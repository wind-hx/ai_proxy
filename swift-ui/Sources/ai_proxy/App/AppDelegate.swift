import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var popover = NSPopover()
    private var cancellables = Set<AnyCancellable>()

    private let store = ConfigStore()
    private let proxyManager = ProxyManager()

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
        let isRunning = proxyManager.isServerRunning()
        updateStatusIcon(isRunning: isRunning)
        statusItem?.menu = buildMenu()
    }

    private func updateStatusIcon(isRunning: Bool) {
        guard let button = statusItem?.button else { return }
        let symbol = NSImage(systemSymbolName: "dog.fill", accessibilityDescription: "AI Proxy")
            ?? NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "AI Proxy")
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        let image = symbol?.withSymbolConfiguration(config) ?? symbol
        image?.isTemplate = true
        button.image = image
        button.appearsDisabled = !isRunning
    }

    private func buildMenu() -> NSMenu {
        let isRunning = proxyManager.isServerRunning()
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
        popover.behavior = .transient
        popover.contentSize = NSSize(width: 520, height: 560)
        popover.contentViewController = NSHostingController(
            rootView: RootView(
                store: store,
                proxyManager: proxyManager,
                onSaved: { [weak self] in
                    self?.popover.performClose(nil)
                }
            )
        )
    }

    @objc private func openConfig() {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @objc private func quitApp() {
        proxyManager.stop()
        NSApp.terminate(nil)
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
