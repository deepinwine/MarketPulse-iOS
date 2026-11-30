# MarketPulse for iOS

MarketPulse 的 iOS 客户端：SwiftUI 原生界面，数据来自已部署的 MarketPulse 服务器（[stock-choose](https://github.com/zegaosun/stock-choose/tree/marketpulse-android)），K 线图沿用网页版的 ECharts 图表，嵌在原生页面里。

## 功能

- **行情**：搜索证券；四个大盘指数的收盘行情；更新全市场日线、同步品种目录（服务器后台执行，显示进度）；最近一次筛选的概况。
- **自选**：服务器上的观察池（可以停止观察），以及只保存在本机的自选。
- **信号**：筛选记录、信号通知；筛选结果可以按状态查看。
- **个股**：最新价与涨跌幅、K 线读数、周期切换、主图指标（MA、看盘系统、TD9、TD13）、两个可切换的副图、左右翻页、更新 K 线、行情说明、图表设置。
- **设置**：服务器地址、登录与记住登录、外观（跟随系统 / 深色 / 浅色）、网页版。

打开时先显示上次取得的数据，再在后台更新。会话过期后用记住的登录信息自动续期；连不上服务器时给出提示并保留已有内容。

策略编辑、运行筛选、文件夹管理、导入 CSV 还没有原生界面，从「设置 → 打开网页版」进入，登录状态会自动带过去。

## 安装到自己的 iPhone

需要 Xcode、[XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）和一根数据线。手机要先点过「信任此电脑」，并打开「设置 → 隐私与安全性 → 开发者模式」。

```bash
./scripts/build-ios.sh            # 手机连着电脑；接了多台设备时在末尾加 UDID
```

也可以在 Xcode 里打开 `MarketPulse.xcodeproj`，选中手机后按 ⏒ 运行。

用脚本安装时，iOS 会拒绝替用户做第一次启动。在手机上点开 MarketPulse，按提示到「设置 → 通用 → VPN与设备管理 → 开发者APP」信任开发者，之后就能正常打开，只需做这一次。

免费 Apple ID 签出的描述文件只有 7 天有效期，过期后 App 打不开，把手机连回电脑重新执行一次上面的命令即可；服务器地址、登录信息和自选都保留在手机上。

首次打开时服务器地址已经预填，点「继续」后登录。勾选「记住登录」会把登录信息存进系统钥匙串。要换服务器，到「设置 → 更换服务器」。

预填的地址是 `MarketPulse/ServerAddress.swift` 里的 `usual`，签名团队是 `project.yml` 里的 `DEVELOPMENT_TEAM`，换人使用时改这两处再执行 `xcodegen generate`。

## 结构

- `MarketPulse/App`：入口、`AppModel`（会话、各个列表、后台任务）、连接与登录页
- `MarketPulse/Core`：接口客户端、数据模型、钥匙串、磁盘缓存、格式化、配色
- `MarketPulse/Features`：各个页面；其中 `Features/Web` 是「网页版」
- `MarketPulse/Resources/ChartBridge`：K 线图页面（`chart.js` 与 ECharts），由 `Features/Quote/ChartView` 承载
- `project.yml`：XcodeGen 的工程定义，改动后执行 `xcodegen generate`

## 测试

单元测试用一个可路由的假服务器，不需要网络。界面测试会登录一台真实的服务器，通过环境变量传入：

```bash
TEST_RUNNER_MOS_TEST_URL=https://你的地址 TEST_RUNNER_MOS_TEST_USERNAME=… TEST_RUNNER_MOS_TEST_PASSWORD=… \
  xcodebuild test -project MarketPulse.xcodeproj -scheme MarketPulse \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

## 与网页版的差别

- K 线图的画法与网页版一致，是从网页版移植到 `chart.js` 的；读数、周期栏和设置是原生的。
- 副图的读数条压在图的上沿，和网页版一样会挡住那一小块的触摸。
- 网页版里导出 CSV 走系统分享面板，站外链接交给 Safari 打开，页面固定在原始比例。

## 来源

- 上游：[stock-choose](https://github.com/zegaosun/stock-choose) 的 `marketpulse-android` 分支，接口与页面文案都来自它。
- K 线图使用 [Apache ECharts](https://echarts.apache.org/) 5.6（Apache-2.0），许可证见 `MarketPulse/Resources/ChartBridge/ECHARTS-LICENSE`。
