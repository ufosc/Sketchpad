# PowerShell 7+: ./test/performance/run.ps1 -Godot /path/to/godot
param([string]$Godot = 'godot')
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../..").Path
$tempRoot = [IO.Path]::GetTempPath()
$copy = Join-Path $tempRoot ([guid]::NewGuid().ToString())
$null = New-Item -ItemType Directory $copy
try {
    foreach ($item in 'project.godot','addons','assets','system','tools','views','widgets') {
        Copy-Item -LiteralPath (Join-Path $root $item) -Destination $copy -Recurse
    }
    $config = Get-Content "$copy/project.godot" -Raw -Encoding utf8
    $config.Replace('config/name="Sketchpad"', 'config/name="SketchpadPerformance"') |
        Set-Content "$copy/project.godot" -Encoding utf8NoBOM
    Copy-Item "$PSScriptRoot/strokes.gd" $copy
    @'
[gd_scene format=3]
[ext_resource type="Script" path="res://strokes.gd" id="1"]
[node name="Strokes" type="Node"]
script = ExtResource("1")
'@ | Set-Content "$copy/strokes.tscn" -Encoding ascii
    & $Godot --headless --path $copy --import *> "$copy/import.log"
    if ($LASTEXITCODE -or (Select-String -Path "$copy/import.log" -Pattern 'ERROR:')) {
        throw (Get-Content "$copy/import.log" -Raw)
    }
    $log = & $Godot --path $copy --rendering-method gl_compatibility --disable-vsync --quit-after 3000 res://strokes.tscn 2>&1
    if ($LASTEXITCODE -or 'STROKES PASS' -notin $log -or ($log -match 'ERROR:')) {
        throw ($log -join [Environment]::NewLine)
    }
    $rows = foreach ($line in $log) {
        if ($line -match '^SAMPLE (\d+) (Brush|Eraser) (\d+)$') {
            [pscustomobject]@{Canvas=$Matches[1]; Tool=$Matches[2]; Microseconds=[long]$Matches[3]}
        }
    }
    if ($rows.Count -ne 20) { throw 'Incomplete stroke samples' }
    $report = @(
        '# Drawing performance'
        ''
        (($log -match '^ENVIRONMENT ') -replace '^ENVIRONMENT ', '')
        ''
        'Elapsed time from pointer release until the undo action is available. Each stroke uses a 32 px stamp and 16 moves. The first brush/eraser pair at each size warms the caches. Five pairs are measured.'
        ''
        '| Square canvas (px) | Tool | Median release (ms) | Samples (microseconds) |'
        '|---:|---|---:|---|'
        foreach ($group in ($rows | Group-Object Canvas,Tool)) {
            $times = @($group.Group.Microseconds | Sort-Object)
            "| $($group.Group[0].Canvas) | $($group.Group[0].Tool) | $($times[2] / 1000) | $($group.Group.Microseconds -join ', ') |"
        }
    )
    $null = New-Item -ItemType Directory "$PSScriptRoot/results" -Force
    $output = "$PSScriptRoot/results/$(Get-Date -Format yyyyMMdd-HHmmss-fff).md"
    $report | Set-Content $output -Encoding utf8NoBOM
    Write-Output $output
} finally {
    if ((Split-Path (Resolve-Path $copy).Path -Parent) -eq $tempRoot.TrimEnd('\','/')) {
        Remove-Item -LiteralPath $copy -Recurse -Force
    }
}
