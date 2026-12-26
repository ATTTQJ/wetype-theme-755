# WeTypeTheme

WeTypeTheme 是微信输入法 iOS 版的键盘美化插件，支持 4.0.4（759）和 4.0.2（755）。

可以自定义键盘配色、字体、图标和按键音，也可以调整按键的位置、大小与输入内容，并备份和恢复主题配置。


## LCSign 安装包

GitHub Actions 成功构建后，Release 只附带一个 `WeTypeTheme-版本-LCSign-Split.deb`，其中包含六个与主程序及扩展一一对应的 arm64 插件和自动注入规则，无需单独添加 dylib。导入 LCSign 后检查各插件分配的应用/扩展目标，再签名；不要与旧版本或 Universal 同时注入。工作流在 main 分支推送时自动运行，也可以手动触发。
