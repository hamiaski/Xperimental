; ============================================================================
;  AutoFisch Xperimental (Derivative of OpenMacro XTernal)
;  SPDX-License-Identifier: AGPL-3.0-only
;
;  Based on OpenMacro XTernal - Copyright (c) 2026 (@anorexc).
;  Modifications - Copyright (c) 2026 Hakki (hamiaski/Xperimental).
;  Licensed under the GNU Affero General Public License, version 3.0 ONLY.
;  See LICENSE and NOTICE in the repository root for full terms and credits.
; ============================================================================
#Requires AutoHotkey v2.0

; ============================================================================
;  Real-Time Current Catch Tracker
;  Uses official Fischipedia mutations catalog (custom/fischipedia_mutations.json),
;  PlayerGui.reel traits, Workspace.active near-bobber Fish models + MeshId DB,
;  and final verification via PlayerGui.hud.safezone.announcements.catch.Main.
;  Supports both single-reel rods and dual-reel Bellona's Waraxe.
; ============================================================================

NewCatchSlot() {
    return {
        status: "IDLE",
        traits: [],
        sizeTag: "",
        mutation: "",
        initialMutation: "",
        initialMutationSource: "",
        finalMutation: "",
        mutationIsExact: false,
        liveSigKey: "",
        liveSigUniqueCount: 0,
        liveSigPartCount: 0,
        liveSigNonPlasticRatio: 0.0,
        liveMeshKey: "",
        fishName: "",
        rarity: "",
        fishNameReliable: false,
        weightText: "",
        source: "",
        hookedModelPtr: 0,
        modelDist: 999.0,
        modelIsNew: false,
        mouthLocked: false,
        verified: false
    }
}

CloneCatchSlot(slot) {
    c := NewCatchSlot()
    if (!IsObject(slot))
        return c
    for _, propName in [
        "status", "sizeTag", "mutation", "initialMutation", "initialMutationSource",
        "finalMutation", "mutationIsExact", "liveSigKey", "liveSigUniqueCount",
        "liveSigPartCount", "liveSigNonPlasticRatio", "liveMeshKey", "fishName",
        "rarity", "fishNameReliable", "weightText", "source", "hookedModelPtr",
        "modelDist", "modelIsNew", "mouthLocked", "verified"
    ] {
        c.%propName% := slot.%propName%
    }
    for tr in slot.traits
        c.traits.Push(tr)
    return c
}

GetCurrentCatchState() {
    static st := {
        status: "IDLE",
        dualMode: false,
        slot1: NewCatchSlot(),
        slot2: NewCatchSlot(),
        traits: [],
        sizeTag: "",
        mutation: "",
        initialMutation: "",
        initialMutationSource: "",
        finalMutation: "",
        mutationIsExact: false,
        liveSigKey: "",
        liveSigUniqueCount: 0,
        liveSigPartCount: 0,
        liveSigNonPlasticRatio: 0.0,
        fishName: "",
        rarity: "",
        weightText: "",
        source: "",
        updatedAt: 0,
        rev: 0,
        fishingStartedAt: 0,
        lastCatchDurationMs: 0,
        lastBaselineAt: 0,
        lastBiteScanAt: 0,
        lastReelTraitScanAt: 0,
        lastWorkspaceScanAt: 0,
        lastHudPollAt: 0,
        hookedModelPtr: 0,
        cycleBiteDetected: false,
        baselineActivePtrs: Map(),
        seenCatchHudPtrs: Map(),
        pendingVerify: 0,
        pendingHudCheckUntil: 0,
        hudBaselineInit: false,
        cachedSummaryRev: -1,
        cachedSummarySec: -1,
        cachedSummary: 0
    }
    return st
}

FormatFishingDuration(ms) {
    totalSec := Max(0, Floor(ms / 1000))
    hrs := Floor(totalSec / 3600)
    rem := Mod(totalSec, 3600)
    mins := Floor(rem / 60)
    secs := Mod(rem, 60)
    if (hrs > 0)
        return Format("{:d}:{:02d}:{:02d}", hrs, mins, secs)
    return Format("{:d}:{:02d}", mins, secs)
}

GetCurrentCatchDurationText(st) {
    if (!IsObject(st))
        return ""
    if (st.status = "LIVE" && st.fishingStartedAt > 0)
        return FormatFishingDuration(Max(0, A_TickCount - st.fishingStartedAt))
    if ((st.status = "CAUGHT" || st.status = "LOST") && st.lastCatchDurationMs > 0)
        return FormatFishingDuration(st.lastCatchDurationMs)
    return ""
}

TouchCatchState(st) {
    st.updatedAt := A_TickCount
    st.rev += 1
}

NotifyCatchUiImmediate(st) {
    SyncPrimaryCatchMirrors(st)
    try UiSyncCurrentCatch()
    try UiSyncHud()
}

SyncPrimaryCatchMirrors(st) {
    s1 := st.slot1
    st.traits := s1.traits
    st.sizeTag := s1.sizeTag
    st.mutation := s1.mutation
    st.initialMutation := s1.initialMutation
    st.initialMutationSource := s1.initialMutationSource
    st.finalMutation := s1.finalMutation
    st.mutationIsExact := s1.mutationIsExact
    st.liveSigKey := s1.liveSigKey
    st.liveSigUniqueCount := s1.liveSigUniqueCount
    st.liveSigPartCount := s1.liveSigPartCount
    st.liveSigNonPlasticRatio := s1.liveSigNonPlasticRatio
    st.fishName := s1.fishName
    st.rarity := s1.rarity
    st.weightText := s1.weightText
    st.source := s1.source
    st.hookedModelPtr := s1.hookedModelPtr
}

GetFischipediaMutationCatalog() {
    static cat := 0
    if (IsObject(cat))
        return cat

    prefixList := []
    slugMap := Map()
    jsonPath := A_ScriptDir "\custom\fischipedia_mutations.json"

    try {
        if (FileExist(jsonPath)) {
            parsed := JSON.parse(FileRead(jsonPath, "UTF-8"))
            if (parsed is Map && parsed.Has("mutations") && parsed["mutations"] is Array) {
                for _, item in parsed["mutations"] {
                    if (!(item is Map) || !item.Has("n"))
                        continue
                    mName := Trim(String(item["n"]))
                    if (mName = "")
                        continue
                    prefixList.Push(mName)
                    low := StrLower(mName)
                    slugMap[low] := mName
                    alnum := RegExReplace(low, "[^a-z0-9]+", "")
                    if (alnum != "" && !slugMap.Has(alnum))
                        slugMap[alnum] := mName
                }
            }
        }
    }

    if (prefixList.Length = 0) {
        fallback := [
            "Bellona's Infliction", "Poseidon's Infliction", "Apollo's Infliction",
            "Zeus's Infliction", "Hades' Infliction", "Tentacle Surge", "Electric Shock",
            "King's Blessing", "Ashen Fortune", "Siren's Spite", "Otherworldly",
            "Guiltbound", "Translucent", "Emberflame", "Fossilized", "Mythical",
            "Darkened", "Negative", "Heavenly", "Prismize", "Subspace", "Scorched",
            "Abyssal", "Electric", "Cracked", "Ghastly", "Frozen", "Albino",
            "Glossy", "Silver", "Mosaic", "Sunken", "Astral", "Aurora",
            "Blessed", "Cosmic", "Cursed", "Nuclear", "Hexed", "Midas",
            "Amber", "Sandy"
        ]
        for _, mName in fallback {
            prefixList.Push(mName)
            low := StrLower(mName)
            slugMap[low] := mName
            alnum := RegExReplace(low, "[^a-z0-9]+", "")
            if (alnum != "" && !slugMap.Has(alnum))
                slugMap[alnum] := mName
        }
    }

    cat := {prefixList: prefixList, slugMap: slugMap}
    return cat
}

GetKnownMutationMap() {
    return GetFischipediaMutationCatalog().slugMap
}

GetKnownMutationPrefixList() {
    return GetFischipediaMutationCatalog().prefixList
}

GetFishCatalog() {
    static cat := 0
    if (IsObject(cat))
        return cat

    rarMap := Map()
    canonMap := Map()
    alnumMap := Map()
    jsonPath := A_ScriptDir "\custom\fischipedia_fish_rarities.json"
    try {
        if (FileExist(jsonPath)) {
            parsed := JSON.parse(FileRead(jsonPath, "UTF-8"))
            if (parsed is Map) {
                hasNames := parsed.Has("names") && parsed["names"] is Map
                if (hasNames) {
                    for k, v in parsed["names"] {
                        kLow := StrLower(Trim(String(k)))
                        cVal := Trim(String(v))
                        if (kLow != "" && cVal != "")
                            canonMap[kLow] := cVal
                    }
                }
                if (parsed.Has("rarities") && parsed["rarities"] is Map) {
                    for k, v in parsed["rarities"] {
                        kLow := StrLower(Trim(String(k)))
                        rVal := Trim(String(v))
                        if (kLow != "" && rVal != "") {
                            rarMap[kLow] := rVal
                            if (!canonMap.Has(kLow))
                                canonMap[kLow] := StrTitle(kLow)
                        }
                    }
                }
                for kLow, cVal in canonMap {
                    alnum := RegExReplace(kLow, "[^a-z0-9]+", "")
                    if (StrLen(alnum) >= 4 && !alnumMap.Has(alnum))
                        alnumMap[alnum] := cVal
                }
            }
        }
    }
    cat := {rarities: rarMap, canonNames: canonMap, alnumNames: alnumMap}
    return cat
}

GetFishRarityMap() {
    return GetFishCatalog().rarities
}

GetFishCanonNameMap() {
    return GetFishCatalog().canonNames
}

GetFishAlnumNameMap() {
    return GetFishCatalog().alnumNames
}

LookupFishRarity(fishName) {
    cleaned := Trim(String(fishName))
    if (cleaned = "")
        return ""
    low := StrLower(cleaned)
    rMap := GetFishRarityMap()
    if (rMap.Has(low))
        return rMap[low]
    norm := StrReplace(low, Chr(0x2019), "'")
    if (norm != low && rMap.Has(norm))
        return rMap[norm]
    return ""
}

FormatMutationNameFromSlug(slug) {
    cleaned := Trim(StrLower(slug))
    if (cleaned = "")
        return ""
    cleaned := RegExReplace(cleaned, "[\s_-]*(template|mutation|effect|vfx|part)$", "")
    if (cleaned = "")
        return ""

    slugMap := GetKnownMutationMap()
    if (slugMap.Has(cleaned))
        return slugMap[cleaned]

    alnum := RegExReplace(cleaned, "[^a-z0-9]+", "")
    if (alnum != "" && slugMap.Has(alnum))
        return slugMap[alnum]

    return ""
}

IsNonColorLearnMutation(mName) {
    low := StrLower(Trim(mName))
    return (low = "translucent" || low = "glossy" || low = "negative"
        || low = "mosaic" || low = "rainbow cluster" || low = "mastered")
}

AddCatchTrait(slot, traitName) {
    if (!IsObject(slot) || traitName = "")
        return false
    for existing in slot.traits {
        if (StrLower(existing) = StrLower(traitName))
            return false
    }
    slot.traits.Push(traitName)
    ordered := []
    for _, canon in ["Possessed", "Glitched", "Alpha", "Shiny", "Sparkling"] {
        for item in slot.traits {
            if (StrLower(item) = StrLower(canon)) {
                ordered.Push(canon)
                break
            }
        }
    }
    slot.traits := ordered
    return true
}

IsTraitLikeName(val) {
    low := StrLower(Trim(val))
    return (low = "possessed" || low = "glitched" || low = "alpha" || low = "shiny" || low = "sparkling")
}

GetWorkspaceActiveFolder() {
    static cachedActive := 0
    ws := GetWorkspaceRoot()
    if (!ws) {
        cachedActive := 0
        return 0
    }
    try {
        if (cachedActive && ReadParent(cachedActive) = ws)
            return cachedActive
    }
    cachedActive := FindChildByName(ws, "active")
    return cachedActive
}

SnapshotActiveWorkspacePtrs(st) {
    ptrMap := Map()
    try {
        activeFolder := GetWorkspaceActiveFolder()
        if (!activeFolder)
            return ptrMap
        for ch in ReadChildren(activeFolder)
            ptrMap[ch] := true
    }
    st.lastBaselineAt := A_TickCount
    return ptrMap
}

OnCatchCycleReset() {
    st := GetCurrentCatchState()
    try {
        if (!st.hudBaselineInit)
            PollCatchAnnouncementHud(true)
        st.cycleBiteDetected := false
        st.hookedModelPtr := 0
        st.lastBiteScanAt := 0
        st.baselineActivePtrs := SnapshotActiveWorkspacePtrs(st)
    }
}

ReadLocalRodBoolValue(valName) {
    global OFFSETS
    if (!OFFSETS.Has("Value"))
        return false
    try {
        charModel := GetCharacterModel()
        if (!charModel)
            return false
        for ch in ReadChildren(charModel) {
            if (ReadClassName(ch) = "Tool") {
                vals := FindChildByName(ch, "values")
                if (vals) {
                    valObj := FindChildByName(vals, valName)
                    if (valObj)
                        return ReadByte(valObj + (OFFSETS["Value"] + 0)) != 0
                }
            }
        }
    }
    return false
}

ReadLocalRodBiteFlag() {
    return ReadLocalRodBoolValue("bite")
}

ReadLocalRodCastedFlag() {
    return ReadLocalRodBoolValue("casted")
}

RebuildFishMeshIndex(db) {
    idFreq := Map()
    idSets := Map()
    for k, ent in db.meshes {
        ids := []
        seen := Map()
        for _, tok in StrSplit(k, "|") {
            if (tok != "" && !seen.Has(tok)) {
                seen[tok] := true
                ids.Push(tok)
                idFreq[tok] := idFreq.Get(tok, 0) + 1
            }
        }
        idSets[k] := ids
    }
    db.idFreq := idFreq
    db.idSets := idSets
}

GetFishMeshSignatureDb() {
    static db := 0
    if (IsObject(db))
        return db

    meshMap := Map()
    dbPath := A_ScriptDir "\custom\fish_mesh_signatures.json"
    needsSave := false
    try {
        if (FileExist(dbPath)) {
            parsed := JSON.parse(FileRead(dbPath, "UTF-8"))
            ver := (parsed is Map && parsed.Has("schema_version") && IsNumber(parsed["schema_version"])) ? Integer(parsed["schema_version"]) : 1
            if (ver < 2)
                needsSave := true
            if (parsed is Map && parsed.Has("meshes") && parsed["meshes"] is Map) {
                for k, v in parsed["meshes"] {
                    kStr := String(k)
                    if (ver < 2 && StrSplit(kStr, "|").Length = 12)
                        continue
                    if (!(v is Map) || !v.Has("n"))
                        continue
                    fName := Trim(String(v["n"]))
                    cVal := v.Has("c") && IsNumber(v["c"]) ? Integer(v["c"]) : 1
                    if (fName != "")
                        meshMap[kStr] := {n: fName, c: cVal}
                }
            }
        }
    }

    db := {meshes: meshMap, path: dbPath, idFreq: Map(), idSets: Map()}
    RebuildFishMeshIndex(db)
    if (needsSave)
        SaveFishMeshSignatureDb(db)
    return db
}

SaveFishMeshSignatureDb(db) {
    try {
        outMap := Map()
        for k, ent in db.meshes
            outMap[k] := Map("n", ent.n, "c", ent.c)
        rootOut := Map("schema_version", 2, "meshes", outMap)
        jsonText := JSON.stringify(rootOut, 4, "  ")
        tmpPath := db.path ".tmp"
        f := FileOpen(tmpPath, "w", "UTF-8")
        if (f) {
            f.Write(jsonText)
            f.Close()
            FileMove(tmpPath, db.path, 1)
        }
    }
}

CollectMeshIdsRecursive(rootNode, outMap, outArr, maxCount := 64, depth := 0) {
    if (!rootNode || depth > 2 || outArr.Length >= maxCount)
        return
    extraOff := GetInspectorExtraOffsets()
    hasMeshOff := extraOff.Has("MeshId")
    hasSpecialOff := extraOff.Has("SpecialMeshId")
    hasUnionOff := extraOff.Has("UnionAssetId")
    if (!hasMeshOff && !hasSpecialOff && !hasUnionOff)
        return

    try {
        for ch in ReadChildren(rootNode) {
            if (outArr.Length >= maxCount)
                break
            cCls := ReadClassName(ch)
            cLower := StrLower(ReadInstanceName(ch))
            if (StrLen(cLower) > 8 && SubStr(cLower, -8) = "template")
                continue
            if (cCls = "MeshPart" && hasMeshOff) {
                rawId := ReadInstanceStringAt(ch, extraOff["MeshId"])
                numId := (rawId != "") ? NumericAssetId(rawId) : ""
                if (numId != "" && !outMap.Has(numId)) {
                    outMap[numId] := true
                    outArr.Push(numId)
                }
            } else if (cCls = "SpecialMesh" && hasSpecialOff) {
                rawId := ReadInstanceStringAt(ch, extraOff["SpecialMeshId"])
                numId := (rawId != "") ? NumericAssetId(rawId) : ""
                if (numId != "" && !outMap.Has(numId)) {
                    outMap[numId] := true
                    outArr.Push(numId)
                }
            } else if ((cCls = "UnionOperation" || cCls = "PartOperation") && hasUnionOff) {
                rawId := ReadInstanceStringAt(ch, extraOff["UnionAssetId"])
                numId := (rawId != "") ? NumericAssetId(rawId) : ""
                if (numId != "" && !outMap.Has(numId)) {
                    outMap[numId] := true
                    outArr.Push(numId)
                }
            } else if (depth < 2 && (cCls = "Model" || cCls = "Part" || cCls = "MeshPart" || cCls = "Folder")) {
                CollectMeshIdsRecursive(ch, outMap, outArr, maxCount, depth + 1)
            }
        }
    }
}

ComputeFishMeshKey(modelPtr) {
    if (!modelPtr)
        return ""
    fishNode := FindChildByName(modelPtr, "Fish")
    scanRoot := fishNode ? fishNode : modelPtr
    idMap := Map()
    idArr := []
    CollectMeshIdsRecursive(scanRoot, idMap, idArr, 64, 0)
    if (idArr.Length = 0)
        return ""
    SortStringArray(idArr)
    out := ""
    for idx, id in idArr
        out .= (idx = 1 ? "" : "|") id
    return out
}

LearnFishMeshSignature(meshKey, fishName) {
    lowName := StrLower(Trim(fishName))
    if (meshKey = "" || fishName = "" || lowName = "fish" || lowName = "model" || IsTraitLikeName(fishName))
        return
    db := GetFishMeshSignatureDb()
    if (!db.meshes.Has(meshKey)) {
        db.meshes[meshKey] := {n: fishName, c: 1}
        RebuildFishMeshIndex(db)
        SaveFishMeshSignatureDb(db)
        return
    }
    ent := db.meshes[meshKey]
    if (StrLower(ent.n) = lowName) {
        ent.c += 1
        if (ent.c <= 5 || Mod(ent.c, 5) = 0)
            SaveFishMeshSignatureDb(db)
    } else if (ent.c <= 1) {
        ent.n := fishName
        ent.c := 1
        SaveFishMeshSignatureDb(db)
    } else {
        ent.c -= 1
        SaveFishMeshSignatureDb(db)
    }
}

LookupFishNameByMeshKey(meshKey) {
    if (meshKey = "")
        return ""
    db := GetFishMeshSignatureDb()
    if (db.meshes.Has(meshKey) && db.meshes[meshKey].c >= 1)
        return db.meshes[meshKey].n

    qIds := StrSplit(meshKey, "|")
    qDistinct := Map()
    qDistinctCount := 0
    for _, id in qIds {
        freq := db.idFreq.Get(id, 0)
        if (freq > 0 && freq < 4 && !qDistinct.Has(id)) {
            qDistinct[id] := true
            qDistinctCount += 1
        }
    }
    if (qDistinctCount = 0)
        return ""

    speciesBest := Map()
    for k, ent in db.meshes {
        if (ent.c < 1 || !db.idSets.Has(k))
            continue
        eIds := db.idSets[k]
        eDistinctCount := 0
        shared := 0
        for _, eid in eIds {
            if (db.idFreq.Get(eid, 0) < 4) {
                eDistinctCount += 1
                if (qDistinct.Has(eid))
                    shared += 1
            }
        }
        if (shared = 0 || eDistinctCount = 0)
            continue

        ratio := shared / Max(1, Min(qDistinctCount, eDistinctCount))
        qualifies := (shared >= 2 && ratio >= 0.65)
            || (shared = 1 && qIds.Length = 1 && eIds.Length = 1 && db.idFreq.Get(eIds[1], 0) = 1)
        if (!qualifies)
            continue

        lowSpecies := StrLower(ent.n)
        if (!speciesBest.Has(lowSpecies)
            || shared > speciesBest[lowSpecies].shared
            || (shared = speciesBest[lowSpecies].shared && ratio > speciesBest[lowSpecies].ratio)) {
            speciesBest[lowSpecies] := {n: ent.n, shared: shared, ratio: ratio}
        }
    }

    bestName := ""
    bestShared := 0
    bestRatio := 0.0
    secondName := ""
    secondShared := 0
    secondRatio := 0.0

    for _, cand in speciesBest {
        if (cand.shared > bestShared || (cand.shared = bestShared && cand.ratio > bestRatio)) {
            secondName := bestName
            secondShared := bestShared
            secondRatio := bestRatio
            bestName := cand.n
            bestShared := cand.shared
            bestRatio := cand.ratio
        } else if (cand.shared > secondShared || (cand.shared = secondShared && cand.ratio > secondRatio)) {
            secondName := cand.n
            secondShared := cand.shared
            secondRatio := cand.ratio
        }
    }

    if (bestName != "" && (secondName = "" || bestShared > secondShared || bestRatio >= (secondRatio + 0.15)))
        return bestName
    return ""
}

TryMatchPartNameToSpecies(rawPartName, alnumMap) {
    static genericWords := Map(
        "body", true, "head", true, "tail", true, "eyes", true, "fins", true,
        "mouth", true, "teeth", true, "cube", true, "sphere", true, "cylinder", true,
        "plane", true, "mesh", true, "meshpart", true, "part", true, "root", true,
        "rootpart", true, "center", true, "hitbox", true, "handle", true, "glow", true,
        "gold", true, "black", true, "white", true, "dark", true, "light", true,
        "bone", true, "circle", true, "lantern", true, "glass", true
    )

    cleaned := RegExReplace(Trim(String(rawPartName)), "i)^(weld_|meshes/|fish_|model_)+", "")
    if (cleaned = "")
        return ""

    stems := [cleaned]
    for _, delim in ["_", ".", " ("] {
        p := InStr(cleaned, delim)
        if (p > 1)
            stems.Push(SubStr(cleaned, 1, p - 1))
    }
    noDigits := RegExReplace(cleaned, "\s*\d+$", "")
    if (noDigits != "" && noDigits != cleaned)
        stems.Push(noDigits)

    for _, stem in stems {
        alnum := RegExReplace(StrLower(stem), "[^a-z0-9]+", "")
        if (StrLen(alnum) < 4 || genericWords.Has(alnum))
            continue
        if (alnumMap.Has(alnum))
            return alnumMap[alnum]
    }
    return ""
}

ResolveSpeciesFromPartNames(modelPtr) {
    if (!modelPtr)
        return ""
    alnumMap := GetFishAlnumNameMap()
    if (alnumMap.Count = 0)
        return ""

    nodes := []
    try {
        fishNode := FindChildByName(modelPtr, "Fish")
        if (fishNode) {
            for ch in ReadChildren(fishNode)
                nodes.Push(ReadInstanceName(ch))
        }
        for ch in ReadChildren(modelPtr) {
            cName := ReadInstanceName(ch)
            nodes.Push(cName)
            if (StrLower(cName) = "center") {
                for sub in ReadChildren(ch) {
                    sName := ReadInstanceName(sub)
                    if (InStr(StrLower(sName), "weld_") = 1)
                        nodes.Push(sName)
                }
            }
        }
    }

    counts := Map()
    checked := 0
    for _, n in nodes {
        checked += 1
        if (checked > 32)
            break
        hit := TryMatchPartNameToSpecies(n, alnumMap)
        if (hit != "")
            counts[hit] := counts.Get(hit, 0) + 1
    }

    bestSpecies := ""
    bestCount := 0
    for sp, cnt in counts {
        if (cnt > bestCount || (cnt = bestCount && StrLen(sp) > StrLen(bestSpecies))) {
            bestSpecies := sp
            bestCount := cnt
        }
    }
    return bestSpecies
}

ResolveFishModelDisplayName(modelPtr, slot) {
    rawName := Trim(ReadInstanceName(modelPtr))
    if (rawName = "")
        return

    if (!slot.fishNameReliable) {
        freshKey := ComputeFishMeshKey(modelPtr)
        if (StrLen(freshKey) > StrLen(slot.liveMeshKey))
            slot.liveMeshKey := freshKey
    }

    low := StrLower(rawName)
    if (IsTraitLikeName(rawName) || low = "fish" || low = "model") {
        if (IsTraitLikeName(rawName))
            AddCatchTrait(slot, StrTitle(rawName))

        resolved := (slot.liveMeshKey != "") ? LookupFishNameByMeshKey(slot.liveMeshKey) : ""
        if (resolved = "")
            resolved := ResolveSpeciesFromPartNames(modelPtr)
        if (resolved = "") {
            try {
                canonMap := GetFishCanonNameMap()
                for ch in ReadChildren(modelPtr) {
                    if (ReadClassName(ch) != "Model")
                        continue
                    cLow := StrLower(Trim(ReadInstanceName(ch)))
                    if (cLow != "" && canonMap.Has(cLow)) {
                        resolved := canonMap[cLow]
                        break
                    }
                }
            }
        }
        if (resolved != "") {
            slot.fishName := resolved
            slot.rarity := LookupFishRarity(resolved)
            slot.fishNameReliable := true
            return
        }
        slot.fishName := ""
        slot.rarity := ""
        slot.fishNameReliable := false
        return
    }

    slot.fishName := rawName
    slot.rarity := LookupFishRarity(rawName)
    slot.fishNameReliable := true
    if (slot.liveMeshKey != "")
        LearnFishMeshSignature(slot.liveMeshKey, rawName)
}

FindSingleNewActiveFishFallback(st, otherAnchors, deadline := 0) {
    results := []
    if (otherAnchors.Length > 0)
        return results
    activeFolder := GetWorkspaceActiveFolder()
    if (!activeFolder)
        return results

    children := ReadChildren(activeFolder)
    idx := children.Length
    while (idx >= 1) {
        m := children[idx]
        idx -= 1
        if (deadline && A_TickCount >= deadline)
            break
        if (ReadClassName(m) != "Model")
            continue
        if (!IsFishActiveModel(m))
            continue
        if (!st.baselineActivePtrs.Has(m)) {
            results.Push({ptr: m, dist: 10.0, isNew: true, mouthLocked: false})
            if (results.Length > 1)
                return []
        }
    }
    return results
}

EvaluateFishOwnership(modelPtr, myAnchors, otherAnchors, isNew) {
    info := ReadFishModelAnchorInfo(modelPtr)
    myBodyDist := 999999.0
    for _, a in myAnchors {
        d := MeasureFishModelDistToBobber(modelPtr, a)
        if (d < myBodyDist)
            myBodyDist := d
    }

    hasMouth := IsObject(info.mouthPos)
    myMouthDist := hasMouth ? MinDistToAnchors(info.mouthPos, myAnchors) : 999999.0
    otherMouthDist := (hasMouth && otherAnchors.Length > 0) ? MinDistToAnchors(info.mouthPos, otherAnchors) : 999999.0
    otherBodyDist := (IsObject(info.centerPos) && otherAnchors.Length > 0) ? MinDistToAnchors(info.centerPos, otherAnchors) : 999999.0

    owned := true
    if (hasMouth && otherAnchors.Length > 0) {
        if (otherMouthDist < 999990.0 && (otherMouthDist + 0.5) < myMouthDist)
            owned := false
        else if (otherMouthDist <= 6.0 && myMouthDist > 6.0)
            owned := false
    } else if (otherAnchors.Length > 0 && otherBodyDist < 999990.0) {
        if (otherBodyDist < (myBodyDist * 0.85))
            owned := false
    }

    mouthLocked := (hasMouth && myMouthDist <= 8.0)
    if (owned) {
        if (hasMouth) {
            if (!(myMouthDist <= (isNew ? 14.0 : 6.0) || myBodyDist <= 8.0))
                owned := false
        } else {
            if (myBodyDist > (isNew ? 35.0 : 8.0))
                owned := false
        }
    }

    effDist := hasMouth ? Min(myMouthDist, myBodyDist) : myBodyDist
    return {
        owned: owned,
        mouthLocked: mouthLocked,
        dist: effDist,
        mouthDist: myMouthDist,
        bodyDist: myBodyDist
    }
}

IsHigherPriorityCandidate(candA, candB) {
    if (candA.mouthLocked != candB.mouthLocked)
        return candA.mouthLocked
    if (candA.isNew != candB.isNew)
        return candA.isNew
    return candA.dist < candB.dist
}

FindNearbyHookedFishModels(st, myAnchors, otherAnchors, deadline := 0) {
    results := []
    if (!IsObject(myAnchors) || myAnchors.Length = 0)
        return results

    activeFolder := GetWorkspaceActiveFolder()
    if (!activeFolder)
        return results

    children := ReadChildren(activeFolder)
    idx := children.Length
    while (idx >= 1) {
        m := children[idx]
        idx -= 1
        if (deadline && A_TickCount >= deadline)
            break
        if (ReadClassName(m) != "Model")
            continue
        if (!IsFishActiveModel(m))
            continue

        isNew := !st.baselineActivePtrs.Has(m)
        ev := EvaluateFishOwnership(m, myAnchors, otherAnchors, isNew)
        if (ev.owned)
            results.Push({ptr: m, dist: ev.dist, isNew: isNew, mouthLocked: ev.mouthLocked})
    }

    n := results.Length
    if (n > 1) {
        i := 2
        while (i <= n) {
            cur := results[i]
            j := i - 1
            while (j >= 1 && IsHigherPriorityCandidate(cur, results[j])) {
                results[j + 1] := results[j]
                j -= 1
            }
            results[j + 1] := cur
            i += 1
        }
    }

    return results
}

ResetLiveSlotFields(slot) {
    slot.status := "LIVE"
    slot.traits := []
    slot.sizeTag := ""
    slot.mutation := ""
    slot.initialMutation := ""
    slot.initialMutationSource := ""
    slot.finalMutation := ""
    slot.mutationIsExact := false
    slot.liveSigKey := ""
    slot.liveSigUniqueCount := 0
    slot.liveSigPartCount := 0
    slot.liveSigNonPlasticRatio := 0.0
    slot.liveMeshKey := ""
    slot.fishName := ""
    slot.rarity := ""
    slot.fishNameReliable := false
    slot.weightText := ""
    slot.hookedModelPtr := 0
    slot.modelDist := 999.0
    slot.modelIsNew := false
    slot.mouthLocked := false
    slot.verified := false
}

PopulateSlotFromHookedModel(slot, modelPtr, srcLabel, now, modelDist := 999.0, modelIsNew := false, preserveTraits := false, mouthLocked := false) {
    prevTraits := []
    if (preserveTraits && IsObject(slot) && slot.traits.Length > 0) {
        for tr in slot.traits
            prevTraits.Push(tr)
    }

    ResetLiveSlotFields(slot)
    slot.hookedModelPtr := modelPtr
    slot.modelDist := modelDist
    slot.modelIsNew := modelIsNew
    slot.mouthLocked := mouthLocked
    slot.source := srcLabel

    for tr in prevTraits
        AddCatchTrait(slot, tr)

    ResolveFishModelDisplayName(modelPtr, slot)
    InspectFishModelTraitsAndMutation(modelPtr, slot)
}

DetectHookedFishOnBite(st, isBite) {
    if (!isBite)
        return false

    now := A_TickCount
    if ((now - st.lastBiteScanAt) < 120)
        return false
    st.lastBiteScanAt := now

    try {
        myAnchors := ReadLocalBobberAnchors()
        otherAnchors := ReadOtherPlayerBobberAnchors(200)
        candidates := (myAnchors.Length > 0)
            ? FindNearbyHookedFishModels(st, myAnchors, otherAnchors, now + 45)
            : FindSingleNewActiveFishFallback(st, otherAnchors, now + 45)
        if (candidates.Length = 0)
            return false

        st.status := "LIVE"
        st.dualMode := IsSet(ROD) && IsBellonaRodText(ROD)
        st.slot1 := NewCatchSlot()
        st.slot2 := NewCatchSlot()
        st.cycleBiteDetected := true
        st.fishingStartedAt := now
        st.lastCatchDurationMs := 0
        st.lastReelTraitScanAt := 0
        st.lastWorkspaceScanAt := now
        st.pendingHudCheckUntil := 0
        TouchCatchState(st)

        c1 := candidates[1]
        PopulateSlotFromHookedModel(st.slot1, c1.ptr, "Live (Bite)", now, c1.dist, c1.isNew, false, c1.mouthLocked)
        if (st.dualMode && candidates.Length >= 2) {
            c2 := candidates[2]
            PopulateSlotFromHookedModel(st.slot2, c2.ptr, "Live (Bite)", now, c2.dist, c2.isNew, false, c2.mouthLocked)
        }

        NotifyCatchUiImmediate(st)
        return true
    }
    return false
}

RefreshCatchBaselineThrottled() {
    if (!IsMemoryReady())
        return
    st := GetCurrentCatchState()
    try {
        now := A_TickCount
        PollCatchAnnouncementHudThrottled()

        isBite := ReadLocalRodBiteFlag()
        if (!st.cycleBiteDetected) {
            if (DetectHookedFishOnBite(st, isBite))
                return
        }

        if (!isBite && !st.cycleBiteDetected && (now - st.lastBaselineAt) >= 300) {
            myAnchors := ReadLocalRodCastedFlag() ? ReadLocalBobberAnchors() : []
            if (myAnchors.Length = 0) {
                st.baselineActivePtrs := SnapshotActiveWorkspacePtrs(st)
            } else {
                ptrMap := Map()
                activeFolder := GetWorkspaceActiveFolder()
                if (activeFolder) {
                    for ch in ReadChildren(activeFolder) {
                        if (ReadClassName(ch) = "Model" && IsFishActiveModel(ch)) {
                            info := ReadFishModelAnchorInfo(ch)
                            refPos := IsObject(info.mouthPos) ? info.mouthPos : info.centerPos
                            if (IsObject(refPos) && MinDistToAnchors(refPos, myAnchors) <= 10.0)
                                continue
                        }
                        ptrMap[ch] := true
                    }
                }
                st.baselineActivePtrs := ptrMap
                st.lastBaselineAt := now
            }
        }
    }
}

IsModelStillValidNearBobber(modelPtr, activeFolder, myAnchors, otherAnchors, isNew := false, requireBobber := false) {
    if (!modelPtr || !activeFolder)
        return false
    try {
        if (ReadParent(modelPtr) != activeFolder)
            return false
        if (IsObject(myAnchors) && myAnchors.Length > 0) {
            ev := EvaluateFishOwnership(modelPtr, myAnchors, otherAnchors, isNew)
            return ev.owned
        } else if (requireBobber) {
            return false
        }
        return true
    }
    return false
}

OnCatchMinigameStart(forceReset := false, isDual := false) {
    global ROD
    st := GetCurrentCatchState()
    wantDual := isDual || (IsSet(ROD) && IsBellonaRodText(ROD))

    if (!forceReset && st.status = "LIVE" && st.cycleBiteDetected && st.slot1.hookedModelPtr && (A_TickCount - st.fishingStartedAt) < 3000) {
        activeFolder := GetWorkspaceActiveFolder()
        myAnchors := ReadLocalBobberAnchors()
        otherAnchors := ReadOtherPlayerBobberAnchors(200)
        if (myAnchors.Length > 0 && IsModelStillValidNearBobber(st.slot1.hookedModelPtr, activeFolder, myAnchors, otherAnchors, st.slot1.modelIsNew, true)) {
            st.dualMode := wantDual
            st.slot1.source := "Live"
            if (wantDual && st.slot2.hookedModelPtr && !IsModelStillValidNearBobber(st.slot2.hookedModelPtr, activeFolder, myAnchors, otherAnchors, st.slot2.modelIsNew, true))
                st.slot2 := NewCatchSlot()
            st.fishingStartedAt := A_TickCount
            st.lastReelTraitScanAt := 0
            st.lastWorkspaceScanAt := 0
            TouchCatchState(st)
            NotifyCatchUiImmediate(st)
            return
        }
    }

    st.status := "LIVE"
    st.dualMode := wantDual
    st.slot1 := NewCatchSlot()
    st.slot1.status := "LIVE"
    st.slot1.source := "Live"
    st.slot2 := NewCatchSlot()
    if (wantDual) {
        st.slot2.status := "LIVE"
        st.slot2.source := "Live"
    }
    st.cycleBiteDetected := false
    st.fishingStartedAt := A_TickCount
    st.lastCatchDurationMs := 0
    st.lastReelTraitScanAt := 0
    st.lastWorkspaceScanAt := 0
    st.pendingHudCheckUntil := 0
    TouchCatchState(st)
    NotifyCatchUiImmediate(st)
}

OnCatchMinigameEnd(nextPhase := "", wasCompleted := false) {
    st := GetCurrentCatchState()
    st.cycleBiteDetected := false
    if (st.status = "LIVE") {
        st.lastCatchDurationMs := (st.fishingStartedAt > 0) ? Max(0, A_TickCount - st.fishingStartedAt) : 0
        endStatus := wasCompleted ? "CAUGHT" : "LOST"
        st.status := endStatus
        if (st.slot1.status = "LIVE")
            st.slot1.status := endStatus
        if (st.dualMode && st.slot2.status = "LIVE")
            st.slot2.status := endStatus
        TouchCatchState(st)
    }
    if (wasCompleted) {
        alreadyVerified := (st.status = "CAUGHT" && st.slot1.verified && (!st.dualMode || st.slot2.verified))
        if (!alreadyVerified) {
            st.pendingVerify := {
                slot1: CloneCatchSlot(st.slot1),
                slot2: CloneCatchSlot(st.slot2),
                dualMode: st.dualMode,
                endedAt: A_TickCount
            }
            st.pendingHudCheckUntil := A_TickCount + (st.dualMode ? 4500 : 3000)
            try PollCatchAnnouncementHud()
        } else {
            st.pendingVerify := 0
            st.pendingHudCheckUntil := 0
        }
    } else {
        st.pendingVerify := 0
        st.pendingHudCheckUntil := 0
    }
    NotifyCatchUiImmediate(st)
}

ScanReelGuiTraits(reelGuiAddr, slot) {
    if (!reelGuiAddr || !IsObject(slot))
        return false
    changed := false
    try {
        for ch in ReadChildren(reelGuiAddr) {
            if (ReadInstanceName(ch) != "SpecialContainer" || !ReadGuiObjectVisible(ch) || !ReadGuiBounds(ch))
                continue
            for sub in ReadChildren(ch) {
                subCls := ReadClassName(sub)
                if (!IsGuiObjectClass(subCls) || !ReadGuiObjectVisible(sub))
                    continue
                b := ReadGuiBounds(sub)
                if (!b || b.w <= 4 || b.h <= 4)
                    continue
                subLower := StrLower(ReadInstanceName(sub))
                if (InStr(subLower, "possessed"))
                    changed |= AddCatchTrait(slot, "Possessed")
                if (InStr(subLower, "glitched"))
                    changed |= AddCatchTrait(slot, "Glitched")
                if (InStr(subLower, "alpha"))
                    changed |= AddCatchTrait(slot, "Alpha")
                if (InStr(subLower, "shiny"))
                    changed |= AddCatchTrait(slot, "Shiny")
                if (InStr(subLower, "sparkling"))
                    changed |= AddCatchTrait(slot, "Sparkling")
            }
        }
    }
    return changed
}

ReadAttachmentWorldPos(partAddr, attachAddr) {
    global OFFSETS
    if (!partAddr || !attachAddr || !OFFSETS.Has("PartPrimitive") || !OFFSETS.Has("PrimitivePosition") || !OFFSETS.Has("PrimitiveRotation"))
        return 0
    extraOff := GetInspectorExtraOffsets()
    if (!extraOff.Has("AttachmentPosition"))
        return 0
    try {
        prim := ReadPointer(partAddr + (OFFSETS["PartPrimitive"] + 0))
        if (!prim)
            return 0
        pos := ReadFloats(prim + (OFFSETS["PrimitivePosition"] + 0), 3)
        rot := ReadFloats(prim + (OFFSETS["PrimitiveRotation"] + 0), 9)
        loc := ReadFloats(attachAddr + extraOff["AttachmentPosition"], 3)
        if (pos.Length < 3 || rot.Length < 9 || loc.Length < 3)
            return 0
        for _, v in pos {
            if (!IsSaneFloat(v))
                return 0
        }
        for _, v in rot {
            if (!IsSaneFloat(v))
                return 0
        }
        for _, v in loc {
            if (!IsSaneFloat(v))
                return 0
        }
        normSq := (rot[1] * rot[1]) + (rot[2] * rot[2]) + (rot[3] * rot[3])
        if (normSq < 0.85 || normSq > 1.15)
            return 0
        return {
            x: pos[1] + (rot[1] * loc[1]) + (rot[2] * loc[2]) + (rot[3] * loc[3]),
            y: pos[2] + (rot[4] * loc[1]) + (rot[5] * loc[2]) + (rot[6] * loc[3]),
            z: pos[3] + (rot[7] * loc[1]) + (rot[8] * loc[2]) + (rot[9] * loc[3])
        }
    }
    return 0
}

ReadCharacterBobberAnchors(charModel) {
    anchors := []
    if (!charModel)
        return anchors
    try {
        for ch in ReadChildren(charModel) {
            if (ReadClassName(ch) != "Tool")
                continue
            for b in ReadChildren(ch) {
                if (ReadInstanceName(b) != "bobber")
                    continue
                mouth0 := FindChildByName(b, "mouth0")
                bPos := mouth0 ? ReadAttachmentWorldPos(b, mouth0) : 0
                if (!IsObject(bPos))
                    bPos := ReadPartWorldPos(b)
                if (IsObject(bPos))
                    anchors.Push(bPos)
            }
        }
    }
    return anchors
}

ReadLocalBobberAnchors() {
    return ReadCharacterBobberAnchors(GetCharacterModel())
}

ReadLocalBobberWorldPos() {
    anchors := ReadLocalBobberAnchors()
    return (anchors.Length > 0) ? anchors[1] : 0
}

ReadOtherPlayerBobberAnchors(maxAgeMs := 200) {
    static lastScanAt := 0
    static cached := []

    now := A_TickCount
    if ((now - lastScanAt) < maxAgeMs)
        return cached
    lastScanAt := now

    anchors := []
    try {
        players := GetPlayers()
        localPlayer := GetLocalPlayer()
        ws := GetWorkspaceRoot()
        if (!players) {
            cached := anchors
            return anchors
        }
        extraOff := GetInspectorExtraOffsets()
        hasModelOff := extraOff.Has("PlayerModelInstance")
        for p in ReadChildren(players) {
            if (p = localPlayer)
                continue
            otherChar := hasModelOff ? ReadPointer(p + extraOff["PlayerModelInstance"]) : 0
            if (!otherChar && ws) {
                pName := ReadInstanceName(p)
                if (pName != "")
                    otherChar := FindChildByName(ws, pName)
            }
            if (!otherChar)
                continue
            for _, pt in ReadCharacterBobberAnchors(otherChar)
                anchors.Push(pt)
        }
    }
    cached := anchors
    return anchors
}

ReadFishModelAnchorInfo(modelPtr) {
    mouthPos := 0
    centerPos := 0
    try {
        centerPart := FindChildByName(modelPtr, "Center")
        if (centerPart) {
            mouthAttach := FindChildByName(centerPart, "mouth")
            if (mouthAttach)
                mouthPos := ReadAttachmentWorldPos(centerPart, mouthAttach)
            centerPos := ReadPartWorldPos(centerPart)
        }
    }
    return {mouthPos: mouthPos, centerPos: centerPos}
}

MinDistToAnchors(pt, anchors) {
    if (!IsObject(pt) || !IsObject(anchors) || anchors.Length = 0)
        return 999999.0
    best := 999999.0
    for _, a in anchors {
        d := Dist3D(pt, a)
        if (d < best)
            best := d
    }
    return best
}

IsFishActiveModel(modelPtr) {
    hasFish := false
    hasCenter := false
    hasHitboxOrHandle := false
    hasBodyPart := false
    try {
        for ch in ReadChildren(modelPtr) {
            cName := ReadInstanceName(ch)
            if (cName = "Fish") {
                hasFish := true
            } else if (cName = "Center") {
                hasCenter := true
                if (!hasBodyPart && FindChildByName(ch, "mouth"))
                    hasBodyPart := true
            } else if (cName = "Hitbox" || cName = "handle") {
                hasHitboxOrHandle := true
            } else {
                cCls := ReadClassName(ch)
                if (cCls = "MeshPart" || cCls = "PartOperation" || cCls = "UnionOperation")
                    hasBodyPart := true
            }
            if (hasFish || (hasCenter && (hasHitboxOrHandle || hasBodyPart)))
                return true
        }
    }
    return false
}

MeasureFishModelDistToBobber(modelPtr, bobberPos) {
    if (!IsObject(bobberPos))
        return 999999.0

    bestDist := 999999.0
    try {
        for _, partName in ["Center", "handle", "Hitbox"] {
            partPtr := FindChildByName(modelPtr, partName)
            if (partPtr) {
                pPos := ReadPartWorldPos(partPtr)
                if (IsObject(pPos)) {
                    d := Dist3D(bobberPos, pPos)
                    if (d < bestDist)
                        bestDist := d
                }
            }
        }

        if (bestDist > 25.0) {
            fishNode := FindChildByName(modelPtr, "Fish")
            if (fishNode) {
                checked := 0
                for sub in ReadChildren(fishNode) {
                    if (checked >= 4)
                        break
                    sCls := ReadClassName(sub)
                    if (sCls != "MeshPart" && sCls != "Part" && sCls != "PartOperation" && sCls != "UnionOperation")
                        continue
                    checked += 1
                    pPos := ReadPartWorldPos(sub)
                    if (IsObject(pPos)) {
                        d := Dist3D(bobberPos, pPos)
                        if (d < bestDist)
                            bestDist := d
                    }
                }
            }
        }

        if (bestDist < 999999.0)
            return bestDist

        approx := ReadModelApproxPos(modelPtr, "Model")
        if (IsObject(approx))
            return Dist3D(bobberPos, approx)
    }
    return bestDist
}

ParseSigTokens(sigKey) {
    tokens := []
    matMap := Map()
    matArr := []
    for _, tok in StrSplit(sigKey, "|") {
        colonPos := InStr(tok, ":")
        if (colonPos <= 1)
            continue
        matStr := SubStr(tok, 1, colonPos - 1)
        hexStr := SubStr(tok, colonPos + 1)
        if (!IsInteger(matStr) || !RegExMatch(hexStr, "^#([0-9A-Fa-f]{6})$", &hm))
            continue
        matId := Integer(matStr)
        rgbVal := Integer("0x" hm[1])
        tokens.Push({
            mat: matId,
            r: (rgbVal >> 16) & 0xFF,
            g: (rgbVal >> 8) & 0xFF,
            b: rgbVal & 0xFF
        })
        if (!matMap.Has(matStr)) {
            matMap[matStr] := true
            matArr.Push(matStr)
        }
    }
    SortStringArray(matArr)
    matKey := ""
    for idx, ms in matArr
        matKey .= (idx = 1 ? "" : "|") ms
    return {tokens: tokens, matKey: matKey}
}

GetMutationSignatureDb() {
    static db := 0
    if (IsObject(db))
        return db

    exactMap := Map()
    dbPath := A_ScriptDir "\custom\mutation_signatures.json"
    needsSave := false
    try {
        if (FileExist(dbPath)) {
            parsed := JSON.parse(FileRead(dbPath, "UTF-8"))
            ver := (parsed is Map && parsed.Has("schema_version") && IsNumber(parsed["schema_version"])) ? Integer(parsed["schema_version"]) : 1
            if (ver < 4)
                needsSave := true
            if (parsed is Map && parsed.Has("exact") && parsed["exact"] is Map) {
                for k, v in parsed["exact"] {
                    if (!(v is Map))
                        continue
                    kStr := String(k)
                    mVal := v.Has("m") ? Trim(String(v["m"])) : ""
                    if (mVal = "" || IsNonColorLearnMutation(mVal) || StrLower(mVal) = "celestial")
                        continue
                    cVal := v.Has("c") && IsNumber(v["c"]) ? Integer(v["c"]) : 1
                    sVal := v.Has("seeded") && (v["seeded"] ? true : false)
                    cfVal := v.Has("conflict") && (v["conflict"] ? true : false)

                    totalVal := v.Has("total") && IsNumber(v["total"]) ? Integer(v["total"]) : 0
                    if (totalVal < cVal) {
                        if (cfVal)
                            totalVal := (cVal >= 4) ? (cVal + 1) : (cVal + 2)
                        else
                            totalVal := cVal
                    }

                    votesMap := Map()
                    if (v.Has("votes") && v["votes"] is Map) {
                        for vm, vc in v["votes"] {
                            if (IsNumber(vc) && Integer(vc) > 0)
                                votesMap[String(vm)] := Integer(vc)
                        }
                    }
                    if (votesMap.Count = 0) {
                        votesMap[mVal] := cVal
                        if (totalVal > cVal)
                            votesMap["__none__"] := totalVal - cVal
                    }

                    parsedTok := ParseSigTokens(kStr)
                    if (ver < 4 && !sVal) {
                        if (parsedTok.tokens.Length > 2 || cVal < 2 || HasPlasticToken(parsedTok.tokens) || (votesMap.Has("__none__") && votesMap["__none__"] > 0))
                            continue
                    }

                    exactMap[kStr] := {
                        m: mVal,
                        c: cVal,
                        total: totalVal,
                        seeded: sVal,
                        votes: votesMap,
                        tokens: parsedTok.tokens,
                        matKey: parsedTok.matKey
                    }
                }
            }
        }
    }

    db := {exact: exactMap, path: dbPath}
    if (needsSave)
        SaveMutationSignatureDb(db)
    return db
}

SaveMutationSignatureDb(db) {
    try {
        exactOut := Map()
        for k, ent in db.exact {
            vOut := Map()
            for vm, vc in ent.votes
                vOut[vm] := vc
            exactOut[k] := Map(
                "m", ent.m,
                "c", ent.c,
                "total", ent.total,
                "seeded", ent.seeded ? JSON.true : JSON.false,
                "votes", vOut
            )
        }
        rootOut := Map("schema_version", 4, "exact", exactOut)
        jsonText := JSON.stringify(rootOut, 4, "  ")
        tmpPath := db.path ".tmp"
        f := FileOpen(tmpPath, "w", "UTF-8")
        if (f) {
            f.Write(jsonText)
            f.Close()
            FileMove(tmpPath, db.path, 1)
        }
    }
}

SortStringArray(arr) {
    n := arr.Length
    if (n <= 1)
        return
    i := 2
    while (i <= n) {
        cur := arr[i]
        j := i - 1
        while (j >= 1 && StrCompare(arr[j], cur) > 0) {
            arr[j + 1] := arr[j]
            j -= 1
        }
        arr[j + 1] := cur
        i += 1
    }
}

CollectFishBodyParts(rootNode, outParts, maxParts := 16, depth := 0) {
    if (!rootNode || depth > 1 || outParts.Length >= maxParts)
        return
    try {
        for ch in ReadChildren(rootNode) {
            if (outParts.Length >= maxParts)
                break
            cCls := ReadClassName(ch)
            cLower := StrLower(ReadInstanceName(ch))
            if (cLower = "center" || cLower = "hitbox" || cLower = "handle")
                continue
            if (StrLen(cLower) > 8 && SubStr(cLower, -8) = "template")
                continue
            if (cCls = "Part" || cCls = "MeshPart" || cCls = "UnionOperation" || cCls = "PartOperation" || cCls = "WedgePart" || cCls = "CornerWedgePart") {
                if (InStr(cLower, "eye"))
                    continue
                outParts.Push(ch)
            } else if (depth = 0 && cCls = "Model") {
                CollectFishBodyParts(ch, outParts, maxParts, depth + 1)
            }
        }
    }
}

ComputeFishVisualFingerprint(modelPtr) {
    res := {
        key: "",
        hexKey: "",
        matKey: "",
        tokMap: Map(),
        tokList: [],
        partCount: 0,
        uniqueCount: 0,
        hexUniqueCount: 0,
        nonPlasticRatio: 0.0,
        highReflStrictRatio: 0.0,
        semiTransStrictRatio: 0.0
    }
    fishNode := FindChildByName(modelPtr, "Fish")
    scanRoot := fishNode ? fishNode : modelPtr

    parts := []
    CollectFishBodyParts(scanRoot, parts, 16, 0)
    if (parts.Length = 0)
        return res

    uniqMap := Map()
    uniqArr := []
    hexMap := Map()
    hexArr := []
    partCount := 0
    nonPlasticCnt := 0
    highReflStrictCnt := 0
    semiTransStrictCnt := 0

    for p in parts {
        trans := ReadPartTransparency(p)
        if (trans >= 0.98)
            continue

        partCount += 1
        if (trans >= 0.60 && trans <= 0.80)
            semiTransStrictCnt += 1

        refl := ReadPartReflectance(p)
        if (refl >= 0.45)
            highReflStrictCnt += 1

        matId := ReadPartMaterialId(p)
        if (matId >= 0 && matId != 256 && matId != 272)
            nonPlasticCnt += 1

        hex := ReadPartColorHex(p)
        if (matId >= 0 && hex != "") {
            tok := String(matId) ":" hex
            if (!uniqMap.Has(tok)) {
                uniqMap[tok] := true
                uniqArr.Push(tok)
            }
            if (!hexMap.Has(hex)) {
                hexMap[hex] := true
                hexArr.Push(hex)
            }
        }
    }

    if (partCount = 0)
        return res

    SortStringArray(uniqArr)
    SortStringArray(hexArr)

    sigKey := ""
    for idx, tok in uniqArr
        sigKey .= (idx = 1 ? "" : "|") tok

    hexKey := ""
    for idx, hx in hexArr
        hexKey .= (idx = 1 ? "" : "|") hx

    parsedTok := ParseSigTokens(sigKey)
    res.key := sigKey
    res.hexKey := hexKey
    res.matKey := parsedTok.matKey
    res.tokList := parsedTok.tokens
    res.tokMap := uniqMap
    res.partCount := partCount
    res.uniqueCount := uniqArr.Length
    res.hexUniqueCount := hexArr.Length
    res.nonPlasticRatio := nonPlasticCnt / partCount
    res.highReflStrictRatio := highReflStrictCnt / partCount
    res.semiTransStrictRatio := semiTransStrictCnt / partCount
    return res
}

HasPlasticToken(tokens) {
    for _, tok in tokens {
        if (tok.mat = 256 || tok.mat = 272)
            return true
    }
    return false
}

IsEntryDominantValid(ent) {
    if (!IsObject(ent) || ent.m = "" || IsNonColorLearnMutation(ent.m))
        return false
    if (ent.seeded)
        return true
    if (ent.votes.Has("__none__") && ent.votes["__none__"] > 0)
        return false
    if (HasPlasticToken(ent.tokens))
        return false
    if (ent.tokens.Length <= 2 && ent.c >= 4 && (ent.c / Max(1, ent.total)) >= 0.95)
        return true
    return false
}

LookupMutationByFingerprint(fp, &outSource) {
    outSource := ""
    if (fp.partCount < 3 || fp.key = "")
        return ""
    db := GetMutationSignatureDb()
    if (db.exact.Has(fp.key)) {
        ent := db.exact[fp.key]
        if (IsEntryDominantValid(ent)) {
            outSource := "ExactSig"
            return ent.m
        }
    }
    return ""
}

RecomputeEntryWinner(ent) {
    bestMut := ""
    bestCount := 0
    for vm, vc in ent.votes {
        if (vm = "__none__")
            continue
        if (vc > bestCount) {
            bestCount := vc
            bestMut := vm
        }
    }
    if (bestMut != "") {
        ent.m := bestMut
        ent.c := bestCount
    }
}

LearnMutationSignatureFromCatch(slot, verifiedFishName) {
    if (slot.liveSigKey = "" || slot.initialMutationSource = "Template")
        return
    if (slot.liveSigPartCount < 3 || slot.liveSigUniqueCount < 1 || slot.liveSigUniqueCount > 2)
        return
    if (slot.fishNameReliable && slot.fishName != "" && StrLower(slot.fishName) != StrLower(verifiedFishName))
        return

    sigKey := slot.liveSigKey
    db := GetMutationSignatureDb()

    if (slot.finalMutation = "") {
        if (db.exact.Has(sigKey) && !db.exact[sigKey].seeded) {
            ent := db.exact[sigKey]
            ent.total += 1
            ent.votes["__none__"] := (ent.votes.Has("__none__") ? ent.votes["__none__"] : 0) + 1
            SaveMutationSignatureDb(db)
        }
        return
    }

    if (IsNonColorLearnMutation(slot.finalMutation) || StrLower(slot.finalMutation) = "celestial")
        return

    if (slot.liveSigNonPlasticRatio < 0.85)
        return

    parsedSig := ParseSigTokens(sigKey)
    if (HasPlasticToken(parsedSig.tokens))
        return

    if (!db.exact.Has(sigKey)) {
        parsedTok := ParseSigTokens(sigKey)
        vMap := Map()
        vMap[slot.finalMutation] := 1
        db.exact[sigKey] := {
            m: slot.finalMutation,
            c: 1,
            total: 1,
            seeded: false,
            votes: vMap,
            tokens: parsedTok.tokens,
            matKey: parsedTok.matKey
        }
        SaveMutationSignatureDb(db)
        return
    }

    ent := db.exact[sigKey]
    if (ent.seeded)
        return
    ent.total += 1
    ent.votes[slot.finalMutation] := (ent.votes.Has(slot.finalMutation) ? ent.votes[slot.finalMutation] : 0) + 1
    RecomputeEntryWinner(ent)
    SaveMutationSignatureDb(db)
}

ScanModelTemplateChildren(node, slot, depth := 0) {
    if (!node || depth > 1)
        return
    try {
        for ch in ReadChildren(node) {
            cLower := StrLower(ReadInstanceName(ch))
            if (StrLen(cLower) > 8 && (SubStr(cLower, -8) = "template" || SubStr(cLower, -8) = "mutation")) {
                slug := SubStr(cLower, 1, StrLen(cLower) - 8)
                formatted := FormatMutationNameFromSlug(slug)
                if (formatted != "") {
                    slot.mutation := formatted
                    slot.initialMutation := formatted
                    slot.initialMutationSource := "Template"
                    slot.mutationIsExact := true
                    return
                }
            }
            if (depth = 0) {
                cCls := ReadClassName(ch)
                if (cCls = "Model" || cCls = "Part" || cCls = "MeshPart")
                    ScanModelTemplateChildren(ch, slot, 1)
                if (slot.mutationIsExact)
                    return
            }
        }
    }
}

IsActiveTraitInstance(addr) {
    global OFFSETS
    if (!addr)
        return false
    cls := ReadClassName(addr)
    if (cls = "BoolValue")
        return OFFSETS.Has("Value") && (ReadByte(addr + (OFFSETS["Value"] + 0)) != 0)
    if (cls = "ParticleEmitter") {
        extraOff := GetInspectorExtraOffsets()
        if (extraOff.Has("ParticleRate")) {
            rate := ReadFloat(addr + extraOff["ParticleRate"])
            return IsSaneFloat(rate) && rate > 0.01
        }
        return true
    }
    if (IsGuiObjectClass(cls))
        return ReadGuiObjectVisible(addr)
    if (cls = "Sparkles" || cls = "Attachment" || cls = "Part" || cls = "MeshPart"
        || cls = "Model" || cls = "Folder" || cls = "PointLight")
        return true
    return false
}

InspectFishModelTraitsAndMutation(modelPtr, slot) {
    if (!modelPtr || !IsObject(slot))
        return

    ; Layer 1: Direct children of modelPtr (and Center/Fish for *template objects)
    try {
        for ch in ReadChildren(modelPtr) {
            cName := ReadInstanceName(ch)
            cLower := StrLower(cName)

            if (cLower = "center" || cLower = "fish" || cLower = "handle" || cLower = "hitbox") {
                if (cLower = "center") {
                    for sub in ReadChildren(ch) {
                        sLower := StrLower(ReadInstanceName(sub))
                        if (sLower = "sparkling" && IsActiveTraitInstance(sub))
                            AddCatchTrait(slot, "Sparkling")
                        else if (sLower = "shiny" && IsActiveTraitInstance(sub))
                            AddCatchTrait(slot, "Shiny")
                    }
                }
                if (!slot.mutationIsExact && (cLower = "center" || cLower = "fish"))
                    ScanModelTemplateChildren(ch, slot)
                continue
            }

            if (StrLen(cLower) > 8 && SubStr(cLower, -8) = "template") {
                slug := SubStr(cLower, 1, StrLen(cLower) - 8)
                formatted := FormatMutationNameFromSlug(slug)
                if (formatted != "") {
                    slot.mutation := formatted
                    slot.initialMutation := formatted
                    slot.initialMutationSource := "Template"
                    slot.mutationIsExact := true
                }
            } else if (cLower = "sparkling" && IsActiveTraitInstance(ch)) {
                AddCatchTrait(slot, "Sparkling")
            } else if (cLower = "shiny" && IsActiveTraitInstance(ch)) {
                AddCatchTrait(slot, "Shiny")
            } else if (cLower = "alpha" && IsActiveTraitInstance(ch)) {
                AddCatchTrait(slot, "Alpha")
            } else if (cLower = "glitched" && IsActiveTraitInstance(ch)) {
                AddCatchTrait(slot, "Glitched")
            } else if (cLower = "possessed" && IsActiveTraitInstance(ch)) {
                AddCatchTrait(slot, "Possessed")
            }
        }
    }

    if (slot.mutationIsExact)
        return

    ; Layer 2: Visual Fingerprint Database (Exact + Strict Property)
    fp := ComputeFishVisualFingerprint(modelPtr)
    slot.liveSigKey := fp.key
    slot.liveSigUniqueCount := fp.uniqueCount
    slot.liveSigPartCount := fp.partCount
    slot.liveSigNonPlasticRatio := fp.nonPlasticRatio

    matchedSrc := ""
    matchedMut := LookupMutationByFingerprint(fp, &matchedSrc)
    if (matchedMut != "") {
        slot.mutation := matchedMut
        slot.initialMutation := matchedMut
        slot.initialMutationSource := matchedSrc
        if (matchedSrc = "ExactSig")
            slot.mutationIsExact := true
    }
}

RefreshExistingSlotModel(slot, activeFolder, myAnchors, otherAnchors) {
    if (!slot.hookedModelPtr)
        return false
    if (!activeFolder || ReadParent(slot.hookedModelPtr) != activeFolder) {
        ResetLiveSlotFields(slot)
        return 2
    }
    if (IsObject(myAnchors) && myAnchors.Length > 0) {
        ev := EvaluateFishOwnership(slot.hookedModelPtr, myAnchors, otherAnchors, slot.modelIsNew)
        if (!ev.owned) {
            ResetLiveSlotFields(slot)
            return 2
        }
        slot.modelDist := ev.dist
        slot.mouthLocked := ev.mouthLocked
    }
    prevName := slot.fishName
    prevMut := slot.mutation
    prevTraits := slot.traits.Length
    if (!slot.fishNameReliable)
        ResolveFishModelDisplayName(slot.hookedModelPtr, slot)
    if (!slot.mutationIsExact)
        InspectFishModelTraitsAndMutation(slot.hookedModelPtr, slot)
    return (slot.fishName != prevName || slot.mutation != prevMut || slot.traits.Length != prevTraits) ? 2 : 1
}

IsBetterHookedCandidate(slot, cand, otherPtr := 0) {
    if (!IsObject(cand) || !cand.ptr)
        return false
    if (cand.ptr = slot.hookedModelPtr || (otherPtr && cand.ptr = otherPtr))
        return false
    if (!slot.hookedModelPtr)
        return true
    if (cand.mouthLocked && !slot.mouthLocked)
        return true
    if (!cand.mouthLocked && slot.mouthLocked)
        return false
    if (cand.isNew && !slot.modelIsNew && cand.dist <= 150.0)
        return true
    if (cand.isNew = slot.modelIsNew && (cand.dist + 0.8) < slot.modelDist)
        return true
    return false
}

ScanWorkspaceActiveHookedFish(st) {
    now := A_TickCount
    elapsed := now - st.fishingStartedAt
    inSettleWindow := (elapsed <= 1800)
    bothReady := st.slot1.hookedModelPtr && st.slot1.fishNameReliable && st.slot1.mutationIsExact
        && (!st.dualMode || (st.slot2.hookedModelPtr && st.slot2.fishNameReliable && st.slot2.mutationIsExact))
    if (bothReady && !inSettleWindow)
        return

    intervalMs := !st.slot1.hookedModelPtr ? 50 : (inSettleWindow ? 120 : 250)
    if ((now - st.lastWorkspaceScanAt) < intervalMs)
        return
    st.lastWorkspaceScanAt := now

    try {
        activeFolder := GetWorkspaceActiveFolder()
        if (!activeFolder)
            return
        myAnchors := ReadLocalBobberAnchors()
        otherAnchors := ReadOtherPlayerBobberAnchors(200)

        r1 := RefreshExistingSlotModel(st.slot1, activeFolder, myAnchors, otherAnchors)
        r2 := st.dualMode ? RefreshExistingSlotModel(st.slot2, activeFolder, myAnchors, otherAnchors) : 1
        changed := (r1 = 2 || r2 = 2)

        if (r1 = 1 && (!st.dualMode || r2 = 1) && !inSettleWindow) {
            if (changed) {
                TouchCatchState(st)
                NotifyCatchUiImmediate(st)
            }
            return
        }

        candidates := (myAnchors.Length > 0)
            ? FindNearbyHookedFishModels(st, myAnchors, otherAnchors, now + 45)
            : (!st.slot1.hookedModelPtr ? FindSingleNewActiveFishFallback(st, otherAnchors, now + 45) : [])
        if (candidates.Length = 0) {
            if (changed) {
                TouchCatchState(st)
                NotifyCatchUiImmediate(st)
            }
            return
        }

        for cand in candidates {
            if (IsBetterHookedCandidate(st.slot1, cand, st.slot2.hookedModelPtr)) {
                st.cycleBiteDetected := true
                st.lastReelTraitScanAt := 0
                PopulateSlotFromHookedModel(st.slot1, cand.ptr, "Live", now, cand.dist, cand.isNew, false, cand.mouthLocked)
                changed := true
            } else if (st.dualMode && IsBetterHookedCandidate(st.slot2, cand, st.slot1.hookedModelPtr)) {
                st.cycleBiteDetected := true
                st.lastReelTraitScanAt := 0
                PopulateSlotFromHookedModel(st.slot2, cand.ptr, "Live", now, cand.dist, cand.isNew, false, cand.mouthLocked)
                changed := true
            }
            if (!inSettleWindow && st.slot1.hookedModelPtr && (!st.dualMode || st.slot2.hookedModelPtr))
                break
        }

        if (changed) {
            TouchCatchState(st)
            NotifyCatchUiImmediate(st)
        }
    }
}

UpdateCurrentCatchLive(reelGuiAddr := 0) {
    if (!IsMemoryReady())
        return
    st := GetCurrentCatchState()
    try {
        if (st.status != "LIVE")
            OnCatchMinigameStart(false, false)

        now := A_TickCount
        if (reelGuiAddr && (now - st.fishingStartedAt) <= 2500 && (now - st.lastReelTraitScanAt) >= 60) {
            st.lastReelTraitScanAt := now
            if (ScanReelGuiTraits(reelGuiAddr, st.slot1)) {
                TouchCatchState(st)
                NotifyCatchUiImmediate(st)
            }
        }

        ScanWorkspaceActiveHookedFish(st)
        SyncPrimaryCatchMirrors(st)
    }
}

UpdateCurrentCatchBellona(sides) {
    if (!IsMemoryReady() || !IsObject(sides))
        return
    st := GetCurrentCatchState()
    try {
        if (st.status != "LIVE" || !st.dualMode)
            OnCatchMinigameStart(false, true)

        now := A_TickCount
        if ((now - st.fishingStartedAt) <= 2500 && (now - st.lastReelTraitScanAt) >= 60) {
            st.lastReelTraitScanAt := now
            changed := false
            if (sides.left && sides.left.HasOwnProp("reel") && sides.left.reel)
                changed |= ScanReelGuiTraits(sides.left.reel, st.slot1)
            if (sides.right && sides.right.HasOwnProp("reel") && sides.right.reel)
                changed |= ScanReelGuiTraits(sides.right.reel, st.slot2)
            if (changed) {
                TouchCatchState(st)
                NotifyCatchUiImmediate(st)
            }
        }

        ScanWorkspaceActiveHookedFish(st)
        SyncPrimaryCatchMirrors(st)
    }
}

UpdatePassiveCurrentCatch() {
    static lastPassiveAt := 0
    now := A_TickCount
    if ((now - lastPassiveAt) < 100)
        return
    lastPassiveAt := now

    if (!IsMemoryReady())
        return
    try {
        if (IsReelGuiVisible()) {
            ctxs := GetReelContexts()
            if (ctxs.Length >= 2)
                UpdateCurrentCatchBellona({left: ctxs[1], right: ctxs[ctxs.Length]})
            else
                UpdateCurrentCatchLive(GetReelGui())
        } else {
            st := GetCurrentCatchState()
            if (st.status = "LIVE")
                OnCatchMinigameEnd("", true)
            else
                RefreshCatchBaselineThrottled()
        }
    }
}

SelectVerificationSlot(container, parsedFishName) {
    if (!container.dualMode)
        return container.slot1

    lowFish := StrLower(parsedFishName)
    if (!container.slot1.verified && container.slot1.fishNameReliable && StrLower(container.slot1.fishName) = lowFish)
        return container.slot1
    if (!container.slot2.verified && container.slot2.fishNameReliable && StrLower(container.slot2.fishName) = lowFish)
        return container.slot2
    if (!container.slot1.verified)
        return container.slot1
    if (!container.slot2.verified)
        return container.slot2
    return container.slot2
}

ParseCatchAnnouncementText(txt) {
    if (RegExMatch(txt, "i)^You just caught an?\s+(.+?)\s+at\s+([0-9.,]+\s*kg.*?)\s*$", &m)) {
        fullDesc := Trim(m[1])
        weightStr := Trim(RegExReplace(m[2], "!", ""))
    } else if (RegExMatch(txt, "i)^You just caught an?\s+(.+?)(?:\s*!+)?\s*$", &m)) {
        fullDesc := Trim(m[1])
        weightStr := ""
    } else {
        return 0
    }

    traits := []
    sizeTag := ""
    rem := fullDesc
    Loop {
        if (!RegExMatch(rem, "i)^(Possessed|Glitched|Alpha|Shiny|Sparkling|Giant|Big|Small|Tiny)\s+(.+)$", &tm))
            break
        tok := StrTitle(tm[1])
        rem := Trim(tm[2])
        if (tok = "Possessed" || tok = "Glitched" || tok = "Alpha" || tok = "Shiny" || tok = "Sparkling")
            traits.Push(tok)
        else
            sizeTag := tok
    }

    parsedMutation := ""
    parsedFish := rem
    for _, pfx in GetKnownMutationPrefixList() {
        pfxLen := StrLen(pfx)
        if (StrLen(rem) > (pfxLen + 1) && SubStr(StrLower(rem), 1, pfxLen) = StrLower(pfx) && SubStr(rem, pfxLen + 1, 1) = " ") {
            parsedMutation := pfx
            parsedFish := Trim(SubStr(rem, pfxLen + 2))
            break
        }
    }

    return {
        traits: traits,
        sizeTag: sizeTag,
        mutation: parsedMutation,
        fishName: parsedFish,
        weightText: weightStr
    }
}

LearnAndApplyVerifiedCatch(slot, parsed) {
    canLearn := (slot.hookedModelPtr != 0
        && (slot.modelDist <= 18.0 || (slot.modelIsNew && slot.modelDist <= 150.0))
        && (!slot.fishNameReliable || slot.fishName = "" || StrLower(slot.fishName) = StrLower(parsed.fishName)))

    slot.traits := []
    for _, tr in parsed.traits
        AddCatchTrait(slot, tr)
    slot.sizeTag := parsed.sizeTag
    slot.fishName := parsed.fishName
    slot.rarity := LookupFishRarity(parsed.fishName)
    slot.fishNameReliable := true
    slot.finalMutation := parsed.mutation
    slot.mutation := parsed.mutation
    slot.weightText := parsed.weightText
    slot.status := "CAUGHT"
    slot.mutationIsExact := true
    slot.verified := true
    slot.source := "Verified"

    if (canLearn) {
        if (slot.liveMeshKey != "")
            try LearnFishMeshSignature(slot.liveMeshKey, parsed.fishName)
        try LearnMutationSignatureFromCatch(slot, parsed.fishName)
    }
}

PollCatchAnnouncementHudThrottled() {
    st := GetCurrentCatchState()
    now := A_TickCount
    interval := (st.pendingHudCheckUntil > now) ? 80 : 350
    if ((now - st.lastHudPollAt) < interval)
        return false
    st.lastHudPollAt := now
    return PollCatchAnnouncementHud()
}

PollCatchAnnouncementHud(baselineOnly := false) {
    if (!IsMemoryReady())
        return false
    st := GetCurrentCatchState()
    st.lastHudPollAt := A_TickCount
    try {
        playerGui := FindPlayerGui()
        if (!playerGui)
            return false

        annFolder := FindChildPath(playerGui, ["hud", "safezone", "announcements"])
        if (!annFolder)
            return false

        activeCatchPtrs := Map()
        newEvents := []
        for ch in ReadChildren(annFolder) {
            if (ReadInstanceName(ch) != "catch")
                continue
            activeCatchPtrs[ch] := true
            mainLbl := FindChildByName(ch, "Main")
            if (!mainLbl)
                continue
            txt := Trim(ReadGuiText(mainLbl))
            if (txt = "" || txt = "You just caught a Sockeye Salmon at 7.4kg!")
                continue
            if (st.seenCatchHudPtrs.Has(ch) && st.seenCatchHudPtrs[ch] = txt)
                continue
            st.seenCatchHudPtrs[ch] := txt
            if (st.hudBaselineInit && !baselineOnly)
                newEvents.Push(txt)
        }

        stalePtrs := []
        for ptr, _ in st.seenCatchHudPtrs {
            if (!activeCatchPtrs.Has(ptr))
                stalePtrs.Push(ptr)
        }
        for _, ptr in stalePtrs
            st.seenCatchHudPtrs.Delete(ptr)

        st.hudBaselineInit := true
        if (baselineOnly || newEvents.Length = 0)
            return false

        updated := false
        for _, txt in newEvents {
            parsed := ParseCatchAnnouncementText(txt)
            if (!parsed)
                continue

            if (st.status = "LIVE") {
                if (IsObject(st.pendingVerify) && (A_TickCount - st.pendingVerify.endedAt) <= 5000 && (A_TickCount - st.fishingStartedAt) <= 2500) {
                    pvSlot := SelectVerificationSlot(st.pendingVerify, parsed.fishName)
                    LearnAndApplyVerifiedCatch(pvSlot, parsed)
                    if (!st.pendingVerify.dualMode || (st.pendingVerify.slot1.verified && st.pendingVerify.slot2.verified))
                        st.pendingHudCheckUntil := 0
                    continue
                }
                slot := SelectVerificationSlot(st, parsed.fishName)
                LearnAndApplyVerifiedCatch(slot, parsed)
                if (!st.dualMode || (st.slot1.verified && st.slot2.verified)) {
                    if (st.fishingStartedAt > 0)
                        st.lastCatchDurationMs := Max(0, A_TickCount - st.fishingStartedAt)
                    st.status := "CAUGHT"
                    st.cycleBiteDetected := false
                    st.pendingHudCheckUntil := 0
                }
                TouchCatchState(st)
                updated := true
                continue
            }

            slot := SelectVerificationSlot(st, parsed.fishName)
            LearnAndApplyVerifiedCatch(slot, parsed)
            st.status := "CAUGHT"
            st.cycleBiteDetected := false
            TouchCatchState(st)
            updated := true
            if (!st.dualMode || (st.slot1.verified && st.slot2.verified))
                st.pendingHudCheckUntil := 0
        }

        if (updated)
            NotifyCatchUiImmediate(st)
        return updated
    }
    return false
}

FormatCatchSlotLine(slot) {
    parts := []
    if (slot.traits.Length > 0) {
        tStr := ""
        for idx, t in slot.traits
            tStr .= (idx = 1 ? "" : ", ") t
        parts.Push("[" tStr "]")
    }
    if (slot.mutation != "")
        parts.Push("[" slot.mutation "]")

    displayFish := slot.fishName
    if (displayFish = "" && slot.status = "LIVE" && (slot.traits.Length > 0 || slot.mutation != "" || slot.hookedModelPtr))
        displayFish := "Fish"
    if (displayFish != "") {
        if (displayFish != "Fish" && slot.rarity != "")
            parts.Push(displayFish " (" slot.rarity ")")
        else
            parts.Push(displayFish)
    }

    line := ""
    for idx, p in parts
        line .= (idx = 1 ? "" : " ") p
    return (line != "") ? line : "---"
}

BuildSingleCatchMeta(st, slot) {
    dur := GetCurrentCatchDurationText(st)
    if (st.status = "LIVE") {
        initTxt := (slot.initialMutation != "") ? (slot.initialMutation " (" (slot.initialMutationSource != "" ? slot.initialMutationSource : "Exact") ")") : "--"
        return (dur != "" ? "Time: " dur " | " : "") "Initial: " initTxt " | " (slot.source != "" ? slot.source : "Live")
    }
    if (st.status = "CAUGHT") {
        prefixMeta := (dur != "" ? dur " | " : "") (slot.sizeTag != "" ? slot.sizeTag " | " : "") (slot.weightText != "" ? slot.weightText : "Caught")
        if (slot.initialMutation != "" && slot.finalMutation != "" && StrLower(slot.initialMutation) != StrLower(slot.finalMutation))
            return prefixMeta " | " slot.initialMutation " -> " slot.finalMutation
        if (slot.initialMutation = "" && slot.finalMutation != "")
            return prefixMeta " | Final: " slot.finalMutation
        return prefixMeta " | " (slot.verified ? "Verified" : "Live")
    }
    if (st.status = "LOST")
        return (dur != "" ? "Fish escaped (" dur ")" : "Fish escaped")
    return "Waiting for bite..."
}

BuildDualCatchMeta(st) {
    dur := GetCurrentCatchDurationText(st)
    if (st.status = "LIVE") {
        m1 := (st.slot1.initialMutation != "") ? st.slot1.initialMutation : "--"
        m2 := (st.slot2.initialMutation != "") ? st.slot2.initialMutation : "--"
        return (dur != "" ? "Time: " dur " | " : "") "L: " m1 " | R: " m2 " | Live"
    }
    if (st.status = "CAUGHT") {
        w1 := (st.slot1.weightText != "") ? st.slot1.weightText : (st.slot1.verified ? "Caught" : "Pending")
        w2 := (st.slot2.weightText != "") ? st.slot2.weightText : (st.slot2.verified ? "Caught" : "Pending")
        return (dur != "" ? dur " | " : "") "L: " w1 " | R: " w2
    }
    if (st.status = "LOST")
        return (dur != "" ? "Fish escaped (" dur ")" : "Fish escaped")
    return "Bellona Dual | Waiting for bite..."
}

GetCurrentCatchUiSummary() {
    global ROD
    st := GetCurrentCatchState()
    isDual := st.dualMode || (IsSet(ROD) && IsBellonaRodText(ROD))
    elapsedSec := (st.status = "LIVE" && st.fishingStartedAt > 0) ? Floor(Max(0, A_TickCount - st.fishingStartedAt) / 1000) : -1

    if (st.cachedSummaryRev = st.rev && st.cachedSummarySec = elapsedSec && IsObject(st.cachedSummary) && st.cachedSummary.isDual = isDual)
        return st.cachedSummary

    line1Raw := FormatCatchSlotLine(st.slot1)
    line2Raw := FormatCatchSlotLine(st.slot2)

    if (isDual) {
        line := "L: " line1Raw
        line2 := "R: " line2Raw
        meta := BuildDualCatchMeta(st)
        hasData := (line1Raw != "---" || line2Raw != "---")
    } else {
        line := line1Raw
        line2 := ""
        meta := BuildSingleCatchMeta(st, st.slot1)
        hasData := (line1Raw != "---")
    }

    summary := {
        status: st.status,
        isDual: isDual,
        line: line,
        line2: line2,
        meta: meta,
        hasData: hasData,
        durationText: GetCurrentCatchDurationText(st)
    }
    st.cachedSummary := summary
    st.cachedSummaryRev := st.rev
    st.cachedSummarySec := elapsedSec
    return summary
}
