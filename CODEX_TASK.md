# Codex 任务说明：维护抖音本地转写工作流

请在当前目录维护一个 Windows 本地工作流，目标是：输入单条抖音视频链接，下载视频，并在本地生成 UTF-8 TXT 字幕稿；尽量同时生成 SRT 时间轴字幕。禁止使用付费 API，禁止把视频音频发送给云端转写服务。

## 当前设计

- 下载：系统 PATH 中的 `yt-dlp`，用 `ffmpeg` 合并媒体流。
- 本地转写：`tools/faster-whisper-xxl.exe`，本地模型默认 `medium`、语言 `Chinese`。
- 脚本：`run.ps1`。
- 下载目录：`videos/`。
- 字幕目录：`transcripts/`。

## 你的任务

1. 先阅读 `README.md` 和 `run.ps1`，不要假设依赖已经安装。
2. 检查 `yt-dlp --version`、`ffmpeg -version` 以及 `tools/faster-whisper-xxl.exe --help` 是否可执行。不要把私密 Cookie、账号令牌或任何登录数据写入日志、README 或仓库。
3. 对照本机转写器实际的 `--help` 输出，验证 `--language Chinese`、`--model medium`、`--output_dir`、`--output_format all` 等参数；本机未安装可执行文件时，明确列为未验证。若参数有差异，只修改必要部分并更新 README。
4. 检查 PowerShell 参数传递、错误码判断、视频最终路径记录、中文路径和已有文件情况。修复可以复现的问题。
5. 不得自动读取浏览器 Cookie，也不得提供 Cookie 重试流程。不要绕过付费、私密或访问控制限制。
6. 没有实际跑过下载/转写时，明确标为“未端到端验证”，不得宣称成功。不要为了测试擅自访问私人账号或下载不属于用户的内容。
7. 最终给出最简单的操作方式、实际测试结果、剩余限制，以及 TXT 文件的准确输出路径。


