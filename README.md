# 微信输入法主题插件 0.2

目标版本为微信输入法 4.0.2，构建号 755。主程序和键盘扩展使用同一个主题库。设置从主程序写入签名团队的 App Group，键盘每次出现时读取。

## 应用内设置

打开微信输入法，在界面右上角点「键盘外观」。可在 26 键和九宫格之间切换预览，手动查看深浅色。滑动圆角和间距时会显示 pt 数值并实时更新预览。主题默认关闭，可随时恢复默认。

- 配色提供石墨、雾蓝、松绿。也可以分别定制浅色和深色的底色、字母键、功能键、按下态和文字颜色。
- 字体支持从「文件」导入本地 TTF、OTF。插件接入键帽主字和上标字体，以及已定位的候选栏音节字体。
- 「自定义图标」提供独立的图标导入页面，可逐个换图和恢复默认。删除区分普通与按下，大小写区分关闭、单次大写和锁定，另含表情、中英切换和键盘内的切换键。
- 工具栏的语音、剪贴板与品牌图标可各自导入。品牌图标可设为隐藏，按钮操作仍然可用。语音录制动画由输入法绘制。
- 形状设置控制圆角和键帽边缘。按键位置和触控区域使用输入法布局。
- 「立即重载键盘」发送外观重载通知，也可开启保存后自动重载。键盘切回前台时会重新读取设置。

设置页使用 UIKit 分组列表、系统色与 Dynamic Type。设计参考 [apple-design 技能](https://github.com/tzzs/apple-design-skill) 和 [Apple 列表指南](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables)。

## GitHub Actions 构建

将本目录作为 GitHub 仓库根目录，在 **Actions → Build WeType Theme → Run workflow** 中把双方获准使用的组名填入 `app_group`。例如已生成的修复 IPA 配套组名为 `group.7GWV248G86.rbeYFY2`。工作流在 GitHub 的 macOS runner 使用 iPhoneOS SDK 编译 arm64 dylib。

Artifacts 中的 `WeTypeTheme-4.0.2-755-arm64` 包含 `WeTypeTheme.dylib` 和 `SHA256.txt`。本流程只需插件源码和组名。签名和打包在本机进行，使用主程序与键盘扩展各自匹配的描述文件。

## 验收

- GitHub 日志显示编译、arm64 架构和动态库文件类型校验通过。
- 同一库由主程序和 `wxkb_plugin.appex` 使用后，能从主界面打开「键盘外观」。关闭再打开设置页仍保留所选项目。
- 切出键盘再切回，检查 26 键和九宫格的圆角与间距、深浅色、删除按下态、大小写三态、表情和中英切换，最后检查语音录制、剪贴板和设置关闭后的恢复。
- 如果设置页提示共享容器不可用，检查构建时的 `app_group` 是否与签名描述文件一致。另行记录应用内入口、设置同步和界面效果的真机结果。
- 入口未显示时，在 iOS 控制台按 `WeTypeTheme 0.2` 筛选，确认有 `loaded in wxkb`、`window observers installed` 和 `settings entry attached`。这些消息分别对应识别主程序、注册窗口回调、添加按钮。
