[CmdletBinding()]
param(
    [Parameter(Mandatory = $false, HelpMessage = 'Douyin video URL or full share text')]
    [string]$Url,

    [Parameter(Mandatory = $false, HelpMessage = 'Path to an existing local video/audio file to transcribe directly')]
    [string]$LocalVideo,

    [Parameter(Mandatory = $false, HelpMessage = 'Whisper model name (e.g. small, medium, large-v3)')]
    [string]$Model = 'medium',

    [Parameter(Mandatory = $false, HelpMessage = 'Spoken language passed to Faster-Whisper-XXL')]
    [string]$Language = 'Chinese',

    [Parameter(Mandatory = $false, HelpMessage = 'Output subtitle/text format (e.g. all, txt, srt)')]
    [string]$OutputFormat = 'all',

    [Parameter(Mandatory = $false, HelpMessage = 'Additional CLI arguments forwarded to faster-whisper-xxl.exe')]
    [string[]]$ExtraWhisperArgs = @()
)

$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$VideoDir = Join-Path $Root 'videos'
$TranscriptDir = Join-Path $Root 'transcripts'
$ToolsDir = Join-Path $Root 'tools'
$WhisperExe = Join-Path $ToolsDir 'faster-whisper-xxl.exe'
$PathRecord = Join-Path $Root '.last-download-path.txt'
$IdRecord = Join-Path $Root '.last-download-id.txt'

New-Item -ItemType Directory -Force -Path $VideoDir, $TranscriptDir, $ToolsDir | Out-Null

function Format-CleanText([string]$RawText) {
    if ($null -eq $RawText) { return '' }
    return $RawText.Trim().Trim([char]0xFEFF)
}

function Resolve-DouyinUrl([string]$InputText) {
    if ([string]::IsNullOrWhiteSpace($InputText)) {
        return $null
    }
    $Candidate = $InputText.Trim()
    $UrlMatch = [regex]::Match($Candidate, 'https?://[A-Za-z0-9\-._~:/?#\[\]@!$&()*+,;=%]+')
    if ($UrlMatch.Success) {
        # Trim trailing ASCII sentence punctuation attached after a pasted URL
        $Candidate = $UrlMatch.Value.TrimEnd([char[]]@(',', '.', ';', '!', '?', ')', ']'))
    }

    $ParsedUri = $null
    if (-not [Uri]::TryCreate($Candidate, [UriKind]::Absolute, [ref]$ParsedUri)) {
        throw 'Please enter a valid Douyin URL (or paste the share text containing a douyin.com link).'
    }
    if ($ParsedUri.Scheme -notin @('http', 'https') -or $ParsedUri.Host -notmatch '(^|\.)douyin\.com$') {
        throw 'Only http(s) links hosted on douyin.com are accepted.'
    }
    return $ParsedUri.AbsoluteUri
}

function Invoke-DouyinDownload([string]$CleanUrl) {
    foreach ($TempFile in @($PathRecord, $IdRecord)) {
        if (Test-Path -LiteralPath $TempFile) {
            Remove-Item -LiteralPath $TempFile -Force
        }
    }

    $DownloadArgs = @(
        '--no-playlist',
        '--no-simulate',
        '--encoding', 'utf-8',
        '--print-to-file', 'after_move:filepath', $PathRecord,
        '--print-to-file', 'video:%(id)s', $IdRecord,
        '--paths', "home:$VideoDir",
        '--output', '%(title).120B [%(id)s].%(ext)s',
        '--merge-output-format', 'mp4',
        '--',
        $CleanUrl
    )
    & yt-dlp @DownloadArgs | Out-Host
    return ($LASTEXITCODE -eq 0)
}

function Resolve-DownloadedVideoPath {
    if (Test-Path -LiteralPath $PathRecord -PathType Leaf) {
        $RecordedPath = Format-CleanText (Get-Content -LiteralPath $PathRecord -Raw -Encoding UTF8)
        if (-not [string]::IsNullOrWhiteSpace($RecordedPath) -and (Test-Path -LiteralPath $RecordedPath -PathType Leaf)) {
            return $RecordedPath
        }
    }

    # Fallback when yt-dlp skips after_move because the target file was already downloaded previously
    if (Test-Path -LiteralPath $IdRecord -PathType Leaf) {
        $VideoId = Format-CleanText (Get-Content -LiteralPath $IdRecord -Raw -Encoding UTF8)
        if (-not [string]::IsNullOrWhiteSpace($VideoId)) {
            $Suffix = " [$VideoId]"
            $ExistingMatch = Get-ChildItem -LiteralPath $VideoDir -File |
                Where-Object { $_.BaseName.EndsWith($Suffix) } |
                Sort-Object LastWriteTime -Descending |
                Select-Object -First 1
            if ($null -ne $ExistingMatch) {
                Write-Host "Reusing existing downloaded video: $($ExistingMatch.FullName)" -ForegroundColor DarkCyan
                return $ExistingMatch.FullName
            }
        }
    }

    return $null
}

if (-not [string]::IsNullOrWhiteSpace($Url) -and -not [string]::IsNullOrWhiteSpace($LocalVideo)) {
    Write-Host 'ERROR: Specify either -Url or -LocalVideo, not both.' -ForegroundColor Red
    exit 1
}

if (-not (Test-Path -LiteralPath $WhisperExe -PathType Leaf)) {
    Write-Host 'ERROR: Faster-Whisper-XXL executable was not found.' -ForegroundColor Red
    Write-Host "Download a Windows x64 archive from https://github.com/Purfview/whisper-standalone-win/releases"
    Write-Host "Extract the archive's contents (not only the EXE) into: $ToolsDir"
    Write-Host 'The executable should be tools\faster-whisper-xxl.exe'
    exit 1
}

if ([string]::IsNullOrWhiteSpace($Url) -and [string]::IsNullOrWhiteSpace($LocalVideo)) {
    $UserInput = Read-Host 'Paste a Douyin URL / share text, or a local video file path'
    if ([string]::IsNullOrWhiteSpace($UserInput)) {
        Write-Host 'No input supplied; cancelled.' -ForegroundColor Yellow
        exit 1
    }
    $TrimmedInput = $UserInput.Trim().Trim('"', "'")
    if (($TrimmedInput -notmatch '^https?://') -and (Test-Path -LiteralPath $TrimmedInput -PathType Leaf)) {
        $LocalVideo = $TrimmedInput
    } else {
        $Url = $UserInput
    }
}

$VideoPath = $null

if (-not [string]::IsNullOrWhiteSpace($LocalVideo)) {
    $CleanLocalPath = $LocalVideo.Trim().Trim('"', "'")
    if (-not (Test-Path -LiteralPath $CleanLocalPath -PathType Leaf)) {
        Write-Host "ERROR: Local video file was not found: $CleanLocalPath" -ForegroundColor Red
        exit 1
    }
    $VideoPath = (Get-Item -LiteralPath $CleanLocalPath).FullName
    Write-Host "`nUsing local media file: $VideoPath" -ForegroundColor Cyan
} else {
    try {
        $ValidatedUrl = Resolve-DouyinUrl $Url
    } catch {
        Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }

    if (-not (Get-Command yt-dlp -ErrorAction SilentlyContinue)) {
        Write-Host 'ERROR: yt-dlp was not found. Install it first: scoop install yt-dlp' -ForegroundColor Red
        exit 1
    }
    if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) {
        Write-Host 'ERROR: ffmpeg was not found. Install it first: scoop install ffmpeg-essentials' -ForegroundColor Red
        exit 1
    }

    try {
        Write-Host "`nDownloading video ($ValidatedUrl)..." -ForegroundColor Cyan
        $DownloadOk = Invoke-DouyinDownload $ValidatedUrl
        if (-not $DownloadOk) {
            Write-Host "Download failed. This workflow does not read browser cookies. Check that the link is public, update yt-dlp with 'scoop update yt-dlp', or pass a manually saved file via -LocalVideo." -ForegroundColor Red
            exit 1
        }

        $VideoPath = Resolve-DownloadedVideoPath
        if ([string]::IsNullOrWhiteSpace($VideoPath)) {
            Write-Host 'yt-dlp reported success, but the final video file could not be located. Check the videos folder.' -ForegroundColor Red
            exit 1
        }
    } finally {
        foreach ($TempFile in @($PathRecord, $IdRecord)) {
            if (Test-Path -LiteralPath $TempFile) {
                Remove-Item -LiteralPath $TempFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Write-Host "`nTranscribing locally (Language: $Language, Model: $Model, Format: $OutputFormat)." -ForegroundColor Cyan
Write-Host 'The first run downloads the model weights; media audio is never uploaded to a transcription API.' -ForegroundColor DarkGray

$WhisperArgs = @(
    $VideoPath,
    '--language', $Language,
    '--model', $Model,
    '--output_dir', $TranscriptDir,
    '--output_format', $OutputFormat
)
if ($ExtraWhisperArgs.Count -gt 0) {
    $WhisperArgs += $ExtraWhisperArgs
}

& $WhisperExe @WhisperArgs
if ($LASTEXITCODE -ne 0) {
    Write-Host 'Transcription failed. Run tools\faster-whisper-xxl.exe --help and check the release notes for current CLI options.' -ForegroundColor Red
    exit 1
}

$BaseName = [System.IO.Path]::GetFileNameWithoutExtension($VideoPath)
$TxtPath = Join-Path $TranscriptDir ($BaseName + '.txt')
$SrtPath = Join-Path $TranscriptDir ($BaseName + '.srt')

if (Test-Path -LiteralPath $TxtPath -PathType Leaf) {
    Write-Host "`nDone. TXT transcript: $TxtPath" -ForegroundColor Green
    if (Test-Path -LiteralPath $SrtPath -PathType Leaf) {
        Write-Host "SRT subtitle:         $SrtPath" -ForegroundColor Green
    }
    Write-Host "Output directory:     $TranscriptDir"
} elseif ($OutputFormat -ne 'all' -and $OutputFormat -ne 'txt') {
    $SpecificPath = Join-Path $TranscriptDir ($BaseName + '.' + $OutputFormat)
    if (Test-Path -LiteralPath $SpecificPath -PathType Leaf) {
        Write-Host "`nDone. Output file: $SpecificPath" -ForegroundColor Green
    } else {
        Write-Host "`nThe transcriber exited successfully; inspect output files in: $TranscriptDir" -ForegroundColor Yellow
    }
} else {
    Write-Host "`nThe transcriber exited successfully but the expected TXT file was not found at: $TxtPath" -ForegroundColor Yellow
    Write-Host "Inspect the files in: $TranscriptDir"
}
