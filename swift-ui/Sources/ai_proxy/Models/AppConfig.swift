import Foundation

struct AppConfig: Codable {
    var bind: String
    var accessKey: String
    var strategy: String
    var requestTimeoutSeconds: Int
    var selectedUpstreamID: UUID?
    var upstreams: [UpstreamProvider]
    var updatedAt: String

    enum CodingKeys: String, CodingKey {
        case bind, accessKey, strategy, requestTimeoutSeconds, selectedUpstreamID, upstreams, updatedAt
        case localProxyHost, localProxyPort, upstreamTimeoutSeconds
    }

    init(
        bind: String,
        accessKey: String,
        strategy: String,
        requestTimeoutSeconds: Int,
        selectedUpstreamID: UUID?,
        upstreams: [UpstreamProvider],
        updatedAt: String
    ) {
        self.bind = bind
        self.accessKey = accessKey
        self.strategy = strategy
        self.requestTimeoutSeconds = requestTimeoutSeconds
        self.selectedUpstreamID = selectedUpstreamID
        self.upstreams = upstreams
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        let bindFromNew = try container.decodeIfPresent(String.self, forKey: .bind)
        let legacyHost = try container.decodeIfPresent(String.self, forKey: .localProxyHost)
        let legacyPort = try container.decodeIfPresent(String.self, forKey: .localProxyPort)

        if let bindFromNew, !bindFromNew.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            bind = bindFromNew
        } else {
            let host = (legacyHost ?? "127.0.0.1").trimmingCharacters(in: .whitespacesAndNewlines)
            let port = (legacyPort ?? "3144").trimmingCharacters(in: .whitespacesAndNewlines)
            bind = "\(host):\(port)"
        }

        accessKey = try container.decodeIfPresent(String.self, forKey: .accessKey) ?? "change-me"
        strategy = try container.decodeIfPresent(String.self, forKey: .strategy) ?? "round_robin"

        if let timeout = try container.decodeIfPresent(Int.self, forKey: .requestTimeoutSeconds) {
            requestTimeoutSeconds = timeout
        } else if let timeoutString = try container.decodeIfPresent(String.self, forKey: .upstreamTimeoutSeconds),
                  let timeoutInt = Int(timeoutString) {
            requestTimeoutSeconds = timeoutInt
        } else {
            requestTimeoutSeconds = 180
        }

        selectedUpstreamID = try container.decodeIfPresent(UUID.self, forKey: .selectedUpstreamID)
        upstreams = try container.decodeIfPresent([UpstreamProvider].self, forKey: .upstreams) ?? []
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt) ?? ISO8601DateFormatter().string(from: Date())
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(bind, forKey: .bind)
        try container.encode(accessKey, forKey: .accessKey)
        try container.encode(strategy, forKey: .strategy)
        try container.encode(requestTimeoutSeconds, forKey: .requestTimeoutSeconds)
        try container.encodeIfPresent(selectedUpstreamID, forKey: .selectedUpstreamID)
        try container.encode(upstreams, forKey: .upstreams)
        try container.encode(updatedAt, forKey: .updatedAt)
    }

    static let `default` = AppConfig(
        bind: "127.0.0.1:3144",
        accessKey: "change-me",
        strategy: "round_robin",
        requestTimeoutSeconds: 180,
        selectedUpstreamID: nil,
        upstreams: [
            UpstreamProvider(name: "nvidia", baseURL: "https://integrate.api.nvidia.com", apiKey: "", enabled: true, direction: .openAIToAnthropic),
        ],
        updatedAt: ISO8601DateFormatter().string(from: Date())
    )
}
