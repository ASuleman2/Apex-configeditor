import QtQuick 2.15
import QtQuick.Controls 2.15

/*
 * Extras tab: game files, launching Apex, in-game options, NVIDIA, profiles, safety.
 * Host provides: backend (getExtra/setExtra/getLaunchOptions/copyLaunchOptions/
 * isConfigLocked/setConfigLocked/hasBackup/restoreBackup/...), settingsVersion (int that
 * bumps on any change), configConnected (bool), mainWindow (highlightKey, requestApply).
 *
 * Laid out as a utility sheet rather than a settings list: the two file paths across the
 * top, launching on the left, everything else on the right. Every row is one line whose
 * name says what it is. Anything that needs doing appears only while it does, and the
 * caption at the bottom repeats a row's one-line description on hover, as a supplement.
 */
Flickable {
    id: extrasTab
    objectName: "extrasFlick"
    property int version: settingsVersion
    contentHeight: content.height + 40
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    flickDeceleration: 3000

    // A wheel notch moves a useful distance and interpolates there rather than jumping
    NumberAnimation {
        id: extrasScroll
        target: extrasTab
        property: "contentY"
        duration: 140
        easing.type: Easing.OutCubic
    }
    WheelHandler {
        acceptedDevices: PointerDevice.Mouse
        onWheel: function (event) {
            var limit = Math.max(0, extrasTab.contentHeight - extrasTab.height);
            var base = extrasScroll.running ? extrasScroll.to : extrasTab.contentY;
            var target = Math.max(0, Math.min(limit, base - event.angleDelta.y / 120 * 130));
            extrasScroll.stop();
            extrasScroll.from = extrasTab.contentY;
            extrasScroll.to = target;
            extrasScroll.start();
            event.accepted = true;
        }
    }

    ScrollBar.vertical: ScrollBar {
        policy: ScrollBar.AsNeeded
        width: 4
        contentItem: Rectangle {
            implicitWidth: 4
            radius: 2
            color: "#ffffff"
            opacity: parent.active ? 0.30 : 0.0
            Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        }
        background: Rectangle { color: "transparent" }
    }

    signal changeFolderRequested()
    signal changeExeRequested()

    property bool resetArmed: false
    property var checkResults: []
    property bool checkOpen: false
    property bool capturingKey: false
    // copyLaunchOptions changes nothing the settings version tracks, so a copy bumps this
    // to re-read whether the copied string is out of date
    property int copyTick: 0
    // The row under the pointer or holding focus, for the caption line
    property string hintKey: ""
    // Set by switching back to Config Editor. The store may still hold its own copy of the
    // options, which only matters once Apex is launched from here, so the reminder stays
    // (across tab visits) until that first launch, or until the mode changes again.
    property bool editorNoteShown: false

    onVisibleChanged: if (!visible) resetArmed = false
    onExternalChanged: if (external) editorNoteShown = false
    Connections {
        target: backend
        function onGameLaunched() { extrasTab.editorNoteShown = false }
    }

    function ex(key) { var _ = version; return backend.getExtra(key); }
    function isOn(key) { return ex(key) === "1"; }
    readonly property bool external: { var _ = version; return backend.launchesExternally() }
    readonly property int colWidth: 516
    readonly property int rightX: width - 12 - colWidth

    // Moving focus to the tab itself makes every field inside run its blur handler,
    // which is what commits the typed value and re-reads what the backend kept.
    function dismissInputFocus() { extrasTab.forceActiveFocus() }

    // Where a given setting sits in this tab, so search can scroll to it
    function findRow(item, key) {
        for (var i = 0; i < item.children.length; i++) {
            var child = item.children[i];
            if (child.settingKey !== undefined && child.settingKey === key) return child;
            var found = findRow(child, key);
            if (found) return found;
        }
        return null;
    }
    function rowY(key) {
        var row = findRow(content, key);
        return row ? row.mapToItem(content, 0, 0).y : -1;
    }

    // ---------- type ----------
    component Name: Text {
        color: "#dadada"
        font.family: "Gilmer Bold"
        font.pixelSize: 16
        font.weight: Font.Bold
        elide: Text.ElideRight
    }
    component Quiet: Text {
        color: "#6f7686"
        font.family: "Gilmer Medium"
        font.pixelSize: 13
    }
    component Flag: Text {
        color: "#5a6070"
        font.family: "Consolas"
        font.pixelSize: 12
    }
    // Something to do. Only ever shown while it is true.
    component Amber: Text {
        color: "#c8a04a"
        font.family: "Gilmer Bold"
        font.pixelSize: 13
        font.weight: Font.Bold
        wrapMode: Text.WordWrap
    }
    component SectionLabel: Item {
        property string label: ""
        width: extrasTab.colWidth
        height: 32
        Text {
            id: slText
            y: 4
            text: parent.label
            color: "#4a4e5a"
            font.family: "Gilmer Bold"
            font.pixelSize: 11
            font.weight: Font.Bold
            font.letterSpacing: 2.5
        }
        Rectangle {
            x: slText.width + 14
            width: parent.width - x
            height: 1
            anchors.verticalCenter: slText.verticalCenter
            color: "#ffffff"
            opacity: 0.06
        }
    }

    // ---------- controls ----------
    // A word that does something. Blue for the normal action, grey for the quiet one,
    // red only for the step that cannot be undone.
    component Action: Text {
        id: act
        property string tone: "accent"
        property bool active: true
        signal clicked()
        color: !active ? "#3f4452"
             : tone === "danger" ? (actMouse.containsMouse ? "#ff6b6f" : "#e5484d")
             : tone === "quiet" ? (actMouse.containsMouse ? "#dadada" : "#8a92a2")
             : (actMouse.containsMouse ? "#6aaee4" : "#3d88c4")
        font.family: "Gilmer Bold"
        font.pixelSize: 14
        font.weight: Font.Bold
        Behavior on color { ColorAnimation { duration: 120 } }
        MouseArea {
            id: actMouse
            anchors.fill: parent
            anchors.margins: -6
            hoverEnabled: true
            enabled: act.active
            cursorShape: act.active ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: act.clicked()
        }
    }
    component Toggle: Item {
        property bool checked: false
        property bool enabledLook: true
        signal toggled(bool on)
        width: 40; height: 24
        opacity: enabledLook ? 1 : 0.4
        Rectangle {
            width: 40; height: 24; radius: 12
            color: checked ? "#3d88c4" : "#2b303c"
            border.color: "#232836"; border.width: 1
            Behavior on color { ColorAnimation { duration: 200 } }
            Rectangle {
                x: checked ? 19 : 3; y: 3; width: 18; height: 18; radius: 9; color: "#eef0f4"
                Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: toggled(!checked)
            }
        }
    }
    // A secondary path: one quiet action on its own line, left aligned
    component LinkLine: Item {
        id: link
        property string settingKey: ""
        property alias text: linkAction.text
        signal clicked()
        width: extrasTab.colWidth
        height: 36
        HoverHandler {
            id: linkHover
            onHoveredChanged: {
                if (hovered) extrasTab.hintKey = link.settingKey;
                else if (extrasTab.hintKey === link.settingKey) extrasTab.hintKey = "";
            }
        }
        RowHighlight { hovered: false; key: link.settingKey }
        Action {
            id: linkAction
            tone: "quiet"
            anchors.verticalCenter: parent.verticalCenter
            onClicked: link.clicked()
        }
    }
    // A typed value: the text and a hairline under it, no box
    component Field: Item {
        id: field
        property alias input: fieldInput
        property alias text: fieldInput.text
        property string placeholder: ""
        property string hint: ""
        property bool mono: false
        height: 28
        TextInput {
            id: fieldInput
            anchors.fill: parent
            verticalAlignment: TextInput.AlignVCenter
            color: "#ffffff"
            font.family: field.mono ? "Consolas" : "Gilmer Bold"
            font.pixelSize: field.mono ? 13 : 14
            font.weight: field.mono ? Font.Normal : Font.Bold
            selectByMouse: true
            clip: true
            Keys.onReturnPressed: focus = false
            Keys.onEnterPressed: focus = false
            onActiveFocusChanged: if (activeFocus && field.hint !== "") extrasTab.hintKey = field.hint
        }
        Text {
            anchors.fill: parent
            verticalAlignment: Text.AlignVCenter
            visible: fieldInput.text === "" && !fieldInput.activeFocus
            text: field.placeholder
            color: "#5a6070"
            font.family: "Gilmer Medium"; font.pixelSize: 13
            elide: Text.ElideRight
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width; height: 1
            color: fieldInput.activeFocus ? "#3579b1" : "#2e3340"
            Behavior on color { ColorAnimation { duration: 120 } }
        }
    }

    // ---------- rows ----------
    component RowHighlight: Rectangle {
        property bool hovered: false
        property string key: ""
        anchors.fill: parent
        anchors.leftMargin: -10; anchors.rightMargin: -10
        color: "#ffffff"
        opacity: key !== "" && key === mainWindow.highlightKey ? 0.10 : (hovered ? 0.03 : 0)
        radius: 6
        z: -1
        Behavior on opacity { NumberAnimation { duration: 140 } }
    }
    // One line: name on the left, whatever it controls on the right
    component Line: Item {
        id: line
        property string settingKey: ""
        property alias name: lineName.text
        property bool dim: false
        readonly property alias hovered: lineHover.hovered
        default property alias controls: lineControls.data
        width: extrasTab.colWidth
        height: 36
        HoverHandler {
            id: lineHover
            onHoveredChanged: {
                if (hovered) extrasTab.hintKey = line.settingKey;
                else if (extrasTab.hintKey === line.settingKey) extrasTab.hintKey = "";
            }
        }
        RowHighlight { hovered: lineHover.hovered; key: line.settingKey }
        Name {
            id: lineName
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width - lineControls.width - 20)
            opacity: line.dim ? 0.4 : 1
        }
        Row {
            id: lineControls
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 16
        }
    }
    component ToggleLine: Line {
        id: tl
        property string flag: ""
        property bool dependsOn: true
        // Owned by another section: shown, stated, and not editable here
        property bool managed: false
        property string managedText: ""
        dim: !dependsOn
        Flag {
            visible: text !== ""
            text: tl.managed ? "" : tl.flag
            anchors.verticalCenter: parent.verticalCenter
        }
        Quiet {
            visible: tl.managed && tl.managedText !== ""
            text: tl.managedText
            anchors.verticalCenter: parent.verticalCenter
        }
        Toggle {
            anchors.verticalCenter: parent.verticalCenter
            checked: extrasTab.isOn(tl.settingKey)
            enabledLook: tl.dependsOn && !tl.managed
            onToggled: function (on) { if (tl.dependsOn && !tl.managed) backend.setExtra(tl.settingKey, on ? "1" : "0") }
        }
    }
    // A contextual line under a row: shown only while it applies
    component Notice: Item {
        property alias text: noticeText.text
        default property alias actions: noticeActions.data
        width: extrasTab.colWidth
        height: noticeText.height + 12
        Amber {
            id: noticeText
            y: 0
            width: parent.width - noticeActions.width - 20
        }
        Row {
            id: noticeActions
            anchors.right: parent.right
            y: 0
            spacing: 16
        }
    }
    component PathLine: Item {
        id: pl
        property string settingKey: ""
        property alias name: plName.text
        property string path: ""
        property bool ok: true
        property string missingText: ""
        property string status: ""
        property bool showDetect: false
        signal change()
        signal detect()
        width: parent.width
        height: 36
        HoverHandler {
            id: plHover
            onHoveredChanged: {
                if (hovered) extrasTab.hintKey = pl.settingKey;
                else if (extrasTab.hintKey === pl.settingKey) extrasTab.hintKey = "";
            }
        }
        RowHighlight { hovered: plHover.hovered; key: pl.settingKey }
        Name {
            id: plName
            width: 190
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            x: 200
            width: parent.width - x - plActions.width - 32
            anchors.verticalCenter: parent.verticalCenter
            visible: pl.ok
            text: pl.path
            elide: Text.ElideMiddle
            color: "#aab1bf"
            font.family: "Consolas"; font.pixelSize: 13
        }
        Amber {
            x: 200
            anchors.verticalCenter: parent.verticalCenter
            visible: !pl.ok
            text: pl.missingText
        }
        Row {
            id: plActions
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 22
            Row {
                visible: pl.ok && pl.status !== ""
                spacing: 7
                anchors.verticalCenter: parent.verticalCenter
                Rectangle { width: 6; height: 6; radius: 3; color: "#4cbf5a"; anchors.verticalCenter: parent.verticalCenter }
                Quiet { text: pl.status; anchors.verticalCenter: parent.verticalCenter }
            }
            Action { visible: !pl.ok && pl.showDetect; text: "Detect"; onClicked: pl.detect() }
            Action { text: "Change"; tone: pl.ok ? "quiet" : "accent"; onClicked: pl.change() }
        }
    }

    Item {
        id: content
        width: extrasTab.width
        height: pathsBlock.height + 22 + Math.max(leftCol.height, rightCol.height)

        // ================= GAME FILES =================
        Column {
            id: pathsBlock
            x: 12
            width: extrasTab.width - 24
            SectionLabel { label: "GAME FILES"; width: parent.width }
            PathLine {
                settingKey: "config_folder"
                name: "Apex Config Folder"
                path: { var _ = extrasTab.version; return backend.getRootFolder() }
                ok: path !== ""
                missingText: "Not connected"
                status: "Connected"
                onChange: extrasTab.changeFolderRequested()
            }
            PathLine {
                settingKey: "game_exe"
                name: "Game Executable"
                path: { var _ = extrasTab.version; return backend.getGameExePath() }
                ok: { var _ = extrasTab.version; return backend.isGameExeSet() }
                missingText: "Not found. Launch needs it"
                status: { var _ = extrasTab.version; return backend.getGamePlatform() }
                showDetect: true
                onChange: extrasTab.changeExeRequested()
                onDetect: backend.autoDetectGame()
            }
        }

        // Between the two columns
        Rectangle {
            x: Math.round((leftCol.x + extrasTab.colWidth + extrasTab.rightX) / 2)
            y: leftCol.y + 6
            width: 1
            height: Math.max(leftCol.height, rightCol.height) - 6
            color: "#ffffff"
            opacity: 0.05
        }

        // ================= LAUNCHING APEX =================
        Column {
            id: leftCol
            x: 12
            y: pathsBlock.height + 22
            width: extrasTab.colWidth

            SectionLabel { label: "LAUNCHING APEX" }

            ToggleLine { settingKey: "novid"; name: "Skip Intro Video"; flag: "-novid" }
            ToggleLine { settingKey: "lobby_uncap"; name: "Uncap Lobby FPS"; flag: "+lobby_max_fps 0" }
            ToggleLine { settingKey: "render_thread"; name: "Render Thread Fix"; flag: "-no_render_on_input_thread" }
            ToggleLine {
                settingKey: "stretched"
                name: "Stretched Resolution"
                managed: { var _ = extrasTab.version; return backend.isStretchManaged() }
                managedText: "Set by Display → Resolution"
            }
            // Tested 2026-09-16: Launch does not write pending changes, so a stretched size
            // waiting in Review still needs Apply whichever way the game is started.
            Notice {
                visible: {
                    var _ = extrasTab.version;
                    if (!extrasTab.isOn("stretched") && !backend.isStretchManaged()) return false;
                    var changes = backend.unsavedChanges;
                    for (var i = 0; i < changes.length; i++)
                        if (String(changes[i]).indexOf("defaultres") === 0) return true;
                    return false;
                }
                text: "The stretched size is not applied yet."
                Action { text: "Apply"; onClicked: mainWindow.requestApply() }
            }

            Line {
                settingKey: "fps_cap"
                name: "FPS Cap"
                Repeater {
                    model: [0, 144, 165, 240, 300]
                    delegate: Action {
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData === 0 ? "Off" : modelData
                        tone: extrasTab.ex("fps_cap") === String(modelData) ? "accent" : "quiet"
                        font.pixelSize: 13
                        onClicked: backend.setExtra("fps_cap", String(modelData))
                    }
                }
                Field {
                    id: fpsField
                    width: 46
                    anchors.verticalCenter: parent.verticalCenter
                    hint: "fps_cap"
                    input.validator: IntValidator { bottom: 0; top: 300 }
                    input.horizontalAlignment: TextInput.AlignRight
                    text: extrasTab.ex("fps_cap")
                    Connections {
                        target: fpsField.input
                        function onActiveFocusChanged() {
                            if (fpsField.input.activeFocus) return;
                            backend.setExtra("fps_cap", fpsField.text === "" ? "0" : fpsField.text);
                            fpsField.text = backend.getExtra("fps_cap");
                        }
                    }
                }
            }

            // Config Editor adding the options at Launch is the normal path and needs no
            // choice. Steam / EA is the manual alternative, one quiet link away, and only
            // it reveals the string to copy. The two paths never show at once, so the same
            // options are never offered into two places.
            Item { visible: !extrasTab.external; width: 1; height: 12 }
            // After coming back from Steam / EA, where options may still be saved, until Launch
            Notice {
                visible: extrasTab.editorNoteShown && !extrasTab.external
                text: "Clear any launch options saved in Steam or the EA app."
            }
            LinkLine {
                visible: !extrasTab.external
                settingKey: "launch_mode"
                text: "Use Steam / EA launch options instead"
                onClicked: {
                    extrasTab.editorNoteShown = false;
                    backend.setExtra("launch_mode", "external");
                }
            }

            // ---- Only for someone who starts Apex from Steam or the EA app ----
            Column {
                visible: extrasTab.external
                width: extrasTab.colWidth

                Item { width: 1; height: 14 }
                Line {
                    settingKey: "launch_options"
                    name: "Paste into Steam or the EA app"
                    Action { text: "Copy"; anchors.verticalCenter: parent.verticalCenter; onClicked: { backend.copyLaunchOptions(); extrasTab.copyTick++ } }
                }
                TextEdit {
                    width: extrasTab.colWidth
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere
                    color: "#c8cdd6"
                    selectionColor: "#3579b1"
                    font.family: "Consolas"; font.pixelSize: 13
                    text: { var _ = extrasTab.version; var s = backend.getLaunchOptions(); return s === "" ? "(no launch options selected)" : s }
                }
                Item { width: 1; height: 10 }
                // Our own snapshot, not a reading of Steam or the EA app
                Notice {
                    visible: { var _ = extrasTab.version + extrasTab.copyTick; return backend.launchOptionsStale() }
                    text: "Changed since you copied. Copy and paste again."
                }
                Line {
                    settingKey: "launch_check"
                    // Nothing can be read from Steam or the EA app, so the user pastes what is there
                    name: "Compare existing launch options"
                    Action {
                        anchors.verticalCenter: parent.verticalCenter
                        text: extrasTab.checkOpen ? "Close" : "Paste"
                        tone: extrasTab.checkOpen ? "quiet" : "accent"
                        onClicked: {
                            extrasTab.checkOpen = !extrasTab.checkOpen;
                            if (extrasTab.checkOpen) pastedField.input.forceActiveFocus();
                            else extrasTab.checkResults = [];
                        }
                    }
                }
                Item {
                    visible: extrasTab.checkOpen
                    width: extrasTab.colWidth
                    height: 36
                    Field {
                        id: pastedField
                        width: parent.width - checkAction.width - 24
                        anchors.verticalCenter: parent.verticalCenter
                        mono: true
                        hint: "launch_check"
                        placeholder: "Paste what Steam or the EA app has now"
                    }
                    Action {
                        id: checkAction
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Compare"
                        active: pastedField.text.trim() !== ""
                        onClicked: extrasTab.checkResults = backend.compareLaunchOptions(pastedField.text)
                    }
                }
                Column {
                    visible: extrasTab.checkOpen && extrasTab.checkResults.length > 0
                    topPadding: 8
                    spacing: 6
                    Repeater {
                        model: extrasTab.checkResults
                        delegate: Row {
                            spacing: 10
                            Rectangle {
                                width: 5; height: 5; radius: 3
                                y: 6
                                color: modelData.kind === "ok" ? "#4cbf5a"
                                     : modelData.kind === "extra" ? "#5a6070" : "#c8a04a"
                            }
                            Text {
                                text: modelData.text
                                color: modelData.kind === "ok" ? "#6f7686" : "#c8cdd6"
                                font.family: "Gilmer Bold"; font.pixelSize: 13; font.weight: Font.Bold
                                width: extrasTab.colWidth - 20
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }
                Item { width: 1; height: 12 }
                LinkLine {
                    settingKey: "launch_mode"
                    text: "Switch back to Config Editor"
                    onClicked: {
                        extrasTab.checkOpen = false;
                        extrasTab.checkResults = [];
                        extrasTab.editorNoteShown = true;
                        backend.setExtra("launch_mode", "editor");
                    }
                }
            }
        }

        // ================= UTILITIES =================
        Column {
            id: rightCol
            x: extrasTab.rightX
            y: leftCol.y
            width: extrasTab.colWidth

            SectionLabel { label: "IN GAME" }
            ToggleLine { settingKey: "audio_unfocused"; name: "Audio When Tabbed Out" }
            Line {
                settingKey: "hide_hud"
                name: "Hide HUD Hotkey"
                Item {
                    width: 64; height: 28
                    anchors.verticalCenter: parent.verticalCenter
                    opacity: extrasTab.isOn("hide_hud") ? 1 : 0.4
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                    Text {
                        anchors.fill: parent
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: extrasTab.capturingKey ? "Press a key" : extrasTab.ex("hide_hud_key")
                        color: extrasTab.capturingKey ? "#3d88c4" : "#ffffff"
                        font.family: "Gilmer Bold"
                        font.pixelSize: extrasTab.capturingKey ? 11 : 14
                        font.weight: Font.Bold
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width; height: 1
                        color: extrasTab.capturingKey ? "#3579b1" : "#2e3340"
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: extrasTab.isOn("hide_hud")
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: { extrasTab.capturingKey = true; keyCatcher.forceActiveFocus() }
                    }
                    Item {
                        id: keyCatcher
                        focus: false
                        Keys.onPressed: function (event) {
                            var name = extrasTab.keyName(event.key);
                            if (name !== "") {
                                backend.setExtra("hide_hud_key", name);
                                extrasTab.capturingKey = false;
                                event.accepted = true;
                            }
                        }
                    }
                }
                Toggle {
                    anchors.verticalCenter: parent.verticalCenter
                    checked: extrasTab.isOn("hide_hud")
                    onToggled: function (on) { backend.setExtra("hide_hud", on ? "1" : "0") }
                }
            }
            // How to use it, only once it is on: without this the key does nothing obvious
            Item {
                visible: extrasTab.isOn("hide_hud")
                width: extrasTab.colWidth
                height: 26
                Quiet {
                    y: -2
                    text: "In game: hold " + extrasTab.ex("hide_hud_key") + ", press Esc, then let go."
                }
            }
            Line {
                settingKey: "reticle_color"
                name: "Reticle Color"
                Row {
                    spacing: 6
                    anchors.verticalCenter: parent.verticalCenter
                    Repeater {
                        model: [ "255 255 255", "0 255 0", "0 255 255", "255 0 255", "255 255 0", "255 120 0", "255 0 0", "120 180 255" ]
                        delegate: Rectangle {
                            property var rgb: modelData.split(" ")
                            property bool current: extrasTab.ex("reticle_color") === modelData
                            width: 16; height: 16; radius: 3
                            anchors.verticalCenter: parent.verticalCenter
                            color: Qt.rgba(rgb[0] / 255, rgb[1] / 255, rgb[2] / 255, 1)
                            border.color: current ? "#ffffff" : "transparent"
                            border.width: current ? 2 : 0
                            MouseArea { anchors.fill: parent; anchors.margins: -3; cursorShape: Qt.PointingHandCursor; onClicked: backend.setExtra("reticle_color", modelData) }
                        }
                    }
                }
                Row {
                    spacing: 10
                    anchors.verticalCenter: parent.verticalCenter
                    Repeater {
                        model: ["R", "G", "B"]
                        delegate: Row {
                            spacing: 5
                            Quiet { text: modelData; anchors.verticalCenter: parent.verticalCenter }
                            Field {
                                id: channel
                                width: 30
                                anchors.verticalCenter: parent.verticalCenter
                                hint: "reticle_color"
                                input.horizontalAlignment: TextInput.AlignHCenter
                                input.validator: IntValidator { bottom: 0; top: 255 }
                                text: { var parts = extrasTab.ex("reticle_color").split(" "); return parts[index] || "255" }
                                Connections {
                                    target: channel.input
                                    function onActiveFocusChanged() {
                                        if (channel.input.activeFocus) return;
                                        var parts = backend.getExtra("reticle_color").split(" ");
                                        while (parts.length < 3) parts.push("255");
                                        parts[index] = channel.text === "" ? "0" : channel.text;
                                        backend.setExtra("reticle_color", parts.join(" "));
                                        channel.text = backend.getExtra("reticle_color").split(" ")[index];
                                    }
                                }
                            }
                        }
                    }
                    Rectangle {
                        width: 14; height: 14; radius: 7
                        anchors.verticalCenter: parent.verticalCenter
                        property var rgb: extrasTab.ex("reticle_color").split(" ")
                        color: Qt.rgba((rgb[0] || 255) / 255, (rgb[1] || 255) / 255, (rgb[2] || 255) / 255, 1)
                    }
                }
            }
            ToggleLine { settingKey: "telemetry_off"; name: "Telemetry Opt-Out" }

            Item { width: 1; height: 14 }
            SectionLabel { label: "NVIDIA" }
            ToggleLine {
                settingKey: "reflex"
                name: "NVIDIA Reflex"
                managed: { var _ = extrasTab.version; return configConnected && !backend.hasSettingsCfg() }
            }
            ToggleLine {
                settingKey: "reflex_boost"
                name: "Reflex Boost"
                dependsOn: extrasTab.isOn("reflex")
                managed: { var _ = extrasTab.version; return configConnected && !backend.hasSettingsCfg() }
            }
            Notice {
                visible: { var _ = extrasTab.version; return configConnected && !backend.hasSettingsCfg() }
                text: "settings.cfg is missing. Start Apex once to create it."
            }

            Item { width: 1; height: 14 }
            SectionLabel { label: "PROFILES" }
            // Making one comes before the list of what was made
            Line {
                settingKey: "profiles"
                name: ""
                width: extrasTab.colWidth
                Field {
                    id: profileField
                    width: extrasTab.colWidth - saveAction.width - 16
                    anchors.verticalCenter: parent.verticalCenter
                    hint: "profiles"
                    placeholder: "Save current settings as..."
                    input.maximumLength: 40
                    Connections {
                        target: profileField.input
                        function onAccepted() {
                            if (profileField.text.trim() === "") return;
                            backend.saveProfile(profileField.text);
                            profileField.text = "";
                            profileField.input.focus = false;
                        }
                    }
                }
                Action {
                    id: saveAction
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Save"
                    active: profileField.text.trim() !== ""
                    onClicked: { backend.saveProfile(profileField.text); profileField.text = ""; profileField.input.focus = false }
                }
            }

            Repeater {
                model: { var _ = extrasTab.version; return backend.getProfileNames() }
                delegate: Line {
                    id: profileLine
                    settingKey: "profiles"
                    name: modelData
                    // Delete stays out of the way until the row is pointed at
                    Action {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Delete"
                        tone: "danger"
                        active: profileLine.hovered
                        opacity: profileLine.hovered ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 120 } }
                        onClicked: backend.deleteProfile(modelData)
                    }
                    Action { anchors.verticalCenter: parent.verticalCenter; text: "Load"; onClicked: backend.loadProfile(modelData) }
                }
            }
            Item { width: 1; height: 14 }
            SectionLabel { label: "SAFETY" }
            Line {
                settingKey: "config_lock"
                name: "Lock Config File"
                Toggle {
                    anchors.verticalCenter: parent.verticalCenter
                    checked: { var _ = extrasTab.version; return backend.isConfigLocked() }
                    enabledLook: configConnected
                    onToggled: function (on) { backend.setConfigLocked(on) }
                }
            }
            Line {
                settingKey: "config_backup"
                name: "Restore Original Files"
                Quiet {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: { var _ = extrasTab.version; return !backend.hasBackup() }
                    text: "Available after your first Apply"
                }
                Action {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: { var _ = extrasTab.version; return backend.hasBackup() }
                    text: "Restore"
                    onClicked: backend.restoreBackup()
                }
            }
            ToggleLine { settingKey: "update_check"; name: "Check For Updates" }
            Line {
                settingKey: "app_reset"
                name: "Reset Config Editor"
                Quiet {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: extrasTab.resetArmed
                    text: "Game files are not touched"
                }
                Action {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: extrasTab.resetArmed
                    text: "Cancel"
                    tone: "quiet"
                    onClicked: extrasTab.resetArmed = false
                }
                Action {
                    anchors.verticalCenter: parent.verticalCenter
                    text: extrasTab.resetArmed ? "Reset" : "Reset..."
                    tone: extrasTab.resetArmed ? "danger" : "quiet"
                    onClicked: { if (extrasTab.resetArmed) { extrasTab.resetArmed = false; backend.resetApp() } else extrasTab.resetArmed = true }
                }
            }
        }
    }

    // Supplementary: the hovered or focused row's one-line description. Pinned to the
    // tab rather than the scrolling content, and blank when nothing is pointed at.
    Text {
        parent: extrasTab
        x: 12
        y: extrasTab.height - 22
        width: extrasTab.width - 24
        text: { var _ = extrasTab.version; return extrasTab.hintKey === "" ? "" : backend.getSettingShort(extrasTab.hintKey) }
        color: "#6f7686"
        font.family: "Gilmer Medium"
        font.pixelSize: 13
        elide: Text.ElideRight
    }

    // Only keys a person would actually bind a HUD toggle to
    function keyName(code) {
        if (code >= Qt.Key_F1 && code <= Qt.Key_F12) return "F" + (code - Qt.Key_F1 + 1);
        if (code >= Qt.Key_A && code <= Qt.Key_Z) return String.fromCharCode(code);
        if (code >= Qt.Key_0 && code <= Qt.Key_9) return String.fromCharCode(code);
        return "";
    }
}
