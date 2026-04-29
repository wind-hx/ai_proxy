import Foundation
import Combine
import Darwin

enum ProxyStatus: String {
    case running = "运行中"
    case stopped = "已停止"
    case error = "错误"
}

@MainActor
final class ProxyManager: ObservableObject {
    @Published var status: ProxyStatus = .stopped
    private var process: Process?

    // The binary name of the Go service
    private let binaryName = "ai-proxy-server"

    func isServerRunning() -> Bool {
        if let running = process, running.isRunning {
            return true
        }

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        task.arguments = ["-f", binaryName]
        do {
            try task.run()
            task.waitUntilExit()
            return task.terminationStatus == 0
        } catch {
            return false
        }
    }

    func syncStatusFromSystem() {
        status = isServerRunning() ? .running : .stopped
    }

    func stopExistingProcessesOnLaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        task.arguments = ["-f", binaryName]

        do {
            try task.run()
            task.waitUntilExit()
        } catch {
            // Ignore: no process found or command failure shouldn't block app launch.
        }

        process = nil
        status = .stopped
    }

    private func resolveBinaryURL() -> URL? {
        if let resourceURL = Bundle.main.resourceURL {
            let direct = resourceURL.appendingPathComponent(binaryName)
            if FileManager.default.fileExists(atPath: direct.path) {
                return direct
            }

            // `swift run` dev fallback: SwiftPM often places resources in a sibling .bundle.
            let debugBundle = resourceURL.appendingPathComponent("ai_proxy_ai_proxy.bundle")
            let fromBundle = debugBundle.appendingPathComponent(binaryName)
            if FileManager.default.fileExists(atPath: fromBundle.path) {
                return fromBundle
            }
        }

        // Manual fallback for non-standard launch environments.
        if let executableURL = Bundle.main.executableURL {
            let executableDir = executableURL.deletingLastPathComponent()
            let siblingResource = executableDir
                .deletingLastPathComponent()
                .appendingPathComponent("Resources")
                .appendingPathComponent(binaryName)
            if FileManager.default.fileExists(atPath: siblingResource.path) {
                return siblingResource
            }
        }

        return nil
    }

    private func splitBind(_ bind: String) -> (host: String, port: String) {
        let trimmed = bind.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":", maxSplits: 1).map(String.init)
        if parts.count == 2 {
            return (parts[0], parts[1])
        }
        return ("127.0.0.1", "3144")
    }

    func start(config: AppConfig) {
        stop()

        // 1. Locate the binary in resources (works for both `swift run` and packaged app)
        guard let binaryURL = resolveBinaryURL() else {
            self.status = .error
            NSLog("Error: Binary \(binaryName) not found in app resources")
            return
        }

        let process = Process()
        process.executableURL = binaryURL

        // 2. Pass config as arguments (Example: -host 127.0.0.1 -port 3144)
        // This assumes the Go binary accepts these flags
        let bind = splitBind(config.bind)
        process.arguments = [
            "-host", bind.host,
            "-port", bind.port,
            "-access-key", config.accessKey,
            "-request-timeout-seconds", String(config.requestTimeoutSeconds)
        ]
        process.environment = {
            var env = ProcessInfo.processInfo.environment
            env["AI_PROXY_CONFIG_PATH"] = ConfigStore.runtimeConfigURL().path
            return env
        }()

        // Redirect output to avoid clogging the system log or to capture errors
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()
            self.process = process
            self.status = .running
            NSLog("AI Proxy service started successfully")

            // Monitor for unexpected termination
            process.terminationHandler = { [weak self] _ in
                DispatchQueue.main.async {
                    self?.status = .stopped
                    self?.process = nil
                }
            }
        } catch {
            self.status = .error
            NSLog("Failed to start proxy service: \(error.localizedDescription)")
        }
    }

    func stop() {
        if let runningProcess = process {
            runningProcess.terminate()
            let waitResult = runningProcess.waitUntilExit(timeout: 1.5)
            if !waitResult {
                runningProcess.interrupt()
                let secondWait = runningProcess.waitUntilExit(timeout: 1.0)
                if !secondWait {
                    Darwin.kill(runningProcess.processIdentifier, SIGKILL)
                    _ = runningProcess.waitUntilExit(timeout: 1.0)
                }
            }
            process = nil
            self.status = .stopped
            NSLog("AI Proxy service stopped")
        } else {
            self.status = .stopped
        }
    }

    func restart(config: AppConfig) {
        NSLog("Restarting AI Proxy service...")
        stop()
        start(config: config)
    }
}

private extension Process {
    func waitUntilExit(timeout: TimeInterval) -> Bool {
        if !isRunning {
            return true
        }

        let deadline = Date().addingTimeInterval(timeout)
        while isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        return !isRunning
    }
}
