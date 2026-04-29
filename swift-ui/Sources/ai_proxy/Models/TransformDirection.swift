import Foundation

enum TransformDirection: String, Codable, CaseIterable, Hashable {
    case openAIToAnthropic = "openai_to_anthropic"
    case anthropicToOpenAI = "anthropic_to_openai"

    var displayName: String {
        switch self {
        case .openAIToAnthropic:
            return "OpenAI -> Anthropic"
        case .anthropicToOpenAI:
            return "Anthropic -> OpenAI"
        }
    }

    var shortTag: String {
        switch self {
        case .openAIToAnthropic:
            return "[O->A]"
        case .anthropicToOpenAI:
            return "[A->O]"
        }
    }
}
