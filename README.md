# WXChatWallpaper

为 **WeChat 8.0.80（com.tencent.xin）** 移植 Regram / Telegram 风格的聊天壁纸：纯色 / 渐变 / 相册图片，带 **模糊** 与 **动态效果（倾斜视差）**，可一键应用到所有聊天。

> 本仓库不包含微信 IPA，也不修改微信本体，只产出一个可被 TrollFools 注入的 `WXChatWallpaper.dylib`。
> 仅用于已安装 TrollStore 的越权环境 / 自用研究。

## 0.6.0 消息排列与悬浮输入栏

按用户提供的 Swiftgram 聊天截图适配，按要求保留微信顶部栏：

- 已确认的私聊文字消息移除逐条头像占位，气泡靠近两侧；群聊、媒体与卡片保留原排列。
- 日期采用较小的半粗白字和深色圆角底色。
- 浅绿色发出气泡与较大圆角；继续沿用恢复版的时间实现。
- 底部增加非交互的输入胶囊、按钮圆形底色；保留微信语音、表情、附件按钮的位置与操作，不伪造 Telegram 功能。
- 只处理日志确认的底部 `InputToolContainerView` / `InputToolViewBar`；不修改整屏 `MMInputToolView` 或顶部栏。
- 「编辑 → 关闭 / 开启 Telegram 消息排列与悬浮输入栏」可恢复原布局。

消息单元复用及每次原生布局前恢复本模块的位移和头像状态，再按当次微信布局重新应用。
不修改消息行高或列表刷新。输入容器过高或无法确认私聊元数据时保留原布局。
GitHub Actions 增加 iOS 模拟器 UIKit 检查：私聊对齐、群聊不变、原生操作对象保留、整屏输入容器透明、重复布局及开关恢复、日期底色。
模拟器使用根据真机日志建立的视图，不包含微信二进制，仍需真机确认键盘、语音模式、引用及滚动复用效果。

## 0.5.3 拍一拍识别与引用诊断

根据 0.5.2 真机日志确认：`ChatTimeCellView` 匹配到日期标签，拍一拍的实际类为 `AppPatMessageCellView`。
新增拍一拍类识别，增强其中的 `UILabel`；自绘文字仍保持原样。
引用区域在当前样本中尚未匹配，新增有限的视图结构诊断，按不同类名树记录最多 12 组结构。
日志仅包含类名、frame、显示状态及文字颜色属性是否存在，不记录消息内容。

0.5.0 的日志也显示：`MMInputToolView` 的 frame 为整屏，设置不透明底色会覆盖聊天列表；
0.5.1 已撤回该改动。后续输入栏适配必须定位底部的 `InputToolContainerView` / `InputToolViewBar`，不能为整屏容器着色。
本次不更改输入栏、消息行高、列表刷新或消息几何。

## 0.5.2 壁纸文字增强

在 0.5.1 恢复版基础上，仅增强识别到的日期、系统提示和引用区域中的 `UILabel` 文字：白色文字配深色阴影。
保留原有字体、附件和显式链接属性。仅在应用自定义壁纸时生效，默认开启。
壁纸页「编辑 → 关闭 / 开启壁纸文字增强」可切换，移除壁纸或复用消息单元时恢复原有文字属性。
未知的私有视图或自行绘制文字的 `RichTextView` 不强行修改；诊断日志记录单元类名与匹配标签数量，便于后续按真机层级适配。
这一步不包含完整 Telegram 聊天页移植；不新增列表刷新、行高代理、输入框或背景容器修改。

## 0.5.1 显示回归修复

收到 0.5.0 安装后聊天记录区域空白、输入栏出现双层边框的反馈后，撤回该版本新增的整页样式适配。
聊天页相关源码恢复到 `9d47ef3`（0.4.2）的实现：保留原来的壁纸、文字气泡和时间功能。
移除新增的消息行高代理挂钩、主动 `reloadData`、输入框边框覆盖，以及无壁纸时额外执行的背景处理。
截图无法确定是哪一条路径导致消息显示异常，因此先整体撤回这些新增路径。
本次恢复显示逻辑，不改变微信消息存储。GitHub 的编译和产物校验不能代替真机验收。
后续 Telegram 整页样式需在原生消息显示正常的基础上逐项验证。

所有编译及产物检查仅在 GitHub Actions 运行，生产服务器不运行应用、编译或测试。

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
  - 预览内带微信风格示例气泡与时间（对应参考图二）
- 应用到聊天：普通会话（`BaseMsgContentViewController`）与公众号会话（`BrandSessionViewController`）背景被替换/覆盖，支持自动刷新
- 备用入口：微信内 **三指长按 1 秒** 打开聊天壁纸
- 诊断日志：壁纸页「编辑 → 诊断日志」，可直接分享

## 不包含

- 参考图一里那 9 张 Telegram 官方预设壁纸（服务端资源，仓库中不存在）。按需求改为纯色 / 渐变色板。
- 每个聊天独立壁纸（当前是全局应用；后续可加）
- 真正的聊天气泡皮肤替换（预览里的气泡只是示意，不改聊天页气泡）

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

GitHub Actions（macOS runner）自动执行：

```bash
bash scripts/build.sh
```

本地产物：`build/WXChatWallpaper.dylib`。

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
```
