# split source file into chunks
[CmdletBinding()]
param(
    [string]$InputFile = 'F:\av\audio\downloads\_source.mp3',
    [ValidateRange(1, [int]::MaxValue)]
    [int]$ChunkMinutes = 59
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $InputFile -PathType Leaf)) {
    throw "Input file not found: $InputFile"
}

$ffmpegCommand = Get-Command ffmpeg -CommandType Application -ErrorAction SilentlyContinue
if (-not $ffmpegCommand) {
    throw 'ffmpeg was not found on PATH.'
}

$inputItem = Get-Item -LiteralPath $InputFile
$outputDirectory = $inputItem.DirectoryName
$baseName = [System.IO.Path]::GetFileNameWithoutExtension($inputItem.Name)
$extension = $inputItem.Extension
$outputPattern = Join-Path $outputDirectory "$baseName.part%02d$extension"
$partNamePattern = '^{0}\.part\d+{1}$' -f [regex]::Escape($baseName), [regex]::Escape($extension)
$existingParts = @(Get-ChildItem -LiteralPath $outputDirectory -File | Where-Object { $_.Name -match $partNamePattern })
if ($existingParts.Count -gt 0) {
    Write-Host "Removing $($existingParts.Count) existing split part(s) before regenerating them." -ForegroundColor Yellow
    foreach ($part in $existingParts) {
        Remove-Item -LiteralPath $part.FullName -Force
    }
}

$chunkSeconds = $ChunkMinutes * 60
$logTimestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$logPath = Join-Path $outputDirectory "${baseName}_splitter_$logTimestamp.log"
$ffmpegArgs = @(
    '-y',
    '-hide_banner',
    '-nostdin',
    '-i', $inputItem.FullName,
    '-map', '0:a:0',
    '-c:a', 'copy',
    '-f', 'segment',
    '-segment_format', 'mp3',
    '-segment_time', "$chunkSeconds",
    '-segment_start_number', '1',
    '-reset_timestamps', '1',
    $outputPattern
)

& $ffmpegCommand.Source @ffmpegArgs 2> $logPath | Out-Null
if ($LASTEXITCODE -ne 0) {
    throw "ffmpeg exited with code $LASTEXITCODE. See log: $logPath"
}

Get-ChildItem -LiteralPath $outputDirectory -Filter "$baseName.part*.mp3" -File |
    Sort-Object Name |
    Select-Object FullName, Length
