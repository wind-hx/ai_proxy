# AI Proxy

AI Proxy is a macOS menu bar app (Swift UI) with a Go backend service for protocol conversion and upstream routing.

## Project Layout

```text
ai_proxy/
├── go/                 # Go backend service
│   ├── main.go
│   ├── go.mod
│   └── internal/
├── swift-ui/           # Swift menu bar application
│   ├── Package.swift
│   └── Sources/ai_proxy/
├── scripts/            # Build/run/package scripts
│   ├── build.sh
│   ├── run-dev.sh
│   └── package.sh
├── version.json        # Single source of app/release version
├── .github/workflows/  # GitHub Actions workflows
├── LICENSE
├── README.md           # English README
└── README.zh-CN.md     # Chinese README
```

## Requirements

- macOS 13+
- Xcode Command Line Tools
- Go 1.21+
- Swift 6 (via Xcode toolchain)

## Development Run

```bash
cd /Users/feit/Project/go-project/ai_proxy
./scripts/run-dev.sh
```

This command:
1. builds the Go backend binary (`ai-proxy-server`)
2. copies it into Swift resources
3. runs the Swift menu bar app

## Build

```bash
cd /Users/feit/Project/go-project/ai_proxy
./scripts/build.sh            # debug
./scripts/build.sh release    # release
```

## Package `.app`

```bash
cd /Users/feit/Project/go-project/ai_proxy
./scripts/package.sh
```

Output:

`/Users/feit/Project/go-project/ai_proxy/dist/AI Proxy.app`

`package.sh` will:
- remove and recreate `dist/`
- build Go + Swift release artifacts
- generate app icon
- copy `ai-proxy-server` into `.app/Contents/Resources/`
- read `version` and `build` from `version.json`

## Version Source

All version values are centralized in:

`/Users/feit/Project/go-project/ai_proxy/version.json`

Example:

```json
{
  "version": "1.0.0",
  "build": "1"
}
```

## Runtime Config

Runtime config is stored at:

`~/Library/Application Support/AI Proxy/config.json`

On first launch, if no runtime config exists, the app copies a default config from bundled resources.

## Menu Behavior

- Incomplete upstream entries are not selectable.
- Selecting a specific upstream sets:
  - `strategy = upstream.name`
- Selecting `Round Robin` sets:
  - `strategy = round_robin`
- Copy proxy address copies:
  - `http://127.0.0.1:<port>/`
- Service action enable rules:
  - when service is stopped/error: `Stop` and `Restart` are disabled
  - when service is running: `Start` is disabled

## Open Source

- License: MIT (`LICENSE`)

## GitHub Release Workflow

Workflow file:

`.github/workflows/release.yml`

Triggers:
- push to `main`/`master`
- manual trigger (`workflow_dispatch`)

Behavior:
- reads version from `version.json`
- uses `v<version>` as release tag (for example `v1.0.0`)
- checks whether this Release already exists
- if exists: skip build/publish
- if not exists: build/package and upload release asset

## Common Issues

1. "App is damaged" warning on another machine  
   Proper fix: sign + notarize before distribution.

   Temporary local workaround:

   ```bash
   xattr -rd com.apple.quarantine "/Applications/AI Proxy.app"
   codesign --force --deep --sign - "/Applications/AI Proxy.app"
   ```

2. App icon not refreshed  
   Re-run `./scripts/package.sh` and replace the old app bundle.

3. Service does not stay running  
   Check port conflicts and verify `ai-proxy-server` logs.
