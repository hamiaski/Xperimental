param(
    [Parameter(Mandatory = $true)][string]$InstallDir,
    [Parameter(Mandatory = $true)][string]$StageDir,
    [Parameter(Mandatory = $true)][string]$TargetVersion,
    [string]$AhkPath = "C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe",
    [string]$ResultJsonPath = "",
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"
$Utf8NoBom = [System.Text.UTF8Encoding]::new($false)

function Write-ResultAndExit {
    param(
        [string]$Status,
        [string]$Message,
        [int]$ExitCode,
        [string[]]$MergedFiles = @(),
        [string[]]$Conflicts = @()
    )
    $payload = [ordered]@{
        status         = $Status
        target_version = $TargetVersion
        merged_files   = @($MergedFiles)
        conflicts      = @($Conflicts)
        message        = $Message
    }
    if ($ResultJsonPath -ne "") {
        $parent = Split-Path -Parent $ResultJsonPath
        if ($parent -and -not (Test-Path -LiteralPath $parent)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
        $json = $payload | ConvertTo-Json -Depth 5
        [System.IO.File]::WriteAllText($ResultJsonPath, $json, $Utf8NoBom)
    }
    Write-Output ($payload | ConvertTo-Json -Depth 5 -Compress)
    exit $ExitCode
}

function Normalize-LF([string]$text) {
    return ($text -replace "`r`n", "`n") -replace "`r", "`n"
}

function Normalize-CRLF([string]$text) {
    return (Normalize-LF $text) -replace "`n", "`r`n"
}

function Copy-FilteredTree {
    param(
        [string]$SourceDir,
        [string]$DestDir,
        [string[]]$ExcludeSubdirs,
        [string[]]$ExcludeFiles
    )
    if (-not (Test-Path -LiteralPath $DestDir)) {
        New-Item -ItemType Directory -Path $DestDir -Force | Out-Null
    }
    $srcFull = (Resolve-Path -LiteralPath $SourceDir).Path.TrimEnd('\')
    $items = Get-ChildItem -LiteralPath $srcFull -Recurse -Force
    foreach ($item in $items) {
        $rel = $item.FullName.Substring($srcFull.Length).TrimStart('\')
        $topSeg = ($rel -split '[\\/]')[0]
        if ($ExcludeSubdirs -contains $topSeg) { continue }
        if ($ExcludeFiles -contains $rel) { continue }

        $target = Join-Path $DestDir $rel
        if ($item.PSIsContainer) {
            if (-not (Test-Path -LiteralPath $target)) {
                New-Item -ItemType Directory -Path $target -Force | Out-Null
            }
        } else {
            $tParent = Split-Path -Parent $target
            if (-not (Test-Path -LiteralPath $tParent)) {
                New-Item -ItemType Directory -Path $tParent -Force | Out-Null
            }
            Copy-Item -LiteralPath $item.FullName -Destination $target -Force
        }
    }
}

$InstallDir = (Resolve-Path -LiteralPath $InstallDir).Path
$StageDir = (Resolve-Path -LiteralPath $StageDir).Path

$gitCmd = Get-Command git -ErrorAction SilentlyContinue
if (-not $gitCmd) {
    Write-ResultAndExit -Status "error" -Message "git is not installed or not found in PATH." -ExitCode 3
}

$manifestPath = Join-Path $InstallDir "custom\mod_manifest.json"
if (-not (Test-Path -LiteralPath $manifestPath)) {
    Write-ResultAndExit -Status "error" -Message "Missing custom/mod_manifest.json in install directory." -ExitCode 3
}

$manifest = ([System.IO.File]::ReadAllText($manifestPath, $Utf8NoBom)) | ConvertFrom-Json
$baseVersion = [string]$manifest.base_version

$workStageDir = $StageDir
$tempWorkCreated = $false
if ($DryRun) {
    $workStageDir = Join-Path $env:TEMP ("xt_merge_work_" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $workStageDir -Force | Out-Null
    Copy-Item -Path (Join-Path $StageDir "*") -Destination $workStageDir -Recurse -Force
    $tempWorkCreated = $true
}

$tempMergeRoot = Join-Path $env:TEMP ("xt_3way_tmp_" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tempMergeRoot -Force | Out-Null

try {
    # Snapshot pristine upstream files before overlay or merge edits
    $pristineUpstream = @{}
    foreach ($relRaw in $manifest.modified_upstream_files) {
        $rel = ($relRaw -replace '[\\/]+', '\')
        $upPath = Join-Path $workStageDir $rel
        if (Test-Path -LiteralPath $upPath) {
            $pristineUpstream[$rel] = [System.IO.File]::ReadAllBytes($upPath)
        }
    }

    # Copy custom overlay files and dirs into staged root
    foreach ($fileRaw in $manifest.custom_files) {
        $rel = ($fileRaw -replace '[\\/]+', '\')
        $src = Join-Path $InstallDir $rel
        if (Test-Path -LiteralPath $src) {
            $dst = Join-Path $workStageDir $rel
            $dParent = Split-Path -Parent $dst
            if ($dParent -and -not (Test-Path -LiteralPath $dParent)) {
                New-Item -ItemType Directory -Path $dParent -Force | Out-Null
            }
            Copy-Item -LiteralPath $src -Destination $dst -Force
        }
    }

    foreach ($dirRaw in $manifest.custom_dirs) {
        $rel = ($dirRaw -replace '[\\/]+', '\')
        $src = Join-Path $InstallDir $rel
        if (Test-Path -LiteralPath $src) {
            $dst = Join-Path $workStageDir $rel
            Copy-FilteredTree -SourceDir $src -DestDir $dst `
                -ExcludeSubdirs @("upstream_base", "merge_conflicts", "backups") `
                -ExcludeFiles @("last_merge_report.txt")
        }
    }

    # 3-way merge each modified upstream file
    $mergedFiles = New-Object System.Collections.Generic.List[string]
    $conflicts = New-Object System.Collections.Generic.List[string]
    $reportLines = New-Object System.Collections.Generic.List[string]
    $reportLines.Add("OpenMacro XTernal - Upstream Mod Merge Report")
    $reportLines.Add("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss"))
    $reportLines.Add("Base Version: $baseVersion -> Target Version: $TargetVersion (DryRun=$DryRun)")
    $reportLines.Add("")

    foreach ($relRaw in $manifest.modified_upstream_files) {
        $rel = ($relRaw -replace '[\\/]+', '\')
        $baseFile = Join-Path $InstallDir (Join-Path "custom\upstream_base" $rel)
        $localFile = Join-Path $InstallDir $rel
        $upstreamFile = Join-Path $workStageDir $rel

        if (-not (Test-Path -LiteralPath $localFile)) {
            $reportLines.Add("[SKIP] $rel (missing local file)")
            continue
        }
        if (-not (Test-Path -LiteralPath $upstreamFile)) {
            $conflicts.Add($rel)
            $reportLines.Add("[CONFLICT] $rel (removed in upstream $TargetVersion)")
            continue
        }
        if (-not (Test-Path -LiteralPath $baseFile)) {
            $conflicts.Add($rel)
            $reportLines.Add("[CONFLICT] $rel (missing baseline in custom\upstream_base\)")
            continue
        }

        $safeTag = ($rel -replace '[\\/:]', '_')
        $tmpLocal = Join-Path $tempMergeRoot ($safeTag + ".local")
        $tmpBase = Join-Path $tempMergeRoot ($safeTag + ".base")
        $tmpUpstream = Join-Path $tempMergeRoot ($safeTag + ".upstream")

        [System.IO.File]::WriteAllText($tmpLocal, (Normalize-LF ([System.IO.File]::ReadAllText($localFile))), $Utf8NoBom)
        [System.IO.File]::WriteAllText($tmpBase, (Normalize-LF ([System.IO.File]::ReadAllText($baseFile))), $Utf8NoBom)
        [System.IO.File]::WriteAllText($tmpUpstream, (Normalize-LF ([System.IO.File]::ReadAllText($upstreamFile))), $Utf8NoBom)

        $mergeOut = & git merge-file -L "local-mod" -L "base-$baseVersion" -L "upstream-$TargetVersion" $tmpLocal $tmpBase $tmpUpstream 2>&1
        $mergeCode = $LASTEXITCODE

        if ($mergeCode -eq 0) {
            $mergedContent = Normalize-CRLF ([System.IO.File]::ReadAllText($tmpLocal, $Utf8NoBom))
            [System.IO.File]::WriteAllText($upstreamFile, $mergedContent, $Utf8NoBom)
            $mergedFiles.Add($rel)
            $reportLines.Add("[OK] $rel")
        } elseif ($mergeCode -gt 0) {
            $conflicts.Add($rel)
            $reportLines.Add("[CONFLICT] $rel ($mergeCode hunk(s))")
            if (-not $DryRun) {
                $conflictDest = Join-Path $InstallDir (Join-Path "custom\merge_conflicts\$TargetVersion" $rel)
                $cParent = Split-Path -Parent $conflictDest
                if (-not (Test-Path -LiteralPath $cParent)) {
                    New-Item -ItemType Directory -Path $cParent -Force | Out-Null
                }
                $conflictContent = Normalize-CRLF ([System.IO.File]::ReadAllText($tmpLocal, $Utf8NoBom))
                [System.IO.File]::WriteAllText($conflictDest, $conflictContent, $Utf8NoBom)
            }
        } else {
            Write-ResultAndExit -Status "error" -Message ("git merge-file failed on " + $rel + ": " + ($mergeOut -join " ")) -ExitCode 3 -MergedFiles $mergedFiles -Conflicts $conflicts
        }
    }

    if ($conflicts.Count -gt 0) {
        if (-not $DryRun) {
            $reportPath = Join-Path $InstallDir "custom\last_merge_report.txt"
            [System.IO.File]::WriteAllText($reportPath, ($reportLines -join "`r`n") + "`r`n", $Utf8NoBom)
        }
        $msg = "Merge conflicts detected for $TargetVersion in: " + ($conflicts -join ", ")
        Write-ResultAndExit -Status "conflict" -Message $msg -ExitCode 2 -MergedFiles $mergedFiles -Conflicts $conflicts
    }

    # Validate merged AHK scripts before committing stage updates
    if (-not (Test-Path -LiteralPath $AhkPath)) {
        Write-ResultAndExit -Status "error" -Message "AutoHotkey64.exe not found at $AhkPath" -ExitCode 3 -MergedFiles $mergedFiles
    }

    $mainStagePath = Join-Path $workStageDir "Main.ahk"
    $valOutFile = Join-Path $tempMergeRoot "ahk_val_out.txt"
    $valErrFile = Join-Path $tempMergeRoot "ahk_val_err.txt"
    $valProc = Start-Process -FilePath $AhkPath -ArgumentList @("/ErrorStdOut", "/validate", "`"$mainStagePath`"") `
        -RedirectStandardOutput $valOutFile -RedirectStandardError $valErrFile -Wait -PassThru -NoNewWindow
    if ($valProc.ExitCode -ne 0) {
        $errOut = if (Test-Path -LiteralPath $valOutFile) { [System.IO.File]::ReadAllText($valOutFile).Trim() } else { "" }
        $errStd = if (Test-Path -LiteralPath $valErrFile) { [System.IO.File]::ReadAllText($valErrFile).Trim() } else { "" }
        $errText = (@($errStd, $errOut) | Where-Object { $_ -ne "" }) -join "`n"
        if (-not $errText) { $errText = "AutoHotkey /validate returned exit code $($valProc.ExitCode)" }
        Write-ResultAndExit -Status "validation_failed" -Message $errText -ExitCode 4 -MergedFiles $mergedFiles
    }

    # Refresh staged upstream_base and manifest base_version on clean validated merge
    foreach ($rel in $pristineUpstream.Keys) {
        $baseOut = Join-Path $workStageDir (Join-Path "custom\upstream_base" $rel)
        $bParent = Split-Path -Parent $baseOut
        if (-not (Test-Path -LiteralPath $bParent)) {
            New-Item -ItemType Directory -Path $bParent -Force | Out-Null
        }
        [System.IO.File]::WriteAllBytes($baseOut, $pristineUpstream[$rel])
    }

    $stageManifestPath = Join-Path $workStageDir "custom\mod_manifest.json"
    $manifest.base_version = $TargetVersion
    [System.IO.File]::WriteAllText($stageManifestPath, ($manifest | ConvertTo-Json -Depth 5), $Utf8NoBom)

    $reportLines.Add("")
    $reportLines.Add("Validation: AutoHotkey64.exe /validate PASSED")
    $stageReportPath = Join-Path $workStageDir "custom\last_merge_report.txt"
    [System.IO.File]::WriteAllText($stageReportPath, ($reportLines -join "`r`n") + "`r`n", $Utf8NoBom)

    Write-ResultAndExit -Status "ok" -Message "All modified upstream files merged cleanly and passed AutoHotkey validation." -ExitCode 0 -MergedFiles $mergedFiles
} finally {
    if (Test-Path -LiteralPath $tempMergeRoot) {
        Remove-Item -LiteralPath $tempMergeRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
    if ($tempWorkCreated -and (Test-Path -LiteralPath $workStageDir)) {
        Remove-Item -LiteralPath $workStageDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
