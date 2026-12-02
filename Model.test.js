var assert = require("assert")
var fs = require("fs")
var path = require("path")
var Model = require("./Model.js")

var NOW_MS = 1796240000000 // 2026-12-02

// 1. Markup neutralization regression coverage
;(function testNeutralizeMarkup() {
  var tracker = 'Vault <img src="https://example.invalid/tracker"> &lt;script&gt;alert(1)&lt;/script&gt; <b>Notes</b>'
  var cleaned = Model.neutralizeMarkup(tracker)
  assert.strictEqual(cleaned.indexOf("<"), -1, "angle brackets must be stripped")
  assert.strictEqual(cleaned.indexOf(">"), -1, "closing angle brackets must be stripped")
  assert.strictEqual(cleaned.indexOf("<img"), -1, "img tag must be removed")
  assert.strictEqual(cleaned.indexOf("<script"), -1, "decoded script tag must be removed")
  assert.strictEqual(cleaned, "Vault alert(1) Notes")

  var unclosed = 'Notes <a href="https://evil.invalid" &nbsp; &#x3c;b&#x3e;'
  var cleanedUnclosed = Model.neutralizeMarkup(unclosed)
  assert.strictEqual(cleanedUnclosed.indexOf("<"), -1)
  assert.strictEqual(cleanedUnclosed.indexOf(">"), -1)
  assert.strictEqual(/&[A-Za-z0-9#]+;/.test(cleanedUnclosed), false)

  var longName = new Array(300).join("X")
  var bounded = Model.neutralizeMarkup(longName, 40)
  assert.ok(bounded.length <= 40, "neutralized text must obey maxLength")
})()

// 2. Shared tooltip & sink regression coverage for markup-shaped vault names
;(function testTooltipSinksNeutralizeMarkup() {
  var maliciousVaults = [
    {
      id: "1111222233334444",
      name: '<img src="https://example.invalid/t"><b>Evil Vault</b>',
      path: "/home/alice/Obsidian/<b>Evil Vault</b>",
      open: true
    }
  ]

  var barTip = Model.barTooltipText(
    maliciousVaults,
    function() { return "<b>Obsidian</b>" },
    function() { return '<img src="https://example.invalid/x"> Obsidian · %1 vault (%2 open)' }
  )
  assert.strictEqual(barTip.indexOf("<"), -1, "barTooltipText must neutralize markup")
  assert.strictEqual(barTip.indexOf(">"), -1)

  var folderTip = Model.vaultTooltipText(maliciousVaults[0], "folder", function() {
    return '<a href="https://evil.invalid">Open %1</a>'
  })
  assert.strictEqual(folderTip.indexOf("<"), -1, "folder tooltip must neutralize markup")
  assert.strictEqual(folderTip.indexOf(">"), -1)

  var copyTip = Model.vaultTooltipText(maliciousVaults[0], "copy", function() {
    return "Copy path for %1"
  })
  assert.strictEqual(copyTip.indexOf("<"), -1, "copy tooltip must neutralize vault markup")
  assert.strictEqual(copyTip.indexOf(">"), -1)
})()

// 3. Vault ID, path, and URI validation (injection resistance)
;(function testValidationAndUri() {
  assert.strictEqual(Model.validateVaultId("1111222233334444"), "1111222233334444")
  assert.strictEqual(Model.validateVaultId("../etc/passwd"), "")
  assert.strictEqual(Model.validateVaultId("vault&file=x"), "")
  assert.strictEqual(Model.validateVaultId("$(id)"), "")
  assert.strictEqual(Model.validateVaultId(""), "")

  assert.strictEqual(Model.validateVaultPath("/home/alice/Obsidian/study/"), "/home/alice/Obsidian/study")
  assert.strictEqual(Model.validateVaultPath("relative/path"), "")
  assert.strictEqual(Model.validateVaultPath("/bad\npath"), "")
  assert.strictEqual(Model.validateVaultPath("/bad\u0000path"), "")

  assert.strictEqual(
    Model.vaultOpenUri({ id: "1111222233334444", name: "study" }),
    "obsidian://open?vault=1111222233334444"
  )
  assert.strictEqual(Model.vaultOpenUri({ id: "bad;rm -rf /" }), "")
  assert.strictEqual(Model.vaultOpenUri(null), "")
})()

// 4. Config parsing, sorting, deduplication, bounds, and markup cleaning
;(function testParseObsidianConfig() {
  var raw = JSON.stringify({
    vaults: {
      "1111222233334444": {
        path: "/home/alice/Obsidian/study-notes",
        ts: NOW_MS - 3600000,
        open: true
      },
      "5555666677778888": {
        path: "/home/alice/Obsidian/personal-notes",
        ts: NOW_MS - 600000
      },
      "evil1234": {
        path: '/home/alice/Obsidian/<img src="x">Notes',
        ts: NOW_MS + 999999999999
      },
      "bad..id": {
        path: "/home/alice/Obsidian/ignored",
        ts: NOW_MS
      },
      "dup12345": {
        path: "/home/alice/Obsidian/study-notes/",
        ts: NOW_MS
      },
      "rel12345": {
        path: "not/absolute",
        ts: NOW_MS
      }
    }
  })

  var parsed = Model.parseObsidianConfig(raw, NOW_MS, "/home/alice", "Recent")
  assert.strictEqual(parsed.ok, true)
  assert.strictEqual(parsed.vaults.length, 3)

  // Future timestamp gets clamped to NOW_MS so evil1234 comes first, then personal-notes, then study-notes.
  assert.strictEqual(parsed.vaults[0].id, "evil1234")
  assert.strictEqual(parsed.vaults[0].name, "Notes")
  assert.strictEqual(parsed.vaults[0].ts, NOW_MS)
  assert.strictEqual(parsed.vaults[1].id, "5555666677778888")
  assert.strictEqual(parsed.vaults[1].parentPath, "~/Obsidian")
  assert.strictEqual(parsed.vaults[2].id, "1111222233334444")
  assert.strictEqual(parsed.vaults[2].open, true)

  var byName = Model.sortVaults(parsed.vaults, "Name")
  assert.deepStrictEqual(
    byName.map(function(v) { return v.name }),
    ["Notes", "personal-notes", "study-notes"]
  )

  // Oversized / malformed config rejected safely
  assert.strictEqual(Model.parseObsidianConfig("not json", NOW_MS, "/home/alice", "Recent").ok, false)
  assert.strictEqual(Model.parseObsidianConfig("", NOW_MS, "/home/alice", "Recent").ok, false)
  var huge = new Array(Model.MAX_CONFIG_LENGTH + 10).join(" ")
  assert.strictEqual(Model.parseObsidianConfig(huge, NOW_MS, "/home/alice", "Recent").ok, false)
})()

// 5. Filtering and IPC lookup
;(function testFilterAndLookup() {
  var vaults = [
    { id: "1111", name: "study-notes", displayPath: "~/Obsidian/study-notes" },
    { id: "2222", name: "personal-notes", displayPath: "~/Obsidian/personal-notes" },
    { id: "3333", name: "work-notes", displayPath: "~/Work/work-notes" }
  ]

  assert.strictEqual(Model.filterVaults(vaults, "").length, 3)
  assert.deepStrictEqual(
    Model.filterVaults(vaults, "obs pers").map(function(v) { return v.id }),
    ["2222"]
  )
  assert.deepStrictEqual(
    Model.filterVaults(vaults, "work").map(function(v) { return v.id }),
    ["3333"]
  )

  assert.strictEqual(Model.findVaultByQuery(vaults, "2222").id, "2222")
  assert.strictEqual(Model.findVaultByQuery(vaults, "STUDY-NOTES").id, "1111")
  assert.strictEqual(Model.findVaultByQuery(vaults, "pers").id, "2222")
  assert.strictEqual(Model.findVaultByQuery(vaults, "nonexistent"), null)
})()

// 6. Config path resolution (native, XDG, Flatpak, custom)
;(function testResolveConfigPaths() {
  assert.deepStrictEqual(
    Model.resolveConfigPaths("", "", "/home/alice"),
    [
      "/home/alice/.config/obsidian/obsidian.json",
      "/home/alice/.var/app/md.obsidian.Obsidian/config/obsidian/obsidian.json"
    ]
  )
  assert.deepStrictEqual(
    Model.resolveConfigPaths("~/custom/obsidian.json", "", "/home/alice"),
    ["/home/alice/custom/obsidian.json"]
  )
})()

// 7. Relative time formatting
;(function testRelativeTime() {
  assert.strictEqual(Model.relativeTime(NOW_MS - 15000, NOW_MS), "just now")
  assert.strictEqual(Model.relativeTime(NOW_MS - 5 * 60000, NOW_MS), "5m ago")
  assert.strictEqual(Model.relativeTime(NOW_MS - 3 * 3600000, NOW_MS), "3h ago")
  assert.strictEqual(Model.relativeTime(NOW_MS - 4 * 86400000, NOW_MS), "4d ago")
  assert.strictEqual(Model.relativeTime(0, NOW_MS), "")
})()

// 8. Add-vault path resolution, validation, default parent inference, and result parsing
;(function testAddVaultHelpers() {
  var existingVaults = [
    { id: "1111222233334444", name: "study-notes", path: "/home/alice/Obsidian/study-notes" },
    { id: "5555666677778888", name: "personal-notes", path: "/home/alice/Obsidian/personal-notes" }
  ]

  assert.strictEqual(
    Model.inferDefaultVaultParent(existingVaults, "", "/home/alice"),
    "~/Obsidian"
  )
  assert.strictEqual(
    Model.inferDefaultVaultParent([], "", "/home/alice"),
    "~/Obsidian"
  )
  assert.strictEqual(
    Model.inferDefaultVaultParent(existingVaults, "/home/alice/Notes", "/home/alice"),
    "~/Notes"
  )

  var created = Model.resolveNewVaultTarget("create", "research", "~/Obsidian", "", existingVaults, "/home/alice")
  assert.strictEqual(created.ok, true)
  assert.strictEqual(created.path, "/home/alice/Obsidian/research")
  assert.strictEqual(created.displayPath, "~/Obsidian/research")
  assert.strictEqual(created.name, "research")

  // Full path pasted directly into name field works seamlessly
  var pasted = Model.resolveNewVaultTarget("create", "~/Documents/wiki", "~/Obsidian", "", existingVaults, "/home/alice")
  assert.strictEqual(pasted.ok, true)
  assert.strictEqual(pasted.path, "/home/alice/Documents/wiki")
  assert.strictEqual(pasted.name, "wiki")

  // Existing mode
  var existingTarget = Model.resolveNewVaultTarget("existing", "", "", "/home/alice/Notes/archive/", existingVaults, "/home/alice")
  assert.strictEqual(existingTarget.ok, true)
  assert.strictEqual(existingTarget.path, "/home/alice/Notes/archive")
  assert.strictEqual(existingTarget.name, "archive")

  // Reject duplicates, slashes, traversal, root, and $HOME
  assert.strictEqual(
    Model.resolveNewVaultTarget("create", "personal-notes", "~/Obsidian", "", existingVaults, "/home/alice").code,
    "already_exists"
  )
  assert.strictEqual(
    Model.resolveNewVaultTarget("create", "bad/name", "~/Obsidian", "", existingVaults, "/home/alice").code,
    "invalid_name"
  )
  assert.strictEqual(
    Model.resolveNewVaultTarget("create", "..", "~/Obsidian", "", existingVaults, "/home/alice").code,
    "invalid_name"
  )
  assert.strictEqual(
    Model.resolveNewVaultTarget("create", "ok", "~/Obsidian/../etc", "", existingVaults, "/home/alice").code,
    "invalid_parent"
  )
  assert.strictEqual(
    Model.resolveNewVaultTarget("existing", "", "", "/home/alice", existingVaults, "/home/alice").code,
    "invalid_path"
  )
  assert.strictEqual(
    Model.resolveNewVaultTarget("existing", "", "", "/", existingVaults, "/home/alice").code,
    "invalid_path"
  )

  // Markup-shaped name preview must be neutralized (and closing tags with '/' rejected as invalid_name)
  assert.strictEqual(
    Model.resolveNewVaultTarget("create", "<b>study</b>", "~/Obsidian", "", existingVaults, "/home/alice").code,
    "invalid_name"
  )
  var markupTarget = Model.resolveNewVaultTarget("create", '<img src="x">study', "~/Obsidian", "", existingVaults, "/home/alice")
  assert.strictEqual(markupTarget.ok, true)
  assert.strictEqual(markupTarget.name, "study")
  assert.strictEqual(markupTarget.name.indexOf("<"), -1)
  assert.strictEqual(markupTarget.displayPath.indexOf("<"), -1)

  // fileUrlToPath
  assert.strictEqual(
    Model.fileUrlToPath("file:///home/alice/.config/omarchy/plugins/io.github.not-narleeek.obsidian-vaults/add-vault.py"),
    "/home/alice/.config/omarchy/plugins/io.github.not-narleeek.obsidian-vaults/add-vault.py"
  )
  assert.strictEqual(
    Model.fileUrlToPath("file:///tmp/my%20dir/add-vault.py"),
    "/tmp/my dir/add-vault.py"
  )

  // parseAddVaultResult
  var okRes = Model.parseAddVaultResult('{"ok":true,"id":"0123456789abcdef","path":"/home/alice/Obsidian/study","name":"<b>study</b>","createdDir":true}\n')
  assert.strictEqual(okRes.ok, true)
  assert.strictEqual(okRes.id, "0123456789abcdef")
  assert.strictEqual(okRes.name, "study")
  assert.strictEqual(okRes.createdDir, true)

  var runRes = Model.parseAddVaultResult('{"ok":false,"code":"obsidian_running","path":"/home/alice/Obsidian/study","createdDir":true}')
  assert.strictEqual(runRes.ok, false)
  assert.strictEqual(runRes.code, "obsidian_running")
  assert.strictEqual(runRes.path, "/home/alice/Obsidian/study")

  assert.strictEqual(Model.parseAddVaultResult("corrupt").ok, false)
  assert.strictEqual(Model.parseAddVaultResult('{"ok":true,"id":"bad;id","path":"/tmp/x"}').ok, false)
})()

// 9. QML static check: PlainText.qml enforces Text.PlainText and Panel.qml uses no raw Text{}
;(function testQmlPlainTextSinkSafety() {
  var plainQml = fs.readFileSync(path.join(__dirname, "PlainText.qml"), "utf8")
  assert.ok(/textFormat\s*:\s*Text\.PlainText/.test(plainQml), "PlainText.qml must set textFormat: Text.PlainText")

  var panelQml = fs.readFileSync(path.join(__dirname, "Panel.qml"), "utf8")
  assert.strictEqual(/\bText\s*\{/.test(panelQml), false, "Panel.qml must use PlainText instead of raw Text {}")
})()

console.log("All Model.test.js checks passed.")
