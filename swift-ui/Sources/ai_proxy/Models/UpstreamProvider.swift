import Foundation

struct UpstreamProvider: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var baseURL: String
    var apiKey: String
    var enabled: Bool
    var direction: TransformDirection

    enum CodingKeys: String, CodingKey {
        case id, name, baseURL, baseUrl, apiKey, enabled, direction
    }

    init(
        id: UUID = UUID(),
        name: String,
        baseURL: String,
        apiKey: String,
        enabled: Bool,
        direction: TransformDirection = .openAIToAnthropic
    ) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.enabled = enabled
        self.direction = direction
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decode(String.self, forKey: .name)
        if let newValue = try container.decodeIfPresent(String.self, forKey: .baseUrl) {
            baseURL = newValue
        } else {
            baseURL = try container.decode(String.self, forKey: .baseURL)
        }
        apiKey = try container.decode(String.self, forKey: .apiKey)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        direction = try container.decodeIfPresent(TransformDirection.self, forKey: .direction) ?? .openAIToAnthropic
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(baseURL, forKey: .baseUrl)
        try container.encode(apiKey, forKey: .apiKey)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(direction, forKey: .direction)
    }

}
