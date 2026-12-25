# cc27ningfixbetterccbri

用于处理 ControlCenter27 与 BetterCCBrightness 同时使用时，白点和夜览附加滑块周围深色背景溢出的兼容补丁。

- 包标识：`com.qweasdhxy.cc27ningfixbetterccbri`
- 源码：`Sources/Tweak.m`
- 构建：使用 Apelin 打开本项目，通过 `apelin-project.json` 构建。
- 部署目标：iOS 16.0 及以上；配置支持 roothide 和 rootless。

补丁通过控制器生命周期和滑块布局回调重新获取附加滑块，裁剪对应材质容器，并限制附加背景的显示。实际兼容效果仍需按设备和插件版本反馈；构建成功不代表已经完成视觉验证。

本仓库只包含兼容补丁源码，不包含 ControlCenter27 或 BetterCCBrightness 的安装包和二进制。

## 从早期测试包迁移

此前安装的测试包标识为 `local.apelin.grape`。新旧包使用相同的 `Grape.dylib` 安装位置，安装新标识的包前应先卸载旧测试包，然后安装新包并重启 SpringBoard。
