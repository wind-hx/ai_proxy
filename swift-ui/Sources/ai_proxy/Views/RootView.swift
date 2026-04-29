import SwiftUI

struct RootView: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var proxyManager: ProxyManager
    let onSaved: () -> Void

    private var hostBinding: Binding<String> {
        Binding(
            get: { splitBind().host },
            set: { newHost in
                let current = splitBind()
                store.config.bind = "\(newHost):\(current.port)"
            }
        )
    }

    private var portBinding: Binding<String> {
        Binding(
            get: { splitBind().port },
            set: { newPort in
                let current = splitBind()
                store.config.bind = "\(current.host):\(newPort)"
            }
        )
    }

    private var accessKeyBinding: Binding<String> {
        Binding(
            get: { store.config.accessKey },
            set: { store.config.accessKey = $0 }
        )
    }

    private var timeoutBinding: Binding<String> {
        Binding(
            get: { String(store.config.requestTimeoutSeconds) },
            set: {
                if let value = Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    store.config.requestTimeoutSeconds = value
                }
            }
        )
    }

    private func splitBind() -> (host: String, port: String) {
        let raw = store.config.bind.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = raw.split(separator: ":", maxSplits: 1).map(String.init)
        if parts.count == 2 {
            return (parts[0], parts[1])
        }
        return ("127.0.0.1", "3144")
    }

    @ViewBuilder
    private func glassInput<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 6)
            .padding(.vertical, 0)
            .frame(height: 22)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.white.opacity(0.22), lineWidth: 1)
            )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("代理配置").font(.title3).bold()
                Spacer()
                Button("保存") {
                    if store.save() {
                        onSaved()
                    }
                }
            }

            GroupBox("本地代理") {
                VStack(spacing: 10) {
                    HStack {
                        Text("地址")
                        glassInput {
                            TransparentTextField(placeholder: "127.0.0.1", text: hostBinding)
                        }
                        Text("端口")
                        glassInput {
                            TransparentTextField(placeholder: "8787", text: portBinding)
                        }
                        .frame(width: 90)
                    }

                    glassInput {
                        TransparentTextField(placeholder: "访问密钥", text: accessKeyBinding)
                    }

                    HStack {
                        Text("上游请求超时(秒)")
                        glassInput {
                            TransparentTextField(placeholder: "30", text: timeoutBinding)
                        }
                        .frame(width: 90)
                        Spacer()
                    }
                }
            }

            GroupBox("上游服务商") {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(Array(store.config.upstreams.enumerated()), id: \.element.id) { index, _ in
                            let provider = $store.config.upstreams[index]
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    glassInput {
                                        TransparentTextField(placeholder: "服务商名称", text: provider.name)
                                    }
                                    Spacer()
                                    Button("删除") {
                                        store.config.upstreams.remove(at: index)
                                        _ = store.save()
                                    }
                                }
                                glassInput {
                                    TransparentTextField(placeholder: "接口地址", text: provider.baseURL)
                                }
                                glassInput {
                                    TransparentSecureField(placeholder: "API 密钥", text: provider.apiKey)
                                }
                                Picker("转换方向", selection: .constant(TransformDirection.openAIToAnthropic)) {
                                    ForEach(TransformDirection.allCases, id: \.self) { direction in
                                        Text(direction.displayName).tag(direction)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .disabled(true)
                            }
                            .padding(.vertical, 4)
                            if index < store.config.upstreams.count - 1 {
                                Divider()
                            }
                        }
                    }
                }
                .frame(minHeight: 300)

                HStack {
                    Button("新增服务商") {
                        store.config.upstreams.append(
                            UpstreamProvider(
                                name: "",
                                baseURL: "",
                                apiKey: "",
                                enabled: false,
                                direction: .openAIToAnthropic
                            )
                        )
                        _ = store.save()
                    }
                    Spacer()
                    Text("删除方式：点击每条右侧“删除”")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                }
            }
        }
        .padding(16)
        .frame(width: 520, height: 560)
        .background(.ultraThinMaterial)
    }
}
