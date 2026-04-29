import Foundation
import Combine

extension Notification.Name {
    static let upstreamProvidersChanged = Notification.Name("upstreamProvidersChanged")
}

@MainActor
final class ConfigStore: ObservableObject {
    @Published var config: AppConfig
    private let fileURL: URL

    init() {
        self.fileURL = Self.defaultConfigURL()
        self.config = .default
        load()
    }

    static func runtimeConfigURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        if let appSupport {
            return appSupport
                .appendingPathComponent("AI Proxy", isDirectory: true)
                .appendingPathComponent("config.json")
        }
        return URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support/AI Proxy", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    private static func defaultConfigURL() -> URL {
        runtimeConfigURL()
    }

    func load() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )

            if !FileManager.default.fileExists(atPath: fileURL.path),
               let bundleResource = Bundle.main.resourceURL?.appendingPathComponent("config.json"),
               FileManager.default.fileExists(atPath: bundleResource.path) {
                try? FileManager.default.copyItem(at: bundleResource, to: fileURL)
            }

            let data = try Data(contentsOf: fileURL)
            config = try JSONDecoder().decode(AppConfig.self, from: data)
            normalizeDirections()
        } catch {
            _ = save()
        }
    }

    func save() -> Bool {
        do {
            normalizeDirections()
            guard validateUniqueUpstreamNames() else {
                NSLog("save config failed: 上游服务商名称重复，必须唯一")
                return false
            }
            config.updatedAt = ISO8601DateFormatter().string(from: Date())
            let data = try JSONEncoder().encode(config)
            try data.write(to: fileURL, options: .atomic)
            NotificationCenter.default.post(name: .upstreamProvidersChanged, object: nil)
            return true
        } catch {
            NSLog("save config failed: \(error.localizedDescription)")
            return false
        }
    }

    private func validateUniqueUpstreamNames() -> Bool {
        var seen = Set<String>()
        for provider in config.upstreams {
            let key = provider.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if key.isEmpty {
                continue
            }
            if seen.contains(key) {
                return false
            }
            seen.insert(key)
        }
        return true
    }

    private func normalizeDirections() {
        // Keep for future migration hooks.
    }
}
