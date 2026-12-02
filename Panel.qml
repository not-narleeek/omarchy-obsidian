import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "io.github.not-narleeek.obsidian-vaults"
  ipcTarget: "io.github.not-narleeek.obsidian-vaults"
  manageIpc: false

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  readonly property string home: Quickshell.env("HOME")
  readonly property string xdgConfigHome: Quickshell.env("XDG_CONFIG_HOME")

  readonly property Item panelFlick: panel.loadedContent ? panel.loadedContent.panelFlick : null
  readonly property Item vaultColumn: panel.loadedContent ? panel.loadedContent.vaultColumn : null
  readonly property Item searchInput: panel.loadedContent ? panel.loadedContent.searchInput : null
  readonly property Item addNameInput: panel.loadedContent ? panel.loadedContent.addNameInput : null
  readonly property Item addParentInput: panel.loadedContent ? panel.loadedContent.addParentInput : null
  readonly property Item addExistingInput: panel.loadedContent ? panel.loadedContent.addExistingInput : null
  readonly property string addVaultScriptPath: Model.fileUrlToPath(Qt.resolvedUrl("add-vault.py"))
  property var vaults: []
  property var missingPaths: ({})
  property bool configLoaded: false
  property bool configError: false
  property double nowMs: Date.now()

  property string filterText: ""
  property bool searchOpen: false
  property bool addFormOpen: false
  property string addMode: "create"
  property string addNameText: ""
  property string addParentText: ""
  property string addExistingText: ""
  property bool addBusy: false
  property bool pickingFolder: false
  property bool preserveAddFormOnOpen: false
  property string addErrorCode: ""
  property string addRunningVaultPath: ""
  property bool addRunningCreatedDir: false
  property int vaultIndex: 0
  property bool cursorActive: false
  property string statusMessage: ""
  // Optimistic local override for sortBy so toggling responds instantly and
  // persists to shell.json when hosted in the bar.
  property var sortByOverride: null
  readonly property string effectiveSortBy: sortByOverride !== null
    ? Model.normalizeSortBy(sortByOverride)
    : Model.normalizeSortBy(setting("sortBy", "Recent"))
  readonly property bool showPath: setting("showPath", true) !== false
  readonly property bool closeOnLaunch: setting("closeOnLaunch", true) !== false
  readonly property string customConfigPath: String(setting("configPath", "") || "")
  readonly property string customDefaultVaultDir: String(setting("defaultVaultDir", "") || "")
  readonly property string inferredDefaultParent: Model.inferDefaultVaultParent(
    root.vaults,
    root.customDefaultVaultDir,
    root.home
  )
  readonly property var resolvedAddTarget: Model.resolveNewVaultTarget(
    root.addMode,
    root.addNameText,
    root.addParentText,
    root.addExistingText,
    root.vaults,
    root.home
  )
  readonly property bool addCanSubmit: root.resolvedAddTarget.ok && !root.addBusy
  readonly property string addValidationError: {
    if (root.addErrorCode !== "" && root.addErrorCode !== "obsidian_running") {
      return root.addErrorText(root.addErrorCode)
    }
    if (!root.resolvedAddTarget.ok && root.resolvedAddTarget.code !== "empty") {
      return root.addErrorText(root.resolvedAddTarget.code)
    }
    return ""
  }
  readonly property var configCandidates: Model.resolveConfigPaths(
    root.customConfigPath,
    root.xdgConfigHome,
    root.home
  )
  property int configCandidateIndex: 0
  readonly property string activeConfigPath: configCandidates.length > 0
    ? configCandidates[Math.min(configCandidateIndex, configCandidates.length - 1)]
    : ""

  readonly property var sortedVaults: Model.sortVaults(root.vaults, root.effectiveSortBy)
  readonly property var filteredVaults: Model.filterVaults(root.sortedVaults, root.filterText)
  readonly property bool showSearchBar: !root.addFormOpen && (root.vaults.length > 4 || root.searchOpen || root.filterText !== "")

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color accent: Commons.Color.accent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property int openCount: Model.openVaultCount(root.vaults)

  readonly property string heroDetailText: root.vaults.length > 0
    ? Model.neutralizeMarkup(
        strings.tn("panel.vaultCount", root.vaults.length).arg(Commons.I18n.formatNumber(root.vaults.length)),
        48
      )
    : ""

  readonly property string heroMetaText: {
    if (root.statusMessage !== "") return Model.neutralizeMarkup(root.statusMessage, 120)
    var parts = []
    if (root.openCount > 0) {
      parts.push(strings.tn("panel.openCount", root.openCount).arg(Commons.I18n.formatNumber(root.openCount)))
    }
    parts.push(root.effectiveSortBy === "name" ? strings.t("panel.sortName") : strings.t("panel.sortRecent"))
    return Model.neutralizeMarkup(parts.join(" · "), 120)
  }

  readonly property string sortToggleTooltip: Model.neutralizeMarkup(
    root.effectiveSortBy === "name"
      ? strings.t("panel.toggleSortToRecent")
      : strings.t("panel.toggleSortToName"),
    120
  )

  onSettingsChanged: {
    if (settings && settings.sortBy !== undefined && sortByOverride !== null) {
      if (Model.normalizeSortBy(settings.sortBy) === Model.normalizeSortBy(sortByOverride)) {
        sortByOverride = null
      }
    }
  }

  onCustomConfigPathChanged: {
    configCandidateIndex = 0
  }

  onFilteredVaultsChanged: ensureCursor()
  onVaultIndexChanged: scrollCursorIntoView()

  function flashStatus(message) {
    root.statusMessage = Model.neutralizeMarkup(message, 120)
    statusClearTimer.restart()
  }

  function formatVaultDate(tsMs) {
    var locale = Qt.locale(Commons.I18n.formatLocale)
    return locale.toString(new Date(tsMs), Locale.NarrowFormat)
  }

  function isVaultMissing(vault) {
    return !!vault && root.missingPaths[vault.path] === true
  }

  function toggleSort() {
    var nextLabel = root.effectiveSortBy === "name" ? "Recent" : "Name"
    root.sortByOverride = nextLabel
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
      var entry = { id: root.moduleName }
      if (root.settings && typeof root.settings === "object") {
        for (var key in root.settings) {
          if (key !== "id") entry[key] = root.settings[key]
        }
      }
      entry.sortBy = nextLabel
      root.bar.shell.updateEntryInline(root.moduleName, entry)
    }
  }

  function refresh() {
    root.nowMs = Date.now()
    if (root.configCandidateIndex !== 0) {
      root.configCandidateIndex = 0
    } else if (root.activeConfigPath !== "") {
      configFile.reload()
    }
  }

  function loadConfigText(rawText) {
    root.nowMs = Date.now()
    var parsed = Model.parseObsidianConfig(rawText, root.nowMs, root.home, root.effectiveSortBy)
    root.vaults = parsed.vaults
    root.configLoaded = true
    root.configError = !parsed.ok
    root.checkVaultDirs()
  }

  function checkVaultDirs() {
    if (dirCheckProc.running) return
    var paths = []
    for (var i = 0; i < root.vaults.length; i++) {
      if (root.vaults[i] && root.vaults[i].path) paths.push(root.vaults[i].path)
    }
    if (paths.length === 0) {
      root.missingPaths = ({})
      return
    }
    dirCheckProc.checkedPaths = paths
    dirCheckProc.command = [
      "bash",
      "-c",
      'for p in "$@"; do if [ -d "$p" ]; then printf "1\\n"; else printf "0\\n"; fi; done',
      "--"
    ].concat(paths)
    dirCheckProc.running = true
  }

  function openVault(vault) {
    if (!vault) return false
    var uri = Model.vaultOpenUri(vault)
    if (uri === "") return false
    Util.execArgv(["xdg-open", uri])
    if (root.closeOnLaunch) root.close()
    return true
  }

  function openVaultFolder(vault) {
    if (!vault) return
    var valid = Model.validateVaultPath(vault.path)
    if (valid === "") return
    Util.execArgv(["xdg-open", valid])
    if (root.closeOnLaunch) root.close()
  }

  function copyVaultPath(vault) {
    if (!vault) return
    var valid = Model.validateVaultPath(vault.path)
    if (valid === "") return
    Util.execArgv(["wl-copy", "--", valid])
    root.flashStatus(strings.t("panel.copiedPath").arg(vault.name))
  }

  function openVaultManager() {
    Util.execArgv(["xdg-open", Model.OBSIDIAN_CHOOSER_URI])
    if (root.closeOnLaunch) root.close()
  }

  function openFirstVault() {
    if (root.sortedVaults.length === 0) {
      root.openVaultManager()
      return
    }
    root.openVault(root.sortedVaults[0])
  }

  function openVaultByQuery(query) {
    var match = Model.findVaultByQuery(root.sortedVaults, query)
    if (!match) return "not_found"
    return root.openVault(match) ? "ok" : "error"
  }

  function selectedVault() {
    if (filteredVaults.length === 0) return null
    return filteredVaults[Math.max(0, Math.min(vaultIndex, filteredVaults.length - 1))]
  }

  function ensureCursor() {
    if (filteredVaults.length === 0) {
      vaultIndex = 0
      cursorActive = false
      return
    }
    if (vaultIndex >= filteredVaults.length) vaultIndex = filteredVaults.length - 1
    if (vaultIndex < 0) vaultIndex = 0
  }

  function setVaultCursor(index) {
    if (index < 0 || index >= filteredVaults.length) return
    cursorActive = true
    vaultIndex = index
    scrollCursorIntoView()
  }

  function moveCursor(dx, dy) {
    if (dy === 0 || filteredVaults.length === 0) return
    if (!cursorActive) {
      cursorActive = true
      vaultIndex = dy < 0 ? filteredVaults.length - 1 : 0
      scrollCursorIntoView()
      return
    }
    vaultIndex = (vaultIndex + dy + filteredVaults.length) % filteredVaults.length
    scrollCursorIntoView()
  }

  function activateCursor() {
    ensureCursor()
    if (filteredVaults.length === 0) return
    root.openVault(selectedVault())
  }

  function addErrorText(code) {
    if (code === "invalid_name") return strings.t("add.errorInvalidName")
    if (code === "invalid_parent") return strings.t("add.errorInvalidParent")
    if (code === "invalid_path") return strings.t("add.errorInvalidPath")
    if (code === "already_exists") return strings.t("add.errorAlreadyExists")
    if (code === "not_a_directory") return strings.t("add.errorNotDirectory")
    if (code === "path_is_file") return strings.t("add.errorPathIsFile")
    if (code === "mkdir_failed") return strings.t("add.errorMkdirFailed")
    if (code === "invalid_config" || code === "config_unreadable" || code === "config_too_large" || code === "write_failed") {
      return strings.t("add.errorConfig")
    }
    if (code === "obsidian_stop_timeout") return strings.t("add.errorStopTimeout")
    return strings.t("add.errorGeneric")
  }

  function syncAddInputs() {
    if (root.addNameInput && root.addNameInput.text !== root.addNameText) root.addNameInput.text = root.addNameText
    if (root.addParentInput && root.addParentInput.text !== root.addParentText) root.addParentInput.text = root.addParentText
    if (root.addExistingInput && root.addExistingInput.text !== root.addExistingText) root.addExistingInput.text = root.addExistingText
  }

  function focusAddInput() {
    Qt.callLater(function() {
      root.syncAddInputs()
      if (root.addMode === "existing" && root.addExistingInput) root.addExistingInput.forceActiveFocus()
      else if (root.addNameInput) root.addNameInput.forceActiveFocus()
    })
  }

  function openAddForm(mode) {
    root.searchOpen = false
    root.filterText = ""
    if (root.searchInput && root.searchInput.text !== "") root.searchInput.text = ""
    root.addMode = mode === "existing" ? "existing" : "create"
    if (!root.addFormOpen) {
      root.addNameText = ""
      root.addParentText = root.inferredDefaultParent
      root.addExistingText = ""
    } else if (root.addParentText === "") {
      root.addParentText = root.inferredDefaultParent
    }
    root.addErrorCode = ""
    root.addRunningVaultPath = ""
    root.addRunningCreatedDir = false
    root.addFormOpen = true
    if (panelFlick) panelFlick.contentY = 0
    root.focusAddInput()
  }

  function setAddMode(nextMode) {
    var normalized = nextMode === "existing" ? "existing" : "create"
    if (root.addMode === normalized) {
      root.focusAddInput()
      return
    }
    root.addMode = normalized
    if (normalized === "create" && root.addParentText === "") {
      root.addParentText = root.inferredDefaultParent
    }
    root.addErrorCode = ""
    root.addRunningVaultPath = ""
    root.addRunningCreatedDir = false
    root.focusAddInput()
  }

  function closeAddForm() {
    root.addFormOpen = false
    root.addErrorCode = ""
    root.addRunningVaultPath = ""
    root.addRunningCreatedDir = false
    root.addNameText = ""
    root.addExistingText = ""
    root.syncAddInputs()
    Qt.callLater(function() {
      if (panel.loadedContent) panel.loadedContent.forceActiveFocus()
    })
  }

  function submitAddVault(restartObsidian) {
    if (root.addBusy) return
    var targetPath = restartObsidian && root.addRunningVaultPath !== ""
      ? root.addRunningVaultPath
      : (root.resolvedAddTarget.ok ? root.resolvedAddTarget.path : "")
    if (targetPath === "") return

    var cfgPath = root.activeConfigPath
      || (root.configCandidates.length > 0 ? root.configCandidates[0] : "")
    if (cfgPath === "" || root.addVaultScriptPath === "") {
      root.addErrorCode = "write_failed"
      return
    }

    var argv = [
      "python3",
      root.addVaultScriptPath,
      "--config", cfgPath,
      "--path", targetPath,
      "--mode", root.addMode
    ]
    if (restartObsidian) argv.push("--restart-obsidian")

    root.addBusy = true
    root.addErrorCode = ""
    addVaultProc.command = argv
    addVaultProc.running = true
  }

  function openRunningVaultInManager() {
    if (root.addRunningVaultPath !== "") {
      Util.execArgv(["wl-copy", "--", root.addRunningVaultPath])
    }
    root.closeAddForm()
    root.openVaultManager()
  }

  function browseForAddFolder() {
    if (folderPickerProc.running) return
    var title = Model.neutralizeMarkup(
      root.addMode === "existing"
        ? strings.t("add.browseExistingTitle")
        : strings.t("add.browseParentTitle"),
      80
    )
    root.pickingFolder = true
    folderPickerProc.pickMode = root.addMode
    folderPickerProc.command = ["omarchy-file-select", "--directory", "--title", title]
    folderPickerProc.running = true
  }

  function openSearch() {
    root.addFormOpen = false
    root.searchOpen = true
    Qt.callLater(function() {
      if (root.searchInput) root.searchInput.forceActiveFocus()
    })
  }

  function closeSearch() {
    root.filterText = ""
    root.searchOpen = false
    if (root.searchInput && root.searchInput.text !== "") root.searchInput.text = ""
    Qt.callLater(function() {
      if (panel.loadedContent) panel.loadedContent.forceActiveFocus()
    })
  }

  function setFilter(nextText) {
    root.filterText = String(nextText || "").slice(0, Model.MAX_QUERY_LENGTH)
    root.vaultIndex = 0
    root.cursorActive = root.filteredVaults.length > 0
  }

  function scrollItemIntoView(item) {
    if (!panelFlick || !item) return
    Qt.callLater(function() {
      if (!item || !panelFlick) return
      var margin = Style.space(6)
      var point = item.mapToItem(panelFlick.contentItem, 0, 0)
      var top = point.y
      var bottom = top + item.height
      var viewTop = panelFlick.contentY
      var viewBottom = viewTop + panelFlick.height
      var maxY = Math.max(0, panelFlick.contentHeight - panelFlick.height)
      if (top < viewTop + margin) panelFlick.contentY = Math.max(0, top - margin)
      else if (bottom > viewBottom - margin) panelFlick.contentY = Math.min(maxY, bottom + margin - panelFlick.height)
    })
  }

  function scrollCursorIntoView() {
    if (vaultColumn && vaultIndex >= 0 && vaultIndex < vaultColumn.children.length) {
      scrollItemIntoView(vaultColumn.children[vaultIndex])
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onOpenedChanged: if (opened) {
    root.nowMs = Date.now()
    root.statusMessage = ""
    if (root.preserveAddFormOnOpen) {
      root.preserveAddFormOnOpen = false
      if (!root.configLoaded || root.configError) root.refresh()
      root.focusAddInput()
      return
    }
    root.filterText = ""
    root.searchOpen = false
    root.addFormOpen = false
    root.addErrorCode = ""
    root.addRunningVaultPath = ""
    root.addRunningCreatedDir = false
    if (root.searchInput && root.searchInput.text !== "") root.searchInput.text = ""
    root.vaultIndex = 0
    root.cursorActive = root.filteredVaults.length > 0
    if (panelFlick) panelFlick.contentY = 0
    if (!root.configLoaded || root.configError) root.refresh()
    else root.checkVaultDirs()
    Qt.callLater(function() {
      if (panel.loadedContent) panel.loadedContent.forceActiveFocus()
    })
  }

  FileView {
    id: configFile
    path: root.activeConfigPath
    watchChanges: true
    printErrors: false
    onLoaded: root.loadConfigText(text())
    onFileChanged: reload()
    onLoadFailed: {
      if (root.configCandidateIndex + 1 < root.configCandidates.length) {
        root.configCandidateIndex += 1
      } else {
        root.vaults = []
        root.missingPaths = ({})
        root.configLoaded = true
        root.configError = true
      }
    }
  }

  Process {
    id: dirCheckProc
    property var checkedPaths: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = String(text || "").split("\n")
        var nextMissing = ({})
        for (var i = 0; i < dirCheckProc.checkedPaths.length; i++) {
          if (lines[i] === "0") nextMissing[dirCheckProc.checkedPaths[i]] = true
        }
        root.missingPaths = nextMissing
      }
    }
  }

  Process {
    id: addVaultProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.addBusy = false
        var res = Model.parseAddVaultResult(text)
        if (res.ok) {
          root.closeAddForm()
          root.refresh()
          root.flashStatus(strings.t("panel.addedVault").arg(res.name))
          root.openVault({ id: res.id, name: res.name, path: res.path })
        } else if (res.code === "obsidian_running") {
          root.addErrorCode = "obsidian_running"
          root.addRunningVaultPath = res.path
          root.addRunningCreatedDir = res.createdDir === true
        } else {
          root.addErrorCode = res.code
          root.addRunningVaultPath = ""
          root.addRunningCreatedDir = false
        }
      }
    }
    onExited: function(exitCode) {
      if (exitCode !== 0 && root.addBusy) {
        root.addBusy = false
        root.addErrorCode = "unknown"
      }
    }
  }

  Process {
    id: folderPickerProc
    property string pickMode: "create"
    property string pickedPath: ""
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = String(text || "").split("\n")
        folderPickerProc.pickedPath = lines.length > 0 ? lines[0].trim() : ""
      }
    }
    onExited: function(exitCode) {
      root.pickingFolder = false
      var raw = folderPickerProc.pickedPath
      folderPickerProc.pickedPath = ""
      if (exitCode === 0 && raw !== "") {
        var valid = Model.validateVaultPath(raw)
        if (valid !== "") {
          var shortened = Model.shortenHomePath(valid, root.home)
          if (folderPickerProc.pickMode === "existing") root.addExistingText = shortened
          else root.addParentText = shortened
          root.addErrorCode = ""
          root.addRunningVaultPath = ""
          root.addRunningCreatedDir = false
        }
      }
      root.addFormOpen = true
      if (!root.opened) {
        root.preserveAddFormOnOpen = true
        root.open()
      } else {
        root.focusAddInput()
      }
    }
  }

  Timer {
    id: statusClearTimer
    interval: 2200
    repeat: false
    onTriggered: root.statusMessage = ""
  }

  ShellIpc {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function refresh(): string { root.refresh(); return "ok" }
    function openVault(query: string): string { return root.openVaultByQuery(query) }
    function openAddForm(): void {
      if (root.opened) {
        root.openAddForm("create")
      } else {
        root.addMode = "create"
        root.addNameText = ""
        root.addParentText = root.inferredDefaultParent
        root.addExistingText = ""
        root.addErrorCode = ""
        root.addRunningVaultPath = ""
        root.addRunningCreatedDir = false
        root.addFormOpen = true
        root.preserveAddFormOnOpen = true
        root.open()
      }
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    slotSize: Style.bar.statusSlot
    tooltipText: root.opened
      ? ""
      : Model.barTooltipText(
          root.vaults,
          function(k, fb) { return strings.t(k, fb) },
          function(k, c, fb) { return strings.tn(k, c, fb) },
          Commons.I18n.formatNumber
        )

    iconComponent: Component {
      Item {
        ObsidianIcon {
          x: (parent.width - width) / 2
          y: (parent.height - height) / 2
          iconSize: button.iconSize
          color: root.barForeground
          opacity: root.vaults.length > 0 ? 1.0 : 0.6
        }
      }
    }

    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton) root.refresh()
      else if (buttonCode === Qt.MiddleButton) root.openFirstVault()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    centerOnBar: false
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(400))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(520))

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias panelFlick: panelFlick
      property alias vaultColumn: vaultColumn
      property alias searchInput: searchInput
      property alias addNameInput: addNameInput
      property alias addParentInput: addParentInput
      property alias addExistingInput: addExistingInput
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      blocked: searchInput.activeFocus || addNameInput.activeFocus || addParentInput.activeFocus || addExistingInput.activeFocus

      onMoveRequested: function(dx, dy) {
        root.moveCursor(dx, dy)
      }
      onActivateRequested: root.activateCursor()
      onCloseRequested: {
        if (root.addFormOpen) root.closeAddForm()
        else if (root.filterText !== "" || root.searchOpen) root.closeSearch()
        else root.close()
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t >= "1" && t <= "9") {
          var idx = parseInt(t, 10) - 1
          if (idx >= 0 && idx < root.filteredVaults.length) {
            root.openVault(root.filteredVaults[idx])
          }
        } else if (t === "n" || t === "N" || t === "+") {
          root.openAddForm("create")
        } else if (t === "/" || t === "\u0006") {
          root.openSearch()
        } else if (t === "f" || t === "F") {
          root.openVaultFolder(root.selectedVault())
        } else if (t === "c" || t === "C") {
          root.copyVaultPath(root.selectedVault())
        } else if (t === "m" || t === "M") {
          root.openVaultManager()
        } else if (t === "s" || t === "S") {
          root.toggleSort()
        } else if (t === "r" || t === "R") {
          root.refresh()
        }
      }

      Flickable {
        id: panelFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: panelFlick.width
          spacing: Style.space(12)

          PanelHero {
            id: hero
            width: parent.width
            title: Model.neutralizeMarkup(strings.t("panel.title"), 60)
            detail: root.heroDetailText
            meta: root.heroMetaText
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconComponent: Component {
              ObsidianIcon {
                iconSize: Style.font.display
                color: root.foreground
              }
            }
          }

          PanelSeparator {
            foreground: root.foreground
          }

          Column {
            width: parent.width
            spacing: Style.space(8)

            RowLayout {
              width: parent.width
              spacing: Style.space(6)

              PanelSectionHeader {
                Layout.fillWidth: true
                text: Model.neutralizeMarkup(strings.t("panel.vaultsHeading"), 80)
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              PanelActionButton {
                id: addButton
                iconText: root.addFormOpen ? "󰅖" : "󰐕"
                foreground: root.foreground
                fontFamily: root.fontFamily
                tooltipText: Model.neutralizeMarkup(
                  root.addFormOpen ? strings.t("add.cancelAction") : strings.t("panel.addVault"),
                  100
                )
                Layout.alignment: Qt.AlignVCenter
                onClicked: {
                  if (root.addFormOpen) root.closeAddForm()
                  else root.openAddForm("create")
                }
              }

              PanelActionButton {
                id: searchButton
                visible: root.vaults.length > 0
                iconText: "󰍉"
                foreground: root.foreground
                fontFamily: root.fontFamily
                tooltipText: Model.neutralizeMarkup(strings.t("panel.searchToggle"), 100)
                Layout.alignment: Qt.AlignVCenter
                onClicked: {
                  if (root.searchOpen) root.closeSearch()
                  else root.openSearch()
                }
              }

              PanelActionButton {
                id: sortButton
                visible: root.vaults.length > 1
                iconText: "󰓡"
                foreground: root.foreground
                fontFamily: root.fontFamily
                tooltipText: root.sortToggleTooltip
                Layout.alignment: Qt.AlignVCenter
                onClicked: root.toggleSort()
              }

              PanelActionButton {
                id: manageButton
                iconText: "󰏌"
                foreground: root.foreground
                fontFamily: root.fontFamily
                tooltipText: Model.neutralizeMarkup(strings.t("panel.manageVaults"), 100)
                Layout.alignment: Qt.AlignVCenter
                onClicked: root.openVaultManager()
              }

              PanelActionButton {
                id: refreshButton
                iconText: "󰑐"
                foreground: root.foreground
                fontFamily: root.fontFamily
                tooltipText: Model.neutralizeMarkup(strings.t("panel.refresh"), 100)
                Layout.alignment: Qt.AlignVCenter
                onClicked: root.refresh()
              }
            }

            BorderSurface {
              id: addFormCard
              visible: root.addFormOpen
              width: parent.width
              implicitHeight: addFormColumn.implicitHeight + Style.space(20)
              radius: Style.cornerRadius
              color: Style.hoverFillFor(root.foreground, root.accent)
              borderSpec: Border.controlSpec("normal", root.foreground, root.accent)

              Column {
                id: addFormColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Style.space(10)
                spacing: Style.space(8)

                RowLayout {
                  width: parent.width
                  spacing: Style.space(6)

                  Button {
                    Layout.fillWidth: true
                    text: Model.neutralizeMarkup(strings.t("add.modeCreate"), 40)
                    selected: root.addMode === "create"
                    bordered: true
                    foreground: root.foreground
                    accent: root.accent
                    fontFamily: root.fontFamily
                    fontSize: Style.font.bodySmall
                    onClicked: root.setAddMode("create")
                  }

                  Button {
                    Layout.fillWidth: true
                    text: Model.neutralizeMarkup(strings.t("add.modeExisting"), 40)
                    selected: root.addMode === "existing"
                    bordered: true
                    foreground: root.foreground
                    accent: root.accent
                    fontFamily: root.fontFamily
                    fontSize: Style.font.bodySmall
                    onClicked: root.setAddMode("existing")
                  }
                }

                TextField {
                  id: addNameInput
                  visible: root.addMode === "create"
                  width: parent.width
                  foreground: root.foreground
                  accent: root.accent
                  font.family: root.fontFamily
                  placeholderText: Model.neutralizeMarkup(strings.t("add.namePlaceholder"), 60)
                  onTextChanged: {
                    if (root.addNameText !== text) {
                      root.addNameText = text
                      root.addErrorCode = ""
                      root.addRunningVaultPath = ""
                      root.addRunningCreatedDir = false
                    }
                  }
                  Keys.onPressed: function(event) {
                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                      if (root.addCanSubmit) root.submitAddVault(false)
                      event.accepted = true
                    } else if (event.key === Qt.Key_Tab && !(event.modifiers & Qt.ShiftModifier)) {
                      addParentInput.forceActiveFocus()
                      event.accepted = true
                    } else if (event.key === Qt.Key_Escape) {
                      root.closeAddForm()
                      event.accepted = true
                    }
                  }
                }

                RowLayout {
                  visible: root.addMode === "create"
                  width: parent.width
                  spacing: Style.space(6)

                  TextField {
                    id: addParentInput
                    Layout.fillWidth: true
                    foreground: root.foreground
                    accent: root.accent
                    font.family: root.fontFamily
                    placeholderText: Model.neutralizeMarkup(strings.t("add.parentPlaceholder"), 60)
                    onTextChanged: {
                      if (root.addParentText !== text) {
                        root.addParentText = text
                        root.addErrorCode = ""
                        root.addRunningVaultPath = ""
                        root.addRunningCreatedDir = false
                      }
                    }
                    Keys.onPressed: function(event) {
                      if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (root.addCanSubmit) root.submitAddVault(false)
                        event.accepted = true
                      } else if (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
                        addNameInput.forceActiveFocus()
                        event.accepted = true
                      } else if (event.key === Qt.Key_Escape) {
                        root.closeAddForm()
                        event.accepted = true
                      }
                    }
                  }

                  PanelActionButton {
                    iconText: "󰝰"
                    bordered: true
                    enabled: !root.pickingFolder && !root.addBusy
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    tooltipText: Model.neutralizeMarkup(strings.t("add.browseFolder"), 80)
                    Layout.alignment: Qt.AlignVCenter
                    onClicked: root.browseForAddFolder()
                  }
                }

                RowLayout {
                  visible: root.addMode === "existing"
                  width: parent.width
                  spacing: Style.space(6)

                  TextField {
                    id: addExistingInput
                    Layout.fillWidth: true
                    foreground: root.foreground
                    accent: root.accent
                    font.family: root.fontFamily
                    placeholderText: Model.neutralizeMarkup(strings.t("add.existingPlaceholder"), 60)
                    onTextChanged: {
                      if (root.addExistingText !== text) {
                        root.addExistingText = text
                        root.addErrorCode = ""
                        root.addRunningVaultPath = ""
                        root.addRunningCreatedDir = false
                      }
                    }
                    Keys.onPressed: function(event) {
                      if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (root.addCanSubmit) root.submitAddVault(false)
                        event.accepted = true
                      } else if (event.key === Qt.Key_Escape) {
                        root.closeAddForm()
                        event.accepted = true
                      }
                    }
                  }

                  PanelActionButton {
                    iconText: "󰝰"
                    bordered: true
                    enabled: !root.pickingFolder && !root.addBusy
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    tooltipText: Model.neutralizeMarkup(strings.t("add.browseFolder"), 80)
                    Layout.alignment: Qt.AlignVCenter
                    onClicked: root.browseForAddFolder()
                  }
                }

                PlainText {
                  visible: root.resolvedAddTarget.ok && root.addErrorCode !== "obsidian_running"
                  width: parent.width
                  text: root.addMode === "existing"
                    ? strings.t("add.previewExisting").arg(root.resolvedAddTarget.name) + " · " + root.resolvedAddTarget.displayPath
                    : root.resolvedAddTarget.displayPath
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideMiddle
                }

                PlainText {
                  visible: root.addValidationError !== ""
                  width: parent.width
                  text: root.addValidationError
                  color: root.urgent
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  wrapMode: Text.WordWrap
                }

                Column {
                  visible: root.addErrorCode === "obsidian_running"
                  width: parent.width
                  spacing: Style.space(6)

                  PlainText {
                    width: parent.width
                    text: root.addRunningCreatedDir && root.addRunningVaultPath !== ""
                      ? strings.t("add.runningCreated").arg(
                          Model.neutralizeMarkup(Model.shortenHomePath(root.addRunningVaultPath, root.home), 120)
                        ) + " " + strings.t("add.runningNotice")
                      : strings.t("add.runningNotice")
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    wrapMode: Text.WordWrap
                  }

                  RowLayout {
                    width: parent.width
                    spacing: Style.space(6)

                    Button {
                      Layout.fillWidth: true
                      text: Model.neutralizeMarkup(strings.t("add.restartAndOpen"), 40)
                      selected: true
                      bordered: true
                      enabled: !root.addBusy
                      foreground: root.foreground
                      accent: root.accent
                      fontFamily: root.fontFamily
                      fontSize: Style.font.bodySmall
                      onClicked: root.submitAddVault(true)
                    }

                    Button {
                      Layout.fillWidth: true
                      text: Model.neutralizeMarkup(strings.t("add.openManager"), 40)
                      bordered: true
                      enabled: !root.addBusy
                      foreground: root.foreground
                      accent: root.accent
                      fontFamily: root.fontFamily
                      fontSize: Style.font.bodySmall
                      onClicked: root.openRunningVaultInManager()
                    }
                  }
                }

                RowLayout {
                  visible: root.addErrorCode !== "obsidian_running"
                  width: parent.width
                  spacing: Style.space(6)

                  Item { Layout.fillWidth: true }

                  Button {
                    text: Model.neutralizeMarkup(strings.t("add.cancelAction"), 40)
                    bordered: true
                    enabled: !root.addBusy
                    foreground: root.foreground
                    accent: root.accent
                    fontFamily: root.fontFamily
                    fontSize: Style.font.bodySmall
                    onClicked: root.closeAddForm()
                  }

                  Button {
                    text: Model.neutralizeMarkup(
                      root.addBusy
                        ? strings.t("add.working")
                        : (root.addMode === "existing" ? strings.t("add.existingAction") : strings.t("add.createAction")),
                      40
                    )
                    selected: root.addCanSubmit
                    bordered: true
                    enabled: root.addCanSubmit
                    foreground: root.foreground
                    accent: root.accent
                    fontFamily: root.fontFamily
                    fontSize: Style.font.bodySmall
                    onClicked: root.submitAddVault(false)
                  }
                }
              }
            }

            TextField {
              id: searchInput
              visible: root.showSearchBar
              width: parent.width
              foreground: root.foreground
              accent: root.accent
              font.family: root.fontFamily
              placeholderText: Model.neutralizeMarkup(strings.t("panel.searchPlaceholder"), 60)
              onTextChanged: root.setFilter(text)

              Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Down) {
                  root.moveCursor(0, 1)
                  event.accepted = true
                } else if (event.key === Qt.Key_Up) {
                  root.moveCursor(0, -1)
                  event.accepted = true
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                  root.activateCursor()
                  event.accepted = true
                } else if (event.key === Qt.Key_Escape) {
                  if (text !== "") text = ""
                  else root.closeSearch()
                  event.accepted = true
                }
              }
            }

            Column {
              visible: root.filteredVaults.length === 0
              width: parent.width
              topPadding: Style.space(10)
              bottomPadding: Style.space(10)
              spacing: Style.space(4)

              PlainText {
                width: parent.width
                text: root.filterText !== ""
                  ? strings.t("panel.noMatches").arg(Model.neutralizeMarkup(root.filterText, 40))
                  : (root.configError ? strings.t("panel.configMissing") : strings.t("panel.empty"))
                color: root.configError && root.filterText === "" ? root.urgent : root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
              }

              PlainText {
                visible: root.filterText === ""
                width: parent.width
                text: strings.t("panel.emptyHint")
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
              }
            }

            Column {
              id: vaultColumn
              visible: root.filteredVaults.length > 0
              width: parent.width
              spacing: Style.space(6)

              Repeater {
                model: root.filteredVaults
                VaultRow {
                  required property var modelData
                  required property int index
                  width: vaultColumn.width
                  vault: modelData
                  rowIndex: index
                }
              }
            }
          }
        }
      }
    }
  }

  component VaultRow: CursorSurface {
    id: vaultRow
    property var vault: null
    property int rowIndex: 0

    readonly property bool vaultOpen: !!vault && vault.open === true
    readonly property bool vaultMissing: root.isVaultMissing(vault)
    readonly property string vaultName: vault ? Model.neutralizeMarkup(vault.name, Model.MAX_NAME_LENGTH) : ""
    readonly property string vaultAge: vault
      ? Model.relativeTime(
          vault.ts,
          root.nowMs,
          function(k, fb) { return strings.t(k, fb) },
          function(k, c, fb) { return strings.tn(k, c, fb) },
          Commons.I18n.formatNumber,
          root.formatVaultDate
        )
      : ""

    readonly property string subtitleText: {
      var parts = []
      if (root.showPath && vault && vault.parentPath !== "") parts.push(vault.parentPath)
      if (vaultAge !== "") parts.push(vaultAge)
      return Model.neutralizeMarkup(parts.join(" · "), 180)
    }

    hasCursor: root.cursorActive && root.vaultIndex === rowIndex
    current: vaultOpen
    foreground: root.foreground
    accent: root.accent
    implicitHeight: vaultContent.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: root.setVaultCursor(vaultRow.rowIndex)
      onClicked: root.openVault(vaultRow.vault)
    }

    RowLayout {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(10)

      PlainText {
        text: vaultRow.rowIndex < 9 ? Commons.I18n.formatNumber(vaultRow.rowIndex + 1) : "·"
        color: vaultRow.hasCursor ? root.foreground : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: true
        horizontalAlignment: Text.AlignRight
        Layout.preferredWidth: Style.space(16)
        Layout.alignment: Qt.AlignVCenter
      }

      ColumnLayout {
        id: vaultContent
        Layout.fillWidth: true
        spacing: Style.space(2)

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.space(6)

          PlainText {
            Layout.fillWidth: true
            text: vaultRow.vaultName
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            font.bold: vaultRow.vaultOpen || vaultRow.hasCursor
            elide: Text.ElideRight
          }

          BorderSurface {
            visible: vaultRow.vaultOpen && !vaultRow.vaultMissing
            implicitWidth: openBadgeText.implicitWidth + Style.space(8)
            implicitHeight: openBadgeText.implicitHeight + Style.space(2)
            radius: Math.min(Style.space(4), Style.cornerRadius)
            color: Style.selectedFillFor(root.foreground, root.accent)
            borderSpec: Border.controlSpec("selected", root.foreground, root.accent)
            Layout.alignment: Qt.AlignVCenter

            PlainText {
              id: openBadgeText
              anchors.centerIn: parent
              text: strings.t("vault.openBadge")
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }

          BorderSurface {
            visible: vaultRow.vaultMissing
            implicitWidth: missingBadgeText.implicitWidth + Style.space(8)
            implicitHeight: missingBadgeText.implicitHeight + Style.space(2)
            radius: Math.min(Style.space(4), Style.cornerRadius)
            color: Util.alpha(root.urgent, 0.16)
            borderSpec: Border.flat(Util.alpha(root.urgent, 0.45), 1)
            Layout.alignment: Qt.AlignVCenter

            PlainText {
              id: missingBadgeText
              anchors.centerIn: parent
              text: strings.t("vault.missingBadge")
              color: root.urgent
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }
        }

        PlainText {
          visible: vaultRow.subtitleText !== ""
          Layout.fillWidth: true
          text: vaultRow.subtitleText
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }

      PanelActionButton {
        id: folderButton
        iconText: "󰝰"
        enabled: !vaultRow.vaultMissing
        foreground: root.foreground
        fontFamily: root.fontFamily
        tooltipText: Model.vaultTooltipText(
          vaultRow.vault,
          "folder",
          function(k, fb) { return strings.t(k, fb) }
        )
        Layout.alignment: Qt.AlignVCenter
        onClicked: root.openVaultFolder(vaultRow.vault)
      }

      PanelActionButton {
        id: copyButton
        iconText: "󰆏"
        foreground: root.foreground
        fontFamily: root.fontFamily
        tooltipText: Model.vaultTooltipText(
          vaultRow.vault,
          "copy",
          function(k, fb) { return strings.t(k, fb) }
        )
        Layout.alignment: Qt.AlignVCenter
        onClicked: root.copyVaultPath(vaultRow.vault)
      }
    }
  }
}
