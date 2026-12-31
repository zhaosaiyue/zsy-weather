# zsy-weather

- 项目范围与验收以 doc/zsy-weather-plan.md 为准。工程入口为 ZSYWeather.xcodeproj，Weather 目录由 Xcode 同步。
- SwiftUI 视图负责展示和交互。网络请求、定位、缓存和时间换算独立于视图。城市时间按国内当地时间处理。
- 演示数据与真实数据隔离。切换城市、删除城市和请求取消后，旧任务不得覆盖新状态。
- 不提交 Secrets.xcconfig、签名材料、个人定位、含密钥的构建输出或安装包。
- 使用 README.md 中的构建命令。界面变更核对浅深色、动态字体、空数据、网络异常与预警状态。区分类型检查、模拟器构建和真机验证结果。
