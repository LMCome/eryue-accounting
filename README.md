# 贰月记账 Android 客户端

自用记账 App 的 Flutter 客户端（包名 `com.eryue.accounting`），数据与 API 均走自有服务器，AI 使用 DeepSeek。

## 自动更新

更新链路与自用 Clash 客户端一致：

- GitHub Release 保存安装包 `eryue-accounting.apk`（arm64 单架构，约 33 MB）
- `update` 分支保存 `update.json`（版本号、更新说明、SHA-256、大小）
- App 启动时通过 `gh-proxy.com` / `ghproxy.net` 镜像读取元数据，弹窗内探测最快线路并 4 段并行下载、校验安装包

推送 `main` 分支或手动触发 `Build Release APK` workflow，会构建、签名并发布新版本。
发布前更新 `pubspec.yaml` 的版本号与 `.github/update-notes.txt` 的本版本更新说明。
