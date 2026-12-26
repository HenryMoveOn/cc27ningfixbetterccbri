# ios27controlfix

修复 ControlCenter27 刚展开时，Control Center 空白区域点按穿透到下层屏幕的问题。

- 包标识：`com.qweasdhxy.cc27ningfixbetterccbri`
- 插件名：`ios27controlfix`
- 源码：`Sources/Tweak.m`
- 构建：使用 Apelin 打开本项目，通过 `apelin-project.json` 构建。
- 部署目标：iOS 16.0 及以上；配置支持 roothide 和 rootless。

控制中心呈现开始后的一秒内，补丁只接住原本会穿透到下层的空白点按；命中控制中心模块自身的触摸仍交给模块处理。

本仓库只包含补丁源码，不包含 ControlCenter27 的安装包或二进制。

## 从早期测试包迁移

此前安装的测试包标识为 `local.apelin.grape`。新包与旧包安装同一个 dylib 路径；安装正式标识的包前，需先卸载旧测试包，再安装新包并重启 SpringBoard。
