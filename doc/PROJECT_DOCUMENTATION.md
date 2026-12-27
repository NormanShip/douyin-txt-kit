# douyin-txt-kit 项目详细说明文档

## 1. 项目概述

`douyin-txt-kit` 是一个面向 **Windows 本地环境** 的轻量级抖音视频语音转文字（ASR）自动化工作流工具。项目通过原生 PowerShell 脚本串联开源媒体下载工具（`yt-dlp` + `FFmpeg`）与本地离线语音识别引擎（`Faster-Whisper-XXL`），实现从 **单条公开抖音视频链接** 到 **本地视频文件 + UTF-8 纯文本稿（`.txt`）+ 时间轴字幕（`.srt` 等）** 的一键转换。

### 核心设计原则
- **纯本地离线转写**：音视频流全程在本地 CPU/GPU 处理，绝不上传第三方云端或调用付费 ASR API，保障数据隐私与零边际成本。
- **零环境冲突**：放弃繁琐的 Python / PyTorch / CUDA 虚拟环境构建，直接采用 `Faster-Whisper-XXL` Windows 独立发行包与系统级 CLI 工具。
- **最小权限与零凭据读取**：当前主版本严格校验 `douyin.com` 域名，不读取本地浏览器 Cookie 或账号登录态，避免会话泄露与越权访问风险。

---

## 2. 目录结构说明

当前工作区目录结构如下：

```text
douyin-txt-kit/
├── run.ps1                      # 主入口脚本：环境自检、URL 校验、视频下载、本地语音转写
├── README.md                    # 快速上手指南与基础故障排查说明
├── CODEX_TASK.md                # 维护约束规范与自动化任务验收标准
├── .gitignore                   # Git 忽略规则（排除下载视频、输出字幕、临时路径记录与二进制工具）
├── tools/                       # 存放 Faster-Whisper-XXL Windows x64 完整解压文件（需手动部署）
│   └── faster-whisper-xxl.exe   # [需部署] 本地语音转写可执行程序及同级运行库 DLL
├── videos/                      # 运行时自动创建/使用：保存 yt-dlp 下载并合并后的 .mp4 原视频
├── transcripts/                 # 运行时自动创建/使用：保存转写输出的 .txt、.srt、.vtt 等文稿
├── .last-download-path.txt      # [运行时临时文件] 记录最近一次下载完成后的视频绝对路径
└── doc/                         # 项目文档目录
    └── PROJECT_DOCUMENTATION.md # 本详细说明文档
```

---

## 3. 系统架构与工作流原理

### 3.1 核心执行流程图

```mermaid
flowchart TD
    A["启动 .\run.ps1"] --> B["初始化目录结构<br/>videos/ transcripts/ tools/"]
    B --> C{"环境依赖自检<br/>yt-dlp / ffmpeg / faster-whisper-xxl.exe"}
    C -- "任一缺失" --> C_ERR["打印安装指引并退出 (Exit 1)"]
    C -- "全部就绪" --> D["读取用户输入 URL (Read-Host)"]
    D --> E{"URI 解析与白名单校验<br/>http(s) + *.douyin.com"}
    E -- "校验失败/空输入" --> E_ERR["拒绝执行并退出 (Exit 1)"]
    E -- "校验通过" --> F["调用 yt-dlp 下载并合并为 MP4<br/>--print-to-file after_move:filepath"]
    F --> G{"下载退出码 == 0 且<br/>.last-download-path.txt 存在?"}
    G -- "否" --> G_ERR["提示检查公开性或更新 yt-dlp (Exit 1)"]
    G -- "是" --> H["读取并校验本地视频文件路径 (-LiteralPath)"]
    H --> I["调用 faster-whisper-xxl.exe 本地转写<br/>--language Chinese --model medium --output_format all"]
    I --> J{"转写退出码 == 0?"}
    J -- "否" --> J_ERR["提示检查 --help 参数与运行库 (Exit 1)"]
    J -- "是" --> K{"检查 transcripts/同名.txt 是否生成"}
    K -- "存在" --> L["输出 TXT 完整路径，流程完成"]
    K -- "不存在" --> M["告警提示手动检查 transcripts/ 目录"]
```

### 3.2 关键技术机制详解

1. **防参数注入与域名白名单（`run.ps1` 第 33–42 行）**
   - 使用 .NET `[Uri]$Url` 强类型解析用户输入，要求协议必须为 `http` 或 `https`，且主机名匹配正则 `(^|\.)douyin\.com$`（兼容 `www.douyin.com`、`v.douyin.com` 等子域）。
   - 既避免了非目标站点的误调用，也彻底阻断了恶意构造 `-o` / `--exec` 等前导横杠字符串向 `yt-dlp` 注入命令行参数的可能。

2. **长文件名截断与路径精确传递（`run.ps1` 第 46–73 行）**
   - **字节级截断防越界**：抖音视频标题常包含大段文案与话题标签，`--output '%(title).120B [%(id)s].%(ext)s'` 将标题限制在 120 字节以内，防止触发 Windows 260 字符 `MAX_PATH` 限制；末尾附加 `[%(id)s]` 确保不同视频即使标题相同也不会相互覆盖。
   - **落盘路径捕获**：利用 `--print-to-file after_move:filepath .last-download-path.txt` 获取 `FFmpeg` 混流合并后的最终文件绝对路径，避免在脚本中通过模糊匹配猜测文件名。
   - **通配符转义安全**：文件名中包含 `[视频ID]`，而方括号 `[` `]` 在 PowerShell 默认 `-Path` 参数中属于通配符模式。脚本在读取记录与验证文件时均采用 `-LiteralPath`，确保含方括号与特殊符号的中文路径精确命中。

3. **本地离线语音识别（`run.ps1` 第 75–91 行）**
   - 调用 `tools\faster-whisper-xxl.exe`，基于 `CTranslate2` 高性能推理引擎运行 Whisper 模型。
   - 默认配置：`--language Chinese`（指定中文避免语种误判）、`--model medium`（兼顾主流 6GB~8GB 显存显卡的推理速度与中文识别准确率）、`--output_format all`（一次性生成纯文本与时间轴字幕）。

---

## 4. 环境部署与安装指南

### 4.1 运行环境要求
- **操作系统**：Windows 10 / Windows 11 (x64)
- **终端环境**：Windows PowerShell 5.1 或 PowerShell 7+
- **硬件建议**：
  - **推荐**：NVIDIA 独立显卡（支持 CUDA，如 RTX 3060 / 4060 及以上，显存 ≥ 6GB 可流畅运行 `medium` 模型，≥ 10GB 可尝试 `large-v3`）。
  - **兼容**：无独立显卡时可回退至 CPU 推理（耗时随视频时长显著增加）。

### 4.2 安装媒体下载工具（`yt-dlp` 与 `FFmpeg`）

推荐使用 Windows 包管理器 [Scoop](https://scoop.sh/) 安装：

```powershell
scoop install yt-dlp ffmpeg-essentials
```

安装完成后验证版本：

```powershell
yt-dlp --version
ffmpeg -version
```

> 若未安装 Scoop，也可使用 `winget install yt-dlp.yt-dlp Gyan.FFmpeg` 安装，并重新打开 PowerShell 窗口使环境变量 `PATH` 生效。

### 4.3 部署本地语音识别器（`Faster-Whisper-XXL`）

1. 访问 GitHub Releases 页面：<https://github.com/Purfview/whisper-standalone-win/releases>
2. 下载最新版本的 **`Faster-Whisper-XXL` Windows x64** 压缩包（通常为 `.7z` 格式）。
3. 将压缩包内的 **全部文件与子文件夹**（包括 `faster-whisper-xxl.exe`、`_internal` 或配套 CUDA/cuBLAS `.dll` 动态链接库）完整解压至本项目的 `tools/` 目录下。
4. 验证可执行文件路径与参数支持：

```powershell
.\tools\faster-whisper-xxl.exe --help
```

> **注意**：首次执行转写时，`Faster-Whisper-XXL` 会自动从 Hugging Face 镜像/源下载 `medium` 模型权重（约 1.5 GB）并缓存至本地，后续运行即可完全离线工作。

---

## 5. 使用说明与输出规范

### 5.1 标准运行步骤

在项目根目录打开 PowerShell，执行以下命令：

```powershell
# 仅在当前 PowerShell 进程临时放行脚本执行策略
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass

# 启动工作流
.\run.ps1
```

根据终端提示 `Paste one Douyin video URL (or its share link)`，粘贴**纯链接部分**并回车：
- 支持格式示例：`https://www.douyin.com/video/7300000000000000000` 或 `https://v.douyin.com/iXXXXXX/`
- **注意**：手机端抖音复制出来的完整分享口令（如 `3.56 复制打开抖音，看看【xxx】https://v.douyin.com/xxx/`）需先删去前后的中文描述，仅保留 `https://...` URL 本体。

### 5.2 输出产物说明

运行成功后，产物分别保存在两个目录中：

| 目录 | 文件命名格式 | 说明 |
| :--- | :--- | :--- |
| `videos/` | `<截断标题> [<视频ID>].mp4` | 合并音视频流后的高清原视频文件 |
| `transcripts/` | `<截断标题> [<视频ID>].txt` | **核心产物**：去除时间轴的纯文本识别稿 |
| `transcripts/` | `<截断标题> [<视频ID>].srt` / `.vtt` / `.tsv` / `.json` | 由 `--output_format all` 附带生成的标准时间轴字幕与分段元数据（视具体发行版支持情况而定） |

---

## 6. 版本演进对比（初版 vs 当前主版本）

相较于早期初始设计版本，当前主版本做了明显的安全性收敛：

| 对比维度 | 早期初始版本 | 当前主版本 (`run.ps1`) | 变更影响评估 |
| :--- | :--- | :--- | :--- |
| **URL 合法性校验** | 仅校验非空字符串 | 新增 `[Uri]` 解析，强制 `http/https` 与 `*.douyin.com` | 安全性大幅提升，消除参数注入隐患 |
| **Cookie 读取策略** | 匿名下载失败后询问是否调用 `--cookies-from-browser chrome` | **完全移除**浏览器 Cookie 读取与重试分支 | 杜绝隐私凭据读取，但受抖音网页反爬限制，匿名下载成功率显著下降 |
| **依赖实测记录** | 未记录宿主机版本 | `README.md` 记录了宿主机 `yt-dlp` 与 `FFmpeg` 实测版本 | 文档状态更透明，明确标注转写器尚未端到端验证 |

---

## 7. 已知局限性与二次开发改进指南

在实际高频使用或二次开发维护中，当前脚本存在以下 **4 个关键技术局限**，建议按需优化：

### 7.1 已下载视频重复运行时的路径丢失 Bug
- **现象**：当同一视频链接已下载到 `videos/`，因转写参数调整或中途报错再次运行 `.\run.ps1` 时，`yt-dlp` 会检测到文件已存在并直接跳过下载与合并阶段（返回退出码 `0`），此时 **`after_move:filepath` 钩子不会触发**，导致 `.last-download-path.txt` 不存在，脚本误判报错退出。
- **修复方向**：改用 `--print-to-file filepath` 配合 `--no-simulate`，或者先通过 `yt-dlp --get-filename` 预获取目标路径，若文件已存在则直接进入转写阶段。

### 7.2 Windows 中文控制台编码不一致隐患
- **现象**：在默认代码页为 GBK（CP936）的 Windows PowerShell 5.1 环境下，`yt-dlp` 写入 `.last-download-path.txt` 的编码若未显式固定，而脚本使用 `Get-Content -Encoding UTF8` 读取，遇到特定中文字符或 Emoji 时可能出现乱码，导致后续 `Test-Path` 找不到视频。
- **修复方向**：在 `yt-dlp` 参数列表中显式加入 `'--encoding', 'utf-8'`。

### 7.3 抖音无 Cookie 下载反爬拦截与分享口令粘贴不便
- **现象**：
  1. 抖音移动端分享默认带中文口令前缀，直接粘贴无法通过 `[Uri]` 校验。
  2. 抖音 Web 端对无 Cookie 请求风控严格，`yt-dlp` 匿名请求常返回空数据或验证码拦截。
- **修复方向**：
  1. 在 URL 解析前用正则 `https?://[^\s]+` 自动从分享口令文本中提取纯链接。
  2. 增加 `-LocalFile` 本地文件模式（或支持把本地 `.mp4` 拖入终端），当在线下载受阻时，允许用户用其他方式保存视频后直接复用本脚本完成离线转写。

### 7.4 CLI 参数化扩展建议
可在 `run.ps1` 顶部引入标准 `param()` 块，使脚本同时支持**交互式运行**与**命令行批处理调用**：

```powershell
param(
    [string]$Url,
    [string]$LocalVideo,
    [ValidateSet('tiny', 'base', 'small', 'medium', 'large-v2', 'large-v3')]
    [string]$Model = 'medium',
    [string]$Language = 'Chinese',
    [string]$OutputFormat = 'all'
)
```

---

## 8. 常见故障排查速查表

| 报错信息 / 现象 | 常见原因 | 解决方案 |
| :--- | :--- | :--- |
| `无法加载文件 run.ps1，因为在此系统上禁止运行脚本` | PowerShell 默认 `Restricted` 执行策略拦截 | 先运行 `Set-ExecutionPolicy -Scope Process Bypass`，再执行 `.\run.ps1` |
| `ERROR: Please enter a valid Douyin URL.` | 粘贴了完整的抖音分享口令（含中文文案） | 删去链接前后的中文文字，仅保留 `https://...douyin.com/...` 部分 |
| `Download failed. This workflow does not read browser cookies...` | `yt-dlp` 版本过旧，或该抖音链接触发了无 Cookie 访问风控 | 1. 运行 `scoop update yt-dlp` 更新解析器；<br/>2. 确认视频为公开状态；<br/>3. 若仍被抖音风控拦截，可手动下载视频后直接调用 `tools\faster-whisper-xxl.exe <视频路径> --language Chinese --model medium --output_dir transcripts --output_format all` |
| `yt-dlp reported success, but the final video path was not recorded.` | 目标视频此前已下载在 `videos/` 目录中，触发了 `after_move` 跳过机制 | 临时删除 `videos/` 下对应的旧 `.mp4` 文件后重跑，或直接对 `videos/` 下已有视频运行 `faster-whisper-xxl.exe` |
| `Transcription failed` 或闪退、提示缺少 DLL | 只复制了 `faster-whisper-xxl.exe` 单文件，或显卡 CUDA 驱动过旧 | 确保将发行包内所有文件完整解压至 `tools/`；更新 NVIDIA 显卡驱动，或添加 `--device cpu` 参数测试 CPU 模式 |
| 输出 TXT 存在同音错别字或背景音乐幻觉词 | Whisper 模型固有特性（尤其在 BGM 嘈杂或无标点口播场景） | 显存充裕时将 `--model medium` 升级为 `--model large-v3`，或开启 VAD 语音活动检测参数（视发行版 `--help` 支持如 `--vad_filter true`），重要文稿需人工复核 |
