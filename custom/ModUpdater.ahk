; ============================================================================
;  AutoFisch Xperimental (Derivative of OpenMacro XTernal)
;  SPDX-License-Identifier: AGPL-3.0-only
;
;  Based on OpenMacro XTernal - Copyright (c) 2026 (@anorexc).
;  Modifications - Copyright (c) 2026 Hakki (hamiaski/Xperimental).
;  Licensed under the GNU Affero General Public License, version 3.0 ONLY.
;  See LICENSE and NOTICE in the repository root for full terms and credits.
; ============================================================================
;  Custom Mod GitHub Auto-Updater
;  Checks the author's GitHub fork first (custom/mod_manifest.json), then falls
;  back to upstream OpenMacro XTernal updates with 3-way custom mod patching.
; ============================================================================
#Requires AutoHotkey v2.0

global MOD_UPDATE_CHECK_CACHE_PATH := APPDATA_DIR "\mod-update-cache.json"
global g_ModUpdateDownloadReq := 0

GetModManifestInfo() {
    info := {
        modVersion: "",
        baseVersion: FULL_VER,
        repo: "",
        branch: "main"
    }
    manifestPath := A_ScriptDir "\custom\mod_manifest.json"
    try {
        if (!FileExist(manifestPath))
            return info
        parsed := JSON.parse(FileRead(manifestPath, "UTF-8"))
        if (!(parsed is Map))
            return info
        if (parsed.Has("mod_version"))
            info.modVersion := Trim(String(parsed["mod_version"]), " `t`r`n")
        if (parsed.Has("base_version") && Trim(String(parsed["base_version"]), " `t`r`n") != "")
            info.baseVersion := Trim(String(parsed["base_version"]), " `t`r`n")
        if (parsed.Has("mod_repo"))
            info.repo := Trim(String(parsed["mod_repo"]), " `t`r`n/")
        if (parsed.Has("mod_branch") && Trim(String(parsed["mod_branch"]), " `t`r`n") != "")
            info.branch := Trim(String(parsed["mod_branch"]), " `t`r`n")
    }
    return info
}

GetModVersionDisplay() {
    info := GetModManifestInfo()
    return (info.modVersion != "") ? (FULL_VER " | " info.modVersion) : FULL_VER
}

_ReadModUpdateCache() {
    global MOD_UPDATE_CHECK_CACHE_PATH, UPDATE_CHECK_TTL

    if (!FileExist(MOD_UPDATE_CHECK_CACHE_PATH))
        return 0

    try {
        cache := JSON.parse(FileRead(MOD_UPDATE_CHECK_CACHE_PATH, "UTF-8"))
        if (!(cache is Map) || !cache.Has("checked_at") || !cache.Has("mod_version"))
            return 0
        age := DateDiff(A_Now, cache["checked_at"], "Seconds")
        if (age < 0 || age > UPDATE_CHECK_TTL)
            return 0
        modVer := Trim(String(cache["mod_version"]), " `t`r`n")
        if (!IsValidVersionString(modVer))
            return 0
        baseVer := cache.Has("base_version") ? Trim(String(cache["base_version"]), " `t`r`n") : ""
        return {modVersion: modVer, baseVersion: baseVer}
    } catch {
        return 0
    }
}

_WriteModUpdateCache(modVer, baseVer) {
    global APPDATA_DIR, MOD_UPDATE_CHECK_CACHE_PATH

    if (!DirExist(APPDATA_DIR))
        DirCreate(APPDATA_DIR)

    try {
        cache := Map(
            "checked_at", A_Now,
            "mod_version", modVer,
            "base_version", baseVer
        )
        file := FileOpen(MOD_UPDATE_CHECK_CACHE_PATH, "w", "UTF-8")
        if (file) {
            file.Write(JSON.stringify(cache, 4))
            file.Close()
        }
    }
}

CheckForModGitUpdate(forceFresh := false) {
    if (GetUpdaterBlockReason() != "")
        return 0

    info := GetModManifestInfo()
    if (info.repo = "" || info.modVersion = "" || !IsValidVersionString(info.modVersion))
        return 0

    remoteModVer := ""
    remoteBaseVer := ""

    try {
        if (!forceFresh) {
            cached := _ReadModUpdateCache()
            if (IsObject(cached)) {
                remoteModVer := cached.modVersion
                remoteBaseVer := cached.baseVersion
            }
        }

        if (remoteModVer = "") {
            rawUrl := "https://raw.githubusercontent.com/" info.repo "/" info.branch "/custom/mod_manifest.json"
            req := SendHttpRequest("GET", rawUrl)
            if (!IsSuccessfulHttpStatus(req.Status))
                return 0
            parsed := JSON.parse(req.ResponseText)
            if (!(parsed is Map) || !parsed.Has("mod_version"))
                return 0
            remoteModVer := Trim(String(parsed["mod_version"]), " `t`r`n")
            if (!IsValidVersionString(remoteModVer))
                return 0
            remoteBaseVer := parsed.Has("base_version") ? Trim(String(parsed["base_version"]), " `t`r`n") : ""
            _WriteModUpdateCache(remoteModVer, remoteBaseVer)
        }

        if (CompareVersions(remoteModVer, info.modVersion) <= 0)
            return 0

        return {
            modVersion: remoteModVer,
            baseVersion: remoteBaseVer,
            repo: info.repo,
            branch: info.branch,
            zipUrl: "https://github.com/" info.repo "/archive/refs/heads/" info.branch ".zip"
        }
    } catch {
        return 0
    }
}

StartModGitUpdateWithProgress(modInfo, onFailed := 0) {
    global g_ModUpdateDownloadReq

    try {
        if ((blockReason := GetUpdaterBlockReason()) != "")
            throw Error(blockReason)
        if (!IsObject(modInfo) || !IsValidVersionString(modInfo.modVersion) || modInfo.zipUrl = "")
            throw Error("Invalid mod update info.")
        localInfo := GetModManifestInfo()
        if (localInfo.modVersion != "" && CompareVersions(modInfo.modVersion, localInfo.modVersion) <= 0)
            throw Error("No newer mod update is available.")
    } catch {
        return false
    }

    UpdateProgress_Show("Mod " modInfo.modVersion)
    WriteUpdateLock()
    Persistent(true)

    tempRoot := CreateUpdateTempRoot("mod-" modInfo.modVersion)
    zipPath := tempRoot "\mod_update.zip"
    UpdateProgress_Set(0, "Downloading mod update from GitHub...")
    try {
        g_ModUpdateDownloadReq := DownloadAsync(
            modInfo.zipUrl,
            zipPath,
            (reqOrErr) => _OnModGitDownloadFinished(reqOrErr, modInfo, tempRoot, zipPath, onFailed),
            _OnUpdateDownloadProgress
        )
    } catch as err {
        CleanupUpdateArtifacts(tempRoot)
        _FailModGitUpdate(err.Message, onFailed)
    }
    return true
}

_OnModGitDownloadFinished(reqOrErr, modInfo, tempRoot, zipPath, onFailed) {
    global g_ModUpdateDownloadReq

    g_ModUpdateDownloadReq := 0
    failed := (reqOrErr is OSError) || !IsSuccessfulHttpStatus(reqOrErr.Status)
    if (failed) {
        CleanupUpdateArtifacts(tempRoot)
        _FailModGitUpdate("Failed to download mod update from GitHub.", onFailed)
        return
    }

    _FinishModGitUpdateInstall(modInfo, tempRoot, zipPath, onFailed)
}

_FinishModGitUpdateInstall(modInfo, tempRoot, zipPath, onFailed) {
    helperPath := ""

    try {
        UpdateProgress_Set(85, "Extracting mod update...")
        WriteUpdateLock()
        extractDir := tempRoot "\staged"

        if (!ExtractZipToDirectory(zipPath, extractDir))
            throw Error("Failed to extract the downloaded GitHub archive.")

        stageRoot := FindStagedAppRoot(extractDir)
        if (stageRoot = "" || !FileExist(stageRoot "\custom\mod_manifest.json"))
            throw Error("The GitHub package is missing required app files.")

        UpdateProgress_Set(92, "Preserving learned catch databases...")
        for _, relFile in ["custom\fish_mesh_signatures.json", "custom\mutation_signatures.json"] {
            localDb := A_ScriptDir "\" relFile
            stagedDb := stageRoot "\" relFile
            if (FileExist(localDb)) {
                localSize := FileGetSize(localDb)
                stagedSize := FileExist(stagedDb) ? FileGetSize(stagedDb) : 0
                if (localSize > stagedSize) {
                    if (!DirExist(stageRoot "\custom"))
                        DirCreate(stageRoot "\custom")
                    FileCopy(localDb, stagedDb, 1)
                }
            }
        }

        UpdateProgress_Set(96, "Validating scripts...")
        valCmd := '"' A_AhkPath '" /validate "' stageRoot '\Main.ahk"'
        if (!_RunExtractorBounded(valCmd, 30000))
            throw Error("Staged script syntax validation timed out.")

        stageBaseVer := GetPackageVersion(stageRoot)
        if (stageBaseVer = "")
            stageBaseVer := FULL_VER

        helperPath := CreateUpdateHelper(stageBaseVer, tempRoot, stageRoot)
        helperPid := LaunchUpdateHelper(helperPath)
        if (!helperPid)
            throw Error("Failed to launch the external updater helper.")

        WriteUpdateLock(helperPid)
        UpdateProgress_Set(100, "Restarting XTernal...")
        ExitApp()
    } catch as err {
        CleanupUpdateArtifacts(tempRoot, helperPath)
        _FailModGitUpdate(err.Message, onFailed)
    }
}

_FailModGitUpdate(message, onFailed) {
    ClearUpdateLock()
    UpdateProgress_Close()
    if (onFailed)
        onFailed(message)
}
