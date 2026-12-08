param(
    [switch]$Check,
    [switch]$DryRun,
    [switch]$Apply,
    [string]$ZipPath = "",
    [string]$Version = "",
    [string]$AhkPath = "C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe"
)

$ErrorActionPreference = "Stop"
$Utf8NoBom = [System.Text.UTF8Encoding]::new($false)
$ApiBases = @(
    "https://swift-proxy.openmacro.workers.dev/api/v2/xternal",
    "https://openmacro.net/api/v2/xternal"
)

if ($DryRun -and $Apply) {
    Write-Error "Specify either -DryRun or -Apply, not both."
    exit 1
}

$InstallDir = (Resolve-Path -LiteralPath (Split-Path -Parent $PSScriptRoot)).Path
$localVerPath = Join-Path $InstallDir "version.txt"
$localVersion = if (Test-Path -LiteralPath $localVerPath) { ([System.IO.File]::ReadAllText($localVerPath)).Trim() } else { "unknown" }

$manifestPath = Join-Path $InstallDir "custom\mod_manifest.json"
$baseVersion = "unknown"
if (Test-Path -LiteralPath $manifestPath) {
    $m = ([System.IO.File]::ReadAllText($manifestPath, $Utf8NoBom)) | ConvertFrom-Json
    $baseVersion = [string]$m.base_version
}

function Get-RemoteVersion {
    foreach ($base in $ApiBases) {
        try {
            $resp = Invoke-RestMethod -Uri "$base/releases/current" -Headers @{ "User-Agent" = "OpenMacro-XTernal Updater" } -TimeoutSec 15
            if ($resp -and $resp.version) {
                return ([string]$resp.version).Trim()
            }
        } catch {
            continue
        }
    }
    return ""
}

function Download-ReleaseZip([string]$ver, [string]$destPath) {
    foreach ($base in $ApiBases) {
        try {
            $url = "$base/releases/$ver/full.zip"
            Write-Host "Downloading $url ..."
            Invoke-WebRequest -Uri $url -OutFile $destPath -Headers @{ "User-Agent" = "OpenMacro-XTernal Updater" } -TimeoutSec 60 -UseBasicParsing
            if (Test-Path -LiteralPath $destPath) { return $true }
        } catch {
            continue
        }
    }
    return $false
}

function Find-StagedRoot([string]$extractRoot) {
    if ((Test-Path -LiteralPath (Join-Path $extractRoot "Main.ahk")) -and (Test-Path -LiteralPath (Join-Path $extractRoot "shared"))) {
        return $extractRoot
    }
    foreach ($sub in Get-ChildItem -LiteralPath $extractRoot -Directory) {
        if ((Test-Path -LiteralPath (Join-Path $sub.FullName "Main.ahk")) -and (Test-Path -LiteralPath (Join-Path $sub.FullName "shared"))) {
            return $sub.FullName
        }
    }
    return ""
}

function Read-StageVersion([string]$stageRoot, [string]$fallback) {
    $vFile = Join-Path $stageRoot "version.txt"
    if (Test-Path -LiteralPath $vFile) {
        $v = ([System.IO.File]::ReadAllText($vFile)).Trim()
        if ($v -match '^v\d+\.\d+\.\d+$') { return $v }
    }
    $cFile = Join-Path $stageRoot "shared\Constants.ahk"
    if (Test-Path -LiteralPath $cFile) {
        $txt = [System.IO.File]::ReadAllText($cFile)
        if ($txt -match '(?m)^\s*FULL_VER\s*:=\s*"(v\d+\.\d+\.\d+)"') {
            return $Matches[1]
        }
    }
    return $fallback
}

# Default mode: Check
if (-not $DryRun -and -not $Apply) {
    $remoteVer = Get-RemoteVersion
    Write-Host "Install Dir  : $InstallDir"
    Write-Host "Local Version: $localVersion"
    Write-Host "Mod Base Ver : $baseVersion"
    if ($remoteVer -eq "") {
        Write-Host "Remote Ver   : (unreachable)"
        exit 0
    }
    Write-Host "Remote Ver   : $remoteVer"
    if ($remoteVer -eq $localVersion) {
        Write-Host "Status       : Up to date ($localVersion)."
    } else {
        Write-Host "Status       : Update available ($localVersion -> $remoteVer). Run with -DryRun to preview 3-way merge."
    }
    exit 0
}

$tempRoot = Join-Path $env:TEMP ("xt_sync_" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null

try {
    $targetVer = $Version
    $workingZip = ""

    if ($ZipPath -ne "") {
        if (-not (Test-Path -LiteralPath $ZipPath)) {
            throw "Provided -ZipPath not found: $ZipPath"
        }
        $workingZip = (Resolve-Path -LiteralPath $ZipPath).Path
    } else {
        if ($targetVer -eq "") {
            $targetVer = Get-RemoteVersion
        }
        if ($targetVer -eq "") {
            throw "Unable to fetch latest remote version from OpenMacro API."
        }
        $workingZip = Join-Path $tempRoot "full.zip"
        if (-not (Download-ReleaseZip -ver $targetVer -destPath $workingZip)) {
            throw "Failed to download release archive for $targetVer."
        }
    }

    $extractDir = Join-Path $tempRoot "staged"
    New-Item -ItemType Directory -Path $extractDir -Force | Out-Null
    $tarPath = Join-Path $env:WINDIR "System32\tar.exe"
    if (Test-Path -LiteralPath $tarPath) {
        & $tarPath -x -f $workingZip -C $extractDir | Out-Null
    } else {
        Expand-Archive -LiteralPath $workingZip -DestinationPath $extractDir -Force
    }

    $stageRoot = Find-StagedRoot $extractDir
    if ($stageRoot -eq "") {
        throw "Extracted package does not contain valid Main.ahk / shared structure."
    }

    $stageVer = Read-StageVersion $stageRoot $targetVer
    if ($stageVer -eq "") {
        throw "Could not determine target version; pass -Version explicitly."
    }

    $mergeScript = Join-Path $InstallDir "custom\ApplyUpdateMerge.ps1"
    $resultJsonPath = Join-Path $tempRoot "merge_result.json"

    Write-Host "Running 3-way custom mod merge for $stageVer (DryRun=$DryRun)..."
    $mergeArgs = @(
        "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
        "-File", $mergeScript,
        "-InstallDir", $InstallDir,
        "-StageDir", $stageRoot,
        "-TargetVersion", $stageVer,
        "-AhkPath", $AhkPath,
        "-ResultJsonPath", $resultJsonPath
    )
    if ($DryRun) { $mergeArgs += "-DryRun" }

    & powershell.exe @mergeArgs
    $mergeExit = $LASTEXITCODE

    if (Test-Path -LiteralPath $resultJsonPath) {
        $res = ([System.IO.File]::ReadAllText($resultJsonPath, $Utf8NoBom)) | ConvertFrom-Json
        Write-Host "Merge Status : $($res.status)"
        Write-Host "Message      : $($res.message)"
        if ($res.conflicts.Count -gt 0) {
            Write-Host "Conflicts    : $($res.conflicts -join ', ')"
        }
    }

    if ($mergeExit -ne 0) {
        exit $mergeExit
    }

    if ($DryRun) {
        Write-Host "DryRun completed cleanly. Live install was not modified."
        exit 0
    }

    # Apply: backup current live install (excluding captures, settings, backups, debug_reel_dump.txt)
    $backupDir = Join-Path $InstallDir ("custom\backups\backup_" + (Get-Date -Format "yyyyMMdd_HHmmss"))
    New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    $robocopy = Join-Path $env:WINDIR "System32\robocopy.exe"

    Write-Host "Backing up current install to $backupDir ..."
    & $robocopy $InstallDir $backupDir /MIR /R:2 /W:1 /NFL /NDL /NJH /NJS /NC /NS /NP /XD "captures" "settings" "backups" /XF "debug_reel_dump.txt" | Out-Null
    if ($LASTEXITCODE -ge 8) {
        throw "Backup robocopy failed with exit code $LASTEXITCODE"
    }

    Write-Host "Applying merged $stageVer update to $InstallDir ..."
    & $robocopy $stageRoot $InstallDir /MIR /R:2 /W:1 /NFL /NDL /NJH /NJS /NC /NS /NP /XD "captures" "settings" "backups" /XF "debug_reel_dump.txt" | Out-Null
    if ($LASTEXITCODE -ge 8) {
        throw "Install robocopy failed with exit code $LASTEXITCODE"
    }

    $conflictFolder = Join-Path $InstallDir "custom\merge_conflicts\$stageVer"
    if (Test-Path -LiteralPath $conflictFolder) {
        Remove-Item -LiteralPath $conflictFolder -Recurse -Force -ErrorAction SilentlyContinue
    }

    Write-Host "Successfully updated to $stageVer with custom mods preserved!"
    exit 0
} finally {
    if (Test-Path -LiteralPath $tempRoot) {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
