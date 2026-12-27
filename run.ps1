$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$VideoDir = Join-Path $Root 'videos'
$TranscriptDir = Join-Path $Root 'transcripts'
$ToolsDir = Join-Path $Root 'tools'
$WhisperExe = Join-Path $ToolsDir 'faster-whisper-xxl.exe'
$PathRecord = Join-Path $Root '.last-download-path.txt'

New-Item -ItemType Directory -Force -Path $VideoDir, $TranscriptDir, $ToolsDir | Out-Null

if (-not (Get-Command yt-dlp -ErrorAction SilentlyContinue)) {
    Write-Host 'ERROR: yt-dlp was not found. Install it first: scoop install yt-dlp' -ForegroundColor Red
    exit 1
}
if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) {
    Write-Host 'ERROR: ffmpeg was not found. Install it first: scoop install ffmpeg-essentials' -ForegroundColor Red
    exit 1
}
if (-not (Test-Path $WhisperExe)) {
    Write-Host 'ERROR: Faster-Whisper-XXL executable was not found.' -ForegroundColor Red
    Write-Host "Download a Windows x64 archive from https://github.com/Purfview/whisper-standalone-win/releases"
    Write-Host "Extract the archive's contents (not only the EXE) into: $ToolsDir"
    Write-Host 'The executable should be tools\faster-whisper-xxl.exe'
    exit 1
}

$Url = Read-Host 'Paste one Douyin video URL (or its share link)'
if ([string]::IsNullOrWhiteSpace($Url)) {
    Write-Host 'No URL supplied; cancelled.' -ForegroundColor Yellow
    exit 1
}

try {
    $ParsedUrl = [Uri]$Url
} catch {
    Write-Host 'ERROR: Please enter a valid Douyin URL.' -ForegroundColor Red
    exit 1
}
if ($ParsedUrl.Scheme -notin @('http', 'https') -or $ParsedUrl.Host -notmatch '(^|\.)douyin\.com$') {
    Write-Host 'ERROR: Only http(s) links hosted on douyin.com are accepted.' -ForegroundColor Red
    exit 1
}

function Invoke-DouyinDownload {
    if (Test-Path $PathRecord) { Remove-Item $PathRecord -Force }
    $DownloadArgs = @(
        '--no-playlist',
        '--print-to-file', 'after_move:filepath', $PathRecord,
        '--paths', "home:$VideoDir",
        '--output', '%(title).120B [%(id)s].%(ext)s',
        '--merge-output-format', 'mp4'
    )
    $DownloadArgs += $Url
    & yt-dlp @DownloadArgs | Out-Host
    return ($LASTEXITCODE -eq 0)
}

Write-Host "`nDownloading video..." -ForegroundColor Cyan
$DownloadOk = Invoke-DouyinDownload
if (-not $DownloadOk) {
    Write-Host "Download failed. This workflow does not read browser cookies. Check that the link is public and update yt-dlp with 'scoop update yt-dlp'." -ForegroundColor Red
    exit 1
}

if (-not (Test-Path $PathRecord)) {
    Write-Host 'yt-dlp reported success, but the final video path was not recorded. Check the videos folder.' -ForegroundColor Red
    exit 1
}
$VideoPath = (Get-Content -LiteralPath $PathRecord -Raw -Encoding UTF8).Trim()
if (-not (Test-Path -LiteralPath $VideoPath -PathType Leaf)) {
    Write-Host "Could not find downloaded video: $VideoPath" -ForegroundColor Red
    exit 1
}

Write-Host "`nTranscribing locally (Chinese, medium model). The first run downloads the model weights; video audio is not uploaded to a transcription API." -ForegroundColor Cyan
& $WhisperExe $VideoPath --language Chinese --model medium --output_dir $TranscriptDir --output_format all
if ($LASTEXITCODE -ne 0) {
    Write-Host 'Transcription failed. Run faster-whisper-xxl.exe --help in the tools folder and check the release notes for current CLI options.' -ForegroundColor Red
    exit 1
}

$BaseName = [System.IO.Path]::GetFileNameWithoutExtension($VideoPath)
$TxtPath = Join-Path $TranscriptDir ($BaseName + '.txt')
if (Test-Path -LiteralPath $TxtPath) {
    Write-Host "`nDone. TXT transcript: $TxtPath" -ForegroundColor Green
    Write-Host "Other subtitle/output files (if emitted by this build): $TranscriptDir"
} else {
    Write-Host "`nThe transcriber exited successfully but the expected TXT file was not found at: $TxtPath" -ForegroundColor Yellow
    Write-Host "Inspect the files in: $TranscriptDir"
}
