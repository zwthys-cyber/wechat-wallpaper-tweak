# WXChatWallpaper

为 **WeChat 8.0.80（com.tencent.xin）** 适配 Regram / Telegram 风格聊天页面：导航栏、输入框、圆形头像、文字气泡及气泡内时间，并支持纯色 / 渐变 / 相册壁纸、模糊及动态效果。

> 本仓库不包含微信 IPA，也不修改微信本体，只产出一个可被 TrollFools 注入的 `WXChatWallpaper.dylib`。
> 仅用于已安装 TrollStore 的越权环境 / 自用研究。

## 功能

- 设置 → 通用 → 聊天背景 → 新增「聊天壁纸」按钮
- 设置颜色：20 个纯色 + 10 个渐变，支持系统取色器自定义颜色
- 从图库中选择：PHPicker 选图，自动压到 2048px
- 全屏预览：
  - 左右滑动预览更多壁纸
  - 「模糊」开关：半径 30 的实时模糊，带交叉淡入
  - 「动态效果」开关：`UIInterpolatingMotionEffect`（±32pt + 外扩 44pt 防露边）
  - 「应用于所有聊天」
  - 分享当前壁纸
  - 预览内使用相同的 Telegram 气泡轮廓、配色与时间样式
- 应用到聊天：普通会话（`BaseMsgContentViewController`）与公众号会话（`BrandSessionViewController`）背景被替换/覆盖，支持自动刷新
- 备用入口：微信内 **三指长按 1 秒** 打开聊天壁纸
- 诊断日志：壁纸页「编辑 → 诊断日志」，可直接分享

## 不包含

- 参考图一里那 9 张 Telegram 官方预设壁纸（服务端资源，仓库中不存在）。按需求改为纯色 / 渐变色板。
- 每个聊天独立壁纸（当前是全局应用；后续可加）
- Telegram 的消息协议、真实已读回执、在线状态及输入状态；继续使用微信自身的数据与发送流程。
- 图片、语音、红包、转账、小程序等卡片的 Telegram 重绘；这些消息保留原生内容与操作。

## Telegram 聊天页面（0.5.0）

- 默认启用；壁纸页右上角「编辑 → 关闭 / 开启 Telegram 聊天页面样式」可切换。
- 浅色导航栏、蓝色文字按钮、圆角输入框；保留原有语音、表情和附件按钮及其操作。
- 识别到的头像改为圆形，日期标签改为半透明底色；保留头像点击操作。
- 文字消息使用左白右浅绿气泡及底部尾巴；深色模式使用深蓝配色。
- 时间使用消息创建时间、本地时区、24 小时制；末行有空间时并排显示，否则在下方留白中显示。
- 发出消息显示真实发送状态：发送中、失败、成功单勾。微信不提供可验证的个人聊天已读回执，不显示推测的双勾。
- 关闭整页样式会恢复本模块修改的属性、原生文字气泡和消息行高。

参考项目：[Regram-ios](https://github.com/zwthys-cyber/Regram-ios)，本地对照版本 `c04d1641`。
主要参考 `ChatMessageBubbleImages.swift`、`ChatMessageDateAndStatusNode.swift` 的轮廓和时间指标。
本仓库使用 Objective-C / UIKit 适配微信运行时，不直接链接 Telegram 的 Swift / AsyncDisplayKit 消息框架。

适配边界：微信使用私有视图层级，输入栏、头像、日期标签按类名识别；不能保证所有微信版本与子类都匹配。
当前保留微信的消息左右排列与头像位置，不实现 Telegram 的连续消息合并、资料页标题头像或重绘语音/媒体消息。
对使用显式行高代理的聊天表格，普通消息行增加 20pt 为时间留白（包括原生媒体卡片行）；日期等小于 40pt 的行不增加。
自动行高或集合视图尚未适配额外行高，空间不足时隐藏该条消息的时间并记录诊断，避免盖住正文。
构建和几何检查通过不能代替微信真机注入验证，仍需检查键盘、旋转、长消息、深色模式及开关恢复。

## 下载

最新构建：[Releases](https://github.com/zwthys-cyber/wechat-wallpaper-tweak/releases)

## 安装

1. 从 GitHub Actions 最新一次成功的 `build` 下载 artifact **WXChatWallpaper-dylib**
2. 解压得到 `WXChatWallpaper.dylib`
3. 打开 **TrollFools** → 选择微信 → 注入 / Inject → 选择该 dylib → 应用
4. 重启微信
5. 进入 **设置 → 通用 → 聊天背景**，底部会出现绿色「聊天壁纸」按钮
6. 如果按钮没出现：在微信任意界面 **三指长按 1 秒**

## 构建

仅在 GitHub Actions（macOS runner）执行布局回归检查、编译、产物验证与打包。生产服务器只做轻量源码与 Git 操作。Actions 自动执行：

```bash
bash scripts/test-layout.sh
bash scripts/build.sh
bash scripts/verify.sh
```

Actions 产物：`build/WXChatWallpaper.dylib`。`codex/**` 功能分支与 `main` 推送均触发构建。

## 调试

日志路径（微信沙盒内）：

```
Library/Caches/WXChatWallpaper.log
```

壁纸页右上角「编辑 → 诊断日志」可以直接分享出来。日志包含：
- 挂钩安装情况
- 每个聊天页的视图层级（类名 / frame / 背景透明度）
- 注入与壁纸保存结果

## 已知限制 / 待验证

- 不同微信子类（公众号会话、折叠聊天等）可能不继承 `BaseMsgContentViewController` 的 `viewDidLoad` 调用链，需要看日志补钩子
- 某些系统/主题下微信原生背景视图可能仍覆盖壁纸，需要根据日志里的视图层级补充隐藏规则
- 「应用到所有聊天」是全局壁纸，不是每聊天一份
- 仅适配 arm64 / iOS 15+ / 微信 8.0.80

## 结构

```
Sources/
  WXCommon.*                       日志、图像、swizzle 工具
  WXWallpaperConfig.*              壁纸持久化（Application Support + NSUserDefaults）
  WXWallpaperItem.*                纯色/渐变色板
  WXWallpaperViews.*               聊天背景视图、开关、预览气泡、分页
  WXWallpaperGalleryViewController.*  图一对应界面
  WXColorPickerViewController.*    设置颜色
  WXWallpaperPreviewViewController.*  图二对应界面
  WXHooks.m                        运行时挂钩与入口
  WXTelegramChatStyle.*             导航栏、输入框、头像与行高适配
  WXTelegramBubbleLayout.*          时间排版几何（Actions 回归检查）
  WXMessageBubbleHook.*             文字气泡替换与时间/状态
```
