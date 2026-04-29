# AI Proxy

macOS 菜单栏代理工具（Swift UI）+ Go 协议转换服务。

## 项目结构

```text
ai_proxy/
├── go/                 # Go 后端
│   ├── main.go
│   ├── go.mod
│   └── internal/
├── swift-ui/           # Swift 菜单栏应用
│   ├── Package.swift
│   └── Sources/ai_proxy/
├── scripts/            # 构建/运行/打包脚本
│   ├── build.sh
│   ├── run-dev.sh
│   └── package.sh
├── version.json        # 统一版本号配置
├── README.md           # 英文文档
└── README.zh-CN.md     # 中文文档
```

## 环境要求

- macOS 13+
- Xcode Command Line Tools
- Go 1.21+
- Swift 6（随 Xcode）

## 开发运行

```bash
cd /Users/feit/Project/go-project/ai_proxy
./scripts/run-dev.sh
```

说明：
- 会先编译 Go 生成 `ai-proxy-server`
- 再运行 Swift 菜单栏应用

## 构建

```bash
cd /Users/feit/Project/go-project/ai_proxy
./scripts/build.sh            # debug
./scripts/build.sh release    # release
```

## 打包 `.app`

```bash
cd /Users/feit/Project/go-project/ai_proxy
./scripts/package.sh
```

输出：
- `/Users/feit/Project/go-project/ai_proxy/dist/AI Proxy.app`

`package.sh` 会：
- 清空并重建 `dist/`
- 构建 Go + Swift release
- 生成并写入 App 图标
- 将 `ai-proxy-server` 复制到 `.app/Contents/Resources/`
- 从 `version.json` 读取版本号和构建号

## 版本配置

所有版本号统一放在：

`/Users/feit/Project/go-project/ai_proxy/version.json`

示例：

```json
{
  "version": "1.0.0",
  "build": "1"
}
```

## 配置文件

运行时配置保存到：

`~/Library/Application Support/AI Proxy/config.json`

首次启动时，若该文件不存在，会从包内默认配置迁移一份。

## 菜单行为（当前）

- 上游服务商配置不完整时不可选
- 选择具体上游服务商：`strategy = 服务商名称`
- 选择“轮询分发”：`strategy = round_robin`
- 可复制代理地址：`http://127.0.0.1:端口/`
- 启停按钮状态：
  - 服务停止时：`停止/重启` 禁用
  - 服务运行时：`启动` 禁用

## 常见问题

1. 启动闪退  
   多见于旧版本将配置写入 `.app/Contents/Resources` 触发签名资源变更。当前版本已改为写入 `Application Support`。

2. 分发后提示“程序已损坏”  
   需要使用 Developer ID 签名并公证（notarize）后分发。

   临时修复（本机手动放行）：

   ```bash
   xattr -rd com.apple.quarantine "/Applications/AI Proxy.app"
   codesign --force --deep --sign - "/Applications/AI Proxy.app"
   ```

3. 图标不更新  
   重新执行 `./scripts/package.sh` 生成全新 `dist`，再替换安装包。

## GitHub 自动发布

工作流文件：

`.github/workflows/release.yml`

触发方式：
- push 到 `main`/`master`
- 手动触发 `workflow_dispatch`

发布逻辑：
- 读取 `version.json` 的版本号
- 使用 `v<version>` 作为 Release tag（例如 `v1.0.0`）
- 若该版本 Release 已存在：跳过打包和发布
- 若不存在：执行构建、打包并上传 Releases 附件
