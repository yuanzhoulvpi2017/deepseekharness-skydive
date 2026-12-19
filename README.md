# SkydiveMac 1.0.3

> **本项目已停止开发。** 1.0.3 是最后一个版本，保留源码和安装包供参考。

用中文语音或文字操作 Mac。独立版采用 Swift 和 AppKit，可单独运行，无需安装 DeepSeek Harness。说出任务后，你可以随时补充指令，也可以点浮窗上的 × 停止。

**[下载 SkydiveMac 1.0.3 独立版（ZIP）](https://github.com/yuanzhoulvpi2017/deepseekharness-skydive/releases/download/v1.0.3/SkydiveMac-1.0.3-arm64.zip)** · [发布说明](https://github.com/yuanzhoulvpi2017/deepseekharness-skydive/releases/tag/v1.0.3) · [仓库内安装包](dist/SkydiveMac-1.0.3-arm64.zip)

适用于 **Apple 芯片 Mac，macOS 14 或更高版本**。ZIP 内为临时签名的 `SkydiveMac.app`，未经 Apple 公证。也可[从源码构建](docs/STANDALONE.md#构建和验证)。

<details>
<summary>安装包 SHA-256</summary>

```text
52c56eec4b705800e00c8254116f666eff0be3f5cd457802180c648c6031b97a
```

</details>

## 安装与使用

1. 解压 ZIP，将 `SkydiveMac.app` 拖入「应用程序」文件夹并打开。点击菜单栏光球或按 ⌃⌥⇧P 展开浮窗。
2. 试试「打开计算器」或「用 Chrome 在 B 站搜索 DeepSeek」。这些指令可直接执行，无需 API Key。按 ⌃⌥⇧V 切换连续语音，按 ⌃⌥⇧. 停止。
3. 需要问答或多步任务时，右键光球，在「Skydive 设置」中填写自己的 DeepSeek API Key。默认使用 DeepSeek Flash，关闭思考模式。
4. 看屏指导和可选的远程语音转录需要自行部署 [MiniCPM-o 4.5 与 vLLM](docs/STANDALONE.md#rtx-3090-上的-vllm-服务)，并配置 SSH 别名 `ubuntu`。安装包不含模型权重、服务器或密钥。

## 1.0.3 更新

- 需要控制或录屏权限时，浮窗会自动打开系统设置。**将左侧虚线框中的应用拖入系统列表，打开开关。** 权限生效后，助手会核对原窗口，再继续当前任务。
- 可以直接打开视频页、搜索结果和常用网站。**搜索 B 站时直达站内结果页。** 地址无效时会尝试重新规划一次。

![SkydiveMac 1.0.3 的控制权限引导，左侧可拖出应用，右侧可重新打开系统设置](docs/screenshots/1.0.3/permissions.png)

**自动模式可以直接读取控件、点击和填写文本。** 任务文字和读取的控件内容可能发送到 DeepSeek。看屏时，窗口截图会通过 SSH 发给你配置的 Ubuntu 主机，识别摘要可能发给 DeepSeek。请避免在含有敏感信息的页面运行。

[独立版使用说明与模型调研](docs/STANDALONE.md) · [独立版源码](standalone/) · [旧版 Harness 插件文档](docs/HARNESS.md)

## 连 Codex 也对 DeepSeek Harness 感到无奈了

> 这个体验确实很折腾。本来是让助手帮你操作电脑，结果还得你自己到处找授权窗口。
>
> —— Codex，2026 年 12 月 17 日

那次，助手尝试移动鼠标时，DeepSeek Harness 又弹出一项单独的键鼠授权。浮窗让我去另一个会话里找确认按钮，30 秒后请求超时。

修完这个问题，Codex 自己都开始建议把 Skydive 做成独立的 Mac 应用了。下面是当时的完整截图。

![Codex 和作者聊到 DeepSeek Harness 的键鼠授权超时，最后建议独立开发 macOS 客户端](docs/screenshots/0.9.3-permissions.png)

0.9.3 已经把键鼠授权搬进浮窗，可以直接点「仅本会话允许」或「拒绝」。[查看授权说明](docs/HARNESS.md#授权与超时排查)
