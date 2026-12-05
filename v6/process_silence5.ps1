<# silence                                            v1.5.0
   chunked silence detect and analyse the mp3 file
#>
param(
    [string]$InputDir="F:\av\audio\downloads",
    [string]$InputFile="_source.mp3",
    [string]$logPath= 'logs',    
    [string]$OutputDir = 'F:\av\audio\done',
    [string]$OutputLog="_silence.log",
    [string]$OutputCsv = "_sil.csv",
    $mode=1,
    $debug=1
)
write-host $PSCommandPath -BackgroundColor cyan
Set-Location $InputDir
#& $silenceScript -dd $InputDir -logPath $silenceLog -InputFile $file.FullName -OutputLog "$baseName.sil.log"
if ($OutputCsv -notmatch 'sil\.csv$') {
    $OutputCsv = $OutputCsv -replace '\.csv$', '.sil.csv'
}
if (-not [System.IO.Path]::IsPathRooted($OutputCsv)) {
    $OutputCsv = Join-Path $OutputDir (Join-Path 'logs' $OutputCsv)
}
$script:DURCtt=0 # Duration constant category'sS total time in seconds
$script:TOTALLENGTH=0

# analyze the MP3 audio file
$ErrorActionPreference = 'Continue'
$modeText = [string]$mode
$modeKey = $modeText.Trim().ToLowerInvariant()
$resolvedMode = 1
switch ($modeKey) {
    '1' { $resolvedMode = 1 }
    'podcast' { $resolvedMode = 1 }
    'balanced' { $resolvedMode = 1 }
    '2' { $resolvedMode = 2 }
    'speech' { $resolvedMode = 2 }
    '3' { $resolvedMode = 3 }
    'quiet' { $resolvedMode = 3 }
    'quiet-room' { $resolvedMode = 3 }
    'traffic' { $resolvedMode = 3 }
    '4' { $resolvedMode = 4 }
    'sleep' { $resolvedMode = 4 }
    '5' { $resolvedMode = 5 }
    'crowd' { $resolvedMode = 5 }
    'noisy' { $resolvedMode = 5 }
    '6' { $resolvedMode = 6 }
    'speed' { $resolvedMode = 6 }
    'aggressive' { $resolvedMode = 6 }
    default {
        if ($modeText -match '^[0-9]+$') {
            $resolvedMode = [int]$modeText
        }
        else {
            $resolvedMode = 1
        }
    }
}


# adjust mode setting so final Trim  TOTAL 75 to 150 seconds
[string]$ModeName = 'podcast'
switch ($resolvedMode) {
    1 {
        # Standard podcast cleanup: trims dead air without chopping normal speech pauses.
        [double]$minDuration = 0.35 # seconds
        [string]$Threshold = '-35dB'
        $ModeName = 'podcast'
        $DURCON=15  # Duration constant for speech duration category
    }
    2 {
        # Slightly more sensitive to short speech gaps and quiet breaths.
        [double]$minDuration = 0.25
        [string]$Threshold = '-30dB'
        $ModeName = 'speech'
        $DURCON=15
    }
    3 {
        # Low-noise / quiet-room setting: preserves only real silence, avoids cleaning too much.
        [double]$minDuration = 0.50
        [string]$Threshold = '-40dB'
        $ModeName = 'quiet-room'
        $DURCON=15
    }
    4 {
        # More aggressive dead-air removal for sleeping or low-content segments.
        [double]$minDuration = 1.00
        [string]$Threshold = '-45dB'
        $ModeName = 'sleep'
        $DURCON=15
    }
    5 {
        # Noisy environment setting: removes longer loud sections but keeps speech audible.
        [double]$minDuration = 0.75
        [string]$Threshold = '-25dB'
        $ModeName = 'noisy'
        $DURCON=15
    }
    6 {
        # Very aggressive cleanup for stripping filler and long gaps.
        [double]$minDuration = 0.12
        [string]$Threshold = '-20dB'
        $ModeName = 'aggressive'
        $DURCON=15
    }
    7 {
        # Very aggressive 
        [double]$minDuration = 0.20
        [string]$Threshold = '-30dB'
        $ModeName = 'aggressive'
        $DURCON=15
    }
    8 {
        # Very aggressive 2
        [double]$minDuration = 0.05
        [string]$Threshold = '-50dB'
        $ModeName = 'aggressive'
        $DURCON=15
    }
    default {
        [double]$minDuration = 0.35
        [string]$Threshold = '-35dB'
        $ModeName = 'podcast'
        $DURCON=15
    }
}
Write-Host "========= Silence mode $resolvedMode [$ModeName] threshold $Threshold, minimum silence $minDuration seconds" -ForegroundColor blue

$ymd = (Get-Date).ToString('yyyyMMdd')
$script:LogDirectory = Join-Path $InputDir 'logs'
$script:DailyLogFile = Join-Path $script:LogDirectory "_$ymd.txt"



function Write-Log {
    param([string]$Message)
    $stamp = (Get-Date).ToString('HH:mm:ss')
    $targetLog = if ($script:LogDirectory) { Join-Path $script:LogDirectory "$ymd.txt" } else { $script:DailyLogFile }
    $null = New-Item -Path (Split-Path -Path $targetLog -Parent) -ItemType Directory -Force
    Add-Content -Path $targetLog -Value "[$stamp] $Message"
}

function Get-AudioDurationSeconds {
    param([string]$Path)

    $probeOutput = @(& ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 $Path 2>$null)
    if ($LASTEXITCODE -ne 0 -or -not $probeOutput) {
        throw "Unable to read input duration: $Path"
    }

    return [double]::Parse(([string]$probeOutput[0]).Trim(), [Globalization.CultureInfo]::InvariantCulture)
}

function AnalyzeSilence {
    param(
        [string]$fName,
        [double]$TimeOffset = 0
    )

    $inputDuration = Get-AudioDurationSeconds -Path $fName
    
    $chunkDuration = 60 * 60
    $baseThresholdDb = [double]($Threshold -replace 'dB$', '')
    $logLines = @()
    if (-not (Test-Path -LiteralPath $fName -PathType Leaf)) {
        throw "Input file not found: $fName"
    }

    for ($chunkStart = 0.0; $chunkStart -lt $inputDuration; $chunkStart += $chunkDuration) {
        $chunkLength = [Math]::Min($chunkDuration, $inputDuration - $chunkStart)
        $chunkDetected = $false

        for ($attempt = 1; $attempt -le 10 -and -not $chunkDetected; $attempt++) {
            $attemptThreshold = [Math]::Min(0, $baseThresholdDb + (($attempt - 1) * 5))
            $filter = "silencedetect=noise=$($attemptThreshold)dB`:d=$minDuration,ametadata=mode=print"
            $arguments = @('-hide_banner', '-nostats', '-ss', $chunkStart.ToString('0.###', [Globalization.CultureInfo]::InvariantCulture), '-i', $fName, '-t', $chunkLength.ToString('0.###', [Globalization.CultureInfo]::InvariantCulture), '-af', $filter, '-f', 'null', '-')

            if ($debug) {
                Write-Host "Chunk $([Math]::Floor($chunkStart / $chunkDuration) + 1): $chunkStart seconds, threshold $($attemptThreshold)dB, d=$minDuration seconds" -ForegroundColor Yellow
            }

            $attemptOutput = @(& ffmpeg @arguments 2>&1 | ForEach-Object { [string]$_ })
            if ($LASTEXITCODE -ne 0) {
                throw "FFmpeg silence analysis failed for '$fName' at $chunkStart seconds with exit code $LASTEXITCODE. $($attemptOutput -join ' ')"
            }

            $chunkLines = @(
                $attemptOutput |
                    ForEach-Object { $_ -replace '^\s*\[[^\]]+\]\s*', '' } |
                    Where-Object { $_ -match '^(frame:|lavfi\.)' }
            )
            $chunkDetected = $chunkLines.Count -gt 0
            if (-not $chunkDetected) {
                Write-Host "No silence found in chunk at $attemptThreshold dB (d=$minDuration seconds), attempt $attempt/10." -ForegroundColor Red
            }
        }

        if (-not $chunkDetected) {
            Write-Warning "No silence detected in chunk beginning at $chunkStart seconds after 10 attempts."
        }

        foreach ($line in $chunkLines) {
            if ($line -match '^frame:(?<frame>\d+)\s+pts:(?<pts>\S+)\s+pts_time:(?<ptsTime>\S+)') {
                $absoluteOffset = $TimeOffset + $chunkStart
                $frameOffset = [int][Math]::Round($absoluteOffset * 44100)
                $ptsOffset = [int64][Math]::Round($absoluteOffset * 90000)
                $logLines += ('frame:{0} pts:{1} pts_time:{2}' -f ([int]$matches.frame + $frameOffset), ([int64]$matches.pts + $ptsOffset), ([double]$matches.ptsTime + $absoluteOffset).ToString('0.########', [Globalization.CultureInfo]::InvariantCulture))
            }
            elseif ($line -match '^lavfi\.(?<key>silence_start|silence_end|silence_duration)=(?<value>-?\d+(?:\.\d+)?)$') {
                $value = [double]$matches.value
                if ($matches.key -ne 'silence_duration') { $value += $TimeOffset + $chunkStart }
                $logLines += ('lavfi.{0}={1}' -f $matches.key, $value.ToString('0.########', [Globalization.CultureInfo]::InvariantCulture))
            }
        }
    }

     # process results from the analysis log and categorize silence segments
    $result = [System.Collections.Generic.List[object]]::new()
    $currentFrame = 0
    $currentPts = $null
    $currentPtsTime = $null
    $silenceStart = $null
    $previousSilenceEnd = [double]$script:PREVIOUSSILENCEEND
    $speechDuration = 0.0
    $silenceDuration = 0.0
    $category = 'none'
    $delete=1


    if (-not $OutputCsv) {
        $OutputCsv = [System.IO.Path]::ChangeExtension("$fName", '.Silence.csv')
    }
  
    $linecount=0
    foreach ($line in $logLines) {
        $linecount++
        if ($line -match '^frame:(?<frame>\d+)\s+pts:(?<pts>\S+)\s+pts_time:(?<ptsTime>\S+)') {
            $currentFrame = [int]$matches.frame
            $currentPts = $matches.pts
            $currentPtsTime = $matches.ptsTime
            continue
        }

        if ($line -match '^lavfi\.silence_start=(?<start>-?\d+(?:\.\d+)?)$') {
            $silenceStart = [double]$matches.start
            $speechDuration = $silenceStart - $previousSilenceEnd

            if ($speechDuration -gt $DURCON) { $script:DURCTT+=$silenceDuration}

            $delete=0
            $category = if ($speechDuration -gt $DURCON+10) { 
                $delete=1
                'constant25' } 
            elseif ($speechDuration -gt $DURCON) { 'constant15' } 
            elseif ($speechDuration -gt $DURCON-10) { 'constant5' } 
            else { 'none' }
            continue
        }

        if ($line -match '^lavfi\.silence_end=(?<end>-?\d+(?:\.\d+)?)$') {
            $silenceEnd = [double]$matches.end
            $silenceDuration = $null
            continue
        }

        if ($line -match '^lavfi\.silence_duration=(?<duration>-?\d+(?:\.\d+)?)$' -and $null -ne $silenceStart) {
            $silenceDuration = [double]$matches.duration
            if ($category -eq 'none') {
                $category = if ($silenceDuration -lt 0.5) { 'breath' } else { 'quiet' }
            }

            $result.Add([PSCustomObject]@{
                Frame = $currentFrame
                pts = $currentPts
                pts_time = $currentPtsTime
                start = $silenceStart
                end = $silenceEnd
                dura = $silenceDuration
                cat = $category
                Delete= $delete
            })

            $previousSilenceEnd = $silenceEnd
            $script:PREVIOUSSILENCEEND = $silenceEnd
            $silenceStart = $null
            $category = 'none'
            [int]$script:TOTALLENGTH=$silenceEnd
            
        }
      #  Write-Host $line
    }

    if ($result.Count -gt 0) {
        if ($debug) {
            $result | Format-Table -Property Frame, pts, pts_time, start, end, dura, cat -AutoSize | Out-Host
        }
    }
    else {
        Write-Host "silence detect none in $fName" -ForegroundColor Red
    }

    return $result.ToArray()
}
            
if($debug){
    Write-Host "========= analyze silence         ===========================================" -foregroundColor Blue
    Write-Host "Input   =  $InputFile"
}


try {
    $inputPath = if ([System.IO.Path]::IsPathRooted($InputFile)) {
        $InputFile
    }
    else {
        Join-Path $InputDir $InputFile
    }
    $inputDuration = Get-AudioDurationSeconds -Path $inputPath
    $analysisFiles = @($inputPath)
    $analysisOffset = 0.0
    $splitDuration = 59 * 60

    if ($inputDuration -gt $splitDuration) {
        $splitterPath = Join-Path $PSScriptRoot 'process_splitter.ps1'
        if (-not (Test-Path -LiteralPath $splitterPath -PathType Leaf)) {
            throw "Splitter script not found: $splitterPath"
        }

        Write-Host "Splitting input into $([int]($splitDuration / 60))-minute parts before silence analysis." -ForegroundColor Cyan
        & $splitterPath -InputFile $inputPath -ChunkMinutes 59 | Out-Host

        $inputItem = Get-Item -LiteralPath $inputPath
        $partPattern = "$([System.IO.Path]::GetFileNameWithoutExtension($inputItem.Name)).part*$($inputItem.Extension)"
        $analysisFiles = @(
            Get-ChildItem -LiteralPath $inputItem.DirectoryName -Filter $partPattern -File |
                Sort-Object Name |
                ForEach-Object { $_.FullName }
        )
        if ($analysisFiles.Count -eq 0) {
            throw "Splitter produced no audio parts for: $inputPath"
        }

        $partsDuration = 0.0
        foreach ($partPath in $analysisFiles) {
            $partsDuration += Get-AudioDurationSeconds -Path $partPath
        }
        if ([Math]::Abs($partsDuration - $inputDuration) -gt 1.0) {
            throw "Split part durations ($partsDuration seconds) do not match source duration ($inputDuration seconds)."
        }
    }

    $script:PREVIOUSSILENCEEND = 0.0
    $analysisResults = [System.Collections.Generic.List[object]]::new()
    foreach ($analysisFile in $analysisFiles) {
        $partResults = @(AnalyzeSilence -Fname $analysisFile -TimeOffset $analysisOffset)
        foreach ($resultRow in $partResults) {
            $analysisResults.Add($resultRow)
        }
        $analysisOffset += Get-AudioDurationSeconds -Path $analysisFile
    }

    if ($analysisResults.Count -gt 0) {
        $csvDirectory = Split-Path -Parent $OutputCsv
        if ($csvDirectory) {
            $null = New-Item -ItemType Directory -Path $csvDirectory -Force
        }
        $analysisResults | Export-Csv -LiteralPath $OutputCsv -NoTypeInformation
        if ($debug) {
            Write-Host "========= Silence output $OutputCsv" -ForegroundColor Green
        }
    }

    $nominalSlrMin = 0.0005
    $nominalSlrMax = 0.0200
    if ($script:TOTALLENGTH -gt 0) {
        $LOUDPCT = [double]$script:DURCtt / [double]$script:TOTALLENGTH
        if ($LOUDPCT -lt $nominalSlrMin -or $LOUDPCT -gt $nominalSlrMax) {
            $formattedSlr = $LOUDPCT.ToString('0.000000', [Globalization.CultureInfo]::InvariantCulture)
            Write-Warning "SLR $formattedSlr is outside the nominal range [$nominalSlrMin, $nominalSlrMax]."
        }
    }
    else {
        $LOUDPCT = 0.0
        Write-Warning "Silence analysis produced no valid duration; using an SLR of 0, outside the nominal range [$nominalSlrMin, $nominalSlrMax]."
    }
    #if ($debug){
        Write-Host "loud detected $LOUDPCT SLRatio"
    #}
    return $LOUDPCT
}
catch {
    throw "Sil detect workflow failed: $($_.Exception.Message)"
}
