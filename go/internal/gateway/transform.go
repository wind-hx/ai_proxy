package gateway

import (
	"encoding/json"
	"fmt"
	"strings"
)

// ============ Anthropic Request Types ============

type anthropicRequest struct {
	Model         string           `json:"model"`
	System        any              `json:"system,omitempty"`
	Messages      []anthropicInput `json:"messages"`
	Tools         []anthropicTool  `json:"tools,omitempty"`
	ToolChoice    any              `json:"tool_choice,omitempty"`
	MaxTokens     int              `json:"max_tokens,omitempty"`
	Temperature   *float64         `json:"temperature,omitempty"`
	Stream        bool             `json:"stream,omitempty"`
	StopSequences []string         `json:"stop_sequences,omitempty"`
}

type anthropicInput struct {
	Role    string `json:"role"`
	Content any    `json:"content"`
}

type anthropicTool struct {
	Name        string         `json:"name"`
	Description string         `json:"description,omitempty"`
	InputSchema map[string]any `json:"input_schema"`
}

// ============ OpenAI Chat Completions Types ============

type openAIChatRequest struct {
	Model       string           `json:"model"`
	Messages    []any            `json:"messages"`
	Tools       []openAIChatTool `json:"tools,omitempty"`
	ToolChoice  any              `json:"tool_choice,omitempty"`
	Stream      bool             `json:"stream,omitempty"`
	MaxTokens   int              `json:"max_tokens,omitempty"`
	Temperature *float64         `json:"temperature,omitempty"`
}

type openAIChatTool struct {
	Type     string             `json:"type"`
	Function openAIChatFunction `json:"function"`
}

type openAIChatFunction struct {
	Name        string         `json:"name"`
	Description string         `json:"description,omitempty"`
	Parameters  map[string]any `json:"parameters,omitempty"`
}

type openAIChatResponse struct {
	ID      string `json:"id"`
	Object  string `json:"object"`
	Choices []struct {
		Message openAIChatMessage `json:"message"`
		Finish  string            `json:"finish_reason"`
	} `json:"choices"`
	Usage struct {
		PromptTokens     int `json:"prompt_tokens"`
		CompletionTokens int `json:"completion_tokens"`
		TotalTokens      int `json:"total_tokens"`
	} `json:"usage"`
	Error *struct {
		Message string `json:"message"`
		Type    string `json:"type"`
		Code    string `json:"code"`
	} `json:"error,omitempty"`
}

type openAIChatMessage struct {
	Role      string               `json:"role,omitempty"`
	Content   any                  `json:"content,omitempty"`
	ToolCalls []openAIChatToolCall `json:"tool_calls,omitempty"`
}

type openAIChatToolCall struct {
	ID       string `json:"id,omitempty"`
	Type     string `json:"type,omitempty"`
	Function struct {
		Name      string `json:"name,omitempty"`
		Arguments string `json:"arguments,omitempty"`
	} `json:"function,omitempty"`
}

// ============ Build Request ============

func buildOpenAIChatRequest(req anthropicRequest, model string) (openAIChatRequest, int, error) {
	estimatedInputTokens := 0

	result := openAIChatRequest{
		Model:    model,
		Stream:   req.Stream,
		Messages: make([]any, 0, len(req.Messages)+1),
	}

	if systemText := extractSystemText(req.System); systemText != "" {
		result.Messages = append(result.Messages, map[string]any{
			"role":    "system",
			"content": systemText,
		})
		estimatedInputTokens += estimateTextTokens(systemText)
	}

	for _, msg := range req.Messages {
		items, tokens := convertAnthropicMessageToOpenAIChatMessages(msg)
		result.Messages = append(result.Messages, items...)
		estimatedInputTokens += tokens
	}

	if len(req.Tools) > 0 {
		result.Tools = make([]openAIChatTool, 0, len(req.Tools))
		for _, tool := range req.Tools {
			result.Tools = append(result.Tools, openAIChatTool{
				Type: "function",
				Function: openAIChatFunction{
					Name:        tool.Name,
					Description: tool.Description,
					Parameters:  sanitizeToolSchema(tool.InputSchema),
				},
			})
		}
		result.ToolChoice = mapChatToolChoice(req.ToolChoice, hasToolResult(req.Messages))
	}

	if req.MaxTokens > 0 {
		result.MaxTokens = req.MaxTokens
	}
	if req.Temperature != nil {
		result.Temperature = req.Temperature
	}

	return result, estimatedInputTokens, nil
}

func sanitizeToolSchema(schema map[string]any) map[string]any {
	if schema == nil {
		return nil
	}
	sanitized, _ := sanitizeSchemaValue(schema).(map[string]any)
	return sanitized
}

func sanitizeSchemaValue(value any) any {
	switch typed := value.(type) {
	case map[string]any:
		result := make(map[string]any, len(typed))
		for key, item := range typed {
			if key == "propertyNames" {
				continue
			}
			result[key] = sanitizeSchemaValue(item)
		}
		return result
	case []any:
		result := make([]any, 0, len(typed))
		for _, item := range typed {
			result = append(result, sanitizeSchemaValue(item))
		}
		return result
	default:
		return value
	}
}

func convertAnthropicMessageToOpenAIChatMessages(msg anthropicInput) ([]any, int) {
	var items []any
	var tokens int

	switch content := msg.Content.(type) {
	case string:
		items = append(items, map[string]any{
			"role":    msg.Role,
			"content": content,
		})
		tokens = estimateTextTokens(content)

	case []any:
		items, tokens = convertAnthropicBlocksToOpenAIChatMessages(content, msg.Role)
	}

	return items, tokens
}

func convertAnthropicBlocksToOpenAIChatMessages(blocks []any, role string) ([]any, int) {
	var items []any
	var messageParts []map[string]any
	var toolCalls []map[string]any
	var tokens int

	flushMessage := func() {
		if len(messageParts) == 0 && len(toolCalls) == 0 {
			return
		}
		msg := map[string]any{"role": role}
		if len(messageParts) == 1 && messageParts[0]["type"] == "text" {
			msg["content"] = messageParts[0]["text"]
		} else if len(messageParts) > 0 {
			msg["content"] = messageParts
		} else {
			msg["content"] = nil
		}
		if len(toolCalls) > 0 {
			msg["tool_calls"] = toolCalls
		}
		items = append(items, msg)
		messageParts = nil
		toolCalls = nil
	}

	for _, block := range blocks {
		m, ok := block.(map[string]any)
		if !ok {
			continue
		}

		blockType, _ := m["type"].(string)
		switch blockType {
		case "text":
			text, _ := m["text"].(string)
			if text != "" {
				messageParts = append(messageParts, map[string]any{
					"type": "text",
					"text": text,
				})
				tokens += estimateTextTokens(text)
			}

		case "thinking":
			// Skip thinking blocks - Claude's internal reasoning

		case "tool_use":
			callID, _ := m["id"].(string)
			name, _ := m["name"].(string)
			args, _ := json.Marshal(m["input"])
			toolCalls = append(toolCalls, map[string]any{
				"id":   callID,
				"type": "function",
				"function": map[string]any{
					"name":      name,
					"arguments": string(args),
				},
			})
			tokens += estimateTextTokens(string(args))

		case "tool_result":
			flushMessage()
			callID, _ := m["tool_use_id"].(string)
			output := toolResultToString(m["content"])
			items = append(items, map[string]any{
				"role":         "tool",
				"tool_call_id": callID,
				"content":      output,
			})
			tokens += estimateTextTokens(output)

		case "image":
			if part := convertImageBlockToOpenAIChat(m); part != nil {
				messageParts = append(messageParts, part)
			}
		}
	}

	flushMessage()
	return items, tokens
}

func convertImageBlockToOpenAIChat(block map[string]any) map[string]any {
	source, ok := block["source"].(map[string]any)
	if !ok {
		return nil
	}

	sourceType, _ := source["type"].(string)
	switch sourceType {
	case "base64":
		mediaType, _ := source["media_type"].(string)
		data, _ := source["data"].(string)
		if data == "" {
			return nil
		}
		if mediaType == "" {
			mediaType = "image/png"
		}
		return map[string]any{
			"type": "image_url",
			"image_url": map[string]any{
				"url": "data:" + mediaType + ";base64," + data,
			},
		}
	case "url":
		url, _ := source["url"].(string)
		if url == "" {
			return nil
		}
		return map[string]any{
			"type": "image_url",
			"image_url": map[string]any{
				"url": url,
			},
		}
	}
	return nil
}

func toolResultToString(content any) string {
	switch v := content.(type) {
	case string:
		return v
	case []any:
		var parts []string
		for _, item := range v {
			if block, ok := item.(map[string]any); ok {
				if text, ok := block["text"].(string); ok {
					parts = append(parts, text)
				}
			}
		}
		return strings.Join(parts, "\n")
	default:
		data, _ := json.Marshal(v)
		return string(data)
	}
}

func mapToolChoice(toolChoice any, hasToolResult bool) any {
	if toolChoice == nil {
		if hasToolResult {
			return "auto"
		}
		return "required"
	}

	switch tc := toolChoice.(type) {
	case map[string]any:
		choiceType, _ := tc["type"].(string)
		switch choiceType {
		case "tool":
			if name, ok := tc["name"].(string); ok && name != "" {
				return map[string]any{
					"type": "function",
					"name": name,
				}
			}
		case "any":
			return "required"
		case "auto":
			return "auto"
		case "none":
			return "none"
		}
	case string:
		switch tc {
		case "any":
			return "required"
		default:
			return tc
		}
	}

	return "auto"
}

func mapChatToolChoice(toolChoice any, hasToolResult bool) any {
	choice := mapToolChoice(toolChoice, hasToolResult)
	if selected, ok := choice.(map[string]any); ok {
		if name, ok := selected["name"].(string); ok && name != "" {
			return map[string]any{
				"type": "function",
				"function": map[string]any{
					"name": name,
				},
			}
		}
	}
	return choice
}

func hasToolResult(messages []anthropicInput) bool {
	for _, msg := range messages {
		blocks, ok := msg.Content.([]any)
		if !ok {
			continue
		}
		for _, block := range blocks {
			m, ok := block.(map[string]any)
			if !ok {
				continue
			}
			if t, _ := m["type"].(string); t == "tool_result" {
				return true
			}
		}
	}
	return false
}

// ============ Transform Response ============

func transformOpenAIChatResponse(raw []byte, requestedModel string) (map[string]any, error) {
	var resp openAIChatResponse
	if err := json.Unmarshal(raw, &resp); err != nil {
		return nil, err
	}

	if resp.Error != nil && resp.Error.Message != "" {
		return nil, fmt.Errorf("%s", resp.Error.Message)
	}

	var content []map[string]any
	stopReason := "end_turn"

	if len(resp.Choices) > 0 {
		choice := resp.Choices[0]
		if text := chatContentToString(choice.Message.Content); text != "" {
			content = append(content, splitThinkTaggedText(text)...)
		}
		for _, call := range choice.Message.ToolCalls {
			var args map[string]any
			if call.Function.Arguments != "" {
				_ = json.Unmarshal([]byte(call.Function.Arguments), &args)
			}
			toolID := call.ID
			if toolID == "" {
				toolID = randomID("toolu")
			}
			content = append(content, map[string]any{
				"type":  "tool_use",
				"id":    toolID,
				"name":  call.Function.Name,
				"input": args,
			})
			stopReason = "tool_use"
		}
		if choice.Finish != "" {
			stopReason = mapFinishReason(choice.Finish)
		}
	}

	model := requestedModel
	if model == "" {
		model = resp.ID
	}

	return map[string]any{
		"id":            resp.ID,
		"type":          "message",
		"role":          "assistant",
		"model":         model,
		"content":       content,
		"stop_reason":   stopReason,
		"stop_sequence": nil,
		"usage": map[string]any{
			"input_tokens":  resp.Usage.PromptTokens,
			"output_tokens": resp.Usage.CompletionTokens,
		},
	}, nil
}

func chatContentToString(content any) string {
	switch value := content.(type) {
	case string:
		return value
	case []any:
		parts := make([]string, 0, len(value))
		for _, item := range value {
			block, ok := item.(map[string]any)
			if !ok {
				continue
			}
			if text, ok := block["text"].(string); ok {
				parts = append(parts, text)
			}
		}
		return strings.Join(parts, "\n")
	default:
		return ""
	}
}

// ============ Helper Functions ============

func extractSystemText(system any) string {
	switch s := system.(type) {
	case string:
		return strings.TrimSpace(s)
	case []any:
		var parts []string
		for _, block := range s {
			if m, ok := block.(map[string]any); ok {
				if text, ok := m["text"].(string); ok {
					parts = append(parts, text)
				}
			}
		}
		return strings.TrimSpace(strings.Join(parts, "\n"))
	}
	return ""
}

func splitThinkTaggedText(text string) []map[string]any {
	const thinkTagOpen = "🐁"
	const thinkTagClose = " 笔者"

	var blocks []map[string]any
	for {
		openIdx := strings.Index(text, thinkTagOpen)
		if openIdx == -1 {
			if text != "" {
				blocks = append(blocks, map[string]any{"type": "text", "text": text})
			}
			return blocks
		}
		if openIdx > 0 {
			blocks = append(blocks, map[string]any{"type": "text", "text": text[:openIdx]})
		}
		text = text[openIdx+len(thinkTagOpen):]
		closeIdx := strings.Index(text, thinkTagClose)
		if closeIdx == -1 {
			if text != "" {
				blocks = append(blocks, map[string]any{"type": "text", "text": text})
			}
			return blocks
		}
		if closeIdx > 0 {
			blocks = append(blocks, map[string]any{"type": "thinking", "thinking": text[:closeIdx]})
		}
		text = text[closeIdx+len(thinkTagClose):]
	}
}

func resolveModel(requested string, available []string) string {
	requested = strings.TrimSpace(requested)
	if requested == "" {
		if len(available) > 0 {
			return available[0]
		}
		return "gpt-4.1-mini"
	}

	set := make(map[string]struct{}, len(available))
	for _, item := range available {
		set[item] = struct{}{}
	}
	if _, ok := set[requested]; ok {
		return requested
	}

	requestLower := strings.ToLower(requested)
	preferred := []string{}
	switch {
	case strings.Contains(requestLower, "haiku"):
		preferred = []string{"mini", "small", "haiku"}
	case strings.Contains(requestLower, "sonnet"):
		preferred = []string{"4.1", "4o", "sonnet", "turbo"}
	case strings.Contains(requestLower, "opus"):
		preferred = []string{"o1", "o3", "4.1", "4o"}
	}

	for _, keyword := range preferred {
		for _, item := range available {
			if strings.Contains(strings.ToLower(item), keyword) {
				return item
			}
		}
	}
	if len(available) > 0 {
		return available[0]
	}
	return requested
}

func estimateAnthropicInputTokens(req anthropicRequest) int {
	total := estimateTextTokens(extractSystemText(req.System))
	for _, message := range req.Messages {
		switch content := message.Content.(type) {
		case string:
			total += estimateTextTokens(content)
		case []any:
			for _, item := range content {
				block, ok := item.(map[string]any)
				if !ok {
					continue
				}
				switch block["type"] {
				case "text":
					if text, _ := block["text"].(string); text != "" {
						total += estimateTextTokens(text)
					}
				case "tool_result":
					total += estimateTextTokens(toolResultToString(block["content"]))
				case "tool_use":
					raw, _ := json.Marshal(block["input"])
					total += estimateTextTokens(string(raw))
				}
			}
		}
	}
	return total
}
