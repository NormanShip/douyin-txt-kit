# douyin-txt-kit 项目详细说明文档

## 1. 项目概述

`douyin-txt-kit` 是一个面向 **Windows 本地环境** 的轻量级抖音视频语音转文字（ASR）自动化工作流工具。项目通过原生 PowerShell 脚本串联开源媒体下载工具（`yt-dlp` + `FFmpeg`）与本地离线语音识别引擎（`Faster-Whisper-XXL`），实现从 **抖音视频链接 / 移动端分享口令 / 本地媒体文件** 到 **UTF-8 纯文本稿（`.txt`）+ 时间轴字幕（`.srt` 等）** 的一键转换。

### 核心设计原则
- **纯本地离线转写**：音视频流全程在本地 CPU/GPU 处理，绝不上传第三方云端或调用付费 ASR API，保障数据隐私与零边际成本。
- **零环境冲突**：放弃繁琐的 Python / PyTorch / CUDA 虚拟环境构建，直接采用 `Faster-Whisper-XXL` Windows 独立发行包与系统级 CLI 工具。
- **最小权限与零凭据读取**：严格校验 `douyin.com` 域名并使用 `--` 参数隔离，不读取本地浏览器 Cookie 或账号登录态；在线下载受阻时支持本地视频直传兜底。

---

## 2. 目录结构说明

```text
douyin-txt-kit/
├── run.ps1                      # 主入口脚本：参数解析、口令提取、环境自检、视频下载与复用、本地转写
├── README.md                    # 快速上手指南与基础故障排查说明
├── CODEX_TASK.md                # 维护约束规范与自动化任务验收标准
├── .gitignore                   # Git 忽略规则（排除下载视频、输出字幕、临时记录文件与二进制工具）
├── tools/                       # 存放 Faster-Whisper-XXL Windows x64 完整解压文件（需手动部署）
│   ├── .gitkeep                 # 目录占位文件
│   └── faster-whisper-xxl.exe   # [需部署] 本地语音转写可执行程序及同级运行库 DLL
├── videos/                      # 保存 yt-dlp 下载并合并后的 .mp4 原视频
├── transcripts/                 # 保存转写输出的 .txt、.srt、.vtt 等文稿
└── doc/                         # 项目文档目录
    └── PROJECT_DOCUMENTATION.md # 本详细说明文档
```

> 运行期间会在项目根目录短暂生成 `.last-download-path.txt` 与 `.last-download-id.txt` 用于跨进程传递 `yt-dlp` 元数据，下载阶段结束后由 `finally` 块自动清理。

---

## 3. 系统架构与工作流原理

### 3.1 核心执行流程图

```mermaid
flowchart TD
    A["启动 .\run.ps1 (支持 CLI 参数或交互输入)"] --> B{"检查 tools\faster-whisper-xxl.exe"}
    B -- "缺失" --> B_ERR["打印下载解压指引并退出 (Exit 1)"]
    B -- "就绪" --> C{"输入模式判定<br/>-LocalVideo 或拖入本地文件?"}
    C -- "本地文件模式" --> D["校验本地媒体文件存在性 (-LiteralPath)"]
    D --> K["调用 faster-whisper-xxl.exe 本地转写"]
    C -- "在线链接/口令模式" --> E["正则提取 URL + [Uri] 白名单校验<br/>http(s) + *.douyin.com"]
    E -- "校验失败" --> E_ERR["拒绝执行并退出 (Exit 1)"]
    E -- "校验通过" --> F{"检查 yt-dlp 与 ffmpeg"}
    F -- "缺失" --> F_ERR["提示 scoop 安装指令并退出 (Exit 1)"]
    F -- "就绪" --> G["调用 yt-dlp 下载 (--encoding utf-8 --no-simulate)<br/>记录 after_move:filepath 与 video:%(id)s"]
    G --> H{"下载退出码 == 0?"}
    H -- "否" --> H_ERR["提示更新 yt-dlp 或改用 -LocalVideo (Exit 1)"]
    H -- "是" --> I{"after_move 路径是否存在?"}
    I -- "存在 (新下载)" --> K
    I -- "未触发 (已下载跳过)" --> J["按 [视频ID] 回退匹配 videos/ 下已有视频"]
    J --> K
    K --> L{"转写退出码 == 0?"}
    L -- "否" --> L_ERR["提示运行 --help 检查参数与运行库 (Exit 1)"]
    L -- "是" --> M["校验并输出 .txt / .srt 最终路径"]
```

### 3.2 关键技术机制详解

1. **分享口令自动提取与双重防注入（`Resolve-DouyinUrl` & `Invoke-DouyinDownload`）**
   - 支持直接粘贴抖音移动端完整分享口令（如 `3.56 复制打开抖音，看看【作品】https://v.douyin.com/xxx/，快来围观！`），通过 RFC 3986 ASCII URL 字符集正则自动剥离前后紧邻的中文字符与尾随标点。
   - 使用 .NET `[Uri]::TryCreate` 强类型解析，严格限制 `http`/`https` 协议及 `(^|\.)douyin\.com$` 域名，并在调用 `yt-dlp` 时使用 `--` 终止选项解析，彻底杜绝命令行参数注入（Argument Injection）。

2. **已下载视频幂等复用与编码一致性（`Invoke-DouyinDownload` & `Resolve-DownloadedVideoPath`）**
   - **显式 UTF-8 编码**：向 `yt-dlp` 传入 `--encoding utf-8`，并在读取临时记录时自动剥离 UTF-8 BOM（`0xFEFF`），解决简体中文 Windows（默认代码页 CP936/GBK）下 PowerShell 5.1 读取中文/Emoji 标题乱码的问题。
   - **长标题字节截断**：`--output '%(title).120B [%(id)s].%(ext)s'` 将标题限制在 120 字节以内，规避 Windows `MAX_PATH` 限制。
   - **`after_move` 跳过回退机制**：当目标视频此前已下载到 `videos/` 时，`yt-dlp` 会直接跳过合并阶段且不触发 `after_move:filepath`。脚本通过 `--no-simulate --print-to-file video:%(id)s` 同步记录视频 ID，自动回退匹配 `videos/` 目录下以 ` [<视频ID>]` 结尾的已有文件，实现重复执行幂等复用。
   - **通配符转义安全**：全程使用 `-LiteralPath` 处理带 `[视频ID]` 方括号的路径，防止 PowerShell 将 `[` `]` 误解析为通配符。

3. **本地视频直传兜底与参数透传**
   - 提供 `-LocalVideo` 参数（交互模式下亦支持直接拖入本地文件路径），在抖音链接受无 Cookie 风控拦截时，无需依赖 `yt-dlp`/`FFmpeg` 即可直接调用本地转写引擎。
   - 支持 `-Model`、`-Language`、`-OutputFormat` 及 `-ExtraWhisperArgs` 数组透传，方便对接不同版本的 `Faster-Whisper-XXL` CLI 特性。

---

## 4. 环境部署与安装指南

### 4.1 运行环境要求
- **操作系统**：Windows 10 / Windows 11 (x64)
- **终端环境**：Windows PowerShell 5.1 或 PowerShell 7+
- **硬件建议**：
  - **推荐**：NVIDIA 独立显卡（支持 CUDA，如 RTX 3060 / 4060 及以上，显存 ≥ 6GB 推荐 `medium` 模型，≥ 10GB 可尝试 `large-v3`）。
  - **兼容**：无独立显卡时可通过 `-ExtraWhisperArgs @('--device', 'cpu')` 使用 CPU 推理。

### 4.2 安装媒体下载工具（`yt-dlp` 与 `FFmpeg`）

推荐使用 [Scoop](https://scoop.sh/) 安装：

```powershell
scoop install yt-dlp ffmpeg-essentials
yt-dlp --version
ffmpeg -version
```

> 若未安装 Scoop，也可使用 `winget install yt-dlp.yt-dlp Gyan.FFmpeg` 安装。

### 4.3 部署本地语音识别器（`Faster-Whisper-XXL`）

1. 访问 GitHub Releases 页面：<https://github.com/Purfview/whisper-standalone-win/releases>
2. 下载 **`Faster-Whisper-XXL` Windows x64** 压缩包（`.7z`）。
3. 将压缩包内的 **全部文件与子目录**（含 `faster-whisper-xxl.exe` 及配套 `.dll`）完整解压至本项目的 `tools/` 目录。
4. 验证可执行文件与本版 CLI 参数：

```powershell
.\tools\faster-whisper-xxl.exe --help
```

> **当前验证状态说明**：本机 `tools\faster-whisper-xxl.exe` 尚未放置，PowerShell 5.1 语法解析与各辅助函数边界测试已通过，但完整下载到转写的端到端流程仍待部署 `Faster-Whisper-XXL` 后实测验证。

---

## 5. CLI 参数说明与使用示例

### 5.1 参数列表

| 参数名 | 类型 | 默认值 | 说明 |
| :--- | :--- | :--- | :--- |
| `-Url` | `string` | 空 | 抖音视频链接或包含链接的完整分享口令（与 `-LocalVideo` 互斥） |
| `-LocalVideo` | `string` | 空 | 本地已有音视频文件路径，跳过 `yt-dlp` 直接转写（与 `-Url` 互斥） |
| `-Model` | `string` | `medium` | Whisper 模型名称（如 `small`、`medium`、`large-v3`） |
| `-Language` | `string` | `Chinese` | 识别语种（传给 `--language`） |
| `-OutputFormat` | `string` | `all` | 输出格式（如 `all`、`txt`、`srt`、`vtt`） |
| `-ExtraWhisperArgs` | `string[]` | `@()` | 透传给 `faster-whisper-xxl.exe` 的附加参数数组 |

### 5.2 常用命令示例

```powershell
# 临时放行当前终端脚本执行权限
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass

# 1. 交互式运行（支持粘贴链接、分享口令或拖入本地视频路径）
.\run.ps1

# 2. 直接传入手机端复制的抖音分享口令
.\run.ps1 -Url "3.56 复制打开抖音，看看【某某的作品】https://v.douyin.com/iXXXXXX/ 快来围观"

# 3. 直接转写本地视频并指定 large-v3 模型
.\run.ps1 -LocalVideo "D:\Videos\clip.mp4" -Model large-v3

# 4. 仅生成 SRT 字幕并额外透传 VAD 过滤参数
.\run.ps1 -LocalVideo ".\videos\demo.mp4" -OutputFormat srt -ExtraWhisperArgs @("--vad_filter", "true")
```

### 5.3 输出产物说明

| 目录 | 文件命名格式 | 说明 |
| :--- | :--- | :--- |
| `videos/` | `<截断标题> [<视频ID>].mp4` | 在线下载模式保存的合并后原视频文件 |
| `transcripts/` | `<视频文件名>.txt` | **核心产物**：去除时间轴的纯文本识别稿 |
| `transcripts/` | `<视频文件名>.srt` / `.vtt` / `.tsv` / `.json` | `--output_format all` 附带生成的时间轴字幕与分段数据 |

---

## 6. 版本演进记录

| 阶段 | 核心演进内容 |
| :--- | :--- |
| **v0.1 初始原型** | 基础串联 `yt-dlp` 与 `Faster-Whisper-XXL`，包含失败后询问读取 Chrome Cookie 的交互分支，无 URL 校验。 |
| **v0.2 安全收敛版** | 移除全部浏览器 Cookie 读取逻辑；引入 `[Uri]` 协议与 `*.douyin.com` 域名白名单校验。 |
| **v0.3 健壮性与参数化优化版（当前）** | 1. 新增 CLI 参数化（`-Url` / `-LocalVideo` / `-Model` / `-Language` / `-OutputFormat` / `-ExtraWhisperArgs`）；<br/>2. 支持从抖音完整分享口令自动提取 URL，并增加 `--` 参数隔离；<br/>3. 新增 `-LocalVideo` 与交互式本地文件识别，解决无 Cookie 风控下的离线转写兜底；<br/>4. 引入 `--encoding utf-8` 与 BOM 清理，并通过 `video:%(id)s` 回退匹配修复已下载视频重跑时的路径丢失 Bug，退出时自动清理临时文件。 |

---

## 7. 常见故障排查速查表

| 报错信息 / 现象 | 常见原因 | 解决方案 |
| :--- | :--- | :--- |
| `无法加载文件 run.ps1，因为在此系统上禁止运行脚本` | PowerShell 默认 `Restricted` 执行策略拦截 | 先运行 `Set-ExecutionPolicy -Scope Process Bypass`，再执行 `.\run.ps1` |
| `ERROR: Only http(s) links hosted on douyin.com are accepted.` | 输入了非抖音域名链接，或本地文件路径不存在被误判为 URL | 检查链接是否为 `douyin.com` 域名；若为本地视频，请确认文件路径真实存在 |
| `Download failed. This workflow does not read browser cookies...` | `yt-dlp` 版本过旧，或该链接触发了抖音无 Cookie 访问风控 | 1. 运行 `scoop update yt-dlp` 更新解析器；<br/>2. 手动保存视频到本地后使用 `.\run.ps1 -LocalVideo "视频路径"` 直接转写 |
| `Transcription failed` 或闪退、提示缺少 DLL | 只复制了 `faster-whisper-xxl.exe` 单文件，或显卡 CUDA 驱动不匹配 | 确保将发行包内所有文件完整解压至 `tools/`；更新显卡驱动或透传 `-ExtraWhisperArgs @("--device", "cpu")` 测试 |
| 输出 TXT 存在同音错别字或背景音乐幻觉词 | Whisper 模型固有特性（尤其在 BGM 嘈杂或口播无停顿场景） | 显存充裕时改用 `-Model large-v3`，重要文稿请人工复核 |
