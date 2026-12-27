# 抖音视频转 TXT：本地工作流

这套小工具用于 Windows：支持输入一条抖音视频链接（或完整抖音分享口令），尝试用 `yt-dlp` 下载并用本地 `Faster-Whisper-XXL` 生成 TXT 文稿与时间轴字幕；当在线下载受抖音无 Cookie 风控限制时，也支持直接传入本地已保存的音视频文件完成离线转写。全程不调用付费转写 API，不读取浏览器 Cookie。

## 目录

- `run.ps1`：一键工作流脚本（支持交互式运行与命令行参数调用）。
- `videos/`：保存下载的视频。
- `transcripts/`：保存识别出的 `.txt`、`.srt` 等输出。
- `tools/`：放置 Faster-Whisper-XXL Windows x64 发行包的全部文件。
- `doc/PROJECT_DOCUMENTATION.md`：项目架构与详细技术说明文档。

## 第一步：安装下载依赖

本机检查结果（2026-10-15）：yt-dlp `2026.08.19` 和 FFmpeg `9.0.1` 可从 PATH 运行（若仅使用 `-LocalVideo` 转写本地已有视频，则无需调用 `yt-dlp` 与 `ffmpeg`）。若其他电脑尚未安装，在 PowerShell 中运行：

```powershell
scoop install yt-dlp ffmpeg-essentials
```

验证：

```powershell
yt-dlp --version
ffmpeg -version
```

如果 `ffmpeg-essentials` 在当前 Scoop bucket 中不可用，可从 FFmpeg Windows 构建页获取 essentials 构建：<https://www.gyan.dev/ffmpeg/builds/>。

## 第二步：安装本地语音识别器

1. 打开 <https://github.com/Purfview/whisper-standalone-win/releases>。
2. 选择 `Faster-Whisper-XXL` 的 Windows x64 发行包（不是 Pro 版也可以）。
3. 解压发行包中的**全部文件**到本项目的 `tools/` 目录；不要只复制 `.exe`，配套 DLL 也需要保留。
4. 确认文件路径为 `tools/faster-whisper-xxl.exe`。

官方 README 的命令示例支持 `--language`、`--model` 与 `--output_dir`，并说明会在检测到 CUDA 时自动选择 GPU；本机尚未安装该发行版（尚未完成端到端转写实测），因此 `--output_format all` 及该可执行文件的完整参数仍须用本机 `tools\faster-whisper-xxl.exe --help` 确认。首次使用所选模型时需要联网下载模型权重；转写音频在本地处理，不会发送到付费转写 API。RTX 4060 可先用 `medium` 模型，若显存允许并且更重视准确率，再尝试 `large-v3`。

## 第三步：运行

在本文件夹中打开 PowerShell：

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\run.ps1
```

### 方式 1：交互式运行
直接运行 `.\run.ps1`，在提示符中粘贴以下任意一种内容：
- **抖音视频链接**（如 `https://www.douyin.com/video/...` 或 `https://v.douyin.com/...`）
- **手机抖音完整分享口令**（脚本会自动提取其中的 `douyin.com` 链接并剔除前后中文文案）
- **本地已有的视频文件路径**（可直接将 `.mp4` 文件拖入终端窗口，跳过下载直接转写）

### 方式 2：命令行参数调用
支持在命令行直接指定链接、本地文件、识别模型、语言、输出格式或附加转写参数：

```powershell
# 直接传入抖音链接或分享口令
.\run.ps1 -Url "3.56 复制打开抖音，看看【示例】https://v.douyin.com/xxxxxx/"

# 跳过在线下载，直接转写本地视频文件（切换为 large-v3 模型）
.\run.ps1 -LocalVideo "D:\Downloads\demo.mp4" -Model large-v3

# 透传额外参数给 faster-whisper-xxl.exe
.\run.ps1 -LocalVideo ".\videos\sample.mp4" -OutputFormat srt -ExtraWhisperArgs @("--device", "cpu")
```

> **下载限制说明**：脚本仅接受 `douyin.com` 子域名的 HTTP(S) 链接，**不会读取浏览器 Cookie**。若 `yt-dlp` 不支持当前链接或被抖音网页风控拦截，可先执行 `scoop update yt-dlp` 更新后重试，或手动保存视频后通过 `-LocalVideo` 转写。若目标视频此前已下载到 `videos/` 目录，重新运行同一链接会自动复用已有视频进入转写。

## 输出结果

- 原视频：`videos/`
- 文字稿：`transcripts/视频名.txt`
- 字幕与其他格式：默认 `--output_format all` 通常包括 `.srt`、`.vtt`、`.tsv`、`.json`；具体取决于所用发行版版本。

纯 TXT 会保留识别文本，不包含字幕时间码。识别可能错字、漏字或把背景音乐当作说话内容，重要内容应人工复核。

## 故障排查

- **提示缺少 `faster-whisper-xxl.exe`**：确认已经把发行包全部内容放到 `tools/`。
- **下载失败**：确认链接可公开访问，再更新 `yt-dlp`；部分链接需要登录或触发风控无法匿名解析（本脚本不会读取 Cookie），可改用 `-LocalVideo` 转写本地视频。
- **显卡不可用**：可通过 `-ExtraWhisperArgs @("--device", "cpu")` 走 CPU 路径，或按发行包说明检查 CUDA 运行库和驱动。
- **没有 TXT 文件**：查看 `transcripts/` 中实际生成的文件，并运行 `tools\faster-whisper-xxl.exe --help` 确认本版参数。
