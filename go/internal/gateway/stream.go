package gateway

import (
	"bufio"
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"
)

type streamState struct {
	RequestedModel   string
	InputTokens      int
	OutputTokens     int
	MessageID        string
	MessageStarted   bool
	TextBlockStarted bool
	TextIndex        int
	NextBlockIndex   int
	OutputText       strings.Builder
	ToolBlocks       map[int]*streamToolBlock
	HasToolUse       bool
}

type streamToolBlock struct {
	ContentIndex int
	ID           string
	Name         string
	Arguments    strings.Builder
	Started      bool
	Stopped      bool
}

func (s *Server) streamAnthropicResponse(w http.ResponseWriter, resp *http.Response, requestedModel string, estimatedInputTokens int) error {
	defer resp.Body.Close()

	flusher, ok := w.(http.Flusher)
	if !ok {
		return fmt.Errorf("streaming not supported by response writer")
	}

	w.Header().Set("Content-Type", "text/event-stream; charset=utf-8")
	w.Header().Set("Cache-Control", "no-cache")
	w.WriteHeader(http.StatusOK)

	state := &streamState{
		RequestedModel: requestedModel,
		InputTokens:    estimatedInputTokens,
		ToolBlocks:     map[int]*streamToolBlock{},
	}

	scanner := bufio.NewScanner(resp.Body)
	scanner.Buffer(make([]byte, 0, 64*1024), 2*1024*1024)

	var event bytes.Buffer
	for scanner.Scan() {
		line := scanner.Text()
		if strings.TrimSpace(line) == "" {
			if event.Len() > 0 {
				done, err := consumeOpenAI2StreamEvent(w, flusher, state, event.Bytes())
				if err != nil {
					return err
				}
				event.Reset()
				if done {
					return nil
				}
			}
			continue
		}
		event.WriteString(line)
		event.WriteByte('\n')
	}

	if err := scanner.Err(); err != nil {
		return err
	}

	if event.Len() > 0 {
		_, err := consumeOpenAI2StreamEvent(w, flusher, state, event.Bytes())
		return err
	}
	return nil
}

type openAIChatStreamEvent struct {
	ID      string `json:"id"`
	Object  string `json:"object"`
	Choices []struct {
		Delta struct {
			Content   string `json:"content,omitempty"`
			ToolCalls []struct {
				Index    int    `json:"index"`
				ID       string `json:"id,omitempty"`
				Type     string `json:"type,omitempty"`
				Function struct {
					Name      string `json:"name,omitempty"`
					Arguments string `json:"arguments,omitempty"`
				} `json:"function,omitempty"`
			} `json:"tool_calls,omitempty"`
		} `json:"delta"`
		FinishReason string `json:"finish_reason,omitempty"`
	} `json:"choices"`
	Usage *struct {
		PromptTokens     int `json:"prompt_tokens"`
		CompletionTokens int `json:"completion_tokens"`
		TotalTokens      int `json:"total_tokens"`
	} `json:"usage,omitempty"`
	Error *struct {
		Message string `json:"message"`
	} `json:"error,omitempty"`
}

func consumeOpenAI2StreamEvent(w http.ResponseWriter, flusher http.Flusher, state *streamState, raw []byte) (bool, error) {
	payload := strings.TrimSpace(extractSSEData(raw))
	if payload == "" {
		return false, nil
	}
	if payload == "[DONE]" {
		stopReason := "end_turn"
		if state.HasToolUse {
			stopReason = "tool_use"
		}
		finalizeStream(w, flusher, state, stopReason)
		return true, nil
	}

	var evt openAIChatStreamEvent
	if err := json.Unmarshal([]byte(payload), &evt); err != nil {
		return false, nil
	}
	if evt.Error != nil && evt.Error.Message != "" {
		return false, fmt.Errorf("upstream error: %s", evt.Error.Message)
	}

	if evt.ID != "" && state.MessageID == "" {
		state.MessageID = evt.ID
	}
	if evt.Usage != nil {
		if evt.Usage.PromptTokens > 0 {
			state.InputTokens = evt.Usage.PromptTokens
		}
		state.OutputTokens = evt.Usage.CompletionTokens
	}

	if err := ensureMessageStarted(w, flusher, state); err != nil {
		return false, err
	}

	for _, choice := range evt.Choices {
		if choice.Delta.Content != "" {
			if err := writeTextDelta(w, flusher, state, choice.Delta.Content); err != nil {
				return false, err
			}
		}

		for _, call := range choice.Delta.ToolCalls {
			if err := writeToolDelta(w, flusher, state, call.Index, call.ID, call.Function.Name, call.Function.Arguments); err != nil {
				return false, err
			}
		}

		if choice.FinishReason != "" {
			stopReason := mapFinishReason(choice.FinishReason)
			if state.HasToolUse {
				stopReason = "tool_use"
			}
			if err := finalizeStream(w, flusher, state, stopReason); err != nil {
				return false, err
			}
			return true, nil
		}
	}

	return false, nil
}

func ensureMessageStarted(w http.ResponseWriter, flusher http.Flusher, state *streamState) error {
	if state.MessageStarted {
		return nil
	}
	if state.MessageID == "" {
		state.MessageID = randomID("msg")
	}
	state.MessageStarted = true
	if err := writeSSE(w, "message_start", map[string]any{
		"type": "message_start",
		"message": map[string]any{
			"id":      state.MessageID,
			"type":    "message",
			"role":    "assistant",
			"model":   state.RequestedModel,
			"content": []any{},
			"usage": map[string]any{
				"input_tokens":  state.InputTokens,
				"output_tokens": 0,
			},
		},
	}); err != nil {
		return err
	}
	flusher.Flush()
	return nil
}

func writeTextDelta(w http.ResponseWriter, flusher http.Flusher, state *streamState, text string) error {
	if !state.TextBlockStarted {
		state.TextBlockStarted = true
		state.TextIndex = state.NextBlockIndex
		state.NextBlockIndex++
		if err := writeSSE(w, "content_block_start", map[string]any{
			"type":  "content_block_start",
			"index": state.TextIndex,
			"content_block": map[string]any{
				"type": "text",
				"text": "",
			},
		}); err != nil {
			return err
		}
		flusher.Flush()
	}

	state.OutputText.WriteString(text)
	if err := writeSSE(w, "content_block_delta", map[string]any{
		"type":  "content_block_delta",
		"index": state.TextIndex,
		"delta": map[string]any{
			"type": "text_delta",
			"text": text,
		},
	}); err != nil {
		return err
	}
	flusher.Flush()
	return nil
}

func writeToolDelta(w http.ResponseWriter, flusher http.Flusher, state *streamState, callIndex int, id, name, arguments string) error {
	block := state.ToolBlocks[callIndex]
	if block == nil {
		block = &streamToolBlock{ID: randomID("toolu")}
		state.ToolBlocks[callIndex] = block
	}
	if id != "" {
		block.ID = id
	}
	if name != "" {
		block.Name = name
	}

	if !block.Started && block.Name != "" {
		if state.TextBlockStarted {
			if err := writeSSE(w, "content_block_stop", map[string]any{
				"type":  "content_block_stop",
				"index": state.TextIndex,
			}); err != nil {
				return err
			}
			flusher.Flush()
			state.TextBlockStarted = false
		}

		block.ContentIndex = state.NextBlockIndex
		state.NextBlockIndex++
		block.Started = true
		state.HasToolUse = true
		if err := writeSSE(w, "content_block_start", map[string]any{
			"type":  "content_block_start",
			"index": block.ContentIndex,
			"content_block": map[string]any{
				"type":  "tool_use",
				"id":    block.ID,
				"name":  block.Name,
				"input": map[string]any{},
			},
		}); err != nil {
			return err
		}
		flusher.Flush()
	}

	if arguments != "" {
		block.Arguments.WriteString(arguments)
		if block.Started {
			if err := writeSSE(w, "content_block_delta", map[string]any{
				"type":  "content_block_delta",
				"index": block.ContentIndex,
				"delta": map[string]any{
					"type":         "input_json_delta",
					"partial_json": arguments,
				},
			}); err != nil {
				return err
			}
			flusher.Flush()
		}
	}

	return nil
}

func finalizeStream(w http.ResponseWriter, flusher http.Flusher, state *streamState, stopReason string) error {
	// Close any open blocks
	if state.TextBlockStarted {
		if err := writeSSE(w, "content_block_stop", map[string]any{
			"type":  "content_block_stop",
			"index": state.TextIndex,
		}); err != nil {
			return err
		}
		flusher.Flush()
	}

	for _, block := range state.ToolBlocks {
		if block.Started && !block.Stopped {
			if err := writeSSE(w, "content_block_stop", map[string]any{
				"type":  "content_block_stop",
				"index": block.ContentIndex,
			}); err != nil {
				return err
			}
			block.Stopped = true
			flusher.Flush()
		}
	}

	outputTokens := state.OutputTokens
	if outputTokens == 0 {
		outputTokens = estimateTextTokens(state.OutputText.String())
	}

	if err := writeSSE(w, "message_delta", map[string]any{
		"type": "message_delta",
		"delta": map[string]any{
			"stop_reason":   stopReason,
			"stop_sequence": nil,
		},
		"usage": map[string]any{
			"output_tokens": outputTokens,
		},
	}); err != nil {
		return err
	}
	flusher.Flush()

	if err := writeSSE(w, "message_stop", map[string]any{"type": "message_stop"}); err != nil {
		return err
	}
	flusher.Flush()
	return nil
}

func writeSSE(w io.Writer, event string, value any) error {
	payload, err := json.Marshal(value)
	if err != nil {
		return err
	}
	_, err = fmt.Fprintf(w, "event: %s\ndata: %s\n\n", event, payload)
	return err
}

func extractSSEData(raw []byte) string {
	lines := strings.Split(string(raw), "\n")
	chunks := make([]string, 0, len(lines))
	for _, line := range lines {
		line = strings.TrimSpace(line)
		if strings.HasPrefix(line, "data:") {
			chunks = append(chunks, strings.TrimSpace(strings.TrimPrefix(line, "data:")))
		}
	}
	return strings.Join(chunks, "\n")
}

func firstNonEmpty(values ...string) string {
	for _, value := range values {
		if strings.TrimSpace(value) != "" {
			return value
		}
	}
	return ""
}
