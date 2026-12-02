var MAX_CONFIG_LENGTH = 262144
var MAX_VAULTS = 200
var MAX_NAME_LENGTH = 80
var MAX_PATH_LENGTH = 512
var MAX_ID_LENGTH = 64
var MAX_QUERY_LENGTH = 120
var MIN_TIMESTAMP_MS = 1546300800000 // 2019-01-01T00:00:00Z
var MAX_FUTURE_SKEW_MS = 86400000    // 24 hours
var OBSIDIAN_CHOOSER_URI = "obsidian://choose-vault"

function formatter(fmt) {
  return typeof fmt === "function"
    ? fmt
    : function(v, d) { return d === undefined ? String(v) : Number(v).toFixed(d) }
}

function translate(t, key, fallback) {
  if (typeof t === "function") return String(t(key, fallback))
  return fallback !== undefined ? String(fallback) : String(key)
}

function translatePlural(tn, key, count, fallback) {
  if (typeof tn === "function") return String(tn(key, count, fallback))
  return fallback !== undefined ? String(fallback) : String(key)
}

// Neutralize untrusted text so Qt's AutoText rich-text detector can never
// interpret markup-shaped input (<img ...>, <script>, <a href=...>, &entity;)
// even when forwarded to a shared tooltip or header component.
function neutralizeMarkup(raw, maxLength) {
  var limit = typeof maxLength === "number" && maxLength > 0 ? maxLength : MAX_NAME_LENGTH
  var s = String(raw === undefined || raw === null ? "" : raw)
  if (s === "") return ""

  if (s.length > limit * 4) s = s.slice(0, limit * 4)

  s = s
    .replace(/&quot;/gi, "\"")
    .replace(/&#x27;|&#39;|&apos;/gi, "'")
    .replace(/&lt;/gi, "<")
    .replace(/&gt;/gi, ">")
    .replace(/&amp;/gi, "&")

  s = s.replace(/<[^>]*>/g, " ")
  s = s.replace(/[<>]/g, "")
  s = s.replace(/&[A-Za-z0-9#]{1,16};/g, "")

  s = s.replace(/[\u0000-\u001F\u007F-\u009F\u2028\u2029]/g, " ")
  s = s.replace(/\s+/g, " ").replace(/^\s+|\s+$/g, "")

  if (s.length > limit) {
    s = s.slice(0, Math.max(1, limit - 1)).replace(/\s+$/g, "") + "…"
  }
  return s
}

function validateVaultId(rawId) {
  var s = String(rawId === undefined || rawId === null ? "" : rawId).replace(/^\s+|\s+$/g, "")
  if (s === "" || s.length > MAX_ID_LENGTH) return ""
  if (!/^[A-Za-z0-9_-]+$/.test(s)) return ""
  return s
}

function validateVaultPath(rawPath) {
  var s = String(rawPath === undefined || rawPath === null ? "" : rawPath).replace(/^\s+|\s+$/g, "")
  if (s === "" || s.length > MAX_PATH_LENGTH) return ""
  if (/[\u0000-\u001F\u007F]/.test(s)) return ""
  if (s.charAt(0) !== "/") return ""
  // Collapse redundant trailing slashes while keeping root "/" intact.
  if (s.length > 1) s = s.replace(/\/+$/, "")
  return s || "/"
}

function validateTimestampMs(rawTs, nowMs) {
  if (rawTs === undefined || rawTs === null || rawTs === "") return 0
  var n = Number(rawTs)
  if (!isFinite(n) || n < MIN_TIMESTAMP_MS) return 0
  var now = nowMs === undefined || nowMs === null ? Date.now() : Number(nowMs)
  if (!isFinite(now) || now < MIN_TIMESTAMP_MS) now = Date.now()
  var clamped = Math.floor(n)
  if (clamped > now + MAX_FUTURE_SKEW_MS) return Math.floor(now)
  return clamped
}

function normalizeSortBy(rawSort) {
  var s = String(rawSort === undefined || rawSort === null ? "" : rawSort).toLowerCase().replace(/^\s+|\s+$/g, "")
  return s === "name" ? "name" : "recent"
}

function expandHome(rawPath, homeDir) {
  var p = String(rawPath === undefined || rawPath === null ? "" : rawPath).replace(/^\s+|\s+$/g, "")
  if (p === "") return ""
  var home = String(homeDir || "").replace(/\/+$/, "")
  if (home !== "") {
    if (p === "~") return home
    if (p.indexOf("~/") === 0) return home + p.slice(1)
  }
  return p
}

function resolveConfigPaths(customPath, xdgConfigHome, homeDir) {
  var candidates = []
  function pushUnique(raw) {
    var expanded = expandHome(raw, homeDir)
    var valid = validateVaultPath(expanded)
    if (valid !== "" && candidates.indexOf(valid) === -1) candidates.push(valid)
  }

  if (customPath !== undefined && customPath !== null && String(customPath).replace(/^\s+|\s+$/g, "") !== "") {
    pushUnique(customPath)
    if (candidates.length > 0) return candidates
  }

  var xdg = validateVaultPath(expandHome(xdgConfigHome, homeDir))
  var home = validateVaultPath(homeDir)
  if (xdg !== "") pushUnique(xdg + "/obsidian/obsidian.json")
  if (home !== "") {
    pushUnique(home + "/.config/obsidian/obsidian.json")
    pushUnique(home + "/.var/app/md.obsidian.Obsidian/config/obsidian/obsidian.json")
  }
  return candidates
}

function shortenHomePath(absPath, homeDir) {
  var valid = validateVaultPath(absPath)
  if (valid === "") return ""
  var home = validateVaultPath(homeDir)
  if (home !== "" && home !== "/") {
    if (valid === home) return "~"
    if (valid.indexOf(home + "/") === 0) return "~" + valid.slice(home.length)
  }
  return valid
}

function vaultDisplayName(absPath) {
  var valid = validateVaultPath(absPath)
  if (valid === "" || valid === "/") return ""
  var slash = valid.lastIndexOf("/")
  var base = slash >= 0 ? valid.slice(slash + 1) : valid
  return neutralizeMarkup(base, MAX_NAME_LENGTH)
}

function vaultParentPath(absPath, homeDir) {
  var valid = validateVaultPath(absPath)
  if (valid === "" || valid === "/") return ""
  var slash = valid.lastIndexOf("/")
  var parent = slash > 0 ? valid.slice(0, slash) : "/"
  return neutralizeMarkup(shortenHomePath(parent, homeDir), MAX_PATH_LENGTH)
}

function sortVaults(vaults, sortBy) {
  var list = Array.isArray(vaults) ? vaults.slice() : []
  var mode = normalizeSortBy(sortBy)
  list.sort(function(a, b) {
    if (mode === "name") {
      var na = String(a.name || "").toLowerCase()
      var nb = String(b.name || "").toLowerCase()
      if (na !== nb) return na < nb ? -1 : 1
      return String(a.path || "") < String(b.path || "") ? -1 : 1
    }
    var ta = Number(a.ts || 0)
    var tb = Number(b.ts || 0)
    if (tb !== ta) return tb - ta
    if (a.open !== b.open) return a.open ? -1 : 1
    var ra = String(a.name || "").toLowerCase()
    var rb = String(b.name || "").toLowerCase()
    if (ra !== rb) return ra < rb ? -1 : 1
    return String(a.id || "") < String(b.id || "") ? -1 : 1
  })
  return list
}

function parseObsidianConfig(rawJson, nowMs, homeDir, sortBy) {
  if (typeof rawJson !== "string") return { ok: false, vaults: [] }
  if (rawJson.length === 0 || rawJson.length > MAX_CONFIG_LENGTH) {
    return { ok: false, vaults: [] }
  }

  var parsed
  try {
    parsed = JSON.parse(rawJson)
  } catch (e) {
    return { ok: false, vaults: [] }
  }

  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    return { ok: false, vaults: [] }
  }

  var rawVaults = parsed.vaults
  if (rawVaults === undefined) {
    return { ok: true, vaults: [] }
  }
  if (!rawVaults || typeof rawVaults !== "object" || Array.isArray(rawVaults)) {
    return { ok: false, vaults: [] }
  }

  var keys = Object.keys(rawVaults)
  var out = []
  var seenPaths = {}

  for (var i = 0; i < keys.length && out.length < MAX_VAULTS; i++) {
    var id = validateVaultId(keys[i])
    if (id === "") continue
    var entry = rawVaults[keys[i]]
    if (!entry || typeof entry !== "object" || Array.isArray(entry)) continue

    var absPath = validateVaultPath(entry.path)
    if (absPath === "" || seenPaths[absPath]) continue
    seenPaths[absPath] = true

    var name = vaultDisplayName(absPath) || id
    var displayPath = neutralizeMarkup(shortenHomePath(absPath, homeDir), MAX_PATH_LENGTH)
    var parentPath = vaultParentPath(absPath, homeDir)
    var ts = validateTimestampMs(entry.ts, nowMs)

    out.push({
      id: id,
      name: name,
      path: absPath,
      displayPath: displayPath,
      parentPath: parentPath,
      ts: ts,
      open: entry.open === true
    })
  }

  return {
    ok: true,
    vaults: sortVaults(out, sortBy)
  }
}

function filterVaults(vaults, rawQuery) {
  var list = Array.isArray(vaults) ? vaults : []
  var cleaned = String(rawQuery === undefined || rawQuery === null ? "" : rawQuery)
    .slice(0, MAX_QUERY_LENGTH)
    .replace(/^\s+|\s+$/g, "")
    .toLowerCase()

  if (cleaned === "") return list.slice()

  var tokens = cleaned.split(/\s+/).filter(function(tok) { return tok.length > 0 })
  if (tokens.length === 0) return list.slice()

  var scored = []
  for (var i = 0; i < list.length; i++) {
    var v = list[i]
    var nameLower = String(v.name || "").toLowerCase()
    var pathLower = String(v.displayPath || v.path || "").toLowerCase()
    var haystack = nameLower + " " + pathLower

    var matched = true
    for (var j = 0; j < tokens.length; j++) {
      if (haystack.indexOf(tokens[j]) === -1) {
        matched = false
        break
      }
    }
    if (!matched) continue

    var rank = 3
    if (nameLower === cleaned) rank = 0
    else if (nameLower.indexOf(cleaned) === 0) rank = 1
    else if (nameLower.indexOf(cleaned) !== -1) rank = 2

    scored.push({ vault: v, rank: rank, index: i })
  }

  scored.sort(function(a, b) {
    if (a.rank !== b.rank) return a.rank - b.rank
    return a.index - b.index
  })

  return scored.map(function(item) { return item.vault })
}

function vaultOpenUri(vault) {
  if (!vault || typeof vault !== "object") return ""
  var id = validateVaultId(vault.id)
  if (id === "") return ""
  return "obsidian://open?vault=" + encodeURIComponent(id)
}

function findVaultByQuery(vaults, rawQuery) {
  var list = Array.isArray(vaults) ? vaults : []
  var query = String(rawQuery === undefined || rawQuery === null ? "" : rawQuery)
    .slice(0, MAX_QUERY_LENGTH)
    .replace(/^\s+|\s+$/g, "")
  if (query === "" || list.length === 0) return null

  var lower = query.toLowerCase()
  for (var i = 0; i < list.length; i++) {
    if (list[i].id === query) return list[i]
  }
  for (var j = 0; j < list.length; j++) {
    if (String(list[j].name || "").toLowerCase() === lower) return list[j]
  }
  var filtered = filterVaults(list, query)
  return filtered.length > 0 ? filtered[0] : null
}

function relativeTime(tsMs, nowMs, t, tn, formatNumber, formatDate) {
  var validTs = validateTimestampMs(tsMs, nowMs)
  if (validTs <= 0) return ""

  var now = nowMs === undefined || nowMs === null ? Date.now() : Number(nowMs)
  var diffSec = Math.max(0, Math.floor((now - validTs) / 1000))
  var fmt = formatter(formatNumber)

  if (diffSec < 60) {
    return neutralizeMarkup(translate(t, "time.justNow", "just now"), 32)
  }
  var mins = Math.floor(diffSec / 60)
  if (mins < 60) {
    return neutralizeMarkup(
      translatePlural(tn, "time.minutesAgo", mins, "%1m ago").replace("%1", fmt(mins)),
      32
    )
  }
  var hours = Math.floor(mins / 60)
  if (hours < 24) {
    return neutralizeMarkup(
      translatePlural(tn, "time.hoursAgo", hours, "%1h ago").replace("%1", fmt(hours)),
      32
    )
  }
  var days = Math.floor(hours / 24)
  if (days < 30) {
    return neutralizeMarkup(
      translatePlural(tn, "time.daysAgo", days, "%1d ago").replace("%1", fmt(days)),
      32
    )
  }
  if (typeof formatDate === "function") {
    return neutralizeMarkup(formatDate(validTs), 48)
  }
  return neutralizeMarkup(
    translatePlural(tn, "time.daysAgo", days, "%1d ago").replace("%1", fmt(days)),
    32
  )
}

function openVaultCount(vaults) {
  if (!Array.isArray(vaults)) return 0
  var count = 0
  for (var i = 0; i < vaults.length; i++) {
    if (vaults[i] && vaults[i].open === true) count++
  }
  return count
}

function barTooltipText(vaults, t, tn, formatNumber) {
  var list = Array.isArray(vaults) ? vaults : []
  if (list.length === 0) {
    return neutralizeMarkup(translate(t, "bar.tooltipEmpty", "Obsidian · No vaults found"), 140)
  }
  var fmt = formatter(formatNumber)
  var openCount = openVaultCount(list)
  if (openCount > 0) {
    var tplOpen = translatePlural(tn, "bar.tooltipWithOpen", list.length, "Obsidian · %1 vaults (%2 open)")
    return neutralizeMarkup(
      tplOpen.replace("%1", fmt(list.length)).replace("%2", fmt(openCount)),
      140
    )
  }
  var tplCount = translatePlural(tn, "bar.tooltipCount", list.length, "Obsidian · %1 vaults")
  return neutralizeMarkup(tplCount.replace("%1", fmt(list.length)), 140)
}

function vaultTooltipText(vault, kind, t) {
  var safeName = vault ? neutralizeMarkup(vault.name, MAX_NAME_LENGTH) : ""
  if (kind === "folder") {
    return neutralizeMarkup(
      translate(t, "vault.openFolder", "Open folder for %1 (F)").replace("%1", safeName),
      140
    )
  }
  if (kind === "copy") {
    return neutralizeMarkup(
      translate(t, "vault.copyPath", "Copy path for %1 (C)").replace("%1", safeName),
      140
    )
  }
  return neutralizeMarkup(
    translate(t, "vault.openInObsidian", "Open %1 in Obsidian").replace("%1", safeName),
    140
  )
}

function fileUrlToPath(rawUrl) {
  var s = String(rawUrl === undefined || rawUrl === null ? "" : rawUrl)
  if (s.indexOf("file://") === 0) {
    s = s.slice(7)
    try {
      s = decodeURIComponent(s)
    } catch (e) {}
  }
  return validateVaultPath(s)
}

function hasPathTraversal(rawPath) {
  var s = String(rawPath === undefined || rawPath === null ? "" : rawPath)
  var parts = s.split("/")
  for (var i = 0; i < parts.length; i++) {
    if (parts[i] === "." || parts[i] === "..") return true
  }
  return false
}

function validateSafeAbsDirPath(rawPath, homeDir) {
  var expanded = expandHome(rawPath, homeDir)
  if (hasPathTraversal(expanded)) return ""
  return validateVaultPath(expanded)
}

function validateNewVaultName(rawName) {
  var s = String(rawName === undefined || rawName === null ? "" : rawName)
    .replace(/^\s+|\s+$/g, "")
  if (s === "" || s.length > MAX_NAME_LENGTH) return ""
  if (/[\u0000-\u001F\u007F]/.test(s)) return ""
  if (s.indexOf("/") !== -1 || s.indexOf("\\") !== -1) return ""
  if (s === "." || s === "..") return ""
  return s
}

function inferDefaultVaultParent(vaults, customDefaultDir, homeDir) {
  var custom = validateSafeAbsDirPath(customDefaultDir, homeDir)
  if (custom !== "") return shortenHomePath(custom, homeDir)

  var list = Array.isArray(vaults) ? vaults : []
  var counts = {}
  var bestDir = ""
  var bestCount = 0

  for (var i = 0; i < list.length; i++) {
    var vp = validateVaultPath(list[i] && list[i].path)
    if (vp === "" || vp === "/") continue
    var slash = vp.lastIndexOf("/")
    var parent = slash > 0 ? vp.slice(0, slash) : "/"
    if (parent === "/") continue
    counts[parent] = (counts[parent] || 0) + 1
    if (counts[parent] > bestCount) {
      bestCount = counts[parent]
      bestDir = parent
    }
  }

  if (bestDir !== "") return shortenHomePath(bestDir, homeDir)
  var home = validateVaultPath(homeDir)
  if (home !== "" && home !== "/") return "~/Obsidian"
  return ""
}

function resolveNewVaultTarget(mode, rawName, rawParent, rawExisting, vaults, homeDir) {
  var effectiveMode = mode === "existing" ? "existing" : "create"
  var home = validateVaultPath(homeDir)
  var targetPath = ""

  if (effectiveMode === "existing") {
    var existingRaw = String(rawExisting === undefined || rawExisting === null ? "" : rawExisting)
      .replace(/^\s+|\s+$/g, "")
    if (existingRaw === "") return { ok: false, code: "empty", path: "", displayPath: "", name: "" }
    targetPath = validateSafeAbsDirPath(existingRaw, home)
    if (targetPath === "") return { ok: false, code: "invalid_path", path: "", displayPath: "", name: "" }
  } else {
    var nameRaw = String(rawName === undefined || rawName === null ? "" : rawName)
      .replace(/^\s+|\s+$/g, "")
    if (nameRaw === "") return { ok: false, code: "empty", path: "", displayPath: "", name: "" }

    if (nameRaw.charAt(0) === "/" || nameRaw.indexOf("~/") === 0) {
      targetPath = validateSafeAbsDirPath(nameRaw, home)
      if (targetPath === "") return { ok: false, code: "invalid_path", path: "", displayPath: "", name: "" }
    } else {
      var validName = validateNewVaultName(nameRaw)
      if (validName === "") return { ok: false, code: "invalid_name", path: "", displayPath: "", name: "" }
      var validParent = validateSafeAbsDirPath(rawParent, home)
      if (validParent === "") return { ok: false, code: "invalid_parent", path: "", displayPath: "", name: "" }
      var joined = (validParent === "/" ? "" : validParent) + "/" + validName
      targetPath = validateVaultPath(joined)
      if (targetPath === "") return { ok: false, code: "invalid_path", path: "", displayPath: "", name: "" }
    }
  }

  if (targetPath === "/" || (home !== "" && targetPath === home)) {
    return { ok: false, code: "invalid_path", path: "", displayPath: "", name: "" }
  }

  var list = Array.isArray(vaults) ? vaults : []
  for (var i = 0; i < list.length; i++) {
    if (validateVaultPath(list[i] && list[i].path) === targetPath) {
      return {
        ok: false,
        code: "already_exists",
        path: targetPath,
        displayPath: neutralizeMarkup(shortenHomePath(targetPath, home), MAX_PATH_LENGTH),
        name: vaultDisplayName(targetPath)
      }
    }
  }

  return {
    ok: true,
    code: "",
    path: targetPath,
    displayPath: neutralizeMarkup(shortenHomePath(targetPath, home), MAX_PATH_LENGTH),
    name: vaultDisplayName(targetPath)
  }
}

function parseAddVaultResult(rawOutput) {
  var s = String(rawOutput === undefined || rawOutput === null ? "" : rawOutput).trim()
  if (s === "" || s.length > 8192) return { ok: false, code: "unknown" }
  var lines = s.split("\n")
  var lastLine = lines[lines.length - 1].trim()
  var parsed
  try {
    parsed = JSON.parse(lastLine)
  } catch (e) {
    return { ok: false, code: "unknown" }
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    return { ok: false, code: "unknown" }
  }
  if (parsed.ok === true) {
    var id = validateVaultId(parsed.id)
    var p = validateVaultPath(parsed.path)
    if (id === "" || p === "") return { ok: false, code: "unknown" }
    return {
      ok: true,
      code: "",
      id: id,
      path: p,
      name: neutralizeMarkup(parsed.name || vaultDisplayName(p), MAX_NAME_LENGTH),
      createdDir: parsed.createdDir === true
    }
  }
  return {
    ok: false,
    code: neutralizeMarkup(parsed.code || "unknown", 48) || "unknown",
    path: validateVaultPath(parsed.path),
    createdDir: parsed.createdDir === true
  }
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    MAX_CONFIG_LENGTH: MAX_CONFIG_LENGTH,
    MAX_VAULTS: MAX_VAULTS,
    MAX_NAME_LENGTH: MAX_NAME_LENGTH,
    MAX_PATH_LENGTH: MAX_PATH_LENGTH,
    MAX_ID_LENGTH: MAX_ID_LENGTH,
    MAX_QUERY_LENGTH: MAX_QUERY_LENGTH,
    MIN_TIMESTAMP_MS: MIN_TIMESTAMP_MS,
    MAX_FUTURE_SKEW_MS: MAX_FUTURE_SKEW_MS,
    OBSIDIAN_CHOOSER_URI: OBSIDIAN_CHOOSER_URI,
    neutralizeMarkup: neutralizeMarkup,
    validateVaultId: validateVaultId,
    validateVaultPath: validateVaultPath,
    validateTimestampMs: validateTimestampMs,
    normalizeSortBy: normalizeSortBy,
    expandHome: expandHome,
    resolveConfigPaths: resolveConfigPaths,
    shortenHomePath: shortenHomePath,
    vaultDisplayName: vaultDisplayName,
    vaultParentPath: vaultParentPath,
    sortVaults: sortVaults,
    parseObsidianConfig: parseObsidianConfig,
    filterVaults: filterVaults,
    vaultOpenUri: vaultOpenUri,
    findVaultByQuery: findVaultByQuery,
    relativeTime: relativeTime,
    openVaultCount: openVaultCount,
    barTooltipText: barTooltipText,
    vaultTooltipText: vaultTooltipText,
    fileUrlToPath: fileUrlToPath,
    hasPathTraversal: hasPathTraversal,
    validateSafeAbsDirPath: validateSafeAbsDirPath,
    validateNewVaultName: validateNewVaultName,
    inferDefaultVaultParent: inferDefaultVaultParent,
    resolveNewVaultTarget: resolveNewVaultTarget,
    parseAddVaultResult: parseAddVaultResult
  }
}
