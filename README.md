# 抖音视频转 TXT：本地工作流

这套小工具用于 Windows：输入一条抖音视频链接，尝试用 `yt-dlp` 下载，再用本地 Faster-Whisper-XXL 生成 TXT 和时间轴字幕。不调用付费转写 API。

## 目录

- `run.ps1`：一键工作流脚本。
- `videos/`：保存下载的视频。
- `transcripts/`：保存识别出的 `.txt`、`.srt` 等输出。
- `tools/`：放置 Faster-Whisper-XXL Windows x64 发行包的全部文件。

## 第一步：安装下载依赖

本机检查结果（2026-10-15）：yt-dlp `2026.08.19` 和 FFmpeg `9.0.1` 可从 PATH 运行。若其他电脑尚未安装，在 PowerShell 中运行：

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

官方 README 的命令示例支持 `--language`、`--model` 与 `--output_dir`，并说明会在检测到 CUDA 时自动选择 GPU；本机尚未安装发行版，因此 `--output_format all` 及该可执行文件的完整参数仍须用本机 `--help` 确认。首次使用所选模型时需要联网下载模型权重；转写音频在本地处理，不会发送到付费转写 API。RTX 4060 可先用 `medium` 模型，若显存允许并且更重视准确率，再尝试 `large-v3`。

## 第三步：运行

在本文件夹中打开 PowerShell：

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\run.ps1
```

粘贴单条抖音视频链接。脚本只进行不使用 Cookie 的下载尝试；失败后会停止并给出提示。

脚本仅接受 `douyin.com` 子域名的 HTTP(S) 链接，不会读取浏览器 Cookie。若 yt-dlp 不支持当前链接或被抖音拦截，脚本会停止，不会自动上传视频。可先更新 yt-dlp：

```powershell
scoop update yt-dlp
```

之后再重试。网站解析会变化，不保证每条抖音链接一直可下载。

## 输出结果

- 原视频：`videos/`
- 文字稿：`transcripts/视频名.txt`
- 其他格式：脚本请求转写器输出 `all` 格式，通常包括 `.srt`、`.vtt`、`.tsv`、`.json`；具体取决于所用发行版版本。

纯 TXT 会保留识别文本，不包含字幕时间码。识别可能错字、漏字或把背景音乐当作说话内容，重要内容应人工复核。

## 故障排查

- **提示缺少 `faster-whisper-xxl.exe`**：确认已经把发行包全部内容放到 `tools/`。
- **下载失败**：确认链接可公开访问，再更新 yt-dlp；部分链接需要登录或暂时无法解析。本脚本不会读取 Cookie。
- **显卡不可用**：可先让转写器使用其可用的 CPU 路径，或按发行包说明检查 CUDA 运行库和驱动。
- **没有 TXT 文件**：查看 `transcripts/` 中实际生成的文件，并运行 `tools\faster-whisper-xxl.exe --help` 确认本版参数。


