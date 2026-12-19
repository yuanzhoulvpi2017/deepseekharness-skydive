# SkydiveMac 1.0.3 独立版

> 本项目已停止开发。[下载最终版安装包](https://github.com/yuanzhoulvpi2017/deepseekharness-skydive/releases/download/v1.0.3/SkydiveMac-1.0.3-arm64.zip) · [返回首页](../README.md)

可以退出 Harness 后使用。客户端采用 Swift 和 AppKit，复用插件的浮窗、听写和标注视图。独立构建不包含插件通信模块，无需 Node、DSH 会话或 Harness 账号。当前只构建 Apple Silicon、macOS 14 及以上版本。

## 1.0.3 直接拖动应用授权

当任务需要控制或录屏权限时，浮窗会打开对应的系统设置页。**按住左侧虚线框里的应用，拖进系统设置的应用列表**，再打开开关。如果已在列表中，只要打开开关即可。右侧齿轮可以重新跳转。若系统不接收拖放，单击虚线框可在访达定位当前程序，再用列表下方的「＋」添加。

只有系统检测到授权生效，任务才会继续。若 macOS 要求退出后重开，请按系统提示操作并重新提交任务。可在自动模式说「检查控制权限」或「检查录屏权限」。[Apple 录屏权限说明](https://support.apple.com/zh-cn/guide/mac-help/mchld6aa7d23/mac)

「用 Chrome 在 B 站搜索 DeepSeek」会直接访问站内搜索结果。模型可以打开具体的视频、搜索和内容页。遇到无效地址会重新规划一次。带有危险协议或明显删除、支付、重定向参数的地址仍会拦截。

## 找到正确的控制权限

右键菜单栏光球，查看「控制权限」，也可以在自动模式输入「检查控制权限」。结果来自正在运行的应用，检查时不调用 DeepSeek。

- 需要读取控件而系统尚未授权时，浮窗暂停听写，自动打开「系统设置 → 隐私与安全」下的控制权限列表。macOS 27.2.1 中文界面将该页称为「设备控制和数据访问」，其他版本可能叫「辅助功能」或「无障碍」。
- 使用当前安装位置对应的条目。装在 `~/Applications/SkydiveMac.app` 时，选绿色纸飞机图标的 **SkydiveMac**。只有 macOS 本人验证能授予权限，应用本身不会修改系统开关。
- 列表里找不到时，从浮窗拖入程序，或用「＋」添加。旧开关已打开但自检仍未通过时，先核对文件位置，再只移除对应旧条目，重新添加当前版本。[Apple 的控制权限说明](https://support.apple.com/zh-cn/guide/mac-help/mh43185/mac)
- 等待最多五分钟，可随时点 × 停止。授权生效后，若原应用和窗口仍匹配，就重新读取控件继续任务。已完成的动作不会重放。若窗口已换，任务停止，避免操作错误窗口。

## 1.0.1 取消逐步确认

独立版直接执行启动、读控件、看屏、点击和填字，不再显示「执行一次」或「本会话允许」。任务运行时点浮窗的 × 即可停止。系统隐私授权、钥匙串访问和 macOS 窗口选择器仍由系统管理。原 Harness 插件的授权流程不变。

## 先试三件事

1. 点击菜单栏光球，输入「用 Chrome 打开 B 站」「打开 https://github.com」或「打开计算器」。自动模式直接调用 NSWorkspace，不需要密钥或辅助功能授权。指定网址会直接交给浏览器。像「打开 B 站，然后看看首页有什么视频」这样的指令，打开网页后再由模型处理后续任务。「搜索杭州天气」会在默认浏览器打开百度并发送搜索词。
2. 输入「看屏指导：在哪里调整字号？」并回车。用系统选择器选一个窗口，问题和截图通过 SSH 交给 Ubuntu 上的 MiniCPM。窗口变化时重新识别，最多两分钟、12 张。提示圈只用于指路，无需 DeepSeek 密钥。
3. 右键菜单栏光球，在「Skydive 设置 · DeepSeek 与权限…」保存自己的 [DeepSeek API Key](https://platform.deepseek.com/)，再试「总结当前窗口」。密钥保存在登录钥匙串。开发时也可给进程设置 `DEEPSEEK_API_KEY`，它优先于钥匙串。不要把密钥写进源码、聊天或截图。

| 快捷键 | 用途 |
| --- | --- |
| ⌃⌥⇧P | 展开或隐藏浮窗 |
| ⌃⌥⇧V | 连续语音 |
| ⌃⌥⇧. | 打断当前任务或停止监听 |

展开空输入框会尝试启动本机中文听写。可右键关闭语音，或为本次运行选择「通过 Ubuntu MiniCPM 转录语音」。后者在停顿后发送最长 18 秒的 WAV，等待转录时无法同时听取下一句话。任务完成后可继续输入。执行中补充指令会取消旧任务并重新规划，已经发生的操作无法撤销。新会话清空最近四轮文字记录。

## 谁能看到什么

- **DeepSeek** 负责通用问答与规划。使用 [deepseek-flash](https://api-docs.deepseek.com/zh-cn/) 并[关闭思考](https://api-docs.deepseek.com/zh-cn/guides/thinking_mode/)。请求包含任务文字、最近对话和按任务自动读取的控件文字或画面描述。只有「自动」允许执行。「指路」只读，「只问答」不调桌面工具。
- **Mac** 通过辅助功能读取前台控件，跳过标为密码的输入框。识别到支付、删除、发送等敏感控件时直接停止。识别依赖应用提供的标签，可能漏判，请避免在敏感页面开启自动模式。执行前再次检查窗口和控件身份。最多九轮规划，不执行模型提供的终端命令。系统隐私权限仍须由本人授予。
- **Ubuntu** 接收主动选择的指导画面、可选语音片段。规划时若需要看图，会自动发送前台窗口单张截图至 Ubuntu，MiniCPM 返回的描述会发给 DeepSeek。截图可能含敏感信息，请先遮挡。自绘界面可能缺少可点击的辅助功能控件，目前不会猜坐标点击。

## 构建和验证

在项目根目录运行。默认临时签名，未公证。长期使用建议固定安装路径、Bundle ID 和同一签名身份。使用临时签名时，重新构建可能导致旧权限不再匹配。[Apple 的代码签名与隐私权限说明](https://developer.apple.com/documentation/xcode/creating-distribution-signed-code-for-the-mac/)

如已有本机开发证书，请使用 `SIGN_IDENTITY="Apple Development" sh standalone/build.sh` 代替下方第一行。有多张同名证书时使用具体的身份标识。退出旧版本后，可用 `open ~/Applications/SkydiveMac.app --args --check-control` 启动已安装的独立版并自检。

```sh
sh standalone/build.sh
open standalone/build/Skydive.app
sh standalone/test.sh
sh standalone/test.sh --desktop
sh standalone/test.sh --browser
sh standalone/test.sh --live
```

可选的 `sh standalone/test.sh --drag` 使用独立测试接收区。两分钟内将左侧应用拖到右侧齿轮，测试会校验收到的文件 URL 并退出，不改动系统权限。

产物为 `standalone/build/Skydive-Mac.zip`。基础测试覆盖本地路由、DeepSeek 请求和模拟响应。桌面测试会实际打开计算器，浏览器测试会用 Chrome 打开 B 站。两项都检查浮窗没有确认按钮且能继续输入和重置会话。远程测试发送仓库浮条图片和 Tingting 合成语音，预期识别出「开始对话」和「计算器」。这些测试不调用付费的 DeepSeek API。

## RTX 3090 上的 vLLM 服务

[MiniCPM-o 4.5](https://huggingface.co/openbmb/MiniCPM-o-4_5) 使用 [vLLM 部署方案](https://github.com/OpenSQZ/MiniCPM-V-CookBook/blob/main/deployment/vllm/minicpm-o4_5_vllm.md)。本机实测 vLLM 0.29.0、BF16、8192 上下文、单并发，3090 整卡已用约 21.3 GiB。每次最多一张图和一段音频。没有启用视频、语音合成或全双工流。

Mac 需能用 `ssh -o BatchMode=yes ubuntu` 连接。服务只监听 Ubuntu 的 127.0.0.1:19455。客户端通过标准输入调用 [request.py](../deploy/minicpm/request.py)，由服务器读取令牌并请求 /v1/chat/completions。无需将令牌复制到 Mac。

复建时在 Ubuntu 用户目录创建 skydive-mini，把 [部署文件](../deploy/minicpm/) 放进去。准备兼容 CUDA 的驱动和工具链，确认目标 GPU 空闲。在该目录运行以下命令。先核对模型仓库的自定义代码，启动脚本启用了 trust-remote-code。

```bash
python3.12 -m venv venv
venv/bin/pip install -r requirements.txt
venv/bin/hf download openbmb/MiniCPM-o-4_5 --revision fb09628e98b1f55d8d5b863e0eccfcdd11bff499 --local-dir model
umask 077
test -s token || openssl rand -hex 32 > token
nvidia-smi --query-gpu=uuid,name --format=csv,noheader
# 将 GPU-... 替换为上面的 3090 UUID
echo 'CUDA_VISIBLE_DEVICES=GPU-...' > gpu.env
mkdir -p ~/.config/systemd/user
cp skydive-mini.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now skydive-mini
loginctl show-user "$USER" -p Linger
```

常驻主机已开启 linger。若新主机显示 no，需要管理员允许登出后保留用户服务。排查时先检查以下状态，再运行 Mac 远程测试。

```sh
ssh ubuntu 'systemctl --user is-active skydive-mini && curl -fsS http://127.0.0.1:19455/health'
ssh ubuntu 'journalctl --user -u skydive-mini -n 40 --no-pager'
```

原 qwen38 服务和模型仍保留。仅在需要回退时运行，切换会中断推理。

```sh
ssh ubuntu 'systemctl --user disable --now skydive-mini && systemctl --user enable --now qwen38'
```

## 从 Skydive 和开源实现学到什么

[官方演示](https://openai.com/index/meet-skydive/)的关键是边看、边听、边接受纠正。检查本机 ChatGPT 内嵌的 Skydive.app（26.1214.1002552）时，发现 LiveKit/WebRTC、SCStream、VideoToolbox、AXUIElement 和 CGEvent 等组件或符号。主程序 SHA-256 为 `1d88c39b3933e46e785f795099e91bcd0ac0dd39a18489d3a60d681844266493`，可与[公开拆解](https://github.com/divyanshsinghtomar-ds/skydive-teardown/blob/main/SKYDIVE-TEARDOWN.md)交叉核对。静态信息只能说明客户端具备这些能力，无法确定云端模型、提示词或调度策略。

| 项目 | 可借鉴的具体做法 | 当前取舍 |
| --- | --- | --- |
| [inside-skydive](https://github.com/ClementineY/inside-skydive/blob/main/research/03-execution-and-review/01-command-dispatch-and-recovery.md)、[逆向笔记](https://github.com/aezizhu/skydive-reverse-engineering) | 指令更改、画面变化和停止信号都可能让旧动作失效 | 用任务版本丢弃过期回复，操作前核对前台应用和窗口 |
| [skydive-re](https://github.com/gxcsoccer/skydive-re)、[Freefall](https://github.com/walidboulanouar/freefall) | 原生覆盖层与辅助功能控件配合 | 指路和点击分开，先读控件，再按编号操作 |
| [OpenSky](https://github.com/saadkamal/opensky)、[MiniSkydive](https://github.com/MiG-NJU/MiniSkydive) | 通过 Whisper 或 SenseVoice 将语音切段和转录从任务规划拆开 | 默认本机听写，可换成 3090 转录，保留独立停止快捷键 |
| [Open Skydive](https://github.com/Anil-matcha/open-skydive)、[DeskDive](https://github.com/lymvista/DeskDive) | 让用户随时接管，按任务选择执行路径 | 简单启动和搜索走本地，复杂请求才走规划循环 |
| [opendyv](https://github.com/OttoOps/opendyv) | 独立处理实时传输 | 现阶段每个请求建立 SSH 连接，延迟高于常驻媒体流 |

## 开放权重模型怎么选

| 模型 | 适用环节 | 限制或验证重点 |
| --- | --- | --- |
| [MiniCPM-o 4.5](https://huggingface.co/openbmb/MiniCPM-o-4_5) | 同一套权重处理截图和语音，已部署 | 单并发时，长截图分析会阻塞语音。模型支持的全双工能力仍需专门运行时 |
| [AmphionLive VoiceControl 9B](https://huggingface.co/AmphionLive/AmphionLive-VoiceControl-9B-MLX-4bit) | 在 Mac 上尝试流式语音指令，[桌面方案](https://github.com/AmphionTeam/AmphionLive/blob/main/docs/get-started/hosts/desktop.md)偏向浏览器 | 视觉需另配模型。测试「打开…算了别打开」能否在动作前撤销 |
| [Offstage Ground 4B](https://huggingface.co/exla-ai/offstage-macos-ground-v2-4b-mlx-8bit)、[CUA 8B](https://huggingface.co/exla-ai/offstage-macos-cua-v2-8b-mlx-8bit) | MLX 本地定位，或结合规划操作 Mac | 先测中文菜单、Retina 缩放、多显示器坐标及内存占用 |
| [GUI-Owl 1.5 2B](https://huggingface.co/mPLUG/GUI-Owl-1.5-2B-Instruct)、[UI-TARS 1.5 7B](https://huggingface.co/ByteDance-Seed/UI-TARS-1.5-7B) | 为画布、自绘按钮等缺少辅助功能信息的区域提供候选位置 | 先记录定位命中率和误点率，再考虑开放点击 |

本次只在目标机器实际跑通 MiniCPM。其余为候选方案，未做同机速度排名。如需自行评测，可以测量从说完到出现第一条反馈的耗时、纠正指令后旧动作执行次数，以及应用切换时误操作次数。
