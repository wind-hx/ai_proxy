import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var configPopover = NSPopover()
    private var aboutPopover = NSPopover()
    private var cancellables = Set<AnyCancellable>()

    private let store = ConfigStore()
    private let proxyManager = ProxyManager()

    private struct VersionConfig: Decodable {
        let version: String
        let build: String
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupPopover()
        setupStatusItem()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(refreshMenu),
            name: .upstreamProvidersChanged,
            object: nil
        )

        store.$config
            .sink { [weak self] _ in
                self?.refreshMenu()
            }
            .store(in: &cancellables)

        proxyManager.$status
            .sink { [weak self] _ in
                self?.refreshMenu()
            }
            .store(in: &cancellables)

        // Ensure a clean startup state.
        proxyManager.stopExistingProcessesOnLaunch()
        refreshMenu()
    }

    func applicationWillTerminate(_ notification: Notification) {
        proxyManager.stop()
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem?.button {
            button.title = ""
        }
        updateStatusIcon(isRunning: proxyManager.isServerRunning())
        statusItem?.menu = buildMenu()
    }

    @objc private func refreshMenu() {
        let isRunning = proxyManager.status == .running || proxyManager.isServerRunning()
        updateStatusIcon(isRunning: isRunning)
        statusItem?.menu = buildMenu()
    }

    private func updateStatusIcon(isRunning: Bool) {
        guard let button = statusItem?.button else { return }
        let symbol = NSImage(systemSymbolName: "dog.fill", accessibilityDescription: "AI Proxy")
            ?? NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "AI Proxy")
        let base = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        let color = NSImage.SymbolConfiguration(hierarchicalColor: isRunning ? .labelColor : .systemGray)
        let image = symbol?.withSymbolConfiguration(base.applying(color)) ?? symbol
        image?.isTemplate = false
        button.appearsDisabled = false
        button.image = image
    }

    private func buildMenu() -> NSMenu {
        let isRunning = proxyManager.status == .running || proxyManager.isServerRunning()
        let menu = NSMenu()
        menu.autoenablesItems = false

        let configItem = NSMenuItem(title: "配置", action: #selector(openConfig), keyEquivalent: "")
        configItem.target = self
        menu.addItem(configItem)

        if store.config.upstreams.isEmpty {
            let emptyItem = NSMenuItem(title: "暂无上游服务商", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        } else {
            for provider in store.config.upstreams {
                let displayName = provider.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? "未命名服务商"
                    : provider.name
                let complete = isProviderComplete(provider)
                let item = NSMenuItem(
                    title: complete
                        ? "\(displayName) \(provider.direction.shortTag)"
                        : "\(displayName) \(provider.direction.shortTag) (配置不完整)",
                    action: complete ? #selector(selectUpstream(_:)) : nil,
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = provider.id.uuidString
                item.isEnabled = complete
                item.state = item.isEnabled && store.config.selectedUpstreamID == provider.id ? .on : .off
                menu.addItem(item)
            }
        }

        let roundRobinItem = NSMenuItem(title: "轮询分发", action: #selector(selectRoundRobin), keyEquivalent: "")
        roundRobinItem.target = self
        roundRobinItem.isEnabled = store.config.upstreams.contains { isProviderComplete($0) }
        roundRobinItem.state = store.config.selectedUpstreamID == nil ? .on : .off
        menu.addItem(roundRobinItem)

        menu.addItem(.separator())

        let startItem = NSMenuItem(title: "启动", action: #selector(startService), keyEquivalent: "s")
        startItem.target = self
        startItem.isEnabled = !isRunning
        menu.addItem(startItem)

        let stopItem = NSMenuItem(title: "停止", action: #selector(stopService), keyEquivalent: "t")
        stopItem.target = self
        stopItem.isEnabled = isRunning
        menu.addItem(stopItem)

        let restartItem = NSMenuItem(title: "重启", action: #selector(restartService), keyEquivalent: "r")
        restartItem.target = self
        restartItem.isEnabled = isRunning
        menu.addItem(restartItem)

        // Dynamic status from ProxyManager
        let statusText = isRunning ? ProxyStatus.running.rawValue : ProxyStatus.stopped.rawValue
        let statusItemMenu = NSMenuItem(title: "状态: \(statusText)", action: nil, keyEquivalent: "")
        statusItemMenu.isEnabled = false
        menu.addItem(statusItemMenu)

        let currentPort = parseBindPort(from: store.config.bind)
        let portText = currentPort.isEmpty ? "-" : currentPort
        let portItem = NSMenuItem(title: "Http Port: \(portText)", action: nil, keyEquivalent: "")
        portItem.isEnabled = false
        menu.addItem(portItem)

        let copyProxyItem = NSMenuItem(title: "复制代理地址", action: #selector(copyProxyAddress), keyEquivalent: "c")
        copyProxyItem.target = self
        copyProxyItem.isEnabled = !currentPort.isEmpty
        menu.addItem(copyProxyItem)

        menu.addItem(.separator())

        let aboutItem = NSMenuItem(title: "关于", action: #selector(showAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        let quitItem = NSMenuItem(title: "退出", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    private func isProviderComplete(_ provider: UpstreamProvider) -> Bool {
        let normalizedName = provider.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let isUniqueName = store.config.upstreams.filter {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == normalizedName.lowercased()
        }.count == 1

        return !normalizedName.isEmpty &&
            isUniqueName &&
            !provider.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !provider.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func parseBindPort(from bind: String) -> String {
        let trimmed = bind.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":", maxSplits: 1).map(String.init)
        return parts.count == 2 ? parts[1] : ""
    }

    private func proxyAddressForCopy() -> String? {
        let port = parseBindPort(from: store.config.bind)
        guard !port.isEmpty else {
            return nil
        }
        return "http://127.0.0.1:\(port)/"
    }

    private func setupPopover() {
        configPopover.behavior = .transient
        configPopover.contentSize = NSSize(width: 520, height: 560)
        configPopover.contentViewController = NSHostingController(
            rootView: RootView(
                store: store,
                proxyManager: proxyManager,
                onSaved: { [weak self] in
                    self?.configPopover.performClose(nil)
                }
            )
        )

        aboutPopover.behavior = .transient
        aboutPopover.contentSize = NSSize(width: 200, height: 88)
        aboutPopover.contentViewController = NSHostingController(
            rootView: AboutView(version: loadVersionString())
        )
    }

    @objc private func openConfig() {
        guard let button = statusItem?.button else { return }
        aboutPopover.performClose(nil)
        if configPopover.isShown {
            configPopover.performClose(nil)
        } else {
            configPopover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @objc private func quitApp() {
        proxyManager.stop()
        NSApp.terminate(nil)
    }

    @objc private func showAbout() {
        guard let button = statusItem?.button else { return }
        if let hosting = aboutPopover.contentViewController as? NSHostingController<AboutView> {
            hosting.rootView = AboutView(version: loadVersionString())
        }
        configPopover.performClose(nil)
        if aboutPopover.isShown {
            aboutPopover.performClose(nil)
        } else {
            aboutPopover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func loadVersionString() -> String {
        let fileManager = FileManager.default
        var candidates: [URL] = []

        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("version.json"))
        }
        candidates.append(URL(fileURLWithPath: fileManager.currentDirectoryPath).appendingPathComponent("version.json"))
        candidates.append(URL(fileURLWithPath: fileManager.currentDirectoryPath).appendingPathComponent("../version.json"))

        for url in candidates {
            if let data = try? Data(contentsOf: url),
               let cfg = try? JSONDecoder().decode(VersionConfig.self, from: data) {
                return "\(cfg.version) (\(cfg.build))"
            }
        }
        return "1.0.0 (1)"
    }

    @objc private func startService() {
        proxyManager.start(config: store.config)
        refreshMenu()
    }

    @objc private func stopService() {
        proxyManager.stop()
        refreshMenu()
    }

    @objc private func restartService() {
        proxyManager.restart(config: store.config)
        refreshMenu()
    }

    @objc private func copyProxyAddress() {
        guard let address = proxyAddressForCopy() else {
            return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(address, forType: .string)
    }

    @objc private func selectUpstream(_ sender: NSMenuItem) {
        guard
            let idString = sender.representedObject as? String,
            let id = UUID(uuidString: idString),
            let provider = store.config.upstreams.first(where: { $0.id == id }),
            isProviderComplete(provider)
        else {
            return
        }
        store.config.selectedUpstreamID = id
        store.config.strategy = provider.name.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = store.save()
        refreshMenu()
    }

    @objc private func selectRoundRobin() {
        guard store.config.upstreams.contains(where: { isProviderComplete($0) }) else {
            return
        }
        store.config.selectedUpstreamID = nil
        store.config.strategy = "round_robin"
        _ = store.save()
        refreshMenu()
    }
}

private struct AboutView: View {
    let version: String

    var body: some View {
        VStack(spacing: 6) {
            Text("AI Proxy")
                .font(.headline)
                .bold()
            Text("版本 \(version)")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(12)
        .background(.ultraThinMaterial)
    }
}
