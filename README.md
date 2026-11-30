# MarketPulse for iOS

安卓版 [`MainActivity.java`](https://github.com/zegaosun/stock-choose/blob/marketpulse-android/android/src/com/stockjingxuan/mobile/MainActivity.java) 的 iOS 对应物：一个 `WKWebView` 外壳，界面全部由已部署的 MarketPulse 服务器提供。不含安卓版的「离线试用」。

## 安装到自己的 iPhone

需要 Xcode、[XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）和一根数据线。手机要先点过「信任此电脑」，并打开「设置 → 隐私与安全性 → 开发者模式」。

```bash
./scripts/build-ios.sh            # 手机连着电脑；接了多台设备时在末尾加 UDID
```

也可以在 Xcode 里打开 `MarketPulse.xcodeproj`，选中手机后按 ⏒ 运行。

用脚本安装时，iOS 会拒绝替用户做第一次启动。在手机上点开 MarketPulse，按提示到「设置 → 通用 → VPN与设备管理 → 开发者APP」信任开发者，之后就能正常打开，只需做这一次。

免费 Apple ID 签出的描述文件只有 7 天有效期，过期后 App 打不开，把手机连回电脑重新执行一次上面的命令即可；服务器地址和登录状态都保留在手机上。

首次打开会弹出「连接 MarketPulse」，地址已经预填，点「连接」后按网页提示登录。之后地址会记住；要换服务器点右上角「连接服务器」。

预填的地址是 `MarketPulse/ServerAddress.swift` 里的 `usual`，签名团队是 `project.yml` 里的 `DEVELOPMENT_TEAM`，换人使用时改这两处再执行 `xcodegen generate`。

## 与安卓版的差别

- 站外链接交给 Safari 打开，安卓版是直接拦截。
- 网页里的「导出当前页 CSV」会弹出系统分享面板，可以存到「文件」或隔空投送。
- Service Worker 在 `WKWebView` 里不可用，网页本身有判断，只是没有离线界面缓存。

## 测试

单元测试不需要服务器。界面测试会登录一台真实的服务器，通过环境变量传入：

```bash
TEST_RUNNER_MOS_TEST_URL=https://你的地址 TEST_RUNNER_MOS_TEST_USERNAME=… TEST_RUNNER_MOS_TEST_PASSWORD=… \
  xcodebuild test -project MarketPulse.xcodeproj -scheme MarketPulse \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```
