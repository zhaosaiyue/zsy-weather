# 二哥天气 · zsy-weather

个人自用的 SwiftUI 天气应用，面向中国国内城市。首页展示实况、24 小时预报、7 天预报、气象预警、分钟降水、空气质量和日出日落。详见[应用方案](doc/zsy-weather-plan.md)。

## 开发环境

工程使用 Xcode 16 的同步文件夹，部署目标为 iOS 17.0 及以上。Mac 需安装完整 Xcode 和目标 iOS 模拟器运行时。真机部署需要支持该设备系统版本的 Xcode。工程仅使用 Apple 系统框架。

## 本地运行

```sh
open ZSYWeather.xcodeproj
```

选择 ZSYWeather 和可用的 iPhone 模拟器，按 ⌘R 运行。未配置和风天气凭据时首页提示配置。晴天、暴雨预警、断网缓存和空数据样例仅用于 Weather/PreviewData.swift 的 Xcode 预览。

命令行构建模拟器版本和无签名真机版本：

```sh
xcodebuild -project ZSYWeather.xcodeproj -scheme ZSYWeather -configuration Debug -destination 'generic/platform=iOS Simulator' build
xcodebuild -project ZSYWeather.xcodeproj -scheme ZSYWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

无签名构建仅用于编译验证，无法直接安装到 iPhone。

## 和风天气

在[和风天气控制台](https://console.qweather.com/)自行创建项目并申请 API Key，获取专属 API Host。核对[产品权限与费用](https://dev.qweather.com/price/)，使用范围包括 GeoAPI、天气预报、天气预警、分钟降水和空气质量。日出日落取自逐日预报，无需单独开通天文接口。

在仓库根目录复制 Secrets.example.xcconfig 为 Secrets.xcconfig，填写 QWEATHER_API_HOST 和 QWEATHER_API_KEY。域名仅填写主机名，不含协议、端口、路径和引号。配置由 Config.xcconfig 在构建时读取，修改后需重新构建。

真实天气首次使用可点定位图标，或点左上角搜索城市。城市列表支持点选切换、左滑删除。下拉强制刷新。定位仅在前台使用，拒绝授权后仍可搜索。“昨天”展示该城市最后保存的当天预报高低温和天气状况，没有对应预报时显示“暂无数据”。

Secrets.xcconfig 不纳入版本控制。密钥会进入应用包，禁止公开安装包、带密钥的构建日志和本地配置。

## 个人签名

在 Xcode 的 Accounts 中添加个人 Apple 账户。连接并信任 iPhone，按系统要求启用开发者模式。在 ZSYWeather 的 Signing & Capabilities 中启用自动签名，选择个人 Team。若标识已被占用，将 Bundle Identifier 改为自己唯一的值。选择 iPhone 作为运行目标后按 ⌘R 安装。

免费 Personal Team 的预置描述文件自签发起 7 天到期，到期后重新构建并安装。[Apple 签名限制](https://developer.apple.com/cn/support/compare-memberships/)

## 许可

自有源代码采用 [MIT](LICENSE) 许可。天气数据由[和风天气](https://www.qweather.com/)及其数据提供方授权，遵循对应产品的使用和署名要求。
