import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Dialogs
import QtQuick.Effects
import QtQuick.Window

ApplicationWindow {
    id: mainWindow
    visible: true
    width: 1440
    height: 1024
    flags: Qt.Window | Qt.FramelessWindowHint
    color: "#0b0d14"
    property bool splashActive: true

    // Bundled fonts — same look on PCs that don't have Gilmer installed
    FontLoader { source: Qt.resolvedUrl("fonts/GilmerBold.otf") }
    FontLoader { source: Qt.resolvedUrl("fonts/GilmerHeavy.otf") }
    FontLoader { source: Qt.resolvedUrl("fonts/GilmerMedium.otf") }

    // Update check result
    property string updateVersion: ""
    property string updateUrl: ""
    property string updateNotes: ""

    // A search result briefly marks the row it landed on
    property string highlightKey: ""
    Timer { id: highlightTimer; interval: 1500; onTriggered: mainWindow.highlightKey = "" }
    Timer { id: revealTimer; interval: 80; onTriggered: scrollToSetting(currentTab, mainWindow.highlightKey) }
    NumberAnimation { id: revealScroll; property: "contentY"; duration: 240; easing.type: Easing.OutCubic }

    function revealSetting(tab, key, row) {
        commandPalette.close();
        backend.switchTab(tab);
        backend.selectSetting(key);
        mainWindow.highlightKey = row ? row : key;
        highlightTimer.restart();
        revealTimer.restart();
    }

    function animateScroll(flick, to) {
        revealScroll.stop();
        revealScroll.target = flick;
        revealScroll.from = flick.contentY;
        revealScroll.to = to;
        revealScroll.start();
    }

    function scrollFlickTo(flick, content, key) {
        var limit = Math.max(0, flick.contentHeight - flick.height);
        for (var i = 0; i < content.children.length; i++) {
            var row = content.children[i];
            if (row.settingKey !== undefined && row.settingKey === key) {
                animateScroll(flick, Math.max(0, Math.min(limit, row.y - 40)));
                return;
            }
        }
    }

    function scrollToSetting(tab, key) {
        if (key === "") return;
        if (tab === "effects") scrollFlickTo(effectsTabFlickable, effectsTabContent, key);
        else if (tab === "display") scrollFlickTo(displayTabFlickable, displayTabContent, key);
        else if (tab === "extras") {
            var y = extrasTabContent.rowY(key);
            var limit = Math.max(0, extrasTabContent.contentHeight - extrasTabContent.height);
            if (y >= 0) animateScroll(extrasTabContent, Math.max(0, Math.min(limit, y - 40)));
        }
    }

    Shortcut { sequence: "Ctrl+K"; onActivated: commandPalette.show() }
    // Ctrl+S applies, but only when there is something to write and nothing modal is up
    Shortcut {
        sequence: "Ctrl+S"
        enabled: configConnected && backend.hasUnsavedChanges && !modalOpen
        onActivated: requestApply()
    }
    Shortcut {
        sequence: "Esc"
        enabled: (reviewPopup.open || sharePopup.open) && !modalOpen
        onActivated: { reviewPopup.open = false; sharePopup.open = false }
    }

    // Motion language: fast, restrained, always ease-out. Nothing overshoots.
    // Fast is hover and press, base is a state changing, slow is a panel arriving.
    readonly property int motionFast: 120
    readonly property int motionBase: 180
    readonly property int motionSlow: 240

    // The details panel swaps content rather than cutting to it
    property real detailsFade: 1
    property string detailsShownKey: ""
    // One background for a setting row, never two stacked: a search landing is strongest;
    // otherwise the selected row keeps a steady faint tint that hovering it does not add
    // to, and an unselected row takes the same tint only while hovered.
    function rowTint(key, hovered) {
        if (key !== undefined && key !== "" && key === highlightKey) return 0.10;
        var selected = backend.selectedSettingKey;
        var isSelected = key === selected
            || (key === "resolution" && (selected === "defaultres" || selected === "defaultresheight"));
        return (isSelected || hovered) ? 0.03 : 0;
    }
    function settleDetailsKey() {
        var key = backend.selectedSettingKey;
        if (key === "defaultres" || key === "defaultresheight") key = "resolution";
        if (key !== detailsShownKey) {
            detailsShownKey = key;
            detailsSwap.restart();
        }
    }
    SequentialAnimation {
        id: detailsSwap
        NumberAnimation { target: mainWindow; property: "detailsFade"; to: 0; duration: 60 }
        NumberAnimation { target: mainWindow; property: "detailsFade"; to: 1; duration: 150; easing.type: Easing.OutCubic }
    }

    // Any modal that should push the app back behind it
    property bool modalOpen: gameRunningDialog.open || resolutionHelp.open || commandPalette.open || sharePasteDialog.open
    property bool modalShowing: gameRunningDialog.visible || resolutionHelp.visible || commandPalette.visible || sharePasteDialog.visible
    // Small SVG icons are rasterized at their source size and then scaled with the rest
    // of the UI, so when uiScale enlarges it they are drawn from a larger source to stay
    // sharp. Never below 1, so at 1.0 and smaller they render exactly as they always have.
    readonly property real iconDensity: Math.max(1, backend.uiScale)
    Component.onCompleted: backend.checkForUpdate()

    // State management
    property string currentTab: "graphics"
    property string currentPreset: ""
    // The preset highlight slides only between two presets; to or from Custom it fades in place
    property bool presetSlide: false
    property int settingsVersion: 0
    property bool configConnected: backend.isConfigConnected
    property bool startupComplete: false

    // Sync preset and select SSAO after UI is fully initialized
    Timer {
        id: presetSyncTimer
        interval: 250
        running: true
        repeat: false
        onTriggered: {
            currentPreset = backend.activePreset
            backend.switchTab("graphics")
            backend.selectSetting("ssao_quality")
            settingsVersion++
            startupComplete = true
        }
    }

    // Re-select SSAO after config connects (delayed so TextInput updates settle first)
    Timer {
        id: postConnectResetTimer
        interval: 100
        repeat: false
        onTriggered: {
            backend.switchTab("graphics")
            backend.selectSetting("ssao_quality")
        }
    }
    
    // Apply. Apex rewrites videoconfig.txt when it closes, so warn while it is open.
    function doApply() {
        if (backend.applyConfig())
            applyButtonItem.showApplied();
        else
            errorNotificationPopup.show("Apply failed.\nYour changes are still marked unsaved.");
    }
    function requestApply() {
        if (!configConnected) {
            configFolderDialog.open();
            return;
        }
        if (backend.isGameRunning()) {
            gameRunningDialog.show();
            return;
        }
        doApply();
    }

    // One quiet control for a setting whose options are modes rather than amounts: a faint
    // borderless track, the chosen option a flat tint. Nothing slides or fades between
    // options; the choice simply is where it is. Resolution's mode picker uses this form.
    component SegmentBar: Item {
        property var options: []
        property int activeIndex: -1
        property int fontSize: 14
        property var labelFor: function (option) { return "" }
        property var subLabelFor: null
        signal picked(var option)

        width: 400
        height: subLabelFor ? 48 : 34
        property real segWidth: 400 / Math.max(1, options.length)

        Rectangle { anchors.fill: parent; radius: 8; color: "#ffffff"; opacity: 0.04 }
        Rectangle {
            visible: activeIndex >= 0
            x: segWidth * Math.max(0, activeIndex) + 2
            y: 2
            width: segWidth - 4
            height: parent.height - 4
            radius: 6
            color: Qt.rgba(0.239, 0.533, 0.769, 0.20)
        }
        Row {
            Repeater {
                model: options
                delegate: Item {
                    width: segWidth
                    height: parent.parent.height
                    property bool isActive: activeIndex === index
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        radius: 6
                        color: "#ffffff"
                        opacity: !parent.isActive && segHover.hovered ? 0.04 : 0
                    }
                    Column {
                        anchors.centerIn: parent
                        spacing: 2
                        Text {
                            text: labelFor(modelData)
                            color: isActive ? "#ffffff" : (segHover.hovered ? "#d6d9df" : "#9aa3b2")
                            font.family: "Gilmer Bold"
                            font.pixelSize: fontSize
                            font.weight: Font.Bold
                            anchors.horizontalCenter: parent.horizontalCenter
                        }
                        Text {
                            visible: subLabelFor !== null
                            text: subLabelFor ? subLabelFor(modelData) : ""
                            color: isActive ? "#9fc4e4" : "#5a6070"
                            font.family: "Gilmer Bold"
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            anchors.horizontalCenter: parent.horizontalCenter
                        }
                    }
                    HoverHandler { id: segHover }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: picked(modelData)
                    }
                }
            }
        }
    }

    // A setting's options when they are modes (Off / TSAA, Fullscreen / Borderless / Windowed).
    // Ordered amounts use StepTrack instead. Same quiet form as SegmentBar.
    component ChoiceBar: Item {
        id: choiceBar
        property string settingKey: ""
        // [{ label, choice, value }]: what it reads, what setSettingChoice takes, and what
        // getSettingValue returns for that option
        property var options: []
        property string currentValue: ""
        // False while the setting this one depends on is off
        property bool available: true
        // A control with its own setter (Target FPS) takes the pick instead of setSettingChoice
        property bool handlesPick: false
        signal picked(var option)
        property int segmentWidth: 80
        readonly property int activeIndex: {
            for (var i = 0; i < options.length; i++)
                if (options[i].value === currentValue) return i;
            return -1;
        }
        objectName: "choice_" + settingKey
        width: segmentWidth * options.length
        height: 34

        Rectangle { anchors.fill: parent; radius: 8; color: "#ffffff"; opacity: 0.04 }
        // The chosen option. Dimmer, not hidden, while unavailable, so the value stays readable
        Rectangle {
            visible: choiceBar.activeIndex >= 0
            x: choiceBar.segmentWidth * Math.max(0, choiceBar.activeIndex) + 2
            y: 2
            width: choiceBar.segmentWidth - 4
            height: choiceBar.height - 4
            radius: 6
            color: Qt.rgba(0.239, 0.533, 0.769, choiceBar.available ? 0.20 : 0.08)
        }
        Row {
            Repeater {
                model: choiceBar.options
                delegate: Item {
                    width: choiceBar.segmentWidth
                    height: choiceBar.height
                    readonly property bool active: choiceBar.activeIndex === index
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        radius: 6
                        color: "#ffffff"
                        opacity: choiceBar.available && !parent.active && segmentHover.hovered ? 0.04 : 0
                    }
                    Text {
                        anchors.centerIn: parent
                        text: modelData.label
                        color: !choiceBar.available ? "#6b7080"
                             : parent.active ? "#ffffff"
                             : segmentHover.hovered ? "#d6d9df" : "#9aa3b2"
                        font.family: "Gilmer Bold"
                        font.pixelSize: 14
                        font.weight: Font.Bold
                    }
                    HoverHandler { id: segmentHover; enabled: choiceBar.available }
                    MouseArea {
                        anchors.fill: parent
                        enabled: choiceBar.available
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (choiceBar.handlesPick) choiceBar.picked(modelData);
                            else backend.setSettingChoice(choiceBar.settingKey, modelData.choice);
                        }
                    }
                }
            }
        }
    }

    // Ordered steps on a track, for a setting whose options go from less to more (Texture
    // Detail, Shadow Quality, Decal Limit, Texture Streaming Budget). Stops are evenly
    // spaced: the order is real, the distance between them is not a claim.
    component StepTrack: Item {
        id: track
        property string settingKey: ""
        property var options: []
        property string currentValue: ""
        property bool available: true
        readonly property int activeIndex: {
            for (var i = 0; i < options.length; i++)
                if (options[i].value === currentValue) return i;
            return -1;
        }
        readonly property int inset: 8
        readonly property real stepGap: options.length > 1 ? (width - 2 * inset) / (options.length - 1) : 0
        function stopX(i) { return inset + i * stepGap }
        objectName: "track_" + settingKey
        width: 470
        height: 36

        Rectangle { x: track.inset; y: 9; width: track.width - 2 * track.inset; height: 2; radius: 1; color: "#232a37" }
        // Filled up to the chosen step. It follows the marker when the value changes (a preset,
        // say), so the move reads as a move rather than a jump.
        Rectangle {
            x: track.inset
            y: 9
            height: 2
            radius: 1
            visible: track.activeIndex > 0
            color: track.available ? "#3d88c4" : "#2a4257"
            width: Math.max(0, track.stopX(Math.max(0, track.activeIndex)) - track.inset)
            Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        }
        Repeater {
            model: track.options
            delegate: Item {
                x: track.stopX(index) - 36
                width: 72
                height: track.height
                readonly property bool active: track.activeIndex === index
                readonly property bool reached: track.activeIndex >= 0 && index <= track.activeIndex
                readonly property bool hovered: track.available && trackArea.hoverIndex === index
                // A small stop; the chosen value is shown by the marker below, not by this
                Rectangle {
                    x: 36 - width / 2
                    y: 10 - height / 2
                    width: parent.hovered && !parent.active ? 8 : 6
                    height: width
                    radius: width / 2
                    color: parent.reached ? (track.available ? "#3d88c4" : "#2a4257") : "#2f3645"
                }
                Text {
                    // First and last labels line up with the track's ends; the rest centre on their stop
                    x: index === 0 ? 36 - track.inset
                     : index === track.options.length - 1 ? 36 + track.inset - width
                     : 36 - width / 2
                    y: 19
                    text: modelData.label
                    color: !track.available ? "#5f6675"
                         : parent.active ? "#ffffff" : (parent.hovered ? "#d6d9df" : "#6f7686")
                    font.family: "Gilmer Bold"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }
            }
        }
        // The chosen value: one marker that moves between stops
        Rectangle {
            visible: track.activeIndex >= 0
            x: track.stopX(Math.max(0, track.activeIndex)) - width / 2
            y: 10 - height / 2
            width: 12
            height: 12
            radius: 6
            color: "#ffffff"
            border.color: track.available ? "#3d88c4" : "#2a4257"
            border.width: 3
            opacity: track.available ? 1 : 0.7
            Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        }

        // One area over the whole track instead of an island per stop: every x belongs to
        // the stop nearest it, so there is nothing between them that does not answer, and
        // holding the button runs along the track the way a slider does.
        MouseArea {
            id: trackArea
            anchors.fill: parent
            enabled: track.available
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            property int hoverIndex: -1
            // What this press has already set, so a drag writes once per stop it passes.
            // Deliberately not compared against track.activeIndex: that comes back through
            // a binding, which has not necessarily caught up within the same press.
            property int lastPicked: -1

            function indexAt(px) {
                if (track.options.length < 2) return 0;
                var i = Math.round((px - track.inset) / track.stepGap);
                return Math.max(0, Math.min(track.options.length - 1, i));
            }
            function pick(px) {
                var i = indexAt(px);
                if (i === lastPicked) return;
                lastPicked = i;
                backend.setSettingChoice(track.settingKey, track.options[i].choice);
            }

            onPressed: { lastPicked = -1; pick(mouseX) }
            onReleased: lastPicked = -1
            onPositionChanged: {
                hoverIndex = indexAt(mouseX);
                if (pressed) pick(mouseX);
            }
            onExited: hoverIndex = -1
        }
    }

    // Dismiss focus from resolution text inputs
    function dismissTextInputFocus() {
        if (resWidthInput.activeFocus) resWidthInput.focus = false;
        if (resHeightInput.activeFocus) resHeightInput.focus = false;
        extrasTabContent.dismissInputFocus();
    }

    Connections {
        target: backend
        function onCurrentTabChanged(tab) { currentTab = tab; dismissTextInputFocus(); }
        function onCurrentPresetChanged(preset) {
            presetSlide = currentPreset !== "" && currentPreset !== "Custom" && preset !== "Custom";
            currentPreset = preset;
            dismissTextInputFocus();
        }
        function onSettingsChanged() { settingsVersion++ }
        function onExtrasChanged() { settingsVersion++ }
        function onProfilesChanged() { settingsVersion++ }
        function onUpdateAvailable(version, url, notes) { updateVersion = version; updateUrl = url; updateNotes = notes }
        function onConfigConnectedChanged(connected) {
            configConnected = connected;
            if (connected && startupComplete) {
                postConnectResetTimer.start();
            }
        }
        // Keys that own a text field. Selecting one of these is what happens when the user
        // clicks into that field, so dismissing focus here would fight them for it.
        readonly property var inputOwningKeys: ["defaultres", "defaultresheight", "fps_cap", "reticle_color", "profiles", "dvs_target_fps"]
        function onSelectedSettingChanged(key) {
            // Judged once the backend call has returned, on the setting the panel describes:
            // a key passed through on the way, or Width and Height inside Resolution, is still
            // the same setting and updates in place instead of replaying the entrance
            Qt.callLater(mainWindow.settleDetailsKey);
            if (inputOwningKeys.indexOf(key) < 0) {
                dismissTextInputFocus();
            }
        }
        function onShowSuccessNotification(message) { successNotificationPopup.show(message) }
        function onShowErrorNotification(message) { errorNotificationPopup.show(message) }
        function onShowInfoNotification(message) { notify(message, "info") }
    }
    
    // Folder Dialog for selecting Apex config root folder
    FolderDialog {
        id: configFolderDialog
        title: "Select Apex Config Folder"
        currentFolder: "file:///" + backend.getDefaultConfigFolder()

        onAccepted: {
            var path = configFolderDialog.selectedFolder.toString()
            path = path.replace(/^file:\/\/\//, "")
            var error = backend.setRootFolder(path)
            settingsVersion++
            if (error === "") {
                successNotificationPopup.show("Connected to Apex.\nSettings loaded from your config files.")
            } else {
                notificationPopup.show("That folder can't be used.\n" + error.split("\n").join(". ") + ". Pick Saved Games\\Respawn\\Apex.")
            }
        }
    }
    
    // Share > Import settings from file. A saved share file, or an Export from an older version.
    FileDialog {
        id: importFileDialog
        title: "Open Settings File"
        nameFilters: ["Settings files (*.txt)", "All files (*)"]
        currentFolder: "file:///" + (Qt.platform.os === "windows" ? "C:/Users/" : "/home/")

        onAccepted: {
            var path = importFileDialog.selectedFile.toString().replace(/^file:\/\/\//, "")
            shareImported(backend.importSettingsFile(path))
        }
    }

    // Share > Save settings to file
    FileDialog {
        id: exportFileDialog
        title: "Save Settings"
        fileMode: FileDialog.SaveFile
        nameFilters: ["Settings files (*.txt)", "All files (*)"]
        currentFolder: "file:///" + (Qt.platform.os === "windows" ? "C:/Users/" : "/home/")
        defaultSuffix: "txt"

        onAccepted: {
            backend.saveShareFile(exportFileDialog.selectedFile.toString().replace(/^file:\/\/\//, ""))
        }
    }

    // What every import ends in: the values wait in Review, nothing is applied
    function shareImported(result) {
        if (!result.ok) {
            errorNotificationPopup.show(result.error);
            return;
        }
        if (!backend.hasUnsavedChanges) {
            successNotificationPopup.show("Nothing to change.\nThose settings already match yours.");
            return;
        }
        reviewPopup.open = true;
        successNotificationPopup.show("Imported " + result.count + (result.count === 1 ? " setting" : " settings")
            + (result.skipped ? ", skipped " + result.skipped : "") + ".\nCheck Review, then Apply.");
    }

    // Game Exe FileDialog for locating ApexLauncher.exe
    FileDialog {
        id: gameExeDialog
        title: "Locate r5apex.exe"
        nameFilters: ["All Files (*)", "Apex Legends (r5apex*.exe)"]
        currentFolder: "file:///" + backend.getDefaultGameFolder()
        
        onAccepted: {
            var path = gameExeDialog.selectedFile.toString()
            // Remove file:/// prefix
            path = path.replace(/^file:\/\/\//, "")
            backend.setGameExePath(path)
            settingsVersion++
        }
    }
    
    // Connect backend signal to open game exe dialog
    Connections {
        target: backend
        function onGamePathRequested() {
            gameExeDialog.open()
        }
    }
    
    // Every result message is one toast. The first line is the headline, the rest detail.
    // A dot says what kind: green done, red went wrong, blue for information.
    ListModel { id: toastModel }
    property int toastSerial: 0
    // A toast is removed from the model only after it has animated out, so
    // dismissing one marks it and the delegate calls back when it has finished.
    function removeToast(serial) {
        for (var i = 0; i < toastModel.count; i++) {
            if (toastModel.get(i).serial === serial) { toastModel.remove(i); return; }
        }
    }

    function notify(message, tone) {
        var lines = String(message).split("\n");
        toastSerial += 1;
        toastModel.append({ serial: toastSerial, title: lines[0], body: lines.slice(1).join(" "),
                            tone: tone || "info", dismissing: false });
        // At most three on screen. The oldest leaves the same way a clicked one does,
        // rather than disappearing mid-animation.
        var live = 0;
        for (var i = toastModel.count - 1; i >= 0; i--) {
            if (toastModel.get(i).dismissing) continue;
            live += 1;
            if (live > 3) dismissToast(toastModel.get(i).serial);
        }
    }
    function dismissToast(serial) {
        for (var i = 0; i < toastModel.count; i++) {
            if (toastModel.get(i).serial === serial) {
                if (!toastModel.get(i).dismissing) toastModel.setProperty(i, "dismissing", true);
                return;
            }
        }
    }

    // Older call sites keep their names
    QtObject { id: notificationPopup; function show(message) { notify(message, "error") } }
    QtObject { id: successNotificationPopup; function show(message) { notify(message, "success") } }
    QtObject { id: errorNotificationPopup; function show(message) { notify(message, "error") } }

    Column {
        id: toastStack
        z: 10002
        width: 320
        x: parent.width - width - 20
        y: parent.height - height - 20 - (welcomePopup.visible ? welcomePopup.height + 10 : 0)
        spacing: 10
        Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

        Repeater {
            model: toastModel
            delegate: Rectangle {
                id: toastCard
                width: toastStack.width
                radius: 12
                color: "#161b25"

                // Arrive: fade in. Leave: fade, then collapse the space so the toasts below
                // move up instead of jumping.
                property bool entered: false
                readonly property bool leaving: model.dismissing === true
                height: leaving ? 0 : toastText.implicitHeight + 28
                opacity: (entered && !leaving) ? 0.97 : 0

                Component.onCompleted: entered = true
                onLeavingChanged: if (leaving) leaveTimer.start()
                Timer { id: leaveTimer; interval: 260; onTriggered: removeToast(model.serial) }

                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on height {
                    SequentialAnimation {
                        PauseAnimation { duration: 120 }
                        NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                    }
                }

                Timer {
                    interval: model.tone === "error" ? 5500 : 3500
                    running: !toastCard.leaving
                    onTriggered: dismissToast(model.serial)
                }
                clip: true
                Rectangle {
                    x: 16
                    y: 19
                    width: 8
                    height: 8
                    radius: 4
                    color: model.tone === "success" ? "#4cbf5a" : (model.tone === "error" ? "#e5484d" : "#4a9ae0")
                }
                Column {
                    id: toastText
                    x: 36
                    y: 14
                    width: parent.width - 52
                    spacing: 3
                    Text {
                        width: parent.width
                        text: model.title
                        color: "#ffffff"
                        wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        font.family: "Gilmer Bold"
                        font.pixelSize: 14
                        font.weight: Font.Bold
                    }
                    Text {
                        width: parent.width
                        visible: model.body !== ""
                        text: model.body
                        color: "#9aa3b2"
                        wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        font.family: "Gilmer Bold"
                        font.pixelSize: 12
                        font.weight: Font.Bold
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: dismissToast(model.serial)
                }
            }
        }
    }

    // Clicking anywhere outside Review or Share closes them
    MouseArea {
        anchors.fill: parent
        z: 8990
        visible: reviewPopup.open || sharePopup.open
        onClicked: { reviewPopup.open = false; sharePopup.open = false }
    }

    // Review: what Apply will write, one row per setting, readable names first
    Popover {
        id: reviewPopup
        property bool confirmDiscard: false
        property var items: backend.unsavedChangeItems
        onOpenChanged: if (!open) confirmDiscard = false
        Connections {
            target: backend
            function onUnsavedChangesChanged() { if (!backend.hasUnsavedChanges) reviewPopup.open = false }
        }
        Connections {
            target: mainWindow
            function onModalOpenChanged() { if (mainWindow.modalOpen) reviewPopup.open = false }
        }

        x: rectangle_2.x + rectangle_2.width - width
        y: rectangle_2.y + rectangle_2.height + 10
        width: 480
        height: reviewHead.height + reviewList.height + reviewFoot.height

        Item {
            id: reviewHead
            width: parent.width
            height: 70
            Text {
                x: 22
                y: 17
                text: "Review changes"
                color: "#ffffff"
                font.family: "Gilmer Bold"
                font.pixelSize: 17
                font.weight: Font.Bold
            }
            Text {
                x: 22
                y: 42
                text: "Nothing is written until you press Apply"
                color: "#6f7686"
                font.family: "Gilmer Bold"
                font.pixelSize: 12
                font.weight: Font.Bold
            }
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: "#ffffff"; opacity: 0.06 }
        }

        Flickable {
            id: reviewList
            y: reviewHead.height
            width: parent.width
            height: Math.min(reviewRows.implicitHeight, 520)
            contentHeight: reviewRows.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height

            Column {
                id: reviewRows
                width: reviewList.width
                topPadding: 4
                bottomPadding: 8
                Repeater {
                    model: reviewPopup.items
                    delegate: Column {
                        width: reviewRows.width
                        property bool firstOfFile: index === 0 || reviewPopup.items[index - 1].file !== modelData.file
                        // The file these rows write, as a quiet divider
                        Item {
                            visible: parent.firstOfFile
                            width: parent.width
                            height: visible ? 32 : 0
                            Text {
                                id: reviewFileLabel
                                x: 22
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 6
                                text: modelData.file
                                color: "#6b7385"
                                font.family: "Consolas"
                                font.pixelSize: 11
                            }
                            Rectangle {
                                anchors.left: reviewFileLabel.right
                                anchors.leftMargin: 10
                                anchors.right: parent.right
                                anchors.rightMargin: 22
                                anchors.verticalCenter: reviewFileLabel.verticalCenter
                                height: 1
                                color: "#ffffff"
                                opacity: 0.05
                            }
                        }
                        Item {
                            width: parent.width
                            height: 52
                            HoverHandler { id: changeHover }
                            Rectangle {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                radius: 8
                                color: "#ffffff"
                                opacity: changeHover.hovered ? 0.035 : 0
                                Behavior on opacity { NumberAnimation { duration: motionFast } }
                            }
                            Text {
                                x: 22
                                y: 9
                                width: parent.width - valueRow.width - undoButton.width - 72
                                text: modelData.name
                                color: "#e8ecf3"
                                elide: Text.ElideRight
                                font.family: "Gilmer Bold"
                                font.pixelSize: 14
                                font.weight: Font.Bold
                            }
                            Text {
                                x: 22
                                y: 30
                                width: parent.width - valueRow.width - undoButton.width - 72
                                text: modelData.detail
                                color: "#586071"
                                elide: Text.ElideRight
                                font.family: "Consolas"
                                font.pixelSize: 11
                            }
                            Row {
                                id: valueRow
                                anchors.right: undoButton.left
                                anchors.rightMargin: 14
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 7
                                Text { anchors.verticalCenter: parent.verticalCenter; text: modelData.before; color: "#6f7686"; font.family: "Gilmer Bold"; font.pixelSize: 13; font.weight: Font.Bold }
                                Text { anchors.verticalCenter: parent.verticalCenter; text: "→"; color: "#4a5162"; font.pixelSize: 13 }
                                Text { anchors.verticalCenter: parent.verticalCenter; text: modelData.after; color: "#ffffff"; font.family: "Gilmer Bold"; font.pixelSize: 13; font.weight: Font.Bold }
                            }
                            Rectangle {
                                id: undoButton
                                anchors.right: parent.right
                                anchors.rightMargin: 18
                                anchors.verticalCenter: parent.verticalCenter
                                width: undoText.implicitWidth + 20
                                height: 26
                                radius: 6
                                color: undoHover.containsMouse ? "#232a38" : "transparent"
                                border.color: undoHover.containsMouse ? "#343c4d" : "#242b37"
                                border.width: 0
                                Behavior on color { ColorAnimation { duration: motionFast } }
                                Text {
                                    id: undoText
                                    anchors.centerIn: parent
                                    text: "Undo"
                                    color: undoHover.containsMouse ? "#ffffff" : "#8a92a2"
                                    font.family: "Gilmer Bold"
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                }
                                MouseArea {
                                    id: undoHover
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: backend.revertUnsavedChange(modelData.id)
                                }
                            }
                        }
                    }
                }
            }
        }
        // A soft fade at the bottom edge while more rows are below
        Rectangle {
            x: 1
            y: reviewList.y + reviewList.height - height
            width: parent.width - 2
            height: 28
            visible: reviewList.interactive
            opacity: reviewList.atYEnd ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: motionFast } }
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#00141922" }
                GradientStop { position: 1.0; color: "#141922" }
            }
        }
        // Where the list is, only when it is longer than the panel
        Rectangle {
            visible: reviewList.interactive
            x: parent.width - 7
            y: reviewList.y + 4 + reviewList.visibleArea.yPosition * (reviewList.height - 8)
            width: 3
            height: Math.max(24, reviewList.visibleArea.heightRatio * (reviewList.height - 8))
            radius: 2
            color: "#ffffff"
            opacity: 0.2
        }

        Item {
            id: reviewFoot
            y: reviewHead.height + reviewList.height
            width: parent.width
            height: 62
            // A darker footer, so the actions stay put and read as separate from the list
            Rectangle { x: 1; y: 0; width: parent.width - 2; height: parent.height - 1; radius: 11; color: "#10141b" }
            Rectangle { x: 1; y: 0; width: parent.width - 2; height: 16; color: "#10141b" }
            Rectangle { width: parent.width; height: 1; color: "#ffffff"; opacity: 0.06 }

            // Discard is not undoable, so it asks right here first
            Row {
                x: 22
                anchors.verticalCenter: parent.verticalCenter
                spacing: 16
                Text {
                    visible: !reviewPopup.confirmDiscard
                    text: "Discard all"
                    color: discardAllHover.containsMouse ? "#ff9a8c" : "#e2705f"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    Behavior on color { ColorAnimation { duration: motionFast } }
                    MouseArea {
                        id: discardAllHover
                        anchors.fill: parent
                        anchors.margins: -8
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: reviewPopup.confirmDiscard = true
                    }
                }
                Text {
                    visible: reviewPopup.confirmDiscard
                    text: "Discard every change?"
                    color: "#c8cdd6"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 13
                    font.weight: Font.Bold
                }
                Text {
                    visible: reviewPopup.confirmDiscard
                    text: "Discard"
                    color: confirmDiscardHover.containsMouse ? "#ff9a8c" : "#e2705f"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    MouseArea {
                        id: confirmDiscardHover
                        anchors.fill: parent
                        anchors.margins: -8
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { reviewPopup.open = false; backend.discardChanges() }
                    }
                }
                Text {
                    visible: reviewPopup.confirmDiscard
                    text: "Keep"
                    color: cancelDiscardHover.containsMouse ? "#ffffff" : "#8a92a2"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    MouseArea {
                        id: cancelDiscardHover
                        anchors.fill: parent
                        anchors.margins: -8
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: reviewPopup.confirmDiscard = false
                    }
                }
            }

            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                width: footApplyText.implicitWidth + 30
                height: 36
                radius: 8
                color: footApplyHover.containsMouse ? "#3d88c4" : "#3579b1"
                Behavior on color { ColorAnimation { duration: motionFast } }
                Text {
                    id: footApplyText
                    anchors.centerIn: parent
                    text: applyButtonItem.label
                    color: "#ffffff"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 14
                    font.weight: Font.Bold
                }
                MouseArea {
                    id: footApplyHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { reviewPopup.open = false; requestApply() }
                }
            }
        }
    }

    // Share: one place for everything that moves settings in or out of the editor.
    // A settings code is the text form, a file is the same thing saved to disk.
    Popover {
        id: sharePopup
        Connections {
            target: mainWindow
            function onModalOpenChanged() { if (mainWindow.modalOpen) sharePopup.open = false }
        }
        x: rectangle_2.x + 6
        y: rectangle_2.y + rectangle_2.height + 10
        width: 230
        height: shareColumn.implicitHeight

        Column {
            id: shareColumn
            width: parent.width
            topPadding: 6
            bottomPadding: 8
            Repeater {
                model: [
                    { heading: "Settings code" },
                    { label: "Copy code", icon: "images/share_copy.svg", action: "copy" },
                    { label: "Paste code…", icon: "images/share_paste.svg", action: "paste" },
                    { heading: "File" },
                    { label: "Save to file…", icon: "images/share_save.svg", action: "save" },
                    { label: "Open file…", icon: "images/share_open.svg", action: "import" }
                ]
                delegate: Item {
                    readonly property bool isHeading: modelData.heading !== undefined
                    width: shareColumn.width
                    height: isHeading ? (index === 0 ? 30 : 36) : 38
                    Text {
                        visible: parent.isHeading
                        x: 18
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 7
                        text: parent.isHeading ? modelData.heading.toUpperCase() : ""
                        color: "#5a6172"
                        font.family: "Gilmer Bold"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 1.8
                    }
                    Rectangle {
                        visible: !parent.isHeading
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        radius: 8
                        color: "#ffffff"
                        opacity: shareItemHover.containsMouse ? 0.06 : 0
                        Behavior on opacity { NumberAnimation { duration: motionFast } }
                    }
                    Image {
                        visible: !parent.isHeading
                        x: 18
                        anchors.verticalCenter: parent.verticalCenter
                        width: 18
                        height: 18
                        sourceSize.width: 36
                        sourceSize.height: 36
                        source: parent.isHeading ? "" : modelData.icon
                        opacity: shareItemHover.containsMouse ? 1 : 0.65
                        Behavior on opacity { NumberAnimation { duration: motionFast } }
                    }
                    Text {
                        visible: !parent.isHeading
                        x: 48
                        anchors.verticalCenter: parent.verticalCenter
                        text: parent.isHeading ? "" : modelData.label
                        color: shareItemHover.containsMouse ? "#ffffff" : "#c8cdd6"
                        font.family: "Gilmer Bold"
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        Behavior on color { ColorAnimation { duration: motionFast } }
                    }
                    MouseArea {
                        id: shareItemHover
                        visible: !parent.isHeading
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            sharePopup.open = false;
                            if (modelData.action === "copy") backend.copyShareCode();
                            else if (modelData.action === "paste") sharePasteDialog.show();
                            else if (modelData.action === "save") exportFileDialog.open();
                            else importFileDialog.open();
                        }
                    }
                }
            }
        }
    }

    // Something else wrote the config files while edits were queued. Never settled
    // silently, but never in the way either: the banner waits at the bottom of the
    // settings column until Keep my edits or Reload from disk is picked.
    Rectangle {
        id: diskBanner
        property bool pending: configConnected && backend.hasDiskChange
        z: 8500
        x: 264
        width: 532
        height: diskBannerRow.implicitHeight + 28
        y: pending ? parent.height - height - 22 : parent.height + 10
        Behavior on y { NumberAnimation { duration: motionSlow; easing.type: Easing.OutCubic } }
        visible: y < parent.height
        radius: 12
        color: "#161b25"

        MouseArea { anchors.fill: parent }

        Row {
            id: diskBannerRow
            x: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 12

            Rectangle {
                width: 8
                height: 8
                radius: 4
                color: "#e0b050"
                anchors.verticalCenter: parent.verticalCenter
            }
            Column {
                width: 532 - 16 - 8 - 12 - diskBannerActions.width - 28
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3
                Text {
                    width: parent.width
                    text: backend.diskChangedFiles.join(" and ") + " changed"
                    color: "#ffffff"
                    wrapMode: Text.WordWrap
                    font.family: "Gilmer Bold"
                    font.pixelSize: 14
                    font.weight: Font.Bold
                }
                Text {
                    width: parent.width
                    text: {
                        var count = backend.unsavedChangeCount;
                        return "Apex or another program saved it. Your " + (count === 1 ? "1 change is" : count + " changes are") + " still queued.";
                    }
                    color: "#7d8596"
                    wrapMode: Text.WordWrap
                    font.family: "Gilmer Medium"
                    font.pixelSize: 13
                }
            }
            Row {
                id: diskBannerActions
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Rectangle {
                    width: keepText.implicitWidth + 24
                    height: 32
                    radius: 8
                    color: keepHover.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.06)
                    Behavior on color { ColorAnimation { duration: 150 } }
                    Text {
                        id: keepText
                        anchors.centerIn: parent
                        text: "Keep my edits"
                        color: keepHover.containsMouse ? "#ffffff" : "#c8cdd6"
                        font.family: "Gilmer Bold"
                        font.pixelSize: 13
                        font.weight: Font.Bold
                    }
                    MouseArea {
                        id: keepHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: backend.keepPendingEdits()
                    }
                }
                Rectangle {
                    width: reloadText.implicitWidth + 24
                    height: 32
                    radius: 8
                    color: reloadHover.containsMouse ? "#3d88c4" : "#3579b1"
                    Behavior on color { ColorAnimation { duration: 150 } }
                    Text {
                        id: reloadText
                        anchors.centerIn: parent
                        text: "Reload from disk"
                        color: "#ffffff"
                        font.family: "Gilmer Bold"
                        font.pixelSize: 13
                        font.weight: Font.Bold
                    }
                    MouseArea {
                        id: reloadHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: backend.discardChanges()
                    }
                }
            }
        }
    }

    // Getting-started checklist (bottom right). Its own surface, not a toast: a toast
    // is a passing result, this stays until setup is done. Same surface as the toasts.
    // One line per step; only the current step is bright and carries its action.
    Rectangle {
        id: welcomePopup
        x: parent.width - width - 20
        y: parent.height - height - 20
        width: 320
        height: allDone ? 58 : 154
        color: "#161b25"
        radius: 12
        z: 9999

        property bool welcomeReady: false
        property bool stepFolder: configConnected
        property bool stepExe: { var _ = settingsVersion; return backend.isGameExeSet() }
        property bool stepApply: { var _ = settingsVersion; return backend.hasAppliedOnce() }
        property bool dismissed: { var _ = settingsVersion; return backend.isWelcomeDismissed() }
        property bool allDone: stepFolder && stepExe && stepApply
        // Apply is inert until there is something to write, so the last step only asks
        // for it once it can actually be pressed.
        property bool canApplyNow: configConnected && backend.hasUnsavedChanges
        // Stay up for the closing line rather than vanishing the moment the last tick lands
        property bool shouldShow: welcomeReady && !dismissed

        opacity: shouldShow ? 0.97 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: motionBase } }

        // If setup was already finished when the panel appeared, onAllDoneChanged never
        // fires, so start the closing timer here too or the last line would never leave.
        Timer {
            id: welcomeDelayTimer
            interval: 400
            running: true
            onTriggered: {
                welcomePopup.welcomeReady = true;
                if (welcomePopup.allDone) lingerTimer.start();
            }
        }
        onAllDoneChanged: if (allDone && welcomeReady) lingerTimer.start()
        Timer { id: lingerTimer; interval: 1800; onTriggered: backend.dismissWelcome() }

        // The closing line, once every step is done
        Row {
            x: 18
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10
            visible: welcomePopup.allDone
            Image {
                width: 18; height: 18
                sourceSize.width: 36 * iconDensity; sourceSize.height: 36 * iconDensity
                source: "images/check.svg"
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: "You're ready"
                color: "#ffffff"
                font.family: "Gilmer Bold"; font.pixelSize: 15; font.weight: Font.Bold
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        Text {
            x: 18; y: 16
            visible: !welcomePopup.allDone
            text: "Get started"
            color: "#ffffff"
            font.family: "Gilmer Bold"; font.pixelSize: 14; font.weight: Font.Bold
        }
        Text {
            x: parent.width - 30; y: welcomePopup.allDone ? 16 : 8
            text: "\u00d7"
            color: closeWelcome.containsMouse ? "#ffffff" : "#5a6070"
            font.pixelSize: 20
            MouseArea { id: closeWelcome; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: backend.dismissWelcome() }
        }

        Column {
            x: 18; y: 46
            width: parent.width - 36
            visible: !welcomePopup.allDone
            Repeater {
                model: [
                    { label: "Connect your Apex folder", action: "Connect", key: "folder" },
                    { label: "Find the game", action: "Find game", key: "exe" },
                    { label: "Apply your changes", action: "Apply", key: "apply" }
                ]
                delegate: Item {
                    width: parent.width
                    height: 34
                    property bool done: modelData.key === "folder" ? welcomePopup.stepFolder : (modelData.key === "exe" ? welcomePopup.stepExe : welcomePopup.stepApply)
                    property bool current: !done && (modelData.key === "folder" || (modelData.key === "exe" && welcomePopup.stepFolder) || (modelData.key === "apply" && welcomePopup.stepFolder && welcomePopup.stepExe))
                    // Apply can only be asked for when it is live. Until then the step
                    // says what to do first, and clicking it does nothing.
                    property bool actionable: !done && (modelData.key !== "apply" || welcomePopup.canApplyNow)
                    property string stepLabel: modelData.key !== "apply" || welcomePopup.canApplyNow || done
                                               ? modelData.label : "Change a setting, then Apply"
                    Image {
                        visible: done
                        width: 14; height: 14
                        sourceSize.width: 28 * iconDensity; sourceSize.height: 28 * iconDensity
                        source: "images/check.svg"
                        opacity: 0.8
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Rectangle {
                        visible: !done
                        x: 4
                        width: 6; height: 6; radius: 3
                        color: current ? "#3d88c4" : "#3a3d45"
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        x: 24
                        anchors.verticalCenter: parent.verticalCenter
                        text: stepLabel
                        color: done ? "#6f7686" : (current ? "#ffffff" : "#8a92a2")
                        font.family: "Gilmer Bold"; font.pixelSize: 13; font.weight: Font.Bold
                    }
                    Text {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        visible: current && actionable
                        text: modelData.action
                        color: stepHover.containsMouse ? "#6aaee4" : "#3d88c4"
                        font.family: "Gilmer Bold"; font.pixelSize: 13; font.weight: Font.Bold
                    }
                    MouseArea {
                        id: stepHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: actionable ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: {
                            if (!actionable) return;
                            if (modelData.key === "folder") configFolderDialog.open();
                            else if (modelData.key === "exe") { if (!backend.autoDetectGame()) gameExeDialog.open(); }
                            else if (modelData.key === "apply") { requestApply(); }
                        }
                    }
                }
            }
        }
    }

    // A sidebar tab icon. Every icon renders at one size, centred on its row. White and
    // quiet at rest, brighter on hover, and the accent version crossfades in when the tab
    // is selected.
    component NavIcon: Item {
        id: navIcon
        property string name: ""
        property bool selected: false
        property bool hovered: false
        x: 14
        y: 34
        width: 24
        height: 24
        Image {
            anchors.fill: parent
            sourceSize.width: 48
            sourceSize.height: 48
            source: "images/nav_" + navIcon.name + ".svg"
            opacity: navIcon.selected ? 0 : (navIcon.hovered ? 0.9 : 0.6)
            Behavior on opacity { NumberAnimation { duration: motionBase; easing.type: Easing.OutCubic } }
        }
        Image {
            anchors.fill: parent
            sourceSize.width: 48
            sourceSize.height: 48
            source: "images/nav_" + navIcon.name + "_on.svg"
            opacity: navIcon.selected ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: motionBase; easing.type: Easing.OutCubic } }
        }
    }

    // Popovers that hang off the top bar (Review, Share). A lighter surface and one soft
    // shadow lift them off the panels behind, and they drop in rather than appear.
    component Popover: Item {
        id: pop
        property bool open: false
        default property alias content: popBody.data
        z: 9000
        visible: opacity > 0.001
        opacity: open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: motionFast; easing.type: Easing.OutCubic } }

        Rectangle {
            id: popShadowShape
            anchors.fill: parent
            anchors.topMargin: 14
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            radius: 14
            color: "#000000"
            visible: false
        }
        MultiEffect {
            anchors.fill: popShadowShape
            source: popShadowShape
            autoPaddingEnabled: true
            blurEnabled: true
            blur: 1.0
            blurMax: 48
            opacity: 0.8
        }
        Rectangle {
            anchors.fill: parent
            radius: 12
            color: "#161b25"
        }
        // A faint top highlight, so the edge reads as raised rather than outlined
        Rectangle { x: 14; y: 1; width: parent.width - 28; height: 1; color: "#ffffff"; opacity: 0.06 }
        // Clicks on the card stay on the card
        MouseArea { anchors.fill: parent }
        Item { id: popBody; anchors.fill: parent }
    }

    // The one modal surface in the app. Backdrop, frosted card, motion and dismissal all
    // live here, so the two modals cannot drift apart again.
    component ModalSurface: Item {
        id: surface
        property bool open: false
        property int cardWidth: 450
        signal dismissed()
        default property alias content: cardColumn.data

        anchors.fill: parent
        visible: opacity > 0.001
        opacity: open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: motionFast; easing.type: Easing.OutQuad } }

        function show() { surface.open = true }
        function close() { surface.open = false }

        // Swallows clicks, hover and wheel, so nothing behind the modal reacts
        Rectangle {
            anchors.fill: parent
            color: "#05070b"
            opacity: 0.50
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.AllButtons
                cursorShape: Qt.ArrowCursor
                onClicked: surface.dismissed()
            }
            WheelHandler { onWheel: function (event) { event.accepted = true } }
        }

        Rectangle {
            width: surface.cardWidth
            height: cardColumn.height + 60
            anchors.centerIn: parent
            radius: 12
            color: "#11151d"
            opacity: 0.96
            MouseArea { anchors.fill: parent }

            Column {
                id: cardColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 30
                spacing: 14
            }
        }
    }

    // Command palette. Ctrl+K anywhere, or Search at the top of the sidebar.
    ModalSurface {
        id: commandPalette
        z: 10060
        cardWidth: 540
        onDismissed: close()

        property var results: []
        property int cursor: 0
        onResultsChanged: paletteFlick.contentY = 0
        // Keyboard moves keep the chosen row inside the scrolling area
        onCursorChanged: {
            var row = paletteRepeater.itemAt(cursor);
            if (!row) return;
            if (row.y < paletteFlick.contentY)
                paletteFlick.contentY = Math.max(0, row.y - 2);
            else if (row.y + row.height > paletteFlick.contentY + paletteFlick.height)
                paletteFlick.contentY = Math.min(paletteFlick.contentHeight - paletteFlick.height,
                                                 row.y + row.height - paletteFlick.height + 2);
        }

        onOpenChanged: {
            if (open) {
                paletteInput.text = "";
                commandPalette.results = backend.searchSettings("");
                commandPalette.cursor = 0;
                paletteInput.forceActiveFocus();
            }
        }
        function choose(index) {
            if (index < 0 || index >= results.length) return;
            var item = results[index];
            if (item.kind !== "action") {
                revealSetting(item.tab, item.key, item.row);
                return;
            }
            close();
            if (item.action === "apply") requestApply();
            else if (item.action === "review") reviewPopup.open = true;
            else if (item.action === "launch") backend.launchGame("");
            else if (item.action === "copy") backend.copyShareCode();
            else if (item.action === "paste") sharePasteDialog.show();
            else if (item.action === "save") exportFileDialog.open();
            else if (item.action === "import") importFileDialog.open();
            else if (item.action === "connect") configFolderDialog.open();
            else if (item.action.indexOf("preset:") === 0) backend.applyPreset(item.action.substring(7));
        }

        Row {
            width: parent.width
            spacing: 12
            Image {
                width: 18
                height: 18
                sourceSize.width: 18 * iconDensity
                sourceSize.height: 18 * iconDensity
                source: "images/nav_search.svg"
                opacity: 0.45
                anchors.verticalCenter: parent.verticalCenter
            }
            TextInput {
                id: paletteInput
                width: parent.width - 34
                height: 30
                verticalAlignment: TextInput.AlignVCenter
                color: "#ffffff"
                font.family: "Gilmer Bold"
                font.pixelSize: 17
                font.weight: Font.Bold
                selectByMouse: true
                clip: true
                onTextChanged: {
                    commandPalette.results = backend.searchSettings(text);
                    commandPalette.cursor = 0;
                }
                Keys.onDownPressed: commandPalette.cursor = Math.min(commandPalette.cursor + 1, commandPalette.results.length - 1)
                Keys.onUpPressed: commandPalette.cursor = Math.max(commandPalette.cursor - 1, 0)
                Keys.onReturnPressed: commandPalette.choose(commandPalette.cursor)
                Keys.onEnterPressed: commandPalette.choose(commandPalette.cursor)
                Keys.onEscapePressed: commandPalette.close()
                Text {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    visible: paletteInput.text === ""
                    text: "Search settings or type an action"
                    color: "#4a4e5a"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 17
                    font.weight: Font.Bold
                }
            }
        }
        Rectangle {
            width: parent.width
            height: 1
            color: "#ffffff"
            opacity: 0.06
        }
        // Results sit in a fixed-height area that scrolls inside itself, so the palette
        // keeps its size whatever the query returns
        Item {
            width: parent.width
            height: 346
            Flickable {
                id: paletteFlick
                anchors.fill: parent
                contentHeight: paletteRows.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height
                Column {
                    id: paletteRows
                    width: paletteFlick.width - 10
                    Repeater {
                        id: paletteRepeater
                        model: commandPalette.results
                        delegate: Column {
                            width: paletteRows.width
                            // Settings and actions each get a small heading where their run starts
                            Text {
                                visible: index === 0 || commandPalette.results[index - 1].kind !== modelData.kind
                                topPadding: index === 0 ? 2 : 10
                                bottomPadding: 6
                                leftPadding: 12
                                text: modelData.kind === "action" ? "ACTIONS" : "SETTINGS"
                                color: "#4a4e5a"
                                font.family: "Gilmer Bold"
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                font.letterSpacing: 2.5
                            }
                            Rectangle {
                                width: parent.width
                                height: 42
                                radius: 8
                                color: commandPalette.cursor === index ? Qt.rgba(0.239, 0.533, 0.769, 0.16) : (resultHover.containsMouse ? "#141a24" : "transparent")
                                Behavior on color { ColorAnimation { duration: motionFast } }
                                Text {
                                    x: 12
                                    y: modelData.detail !== "" ? 6 : 0
                                    height: modelData.detail !== "" ? implicitHeight : parent.height
                                    verticalAlignment: Text.AlignVCenter
                                    width: parent.width - resultValue.implicitWidth - 40
                                    elide: Text.ElideRight
                                    text: modelData.name
                                    color: "#ffffff"
                                    font.family: "Gilmer Bold"
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                }
                                Text {
                                    x: 12
                                    y: 24
                                    visible: modelData.detail !== ""
                                    width: parent.width - resultValue.implicitWidth - 40
                                    elide: Text.ElideRight
                                    text: modelData.kind === "action" ? modelData.detail : modelData.tabLabel + "  ·  " + modelData.detail
                                    color: "#5a6070"
                                    font.family: "Gilmer Bold"
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                }
                                // What it is set to now, so a search also answers that
                                Text {
                                    id: resultValue
                                    anchors.right: parent.right
                                    anchors.rightMargin: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.value
                                    color: commandPalette.cursor === index ? "#cdd8e6" : "#8a92a2"
                                    font.family: "Gilmer Bold"
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                }
                                MouseArea {
                                    id: resultHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onEntered: commandPalette.cursor = index
                                    onClicked: commandPalette.choose(index)
                                }
                            }
                        }
                    }
                }
            }
            // Where the list is, only when it is longer than the area
            Rectangle {
                visible: paletteFlick.interactive
                x: parent.width - 3
                y: 2 + paletteFlick.visibleArea.yPosition * (paletteFlick.height - 4)
                width: 3
                height: Math.max(24, paletteFlick.visibleArea.heightRatio * (paletteFlick.height - 4))
                radius: 2
                color: "#ffffff"
                opacity: 0.18
            }
            Text {
                anchors.centerIn: parent
                visible: paletteInput.text !== "" && commandPalette.results.length === 0
                text: "Nothing matches"
                color: "#6f7686"
                font.family: "Gilmer Bold"
                font.pixelSize: 14
                font.weight: Font.Bold
            }
        }
        Row {
            spacing: 18
            Repeater {
                model: [["\u2191 \u2193", "move"], ["Enter", "open"], ["Esc", "close"]]
                delegate: Row {
                    spacing: 6
                    Text { text: modelData[0]; color: "#8a92a2"; font.family: "Gilmer Bold"; font.pixelSize: 11; font.weight: Font.Bold }
                    Text { text: modelData[1]; color: "#4a4e5a"; font.family: "Gilmer Bold"; font.pixelSize: 11; font.weight: Font.Bold }
                }
            }
        }
    }

    // Setup help for stretched resolution, opened from the Resolution section
    ModalSurface {
        id: resolutionHelp
        z: 10040
        cardWidth: 450
        onDismissed: close()
        function open_() { show() }

        Text {
            text: "If the stretch does not apply"
            color: "#ffffff"
            font.family: "Gilmer Bold"
            font.pixelSize: 22
            font.weight: Font.Bold
        }
        Text {
            width: parent.width
            text: "Apex usually takes the size straight from videoconfig.txt. When it will not, check these three."
            color: "#9aa3b2"
            font.family: "Gilmer Bold"
            font.pixelSize: 14
            font.weight: Font.Bold
            wrapMode: Text.WordWrap
        }
        Item { width: 1; height: 2 }
        Repeater {
            model: [
                "Display Mode on Fullscreen",
                "GPU scaling set to fill the screen",
                "The size added as a custom resolution"
            ]
            delegate: Row {
                spacing: 10
                Rectangle { width: 5; height: 5; radius: 3; color: "#3d88c4"; y: 7 }
                Text {
                    text: modelData
                    color: "#c8cdd6"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 14
                    font.weight: Font.Bold
                }
            }
        }
        Item { width: 1; height: 4 }
        Item {
            width: parent.width
            height: 34
            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "Still having trouble?  Discord \u2192"
                color: helpDiscordHover.containsMouse ? "#ffffff" : "#3d88c4"
                font.family: "Gilmer Bold"
                font.pixelSize: 12
                font.weight: Font.Bold
                Behavior on color { ColorAnimation { duration: 150 } }
                MouseArea {
                    id: helpDiscordHover
                    anchors.fill: parent
                    anchors.margins: -8
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: backend.openDiscordLink()
                }
            }
            Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: "Close"
                color: helpCloseHover.containsMouse ? "#ffffff" : "#828282"
                font.family: "Gilmer Bold"
                font.pixelSize: 14
                font.weight: Font.Bold
                Behavior on color { ColorAnimation { duration: 150 } }
                MouseArea {
                    id: helpCloseHover
                    anchors.fill: parent
                    anchors.margins: -10
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: resolutionHelp.close()
                }
            }
        }
    }



    // Share > Paste code
    ModalSurface {
        id: sharePasteDialog
        z: 10045
        cardWidth: 470
        onDismissed: close()
        onOpenChanged: {
            if (open) {
                pasteInput.text = "";
                pasteError.text = "";
                pasteInput.forceActiveFocus();
            }
        }
        function submit() {
            var result = backend.importShareCode(pasteInput.text);
            if (!result.ok) {
                pasteError.text = result.error;
                return;
            }
            close();
            shareImported(result);
        }

        Text {
            text: "Paste code"
            color: "#ffffff"
            font.family: "Gilmer Bold"
            font.pixelSize: 22
            font.weight: Font.Bold
        }
        Rectangle {
            width: parent.width
            height: 96
            radius: 8
            color: "#0f1219"
            border.color: pasteInput.activeFocus ? "#3579b1" : "#1b2030"
            border.width: 1
            Flickable {
                id: pasteFlick
                anchors.fill: parent
                anchors.margins: 10
                contentHeight: pasteInput.implicitHeight
                clip: true
                TextEdit {
                    id: pasteInput
                    width: pasteFlick.width
                    wrapMode: TextEdit.WrapAnywhere
                    color: "#ffffff"
                    selectByMouse: true
                    font.family: "Consolas"
                    font.pixelSize: 12
                    Keys.onReturnPressed: sharePasteDialog.submit()
                    Keys.onEscapePressed: sharePasteDialog.close()
                    onTextChanged: pasteError.text = ""
                }
            }
            Text {
                x: 10
                y: 10
                visible: pasteInput.text === ""
                text: "Paste a settings code here"
                color: "#4a4e5a"
                font.family: "Gilmer Bold"
                font.pixelSize: 12
            }
        }
        Text {
            id: pasteError
            width: parent.width
            visible: text !== ""
            color: "#ff8a80"
            wrapMode: Text.WordWrap
            font.family: "Gilmer Bold"
            font.pixelSize: 12
            font.weight: Font.Bold
        }
        Item {
            width: parent.width
            height: 38
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 22
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Cancel"
                    color: pasteCancelHover.containsMouse ? "#ffffff" : "#828282"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    MouseArea {
                        id: pasteCancelHover
                        anchors.fill: parent
                        anchors.margins: -10
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sharePasteDialog.close()
                    }
                }
                Rectangle {
                    width: pasteImportText.width + 32
                    height: 38
                    radius: 10
                    opacity: pasteInput.text.trim() === "" ? 0.5 : 1
                    color: pasteImportHover.containsMouse ? "#3d88c4" : "#3579b1"
                    Behavior on color { ColorAnimation { duration: 150 } }
                    Text {
                        id: pasteImportText
                        anchors.centerIn: parent
                        text: "Import"
                        color: "#ffffff"
                        font.family: "Gilmer Bold"
                        font.pixelSize: 14
                        font.weight: Font.Bold
                    }
                    MouseArea {
                        id: pasteImportHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (pasteInput.text.trim() !== "") sharePasteDialog.submit()
                    }
                }
            }
        }
    }

    // Apply guard, shown while Apex is still open
    ModalSurface {
        id: gameRunningDialog
        z: 10050
        cardWidth: 440
        onDismissed: close()

        Text {
            text: "Apex is running"
            color: "#ffffff"
            font.family: "Gilmer Bold"
            font.pixelSize: 22
            font.weight: Font.Bold
        }
        Text {
            width: parent.width
            text: "Settings you apply now can be undone by the game. Close Apex first."
            color: "#9aa3b2"
            font.family: "Gilmer Bold"
            font.pixelSize: 14
            font.weight: Font.Bold
            wrapMode: Text.WordWrap
        }
        Item { width: 1; height: 4 }
        Item {
            width: parent.width
            height: 38
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 22
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Cancel"
                    color: cancelApplyHover.containsMouse ? "#ffffff" : "#828282"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    Behavior on color { ColorAnimation { duration: 150 } }
                    MouseArea {
                        id: cancelApplyHover
                        anchors.fill: parent
                        anchors.margins: -10
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: gameRunningDialog.close()
                    }
                }
                Rectangle {
                    width: applyAnywayText.width + 32
                    height: 38
                    radius: 10
                    color: applyAnywayHover.containsMouse ? "#3d88c4" : "#3579b1"
                    Behavior on color { ColorAnimation { duration: 150 } }
                    Text {
                        id: applyAnywayText
                        anchors.centerIn: parent
                        text: "Apply anyway"
                        color: "#ffffff"
                        font.family: "Gilmer Bold"
                        font.pixelSize: 14
                        font.weight: Font.Bold
                    }
                    MouseArea {
                        id: applyAnywayHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { gameRunningDialog.close(); doApply(); }
                    }
                }
            }
        }
    }



    // Everything the Apply guard sits in front of. Grouped so a layer effect can blur
    // the lot; the guard, the toasts and the splash stay outside it.
    //
    // Two chained passes rather than one wide one. MultiEffect downsamples harder as
    // blurMax grows, which is what smears highlights into a greasy bloom, so a pair of
    // small clean blurs buys the same width at much better quality.
    Item {
        id: appBlurOuter
        anchors.fill: parent
        layer.enabled: mainWindow.modalShowing
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 18
            blur: mainWindow.modalOpen ? 1.0 : 0.0
            saturation: mainWindow.modalOpen ? -0.15 : 0.0
            Behavior on blur { NumberAnimation { duration: 200; easing.type: Easing.OutQuad } }
            Behavior on saturation { NumberAnimation { duration: 200; easing.type: Easing.OutQuad } }
        }

    Item {
        id: appContent
        anchors.fill: parent

        layer.enabled: mainWindow.modalShowing
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 18
            blur: mainWindow.modalOpen ? 1.0 : 0.0
            Behavior on blur { NumberAnimation { duration: 200; easing.type: Easing.OutQuad } }
        }

Rectangle {
    id: desktop_1

    height: 1024
    width: 1440

    clip: true
    color: "#0b0d14"
    radius: 18

    // Draggable area for moving window (delegates to OS window manager)
    MouseArea {
        id: dragArea
        x: 0
        y: 0
        width: parent.width
        height: 80  // Top 80px is draggable
        cursorShape: Qt.PointingHandCursor

        onPressed: {
            backend.startSystemMove()
        }
    }

    // Background image with dark overlay for readability
    Image {
        id: backgroundImage
        anchors.fill: parent
        source: Qt.resolvedUrl("assets/background.png")
        fillMode: Image.PreserveAspectCrop
        smooth: true
    }
    Rectangle {
        id: backgroundOverlay
        anchors.fill: parent
        color: "#0b0d14"
        opacity: 0.75
    }

    // ==================== STRUCTURAL PANELS ====================

    // Header bottom divider
    Rectangle {
        x: 8
        y: 78
        width: 1424
        height: 1
        color: "#ffffff"
        opacity: 0.04
    }

    // Sidebar right edge divider
    Rectangle {
        x: 252
        y: 85
        width: 1
        height: 926
        color: "#ffffff"
        opacity: 0.04
    }
    Item {
        id: rectangle_2

        // A fixed size: every slot in the action row has a fixed width.
        // 128 is the left half: 20 pad + 30 share + 14 + 27 folder + 18 + 1 divider + 18.
        width: 128 + actionRow.width + 20
        x: 1338 - width
        y: 13
        height: 52
        z: 20

        Rectangle {
            anchors.fill: parent
            color: "#c00c0f16"
            radius: 10
            border.color: "#161a24"
            border.width: 0
        }

        // The two icons as one left-anchored row, mirroring actionRow on the right
        Row {
            id: topBarIcons
            anchors.left: parent.left
            anchors.leftMargin: 20
            anchors.verticalCenter: parent.verticalCenter
            spacing: 14

        Image {
            id: share
            width: 30
            height: 27
            sourceSize.width: 24 * iconDensity
            sourceSize.height: 24 * iconDensity
            source: "images/Share.svg"
            fillMode: Image.PreserveAspectFit
            opacity: shareHover.containsMouse ? 1.0 : 0.6
            Behavior on opacity { NumberAnimation { duration: 150 } }

            MouseArea {
                id: shareHover
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: true
                onClicked: sharePopup.open = !sharePopup.open
            }

            ToolTip {
                visible: shareHover.containsMouse
                text: "Share"
                delay: 400
                background: Rectangle {
                    color: "#1a1e28"
                    border.color: "#2a3040"
                    border.width: 0
                    radius: 6
                }
                contentItem: Text {
                    text: "Share"
                    color: "#c0c0c0"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }
            }
        }

        Image {
            id: folder
            width: 27
            height: 27
            sourceSize.width: 26 * iconDensity
            sourceSize.height: 26 * iconDensity
            source: "images/Folder.svg"
            fillMode: Image.PreserveAspectFit
            opacity: configConnected ? (folderHover.containsMouse ? 1.0 : 0.6) : 1.0
            Behavior on opacity { NumberAnimation { duration: 150 } }

            // Steady soft halo while not connected: it draws the eye without moving
            Rectangle {
                x: -6; y: -6; width: 39; height: 39; radius: 20
                color: "#3579b1"
                opacity: configConnected ? 0 : 0.26
                z: -1
                Behavior on opacity { NumberAnimation { duration: 500 } }
            }

            // Connection status indicator (red = not connected, green = connected)
            Rectangle {
                x: 19
                y: -1
                width: 8
                height: 8
                radius: 4
                color: configConnected ? "#5ce86e" : "#e5484d"
                border.color: "#1a1a1a"
                border.width: 1

                Behavior on color { ColorAnimation { duration: 200 } }

                // soft halo so connected reads at a glance
                Rectangle {
                    id: connectedGlowShape
                    anchors.centerIn: parent
                    width: 11
                    height: 11
                    radius: 6
                    color: "#5ce86e"
                    visible: false
                }
                MultiEffect {
                    anchors.fill: connectedGlowShape
                    source: connectedGlowShape
                    autoPaddingEnabled: true
                    blurEnabled: true
                    blur: 1.0
                    blurMax: 18
                    opacity: configConnected ? 0.75 : 0
                    z: -1
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                }
            }

            MouseArea {
                id: folderHover
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: true
                onClicked: configFolderDialog.open()
            }

            ToolTip {
                visible: folderHover.containsMouse
                text: "Open Config"
                delay: 400
                font.family: "Gilmer Bold"
                font.pixelSize: 12
                font.weight: Font.Bold
                background: Rectangle {
                    color: "#1a1e28"
                    border.color: "#2a3040"
                    border.width: 0
                    radius: 6
                }
                contentItem: Text {
                    text: "Open Config"
                    color: "#c0c0c0"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }
            }
        }

        }

        // Vertical separator between icons and buttons
        Rectangle {
            anchors.left: topBarIcons.right
            anchors.leftMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            width: 1
            height: 28
            color: "#ffffff"
            opacity: 0.08
        }

        // Review, Apply and Launch, right-aligned in the bar. Apply and Launch have fixed
        // widths, so a change count or Applied never moves anything. Review opens a slot to
        // the left of Apply only while there is something to review.
        Row {
            id: actionRow
            anchors.right: parent.right
            anchors.rightMargin: 20
            anchors.verticalCenter: parent.verticalCenter
            spacing: 0

            // What Apply will write. Arriving, the slot opens and then the button fades in;
            // leaving, the button fades and then the slot closes. Apply and Launch stay put.
            Item {
                id: reviewButtonItem
                readonly property bool shown: applyButtonItem.dirty
                // Review says how much is waiting, so it is as wide as its longest form
                // and the button sits against its right edge. The slot keeps that width
                // whatever the count is, so Apply, Launch and the bar never move.
                readonly property string countText: "Review · " + (applyButtonItem.shownCount > 99 ? "99+" : applyButtonItem.shownCount)
                TextMetrics { id: reviewMetrics; font: reviewLabel.font; text: reviewButtonItem.countText }
                TextMetrics { id: reviewMaxMetrics; font: reviewLabel.font; text: "Review · 99+" }
                readonly property real faceWidth: Math.ceil(reviewMetrics.width) + 26
                readonly property real slotWidth: Math.ceil(reviewMaxMetrics.width) + 26 + 8
                width: shown ? slotWidth : 0
                height: 38
                clip: true
                enabled: shown
                // Leaving (currently open): wait for the fade, then close the slot
                Behavior on width {
                    SequentialAnimation {
                        PauseAnimation { duration: reviewButtonItem.width > 0 ? motionFast : 0 }
                        NumberAnimation { duration: motionSlow; easing.type: Easing.OutCubic }
                    }
                }
                opacity: shown ? 1 : 0
                // Arriving (currently hidden): let the slot open a little, then fade in
                Behavior on opacity {
                    SequentialAnimation {
                        PauseAnimation { duration: reviewButtonItem.opacity > 0.5 ? 0 : 90 }
                        NumberAnimation { duration: reviewButtonItem.opacity > 0.5 ? motionFast : motionBase }
                    }
                }

                Item {
                    id: reviewFace
                    // Anchored to the right edge, so the button is revealed from beside Apply
                    x: parent.width - reviewButtonItem.faceWidth - 8
                    width: reviewButtonItem.faceWidth
                    height: 38
                    scale: reviewHover.pressed ? 0.97 : 1.0
                    Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                Rectangle {
                    anchors.fill: parent
                    radius: 8
                    color: reviewPopup.open ? "#232a38" : (reviewHover.containsMouse ? "#1e2330" : "#171c26")
                    border.color: (reviewPopup.open || reviewHover.containsMouse) ? "#2a3040" : "#1e2430"
                    border.width: 0
                    Behavior on color { ColorAnimation { duration: motionFast } }
                    Behavior on border.color { ColorAnimation { duration: motionFast } }
                }
                Text {
                    id: reviewLabel
                    anchors.centerIn: parent
                    text: reviewButtonItem.countText
                    color: (reviewPopup.open || reviewHover.containsMouse) ? "#ffffff" : "#b0b0b0"
                    font.family: "Gilmer Bold"
                    font.letterSpacing: 0.50
                    font.pixelSize: 16
                    font.weight: Font.Bold
                    Behavior on color { ColorAnimation { duration: motionFast } }
                }
                MouseArea {
                    id: reviewHover
                    anchors.fill: parent
                    anchors.margins: -6
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true
                    onClicked: reviewPopup.open = !reviewPopup.open
                }
                }
            }

            // Apply. Quiet and inert with nothing to write, blue with the count while changes
            // are queued, a short Applied tick after writing. The states crossfade in place.
            Item {
                id: applyButtonItem
                property bool dirty: configConnected && backend.hasUnsavedChanges
                property bool justApplied: false
                readonly property string mode: !configConnected ? "connect"
                                             : dirty ? "pending"
                                             : justApplied ? "applied" : "clean"
                readonly property bool actionable: mode === "connect" || mode === "pending"
                readonly property int count: backend.unsavedChangeCount
                // Held while the chip fades out, so it never shows 0 on its way out
                property int shownCount: 0
                onCountChanged: if (count > 0) shownCount = count
                Component.onCompleted: shownCount = count
                // What the button says in words, for the Review footer and for checks.
                // The count lives on Review now, so Apply is the verb and nothing else.
                readonly property string label: mode === "connect" ? "Connect folder"
                                              : mode === "applied" ? "Applied" : "Apply"
                function showApplied() { justApplied = true; appliedTimer.restart() }
                // "Apply" is centred on the ink of the word rather than its advance width,
                // so it sits optically centred in the button in every state.
                readonly property real wordWidth: applyWordMetrics.tightBoundingRect.width
                readonly property real groupX: Math.round((width - wordWidth) / 2)
                TextMetrics { id: applyWordMetrics; font: applyWord.font; text: "Apply" }
                width: 144
                height: 38
                scale: applyHover.pressed && actionable ? 0.97 : 1.0
                Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
                Timer { id: appliedTimer; interval: 1600; onTriggered: applyButtonItem.justApplied = false }

                // Soft glow while there is something to apply. One real blur, no stepped rings.
                Rectangle {
                    id: applyGlowShape
                    anchors.fill: parent
                    radius: 8
                    color: "#4a9ae0"
                    visible: false
                }
                MultiEffect {
                    anchors.fill: applyGlowShape
                    source: applyGlowShape
                    autoPaddingEnabled: true
                    blurEnabled: true
                    blur: 1.0
                    blurMax: 32
                    opacity: !applyButtonItem.actionable ? 0 : (applyHover.containsMouse ? 0.8 : 0.45)
                    z: -1
                    Behavior on opacity { NumberAnimation { duration: motionBase } }
                }
                // Quiet base that clean and Applied sit on
                Rectangle {
                    anchors.fill: parent
                    radius: 8
                    color: "#141922"
                    border.color: "#1e2430"
                    border.width: 0
                }
                // Blue face, faded in while Apply would do something
                Rectangle {
                    id: rectangle_7
                    anchors.fill: parent
                    radius: 8
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: applyHover.containsMouse ? "#3580b8" : "#2d6da3" }
                        GradientStop { position: 1.0; color: applyHover.containsMouse ? "#4a96d4" : "#3d85c0" }
                    }
                    opacity: applyButtonItem.actionable ? (applyHover.containsMouse ? 1.0 : 0.9) : 0
                    Behavior on opacity { NumberAnimation { duration: motionBase; easing.type: Easing.OutCubic } }
                }

                // "Apply", the first half of the centred group
                Text {
                    id: applyWord
                    x: applyButtonItem.groupX - applyWordMetrics.tightBoundingRect.x
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Apply"
                    color: applyButtonItem.mode === "pending" ? "#ffffff" : "#6f7686"
                    opacity: (applyButtonItem.mode === "pending" || applyButtonItem.mode === "clean") ? 1 : 0
                    font.family: "Gilmer Bold"
                    font.letterSpacing: 0.50
                    font.pixelSize: 16
                    font.weight: Font.Bold
                    Behavior on color { ColorAnimation { duration: motionBase } }
                    Behavior on opacity {
                        SequentialAnimation {
                            PauseAnimation { duration: applyWord.opacity > 0.5 ? 0 : motionFast }
                            NumberAnimation { duration: applyWord.opacity > 0.5 ? motionFast : motionBase }
                        }
                    }
                }
                Text {
                    anchors.centerIn: parent
                    text: "Connect folder"
                    color: "#ffffff"
                    id: connectWord
                    opacity: applyButtonItem.mode === "connect" ? 1 : 0
                    font.family: "Gilmer Bold"
                    font.letterSpacing: 0.50
                    font.pixelSize: 16
                    font.weight: Font.Bold
                    Behavior on opacity {
                        SequentialAnimation {
                            PauseAnimation { duration: connectWord.opacity > 0.5 ? 0 : motionFast }
                            NumberAnimation { duration: connectWord.opacity > 0.5 ? motionFast : motionBase }
                        }
                    }
                }
                Row {
                    anchors.centerIn: parent
                    spacing: 7
                    id: appliedWord
                    opacity: applyButtonItem.mode === "applied" ? 1 : 0
                    Image {
                        width: 16; height: 16
                        sourceSize.width: 32 * iconDensity; sourceSize.height: 32 * iconDensity
                        source: "images/check.svg"
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: "Applied"
                        color: "#8fd9a8"
                        font.family: "Gilmer Bold"
                        font.letterSpacing: 0.50
                        font.pixelSize: 16
                        font.weight: Font.Bold
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Behavior on opacity {
                        SequentialAnimation {
                            PauseAnimation { duration: appliedWord.opacity > 0.5 ? 0 : motionFast }
                            NumberAnimation { duration: appliedWord.opacity > 0.5 ? motionFast : motionBase }
                        }
                    }
                }

                MouseArea {
                    id: applyHover
                    anchors.fill: parent
                    anchors.margins: -6
                    enabled: applyButtonItem.actionable
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    hoverEnabled: true
                    onClicked: { reviewPopup.open = false; requestApply() }
                }
            }

            Item { width: 8; height: 38 }

            // Launch button
            Item {
                id: launchButtonItem
                width: 92
                height: 38
                scale: launchHover.pressed ? 0.96 : 1.0
                Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                Rectangle {
                    id: rectangle_9
                    anchors.fill: parent
                    radius: 8
                    color: launchHover.containsMouse ? "#1e2330" : "#171c26"
                    border.color: launchHover.containsMouse ? "#2a3040" : "#1e2430"
                    border.width: 0
                    Behavior on color { ColorAnimation { duration: 150 } }
                    Behavior on border.color { ColorAnimation { duration: 150 } }
                }

                Text {
                    id: launch
                    anchors.centerIn: parent
                    color: launchHover.containsMouse ? "#ffffff" : "#b0b0b0"
                    font.family: "Gilmer Bold"
                    font.letterSpacing: 0.50
                    font.pixelSize: 16
                    font.weight: Font.Bold
                    text: "Launch"
                    Behavior on color { ColorAnimation { duration: 150 } }
                }

                MouseArea {
                    id: launchHover
                    anchors.fill: parent
                    anchors.margins: -6
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: function(mouse) {
                        if (mouse.button === Qt.LeftButton) {
                            backend.launchGame("")
                        } else if (mouse.button === Qt.RightButton) {
                            gameExeDialog.open()
                        }
                    }
                }
            }
        }

    }

    // Search, at the top of the sidebar. Ctrl+K opens the same palette from anywhere.
    Rectangle {
        id: sidebarSearch
        x: 14
        y: 96
        width: 230
        height: 36
        radius: 10
        color: sidebarSearchHover.containsMouse ? "#14ffffff" : "#0affffff"
        Behavior on color { ColorAnimation { duration: 150 } }
        Image {
            x: 16
            anchors.verticalCenter: parent.verticalCenter
            width: 18
            height: 18
            sourceSize.width: 18 * iconDensity
            sourceSize.height: 18 * iconDensity
            source: "images/nav_search.svg"
            opacity: sidebarSearchHover.containsMouse ? 0.8 : 0.5
            Behavior on opacity { NumberAnimation { duration: 150 } }
        }
        Text {
            x: 48
            anchors.verticalCenter: parent.verticalCenter
            text: "Search"
            color: sidebarSearchHover.containsMouse ? "#cdcdcd" : "#8a92a2"
            font.family: "Gilmer Bold"
            font.pixelSize: 15
            font.weight: Font.Bold
            Behavior on color { ColorAnimation { duration: 150 } }
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            text: "Ctrl K"
            color: "#5a6070"
            font.family: "Gilmer Bold"
            font.pixelSize: 12
            font.weight: Font.Bold
            font.letterSpacing: 0.5
        }
        MouseArea {
            id: sidebarSearchHover
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: commandPalette.show()
        }
    }

    Rectangle {
        id: rectangle_5

        x: 364
        y: 13
        width: 436
        height: 52
        color: "#c00c0f16"
        radius: 10
        border.color: "#161a24"
        border.width: 0
    }
    Rectangle {
        id: rectangle_11

        x: 14
        y: {
            switch(currentTab) {
                case "graphics": return 150
                case "textures": return 206
                case "shadows": return 262
                case "effects": return 318
                case "performance": return 374
                case "display": return 430
                case "extras": return 486
                default: return 150
            }
        }

        Behavior on y { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

        width: 230
        height: 46
        // A soft fill marks the tab; no border and no accent bar
        color: "#10ffffff"
        radius: 10
    }
    Rectangle {
        id: rectangle_14

        x: {
            switch(currentPreset) {
                case "Competitive": return 446
                case "Balanced": return 586
                case "Ultra": return 710
                default: return 446
            }
        }
        y: 19

        height: 40
        width: {
            switch(currentPreset) {
                case "Competitive": return 136
                case "Balanced": return 120
                case "Ultra": return 84
                default: return 136
            }
        }

        color: "#3d88c4"
        opacity: (settingsVersion >= 0 && currentPreset !== "" && currentPreset !== "Custom") ? 0.16 : 0
        visible: opacity > 0
        radius: 9
        border.color: "#3d88c4"
        border.width: 0

        Behavior on opacity {
            NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
        }
        Behavior on x {
            enabled: presetSlide
            NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
        }
        Behavior on width {
            enabled: presetSlide
            NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
        }
    }
    Item {
        id: group_5

        x: 458
        y: 27

        height: 22
        width: 112

        Text {
            id: competitive
            x: 0
            y: -1

            height: 22
            width: 112

            color: (settingsVersion >= 0 && currentPreset === "Competitive") ? "#ffffff" : (competitiveHover.containsMouse ? "#cdcdcd" : "#9a9a9a")
            font.family: "Gilmer Bold"
            font.letterSpacing: 0.50
            font.pixelSize: 18
            font.weight: Font.Bold
            horizontalAlignment: Text.AlignHCenter
            lineHeight: 20
            lineHeightMode: Text.FixedHeight
            text: "Competitive"
            textFormat: Text.PlainText
            verticalAlignment: Text.AlignVCenter

            Behavior on color { ColorAnimation { duration: 200 } }
        }

        MouseArea {
            id: competitiveHover
            anchors.fill: parent
            anchors.margins: -14
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: backend.applyPreset("Competitive")
        }
    }
    Item {
        id: group_6

        x: 598
        y: 27

        height: 22
        width: 96

        Text {
            id: balanced
            x: 0
            y: -1

            height: 22
            width: 96

            color: (settingsVersion >= 0 && currentPreset === "Balanced") ? "#ffffff" : (balancedHover.containsMouse ? "#cdcdcd" : "#9a9a9a")
            font.family: "Gilmer Bold"
            font.letterSpacing: 0.50
            font.pixelSize: 18
            font.weight: Font.Bold
            horizontalAlignment: Text.AlignHCenter
            lineHeight: 20
            lineHeightMode: Text.FixedHeight
            text: "Balanced"
            textFormat: Text.PlainText
            verticalAlignment: Text.AlignVCenter
        
            Behavior on color { ColorAnimation { duration: 200 } }
        }
        MouseArea {
            id: balancedHover
            anchors.fill: parent
            anchors.margins: -14
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: backend.applyPreset("Balanced")
        }
    }
    }
    Item {
        id: group_7

        x: 722
        y: 27

        height: 22
        width: 60

        Text {
            id: ultra
            x: 0
            y: -1

            height: 22
            width: 60

            color: (settingsVersion >= 0 && currentPreset === "Ultra") ? "#ffffff" : (ultraHover.containsMouse ? "#cdcdcd" : "#9a9a9a")
            font.family: "Gilmer Bold"
            font.letterSpacing: 0.50
            font.pixelSize: 18
            font.weight: Font.Bold
            horizontalAlignment: Text.AlignHCenter
            lineHeight: 20
            lineHeightMode: Text.FixedHeight
            text: "Ultra"
            textFormat: Text.PlainText
            verticalAlignment: Text.AlignVCenter
        
            Behavior on color { ColorAnimation { duration: 200 } }
        }
        MouseArea {
            id: ultraHover
            anchors.fill: parent
            anchors.margins: -14
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: backend.applyPreset("Ultra")
        }
    }
    Item {
        id: closeButton
        x: 1375
        y: 13
        width: 52
        height: 52

        Rectangle {
            id: rectangle_1
            anchors.fill: parent
            color: closeHover.containsMouse ? "#2a1518" : "#c00c0f16"
            radius: 10
            border.color: closeHover.containsMouse ? "#3a2025" : "#161a24"
            border.width: 0
            Behavior on color { ColorAnimation { duration: 150 } }
            Behavior on border.color { ColorAnimation { duration: 150 } }
        }

        // X icon drawn with two rotated lines
        Item {
            anchors.centerIn: parent
            width: 14
            height: 14
            opacity: closeHover.containsMouse ? 1.0 : 0.5
            Behavior on opacity { NumberAnimation { duration: 150 } }

            Rectangle {
                anchors.centerIn: parent
                width: 18
                height: 1.5
                radius: 1
                color: "#ffffff"
                rotation: 45
            }
            Rectangle {
                anchors.centerIn: parent
                width: 18
                height: 1.5
                radius: 1
                color: "#ffffff"
                rotation: -45
            }
        }

        MouseArea {
            id: closeHover
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: Qt.quit()
        }
    }
    Text {
        id: graphics

        x: 14
        y: 127

        height: 92
        width: 230

        color: currentTab === "graphics" ? "#ffffff" : (graphicsHover.containsMouse ? "#cdcdcd" : "#9a9a9a")
        font.family: "Gilmer Bold"
        font.letterSpacing: 0.8
        font.pixelSize: 18
        font.weight: Font.Bold
        horizontalAlignment: Text.AlignLeft
        leftPadding: 48
        lineHeight: 20
        lineHeightMode: Text.FixedHeight
        text: "Graphics"
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter

        Rectangle {
            x: 0; y: 23; width: 230; height: 46; radius: 10; z: -1
            color: "#ffffff"
            opacity: currentTab === "graphics" ? 0 : (graphicsHover.containsMouse ? 0.04 : 0)
            Behavior on opacity { NumberAnimation { duration: 150 } }
        }

        NavIcon { name: "graphics"; selected: currentTab === "graphics"; hovered: graphicsHover.containsMouse }

        MouseArea {
            id: graphicsHover
            // The row's own 56px band, not the whole 92px label box: the boxes overlap, and a
            // full-size area let the row below or above swallow most of this one's clicks
            x: 0; y: 18; width: parent.width; height: 56
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: backend.switchTab("graphics")
        }
    }
    Text {
        id: preset_

        x: 310
        y: 13

        height: 52
        width: 183

        color: "#ffffff"
        font.family: "Gilmer Heavy"
        font.letterSpacing: 2
        font.pixelSize: 13
        font.weight: Font.ExtraBold
        horizontalAlignment: Text.AlignHCenter
        lineHeight: 20
        lineHeightMode: Text.FixedHeight
        opacity: 0.16
        text: "Preset:"
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter
    }
    Text {
        id: textures

        x: 14
        y: 183

        height: 92
        width: 230

        color: currentTab === "textures" ? "#ffffff" : (texturesHover.containsMouse ? "#cdcdcd" : "#9a9a9a")
        font.family: "Gilmer Bold"
        font.letterSpacing: 0.8
        font.pixelSize: 18
        font.weight: Font.Bold
        horizontalAlignment: Text.AlignLeft
        leftPadding: 48
        lineHeight: 20
        lineHeightMode: Text.FixedHeight
        text: "Textures"
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter

        Rectangle {
            x: 0; y: 23; width: 230; height: 46; radius: 10; z: -1
            color: "#ffffff"
            opacity: currentTab === "textures" ? 0 : (texturesHover.containsMouse ? 0.04 : 0)
            Behavior on opacity { NumberAnimation { duration: 150 } }
        }
        NavIcon { name: "textures"; selected: currentTab === "textures"; hovered: texturesHover.containsMouse }
        MouseArea {
            id: texturesHover
            // The row's own 56px band, not the whole 92px label box: the boxes overlap, and a
            // full-size area let the row below or above swallow most of this one's clicks
            x: 0; y: 18; width: parent.width; height: 56
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: backend.switchTab("textures")
        }
    }
    Text {
        id: shadows

        x: 14
        y: 239

        height: 92
        width: 230

        color: currentTab === "shadows" ? "#ffffff" : (shadowsHover.containsMouse ? "#cdcdcd" : "#9a9a9a")
        font.family: "Gilmer Bold"
        font.letterSpacing: 0.8
        font.pixelSize: 18
        font.weight: Font.Bold
        horizontalAlignment: Text.AlignLeft
        leftPadding: 48
        lineHeight: 20
        lineHeightMode: Text.FixedHeight
        text: "Shadows"
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter

        Rectangle {
            x: 0; y: 23; width: 230; height: 46; radius: 10; z: -1
            color: "#ffffff"
            opacity: currentTab === "shadows" ? 0 : (shadowsHover.containsMouse ? 0.04 : 0)
            Behavior on opacity { NumberAnimation { duration: 150 } }
        }
        NavIcon { name: "shadows"; selected: currentTab === "shadows"; hovered: shadowsHover.containsMouse }
        MouseArea {
            id: shadowsHover
            // The row's own 56px band, not the whole 92px label box: the boxes overlap, and a
            // full-size area let the row below or above swallow most of this one's clicks
            x: 0; y: 18; width: parent.width; height: 56
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: backend.switchTab("shadows")
        }
    }
    Text {
        id: display

        x: 14
        y: 407

        height: 92
        width: 230

        color: currentTab === "display" ? "#ffffff" : (displayHover.containsMouse ? "#cdcdcd" : "#9a9a9a")
        font.family: "Gilmer Bold"
        font.letterSpacing: 0.8
        font.pixelSize: 18
        font.weight: Font.Bold
        horizontalAlignment: Text.AlignLeft
        leftPadding: 48
        lineHeight: 20
        lineHeightMode: Text.FixedHeight
        text: "Display"
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter

        Rectangle {
            x: 0; y: 23; width: 230; height: 46; radius: 10; z: -1
            color: "#ffffff"
            opacity: currentTab === "display" ? 0 : (displayHover.containsMouse ? 0.04 : 0)
            Behavior on opacity { NumberAnimation { duration: 150 } }
        }
        NavIcon { name: "display"; selected: currentTab === "display"; hovered: displayHover.containsMouse }
        MouseArea {
            id: displayHover
            // The row's own 56px band, not the whole 92px label box: the boxes overlap, and a
            // full-size area let the row below or above swallow most of this one's clicks
            x: 0; y: 18; width: parent.width; height: 56
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: backend.switchTab("display")
        }
    }
    Image {
        id: element

        x: 14
        y: 15

        source: Qt.resolvedUrl("assets/element.png")
    }
    Image {
        id: element_1

        x: 63
        y: 23

        source: Qt.resolvedUrl("assets/element_1.png")
    }
    Text {
        id: effects

        x: 14
        y: 295

        height: 92
        width: 230

        color: currentTab === "effects" ? "#ffffff" : (effectsHover.containsMouse ? "#cdcdcd" : "#9a9a9a")
        font.family: "Gilmer Bold"
        font.letterSpacing: 0.8
        font.pixelSize: 18
        font.weight: Font.Bold
        horizontalAlignment: Text.AlignLeft
        leftPadding: 48
        lineHeight: 20
        lineHeightMode: Text.FixedHeight
        text: "Effects"
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter

        Rectangle {
            x: 0; y: 23; width: 230; height: 46; radius: 10; z: -1
            color: "#ffffff"
            opacity: currentTab === "effects" ? 0 : (effectsHover.containsMouse ? 0.04 : 0)
            Behavior on opacity { NumberAnimation { duration: 150 } }
        }
        NavIcon { name: "effects"; selected: currentTab === "effects"; hovered: effectsHover.containsMouse }
        MouseArea {
            id: effectsHover
            // The row's own 56px band, not the whole 92px label box: the boxes overlap, and a
            // full-size area let the row below or above swallow most of this one's clicks
            x: 0; y: 18; width: parent.width; height: 56
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: backend.switchTab("effects")
        }
    }

    Text {
        id: performance

        x: 14
        y: 351

        height: 92
        width: 230

        color: currentTab === "performance" ? "#ffffff" : (performanceHover.containsMouse ? "#cdcdcd" : "#9a9a9a")
        font.family: "Gilmer Bold"
        font.letterSpacing: 0.8
        font.pixelSize: 18
        font.weight: Font.Bold
        horizontalAlignment: Text.AlignLeft
        leftPadding: 48
        lineHeight: 20
        lineHeightMode: Text.FixedHeight
        text: "Performance"
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter

        Rectangle {
            x: 0; y: 23; width: 230; height: 46; radius: 10; z: -1
            color: "#ffffff"
            opacity: currentTab === "performance" ? 0 : (performanceHover.containsMouse ? 0.04 : 0)
            Behavior on opacity { NumberAnimation { duration: 150 } }
        }
        NavIcon { name: "performance"; selected: currentTab === "performance"; hovered: performanceHover.containsMouse }
        MouseArea {
            id: performanceHover
            // The row's own 56px band, not the whole 92px label box: the boxes overlap, and a
            // full-size area let the row below or above swallow most of this one's clicks
            x: 0; y: 18; width: parent.width; height: 56
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: backend.switchTab("performance")
        }
    }
    Text {
        id: extras

        x: 14
        y: 463

        height: 92
        width: 230

        color: currentTab === "extras" ? "#ffffff" : (extrasHover.containsMouse ? "#cdcdcd" : "#9a9a9a")
        font.family: "Gilmer Bold"
        font.letterSpacing: 0.8
        font.pixelSize: 18
        font.weight: Font.Bold
        horizontalAlignment: Text.AlignLeft
        leftPadding: 48
        lineHeight: 20
        lineHeightMode: Text.FixedHeight
        text: "Extras"
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter

        Rectangle {
            x: 0; y: 23; width: 230; height: 46; radius: 10; z: -1
            color: "#ffffff"
            opacity: currentTab === "extras" ? 0 : (extrasHover.containsMouse ? 0.04 : 0)
            Behavior on opacity { NumberAnimation { duration: 150 } }
        }
        NavIcon { name: "extras"; selected: currentTab === "extras"; hovered: extrasHover.containsMouse }
        MouseArea {
            id: extrasHover
            // The row's own 56px band, not the whole 92px label box: the boxes overlap, and a
            // full-size area let the row below or above swallow most of this one's clicks
            x: 0; y: 18; width: parent.width; height: 56
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: backend.switchTab("extras")
        }
    }
    // Left border line
    Rectangle {
        x: 569
        y: 21
        width: 2
        height: 33
        color: "#d9d9d9"
        opacity: 0.06
        z: -1
    }
    // Right border line
    Rectangle {
        x: 681
        y: 21
        width: 2
        height: 33
        color: "#d9d9d9"
        opacity: 0.06
        z: -1
    }
    Image {
        id: discord_logo_discord_icon_transparent_free_png_1

        x: 4
        y: 958

        source: Qt.resolvedUrl(
                    "assets/discord_logo_discord_icon_transparent_free_png_1.png")
        
        opacity: discordHover.containsMouse ? 1.0 : 0.75
        Behavior on opacity { NumberAnimation { duration: 150 } }
        
        MouseArea {
            id: discordHover
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: backend.openDiscordLink()
        }
    }
    // Version / update pill (bottom of sidebar). Rises to make room for the notes panel.
    Rectangle {
        id: versionPill
        x: 56
        y: 972 - (updateNotesPanel.visible ? updateNotesPanel.height + 8 : 0)
        Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        width: verText.width + 20
        height: 24
        radius: 12
        color: updateVersion !== "" ? (updHover.containsMouse ? "#3d88c4" : "#3579b1") : "transparent"
        border.color: updateVersion !== "" ? "transparent" : "#2a3140"
        border.width: 0
        Behavior on color { ColorAnimation { duration: 150 } }
        Text {
            id: verText
            anchors.centerIn: parent
            text: updateVersion !== "" ? "Update " + updateVersion + " available" : "v" + backend.appVersion()
            // Remote text, never markup: styled text could load images from the network
            textFormat: Text.PlainText
            color: updateVersion !== "" ? "#ffffff" : "#5a6070"
            font.family: "Gilmer Bold"; font.pixelSize: 11; font.weight: Font.Bold
        }
        MouseArea {
            id: updHover
            anchors.fill: parent
            hoverEnabled: true
            enabled: updateVersion !== ""
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: backend.openUrl(updateUrl)
        }
    }

    // What is in that update, as sent by the update check
    Rectangle {
        id: updateNotesPanel
        x: 56
        y: versionPill.y + versionPill.height + 8
        width: 200
        height: updateNotesText.height + 24
        radius: 10
        color: "#0d0e12"
        border.color: "#1e2430"
        border.width: 0
        visible: updateVersion !== "" && updateNotes !== ""

        Rectangle { x: 12; y: 12; width: 3; height: parent.height - 24; radius: 2; color: "#3579b1" }

        Text {
            id: updateNotesText
            x: 25
            y: 12
            width: parent.width - 37
            text: updateNotes
            textFormat: Text.PlainText
            color: "#9aa3b2"
            font.family: "Gilmer Bold"
            font.pixelSize: 11
            wrapMode: Text.WordWrap
            maximumLineCount: 8
            elide: Text.ElideRight
        }
    }

    // Right panel vertical divider. Extras has no details panel: it uses the full width.
    Rectangle {
        x: 796
        y: 85
        width: 1
        height: 926
        color: "#ffffff"
        opacity: 0.04
        visible: currentTab !== "extras"
    }

    // Right panel header
    Text {
        x: 827
        y: 96
        visible: currentTab !== "extras"
        text: "SETTING DETAILS"
        color: "#4a4e5a"
        font.family: "Gilmer Bold"
        font.pixelSize: 10
        font.weight: Font.Bold
        font.letterSpacing: 2.5
    }

    // ==================== RIGHT-SIDE PANEL (vertical stack) ====================
    Column {
        id: rightSidePanel
        x: 827
        y: 122
        width: 577
        spacing: 0
        visible: currentTab !== "extras"

        // Read once per change, shared by every part of the panel
        readonly property var info: {
            var _ = settingsVersion;
            var key = backend.selectedSettingKey;
            return key === "" ? ({}) : backend.getSelectedSettingInfo();
        }

        // Whether this setting is drawn by LivePreview. Asked of the data, never of
        // livePreview.visible: an Item is only visible when its ancestors are too, so
        // reading that here would make the answer depend on what it decides.
        readonly property bool liveDrawn: {
            var _ = settingsVersion;
            var key = backend.selectedSettingKey;
            return key !== "" && livePreview.supports(key);
        }

        // Only a setting with a real picture gets the picture box. The rest show their name
        // and value in a plain header instead of an empty frame.
        readonly property bool hasMedia: {
            var _ = settingsVersion;
            var key = backend.selectedSettingKey;
            if (key === "") return false;
            if (liveDrawn) return true;
            return backend.getPreviewImage(key, backend.getSettingValue(key)) !== "";
        }

        // Layer 2: Preview Image (secondary panel)
        Item {
            width: parent.width
            height: 333
            visible: rightSidePanel.hasMedia
            opacity: mainWindow.detailsFade
            y: (1 - mainWindow.detailsFade) * 6

            // Coming back from a setting that had no picture, the effect behind this box
            // can still be holding the last frame it drew. Re-assert what belongs here.
            onVisibleChanged: if (visible) previewClip.applyWant()

            // Content rendered through MultiEffect for rounded corner clipping
            Rectangle {
                id: previewClip
                anchors.fill: parent
                radius: 10
                color: rightSidePanel.liveDrawn ? "transparent" : "#0c0f16"
                visible: false

                // One picture crossfades into the next so a new source never flashes black.
                //
                // Everything below is decided from wantSource and Image.status alone. An
                // earlier version also tested `opacity === 0`, but opacity is animated, so
                // during the 180ms fade the test answered for a state the box was no longer
                // in, the swap was skipped, and whichever picture was up stayed up until
                // something else moved. Source and status are the only facts here.
                property bool frontIsA: true

                // What this box should be showing right now. Empty means the live-drawn
                // preview is in charge, or the setting has no picture at all.
                readonly property url wantSource: {
                    var _ = settingsVersion;
                    var key = backend.selectedSettingKey;
                    if (key === "" || !rightSidePanel.hasMedia) return "";
                    if (rightSidePanel.liveDrawn) return "";
                    var path = backend.getPreviewImage(key, backend.getSettingValue(key));
                    // Qt.resolvedUrl("") resolves to this file, which would then be handed
                    // to an Image as a source that can never load.
                    return path === "" ? "" : Qt.resolvedUrl(path);
                }
                // A new setting shows its picture at once. A new value of the same setting waits
                // a moment first, so dragging a slider across several captures settles on one
                // picture instead of flickering through all of them.
                property string wantKey: ""
                onWantSourceChanged: {
                    split = 0;
                    var key = backend.selectedSettingKey;
                    if (key !== wantKey || String(wantSource) === "") { wantKey = key; settle.stop(); applyWant(); }
                    else settle.restart();
                }
                Timer { id: settle; interval: 160; onTriggered: previewClip.applyWant() }
                Component.onCompleted: applyWant()

                // The other end of the setting, to hold the current picture against: Off
                // beside On, None beside 8GB. Revealed from the left as far as the divider.
                readonly property var compare: {
                    var _ = settingsVersion;
                    var key = backend.selectedSettingKey;
                    if (key === "" || rightSidePanel.liveDrawn || !rightSidePanel.hasMedia) return ({});
                    return backend.getPreviewCompare(key, backend.getSettingValue(key));
                }
                readonly property bool canCompare: !!compare.path
                // The labels keep the setting's own order, lower on the left. So the other
                // picture comes in from the left when it is the lower state, and from the
                // right when the chosen state is the lowest and the other is above it.
                readonly property bool fromRight: compare.side === "right"
                // How much of the width shows the other picture, 0 to 1. A new picture
                // starts on the chosen state, with nothing revealed.
                property real split: 0
                // Set while the pointer is wiping, so the divider follows it exactly; a snap
                // from a label or a key still glides. Not read off compareDrag.pressed: the
                // press is delivered before that property's bindings have caught up.
                property bool wiping: false
                Behavior on split { enabled: !previewClip.wiping; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                // Whether any of the other picture is on show. Asked of the data: an item
                // inside this hidden source never reports itself visible.
                readonly property bool revealing: canCompare && split > 0

                function applyWant() {
                    var front = frontIsA ? previewImageA : previewImageB;
                    var back = frontIsA ? previewImageB : previewImageA;
                    if (String(wantSource) === "") {
                        previewImageA.source = "";
                        previewImageB.source = "";
                        previewImageA.opacity = 0;
                        previewImageB.opacity = 0;
                        frontIsA = true;
                        return;
                    }
                    if (String(front.source) === String(wantSource)) {
                        // Already the right picture: make sure it is the one on show
                        if (front.status === Image.Ready) {
                            front.opacity = 1;
                            back.opacity = 0;
                        }
                        return;
                    }
                    back.source = wantSource;
                    if (back.status === Image.Ready) imageReady(back);
                }

                // Called whenever either image finishes loading. A load that finished for a
                // source nobody wants any more is ignored rather than shown.
                function imageReady(img) {
                    if (String(img.source) !== String(wantSource)) return;
                    var other = (img === previewImageA) ? previewImageB : previewImageA;
                    frontIsA = (img === previewImageA);
                    img.opacity = 1;
                    coveredTimer.covered = other;
                    coveredTimer.restart();
                }
                // Clears the picture underneath once the one on top has finished fading in
                Timer {
                    id: coveredTimer
                    property var covered: null
                    interval: 300
                    onTriggered: {
                        var front = previewClip.frontIsA ? previewImageA : previewImageB;
                        if (covered && covered !== front) covered.opacity = 0;
                    }
                }

                Image {
                    id: previewImageA
                    // Decoded near the size it is shown at: a 2400px capture squeezed into the box
                    // without this shimmers and looks rough
                    sourceSize.width: 1400
                    mipmap: true
                    anchors.fill: parent
                    source: ""
                    fillMode: Image.PreserveAspectCrop
                    smooth: true
                    asynchronous: true
                    opacity: 0
                    z: previewClip.frontIsA ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.InOutQuad } }
                    onStatusChanged: if (status === Image.Ready) previewClip.imageReady(previewImageA)
                }

                Image {
                    id: previewImageB
                    // Decoded near the size it is shown at: a 2400px capture squeezed into the box
                    // without this shimmers and looks rough
                    sourceSize.width: 1400
                    mipmap: true
                    anchors.fill: parent
                    source: ""
                    fillMode: Image.PreserveAspectCrop
                    smooth: true
                    asynchronous: true
                    opacity: 0
                    z: previewClip.frontIsA ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.InOutQuad } }
                    onStatusChanged: if (status === Image.Ready) previewClip.imageReady(previewImageB)
                }

                // The other picture, cut off at the divider. Same crop as the one under it,
                // so the two line up exactly and only the setting differs. Nothing in this
                // hidden source sets `visible`: the effect renders it as if shown, and an
                // item that has once been explicitly hidden here stays out of the render.
                // Width and opacity do the hiding instead.
                Item {
                    id: compareClip
                    x: previewClip.fromRight ? parent.width - width : 0
                    y: 0
                    height: parent.height
                    width: previewClip.canCompare ? Math.round(parent.width * previewClip.split) : 0
                    clip: true
                    z: 2
                    Image {
                        id: compareImage
                        // Decoded near the size it is shown at: a 2400px capture squeezed into the box
                        // without this shimmers and looks rough
                        sourceSize.width: 1400
                        mipmap: true
                        x: -compareClip.x
                        width: previewClip.width
                        height: previewClip.height
                        source: previewClip.canCompare ? Qt.resolvedUrl(previewClip.compare.path) : ""
                        fillMode: Image.PreserveAspectCrop
                        smooth: true
                        asynchronous: true
                    }
                }
                Rectangle {
                    z: 3
                    x: (previewClip.fromRight ? compareClip.x : compareClip.width) - 1
                    width: 2
                    height: parent.height
                    color: "#ffffff"
                    opacity: previewClip.revealing ? 0.85 : 0
                }
            }

            // Rounded corner mask
            Item {
                id: previewMask
                anchors.fill: parent
                visible: false
                layer.enabled: true
                Rectangle {
                    anchors.fill: parent
                    radius: 10
                    color: "white"
                }
            }

            // Live-drawn preview for diagram-style settings (FOV, gauges, shadows, etc.)
            // Sits under the image layer; previewClip goes transparent when this is active.
            LivePreview {
                id: livePreview
                anchors.fill: parent
                settingKey: backend.selectedSettingKey
                visible: rightSidePanel.liveDrawn
                value: {
                    var _ = settingsVersion;
                    return settingKey === "" ? "" : backend.getSettingValue(settingKey);
                }
                resWidth: { var _ = settingsVersion; return parseInt(backend.getSettingValue("defaultres")) || 1920; }
                resHeight: { var _ = settingsVersion; return parseInt(backend.getSettingValue("defaultresheight")) || 1080; }
                nativeWidth: { var _ = settingsVersion; return backend.getNativeResolution().width; }
                nativeHeight: { var _ = settingsVersion; return backend.getNativeResolution().height; }
                aspectName: { var _ = settingsVersion; return backend.getCurrentAspect(); }
                shapeRatio: resHeight > 0 ? resWidth / resHeight : 1.7778
            }

            MultiEffect {
                source: previewClip
                anchors.fill: parent
                maskEnabled: true
                maskSource: previewMask
            }

            // Frame: hairline border over whichever preview is showing
            Rectangle {
                anchors.fill: parent
                radius: 10
                color: "transparent"
                border.color: "#ffffff"
                border.width: 1
                opacity: 0.07
            }

            // What kind of picture this is, said once and quietly: a capture from the game,
            // or a drawing that explains. Instruments such as the FOV cone say neither,
            // since nobody could take them for the game.
            component PreviewTag: Rectangle {
                property string label: ""
                property bool onImage: false
                visible: label !== ""
                width: tagText.implicitWidth + (onImage ? 14 : 0)
                height: 18
                radius: 5
                color: onImage ? "#b00b0d14" : "transparent"
                Text {
                    id: tagText
                    anchors.centerIn: parent
                    text: parent.label
                    color: parent.onImage ? "#c8cdd6" : "#565d6d"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    font.letterSpacing: 1.6
                }
            }
            readonly property bool showsCapture: !rightSidePanel.liveDrawn && String(previewClip.wantSource) !== ""
            // A setting between two captures shows the nearer one and says so: Texture
            // Streaming at 4GB shows the 8GB capture, LOD at 1.0 shows 0.6.
            readonly property string capturedAt: {
                var _ = settingsVersion;
                var key = backend.selectedSettingKey;
                return key === "" || !showsCapture ? "" : backend.getPreviewCapturedAt(key, backend.getSettingValue(key));
            }
            PreviewTag {
                x: 12; y: 12
                onImage: parent.showsCapture
                label: !parent.showsCapture ? "" : (parent.capturedAt !== "" ? "IN-GAME \u00b7 CAPTURED AT " + parent.capturedAt.toUpperCase() : "IN-GAME")
            }

            // Compare: press anywhere on the picture and the other state fills up to the
            // pointer; drag to wipe. The labels below snap to one state or the other, and
            // once the picture has been clicked, the arrow keys move the divider too.
            MouseArea {
                id: compareDrag
                anchors.fill: parent
                enabled: previewClip.canCompare
                hoverEnabled: enabled
                cursorShape: enabled ? Qt.SizeHorCursor : Qt.ArrowCursor
                function place(px) { var f = Math.max(0, Math.min(1, px / width)); previewClip.split = previewClip.fromRight ? 1 - f : f; }
                onPressed: function (m) { parent.forceActiveFocus(); previewClip.wiping = true; place(m.x); }
                onPositionChanged: function (m) { if (pressed) place(m.x); }
                onReleased: previewClip.wiping = false
                onCanceled: previewClip.wiping = false
            }
            // The keys move the divider the way they point, whichever side it started from
            function nudge(dir) { if (previewClip.canCompare) previewClip.split = Math.max(0, Math.min(1, previewClip.split + (previewClip.fromRight ? -dir : dir) * 0.1)); }
            Keys.onLeftPressed: nudge(-1)
            Keys.onRightPressed: nudge(1)

            // The handle on the divider
            Rectangle {
                visible: previewClip.revealing
                x: Math.max(4, Math.min(parent.width - width - 4, (previewClip.fromRight ? compareClip.x : compareClip.width) - width / 2))
                y: parent.height / 2 - height / 2
                width: 26; height: 26; radius: 13
                color: "#0b0d14"
                border.color: "#ffffff"
                border.width: 1.5
                Canvas {
                    anchors.fill: parent
                    onPaint: {
                        var c = getContext("2d"); c.reset(); c.strokeStyle = "#ffffff"; c.lineWidth = 1.5; c.lineCap = "round";
                        c.beginPath(); c.moveTo(11, 9); c.lineTo(7, 13); c.lineTo(11, 17); c.stroke();
                        c.beginPath(); c.moveTo(15, 9); c.lineTo(19, 13); c.lineTo(15, 17); c.stroke();
                    }
                }
            }

            // The two states, named at the bottom corners. Click one to see only it.
            component CompareLabel: Rectangle {
                property string label: ""
                property bool current: false
                property bool lit: false
                signal picked()
                visible: previewClip.canCompare && label !== ""
                width: compareText.implicitWidth + 16
                height: 20
                radius: 5
                color: "#d80b0d14"
                Text {
                    id: compareText
                    anchors.centerIn: parent
                    text: parent.label.toUpperCase()
                    color: parent.lit ? "#ffffff" : "#9aa1ae"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    font.letterSpacing: 1.6
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.picked() }
            }
            CompareLabel {
                id: compareLow
                x: 12; y: parent.height - height - 12
                label: (previewClip.fromRight ? previewClip.compare.current : previewClip.compare.label) || ""
                lit: previewClip.fromRight ? previewClip.split <= 0.5 : previewClip.split > 0.5
                onPicked: previewClip.split = previewClip.fromRight ? 0 : 1
            }
            // Until the picture is touched, say what it can do
            Rectangle {
                visible: compareLow.visible && previewClip.split === 0
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: compareLow.verticalCenter
                width: compareHint.implicitWidth + 16
                height: 20
                radius: 5
                color: "#d80b0d14"
                Text {
                    id: compareHint
                    anchors.centerIn: parent
                    text: "DRAG TO COMPARE"
                    color: "#9aa1ae"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    font.letterSpacing: 1.6
                }
            }
            CompareLabel {
                x: parent.width - width - 12; y: parent.height - height - 12
                label: (previewClip.fromRight ? previewClip.compare.label : previewClip.compare.current) || ""
                lit: previewClip.fromRight ? previewClip.split > 0.5 : previewClip.split <= 0.5
                onPicked: previewClip.split = previewClip.fromRight ? 1 : 0
            }
        }

        Item { width: 1; height: rightSidePanel.hasMedia ? 22 : 2 }

        // What the setting is and what it is set to: the first thing to read
        Item {
            id: detailsHeader
            width: parent.width
            height: 34
            visible: backend.selectedSettingKey !== ""
            opacity: mainWindow.detailsFade

            Text {
                id: detailsTitle
                anchors.left: parent.left
                anchors.right: detailsValuePill.visible ? detailsValuePill.left : parent.right
                anchors.rightMargin: detailsValuePill.visible ? 16 : 0
                anchors.verticalCenter: parent.verticalCenter
                text: rightSidePanel.info.name || ""
                color: "#ffffff"
                elide: Text.ElideRight
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }

            // The current value, readable rather than raw. Quiet, so it doesn't compete
            // with the name.
            Rectangle {
                id: detailsValuePill
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(detailsValueMetrics.advanceWidth + 26, parent.width * 0.45)
                height: 30
                radius: 8
                color: "#171d28"
                border.color: "#29313f"
                border.width: 0
                visible: detailsValueText.text !== ""
                TextMetrics {
                    id: detailsValueMetrics
                    font: detailsValueText.font
                    text: detailsValueText.text
                }
                Text {
                    id: detailsValueText
                    anchors.centerIn: parent
                    width: parent.width - 26
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideMiddle
                    text: rightSidePanel.info.option_label || ""
                    color: "#e8ecf3"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 14
                    font.weight: Font.Bold
                }
            }
        }

        Item { width: 1; height: 12 }

        // What it does, in plain words. The main text of the panel.
        Text {
            id: detailsDescription
            width: parent.width
            opacity: mainWindow.detailsFade
            text: rightSidePanel.info.description || ""
            color: "#c3c8d1"
            font.family: "Gilmer Medium"
            font.pixelSize: 16
            lineHeight: 24
            lineHeightMode: Text.FixedHeight
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
        }

        // Why there is no picture, where there is none and a reason is owed
        Text {
            id: detailsNoPreview
            readonly property string reason: {
                var _ = settingsVersion;
                var key = backend.selectedSettingKey;
                return key === "" || rightSidePanel.hasMedia ? "" : backend.getNoPreviewReason(key);
            }
            visible: reason !== ""
            width: parent.width
            topPadding: 10
            opacity: mainWindow.detailsFade
            text: reason
            color: "#8a92a2"
            font.family: "Gilmer Medium"
            font.pixelSize: 13
            lineHeight: 20
            lineHeightMode: Text.FixedHeight
            wrapMode: Text.WordWrap
        }

        // A measured figure, where there is one (Resolution's pixel load)
        Text {
            id: detailsStat
            visible: !!rightSidePanel.info.stat
            topPadding: 10
            opacity: mainWindow.detailsFade
            text: (rightSidePanel.info.stat_label || "") + "   " + (rightSidePanel.info.stat || "")
            color: "#8a92a2"
            font.family: "Gilmer Bold"
            font.pixelSize: 13
            font.weight: Font.Bold
        }

        Item { width: 1; height: 30 }

        // The technical side, kept quiet: where it lives and the raw line for each key.
        // Click a line to copy it.
        Column {
            id: detailsTechnical
            width: parent.width
            visible: backend.selectedSettingKey !== ""
            opacity: mainWindow.detailsFade

            Rectangle { width: parent.width; height: 1; color: "#ffffff"; opacity: 0.06 }
            Item { width: 1; height: 14 }

            // A file keeps its own spelling in mono; a place that isn't a file reads as text
            Text {
                id: detailsSource
                width: parent.width
                text: rightSidePanel.info.source || ""
                color: "#7d8596"
                wrapMode: Text.WordWrap
                font.family: rightSidePanel.info.source_label === "Where" ? "Gilmer Bold" : "Consolas"
                font.pixelSize: 12
                font.weight: rightSidePanel.info.source_label === "Where" ? Font.Bold : Font.Normal
            }

            Item { width: 1; height: (factsRepeater.count > 0 || detailsPresetNote.visible) ? 8 : 0 }

            Text {
                id: detailsPresetNote
                visible: !!rightSidePanel.info.is_preset
                topPadding: 4
                text: "Sets " + (rightSidePanel.info.config_key || "")
                color: "#aeb5c1"
                font.family: "Gilmer Bold"
                font.pixelSize: 13
                font.weight: Font.Bold
            }

            Repeater {
                id: factsRepeater
                model: rightSidePanel.info.facts || []
                delegate: Item {
                    id: factRow
                    property bool copied: false
                    readonly property bool bare: modelData.key === ""
                    readonly property string line: bare ? modelData.value : modelData.key + " " + modelData.value
                    width: detailsTechnical.width
                    height: factValue.height + 12
                    Timer { id: copiedTimer; interval: 1200; onTriggered: factRow.copied = false }

                    Rectangle {
                        x: -10
                        width: parent.width + 20
                        height: parent.height
                        radius: 6
                        color: "#ffffff"
                        opacity: factHover.containsMouse ? 0.045 : 0
                        Behavior on opacity { NumberAnimation { duration: motionFast } }
                    }
                    Text {
                        id: factKey
                        visible: !factRow.bare
                        y: 6
                        width: Math.min(implicitWidth, parent.width * 0.62)
                        elide: Text.ElideMiddle
                        text: modelData.key
                        color: "#8a92a2"
                        font.family: "Consolas"
                        font.pixelSize: 13
                    }
                    // Right-aligned beside its key; a bare value takes the whole line and wraps
                    Text {
                        id: factValue
                        y: 6
                        x: factRow.bare ? 0 : parent.width - width
                        width: factRow.bare ? parent.width - 64 : Math.min(implicitWidth, parent.width - factKey.width - 24)
                        horizontalAlignment: factRow.bare ? Text.AlignLeft : Text.AlignRight
                        wrapMode: factRow.bare ? Text.WrapAtWordBoundaryOrAnywhere : Text.NoWrap
                        elide: factRow.bare ? Text.ElideNone : Text.ElideLeft
                        text: modelData.value
                        color: "#dfe4ec"
                        font.family: "Consolas"
                        font.pixelSize: 13
                        opacity: factRow.copied ? 0 : 1
                        Behavior on opacity { NumberAnimation { duration: motionFast } }
                    }
                    Text {
                        anchors.right: parent.right
                        y: 6
                        text: "Copied"
                        color: "#5aa3e0"
                        font.family: "Gilmer Bold"
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        opacity: factRow.copied ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: motionFast } }
                    }
                    MouseArea {
                        id: factHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            backend.copyText(factRow.line);
                            factRow.copied = true;
                            copiedTimer.restart();
                        }
                    }
                }
            }
        }
    }

    Image {
        id: sun1
        x: -46
        y: 260
        source: "images/Sun.svg"
        fillMode: Image.PreserveAspectFit
    }
    
    // ==================== GRAPHICS TAB CONTENT ====================
    Item {
        id: graphicsTabContent

        x: 264
        y: 120
        width: 532
        height: 800

        // Setting dividers
        Repeater {
            model: [80, 188, 272, 356]
            Rectangle {
                x: 16; y: modelData; width: 500; height: 1
                color: "#ffffff"; opacity: 0.05
            }
        }
        
        visible: currentTab === "graphics"
        opacity: visible ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        
        // Setting 1: SSAO
        Item {
            property bool hovered: false
            property string settingKey: "ssao_quality"
            HoverHandler { onHoveredChanged: parent.hovered = hovered }
            y: 0
            width: 532
            height: 80

            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("ssao_quality")
            }
            

            
            Column {
                x: 16
                y: 6
                width: parent.width - 32
                spacing: 4
                
                // Title + Toggle Row
                Row {
                    spacing: 0
                    
                    Item { width: 452; height: 30
                        Text {
                        text: "SSAO"
                        color: backend.selectedSettingKey === "ssao_quality" ? "#ffffff" : "#d0d3d9"
                        font.family: "Gilmer Bold"
                        font.pixelSize: 24
                        font.weight: Font.Bold
                        
                        }
                    }
                    
                    Item {
                        width: 40
                        height: 30
                        
                        Rectangle {
                            id: ssaoToggleNew
                            y: 3
                            width: 40
                            height: 24
                            radius: 12
                            color: (settingsVersion >= 0 && backend.getSettingToggle("ssao_quality")) ? "#3d88c4" : "#2b303c"
                            border.color: "#232836"
                            border.width: 1
                            Behavior on color { ColorAnimation { duration: 180 } }
                            
                            Rectangle {
                                id: ssaoKnobNew
                                x: (settingsVersion >= 0 && backend.getSettingToggle("ssao_quality")) ? 19 : 3
                                y: 3
                                width: 18
                                height: 18
                                radius: 9
                                color: "#eef0f4"
                                
                                Behavior on x {
                                    NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                                }
                            }
                            
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                hoverEnabled: true
                                onClicked: {
                                    var current = backend.getSettingToggle("ssao_quality")
                                    backend.setSettingToggle("ssao_quality", !current)
                                }
                            }
                        }
                    }
                }
                
                Text {
                    text: backend.getSettingShort("ssao_quality")
                    color: "#7d8596"
                    font.family: "Gilmer Medium"
                    font.pixelSize: 14
                }
            }
        }
        
        Item {
            property bool hovered: hh2.hovered || ch2.hovered
            property string settingKey: "mat_antialias_mode"
            HoverHandler { id: hh2 }
            y: 84
            width: 532
            height: 104
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("mat_antialias_mode")
            }
        }
        // Setting 2: Anti-Aliasing
        Column {
            HoverHandler { id: ch2 }
            x: 16
            y: 84 + 6
            spacing: 0

            Text {
                text: "Anti-Aliasing"
                color: backend.selectedSettingKey === "mat_antialias_mode" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: backend.getSettingShort("mat_antialias_mode")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            // Styled like Texture Budget
            ChoiceBar {
                settingKey: "mat_antialias_mode"
                segmentWidth: 90
                currentValue: { var _ = settingsVersion; return backend.getSettingValue("mat_antialias_mode") }
                options: [
                    { label: "Off", choice: "Off", value: "0" },
                    { label: "TSAA", choice: "TSAA", value: "12" }
                ]
            }
        }
        
        Item {
            property bool hovered: hh3.hovered || ch3.hovered
            property string settingKey: "volumetric_lighting"
            HoverHandler { id: hh3 }
            y: 192
            width: 532
            height: 80
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("volumetric_lighting")
            }
        }
        // Setting 3: Volumetric Lighting
        Column {
            HoverHandler { id: ch3 }
            x: 16
            y: 192 + 6
            spacing: 4

            // Title + Toggle Row
            Row {
                spacing: 0

                Item { width: 452; height: 30
                    Text {
                    text: "Volumetric Lighting"
                    color: backend.selectedSettingKey === "volumetric_lighting" ? "#ffffff" : "#d0d3d9"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 24
                    font.weight: Font.Bold
                    
                    }
                }
                
                Item {
                    width: 40
                    height: 30
                    
                    Rectangle {
                        id: volLightToggleNew
                        y: 3
                        width: 40
                        height: 24
                        radius: 12
                        color: (settingsVersion >= 0 && backend.getSettingToggle("volumetric_lighting")) ? "#3d88c4" : "#2b303c"
                        border.color: "#232836"
                        border.width: 1
                        Behavior on color { ColorAnimation { duration: 180 } }
                        
                        Rectangle {
                            id: volLightKnobNew
                            x: (settingsVersion >= 0 && backend.getSettingToggle("volumetric_lighting")) ? 19 : 3
                            y: 3
                            width: 18
                            height: 18
                            radius: 9
                            color: "#eef0f4"
                            
                            Behavior on x {
                                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                            }
                        }
                        
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true
                            onClicked: {
                                var current = backend.getSettingToggle("volumetric_lighting")
                                backend.setSettingToggle("volumetric_lighting", !current)
                            }
                        }
                    }
                }
            }
            
            Text {
                text: backend.getSettingShort("volumetric_lighting")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
        }
        
        Item {
            property bool hovered: hh4.hovered || ch4.hovered
            property string settingKey: "volumetric_fog"
            HoverHandler { id: hh4 }
            y: 276
            width: 532
            height: 80
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("volumetric_fog")
            }
        }
        // Setting 4: Volumetric Fog
        Column {
            HoverHandler { id: ch4 }
            x: 16
            y: 276 + 6
            spacing: 4
            
            // Title + Toggle Row
            Row {
                spacing: 0
                
                Item { width: 452; height: 30
                    Text {
                    text: "Volumetric Fog"
                    color: backend.selectedSettingKey === "volumetric_fog" ? "#ffffff" : "#d0d3d9"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 24
                    font.weight: Font.Bold
                    
                    }
                }
                
                Item {
                    width: 40
                    height: 30
                    
                    Rectangle {
                        id: volFogToggleNew
                        y: 3
                        width: 40
                        height: 24
                        radius: 12
                        color: (settingsVersion >= 0 && backend.getSettingToggle("volumetric_fog")) ? "#3d88c4" : "#2b303c"
                        border.color: "#232836"
                        border.width: 1
                        Behavior on color { ColorAnimation { duration: 180 } }
                        
                        Rectangle {
                            id: volFogKnobNew
                            x: (settingsVersion >= 0 && backend.getSettingToggle("volumetric_fog")) ? 19 : 3
                            y: 3
                            width: 18
                            height: 18
                            radius: 9
                            color: "#eef0f4"
                            
                            Behavior on x {
                                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                            }
                        }
                        
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true
                            onClicked: {
                                var current = backend.getSettingToggle("volumetric_fog")
                                backend.setSettingToggle("volumetric_fog", !current)
                            }
                        }
                    }
                }
            }
            
            Text {
                text: backend.getSettingShort("volumetric_fog")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
        }
        
        Item {
            property bool hovered: hh5.hovered || ch5.hovered
            property string settingKey: "map_detail_level"
            HoverHandler { id: hh5 }
            y: 360
            width: 532
            height: 80
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("map_detail_level")
            }
        }
        // Setting 5: Map Detail
        Column {
            HoverHandler { id: ch5 }
            x: 16
            y: 360 + 6
            spacing: 4
            
            // Title + Toggle Row
            Row {
                spacing: 0
                
                Item { width: 452; height: 30
                    Text {
                    text: "Map Detail"
                    color: backend.selectedSettingKey === "map_detail_level" ? "#ffffff" : "#d0d3d9"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 24
                    font.weight: Font.Bold
                    
                    }
                }
                
                Item {
                    width: 40
                    height: 30
                    
                    Rectangle {
                        id: mapDetailToggleNew
                        y: 3
                        width: 40
                        height: 24
                        radius: 12
                        color: (settingsVersion >= 0 && backend.getSettingToggle("map_detail_level")) ? "#3d88c4" : "#2b303c"
                        border.color: "#232836"
                        border.width: 1
                        Behavior on color { ColorAnimation { duration: 180 } }
                        
                        Rectangle {
                            id: mapDetailKnobNew
                            x: (settingsVersion >= 0 && backend.getSettingToggle("map_detail_level")) ? 19 : 3
                            y: 3
                            width: 18
                            height: 18
                            radius: 9
                            color: "#eef0f4"
                            
                            Behavior on x {
                                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                            }
                        }
                        
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true
                            onClicked: {
                                var current = backend.getSettingToggle("map_detail_level")
                                backend.setSettingToggle("map_detail_level", !current)
                            }
                        }
                    }
                }
            }
            
            Text {
                text: backend.getSettingShort("map_detail_level")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
        }
    }
    
    // TEXTURES TAB CONTENT
    Item {
        id: texturesTabContent
        x: 264
        y: 120

        Repeater {
            model: [104, 212, 320, 404]
            Rectangle {
                x: 16; y: modelData; width: 500; height: 1
                color: "#ffffff"; opacity: 0.05
            }
        }
        width: 500
        height: 800
        visible: currentTab === "textures"
        opacity: visible ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        
        Item {
            property bool hovered: hh6.hovered || ch6.hovered
            property string settingKey: "stream_memory"
            HoverHandler { id: hh6 }
            y: 0
            width: 532
            height: 104
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("stream_memory")
            }
        }
        // Setting 1: Texture Streaming Budget
        Column {
            HoverHandler { id: ch6 }
            x: 16
            y: 0 + 6
            spacing: 0

            Text {
                text: "Texture Streaming Budget"
                color: backend.selectedSettingKey === "stream_memory" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: backend.getSettingShort("stream_memory")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            // 6-option selector
            StepTrack {
                settingKey: "stream_memory"
                width: 480
                currentValue: { var _ = settingsVersion; return backend.getSettingValue("stream_memory") }
                options: [
                    { label: "None", choice: "None", value: "0" },
                    { label: "2GB", choice: "2GB", value: "160000" },
                    { label: "3GB", choice: "3GB", value: "600000" },
                    { label: "4GB", choice: "4GB", value: "1000000" },
                    { label: "6GB", choice: "6GB", value: "2000000" },
                    { label: "8GB", choice: "8GB", value: "3000000" }
                ]
            }
        }
        
        Item {
            property bool hovered: hh7.hovered || ch7.hovered
            property string settingKey: "dynamic_streaming_budget"
            HoverHandler { id: hh7 }
            y: 324
            width: 532
            height: 80
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("dynamic_streaming_budget")
            }
        }
        // Setting 4: Dynamic Texture Streaming
        Column {
            id: dynamicStreamingRow
            HoverHandler { id: ch7 }
            x: 16
            y: 324 + 6
            spacing: 4
            readonly property bool available: settingsVersion >= 0 && backend.getSettingValue("stream_memory") !== "0"
            opacity: available ? 1.0 : 0.4

            Row {
                spacing: 0

                Item { width: 452; height: 30
                    Text {
                    text: "Dynamic Texture Streaming"
                    color: backend.selectedSettingKey === "dynamic_streaming_budget" ? "#ffffff" : "#d0d3d9"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 24
                    font.weight: Font.Bold
                    
                    }
                }
                
                Item {
                    width: 40
                    height: 30
                    
                    Rectangle {
                        id: dynamicStreamToggle
                        y: 9
                        width: 40
                        height: 24
                        radius: 12
                        color: (settingsVersion >= 0 && backend.getSettingToggle("dynamic_streaming_budget")) ? "#3d88c4" : "#2b303c"
                        border.color: "#232836"
                        border.width: 1
                        
                        Rectangle {
                            id: dynamicStreamKnob
                            x: (settingsVersion >= 0 && backend.getSettingToggle("dynamic_streaming_budget")) ? 19 : 3
                            y: 3
                            width: 18
                            height: 18
                            radius: 9
                            color: "#eef0f4"
                            
                            Behavior on x { NumberAnimation { duration: 200 } }
                        }
                        
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true
                            enabled: dynamicStreamingRow.available
                            onClicked: {
                                var current = backend.getSettingToggle("dynamic_streaming_budget")
                                backend.setSettingToggle("dynamic_streaming_budget", !current)
                            }
                        }
                        
                        Behavior on color { ColorAnimation { duration: 200 } }
                    }
                }
            }
            
            Text {
                text: backend.getSettingShort("dynamic_streaming_budget")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
        }
        
        Item {
            property bool hovered: hh8.hovered || ch8.hovered
            property string settingKey: "mat_picmip"
            HoverHandler { id: hh8 }
            y: 108
            width: 532
            height: 104
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("mat_picmip")
            }
        }
        // Setting 2: Texture Detail
        Column {
            HoverHandler { id: ch8 }
            x: 16
            y: 108 + 6
            spacing: 0

            Text {
                text: "Texture Detail"
                color: backend.selectedSettingKey === "mat_picmip" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: backend.getSettingShort("mat_picmip")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            StepTrack {
                settingKey: "mat_picmip"
                width: 300
                currentValue: { var _ = settingsVersion; return backend.getSettingValue("mat_picmip") }
                options: [
                    { label: "Low", choice: "Low", value: "4" },
                    { label: "Medium", choice: "Medium", value: "2" },
                    { label: "High", choice: "High", value: "0" }
                ]
            }
        }
        
        Item {
            property bool hovered: hh9.hovered || ch9.hovered
            property string settingKey: "mat_forceaniso"
            HoverHandler { id: hh9 }
            y: 216
            width: 532
            height: 104
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("mat_forceaniso")
            }
        }
        // Setting 3: Anisotropic Filtering
        Column {
            HoverHandler { id: ch9 }
            x: 16
            y: 216 + 6
            spacing: 0

            Text {
                text: "Anisotropic Filtering"
                color: backend.selectedSettingKey === "mat_forceaniso" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: backend.getSettingShort("mat_forceaniso")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            StepTrack {
                settingKey: "mat_forceaniso"
                width: 380
                currentValue: { var _ = settingsVersion; return backend.getSettingValue("mat_forceaniso") }
                options: [
                    { label: "Off", choice: "Off", value: "0" },
                    { label: "2x", choice: "2x", value: "2" },
                    { label: "8x", choice: "8x", value: "8" },
                    { label: "16x", choice: "16x", value: "16" }
                ]
            }
        }
        
        Item {
            property bool hovered: hh10.hovered || ch10.hovered
            property string settingKey: "mat_mip_linear"
            HoverHandler { id: hh10 }
            y: 408
            width: 532
            height: 80
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("mat_mip_linear")
            }
        }
        // Setting 5: Trilinear Filtering
        Column {
            HoverHandler { id: ch10 }
            x: 16
            y: 408 + 6
            spacing: 4
            
            Row {
                spacing: 0
                
                Item { width: 452; height: 30
                    Text {
                    text: "Trilinear Filtering"
                    color: backend.selectedSettingKey === "mat_mip_linear" ? "#ffffff" : "#d0d3d9"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 24
                    font.weight: Font.Bold
                    
                    }
                }
                
                Item {
                    width: 40
                    height: 30
                    
                    Rectangle {
                        id: trilinearToggle
                        y: 9
                        width: 40
                        height: 24
                        radius: 12
                        color: (settingsVersion >= 0 && backend.getSettingToggle("mat_mip_linear")) ? "#3d88c4" : "#2b303c"
                        border.color: "#232836"
                        border.width: 1
                        
                        Rectangle {
                            id: trilinearKnob
                            x: (settingsVersion >= 0 && backend.getSettingToggle("mat_mip_linear")) ? 19 : 3
                            y: 3
                            width: 18
                            height: 18
                            radius: 9
                            color: "#eef0f4"
                            
                            Behavior on x { NumberAnimation { duration: 200 } }
                        }
                        
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true
                            onClicked: {
                                var current = backend.getSettingToggle("mat_mip_linear")
                                backend.setSettingToggle("mat_mip_linear", !current)
                            }
                        }
                        
                        Behavior on color { ColorAnimation { duration: 200 } }
                    }
                }
            }
            
            Text {
                text: backend.getSettingShort("mat_mip_linear")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
        }
    }
    
    // SHADOWS TAB CONTENT
    Item {
        id: shadowsTabContent
        x: 264
        y: 120
        width: 532
        height: 800
        visible: currentTab === "shadows"
        opacity: visible ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 180 } }

        // One divider between the two groups. Inside a group, the settings that depend on the
        // one above hang off a thin guide instead of being split by dividers.
        Repeater {
            model: [188]
            Rectangle {
                x: 16; y: modelData; width: 500; height: 1
                color: "#ffffff"; opacity: 0.05
            }
        }
        Rectangle { x: 26; y: 90; width: 2; height: 94; radius: 1; color: "#ffffff"; opacity: 0.07 }
        Rectangle { x: 26; y: 282; width: 2; height: 202; radius: 1; color: "#ffffff"; opacity: 0.07 }

        Item {
            property bool hovered: hh11.hovered || ch11.hovered
            property string settingKey: "shadow_enable"
            HoverHandler { id: hh11 }
            y: 0
            width: 532
            height: 80
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("shadow_enable")
            }
        }
        // Setting 1: Dynamic Shadows (Master Toggle)
        Column {
            HoverHandler { id: ch11 }
            x: 16
            y: 0 + 6
            spacing: 4

            Row {
                spacing: 0

                Item { width: 452; height: 30
                    Text {
                    text: "Dynamic Shadows"
                    color: backend.selectedSettingKey === "shadow_enable" ? "#ffffff" : "#d0d3d9"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 24
                    font.weight: Font.Bold
                    
                    }
                }
                
                Item {
                    width: 40
                    height: 30
                    
                    Rectangle {
                        id: shadowEnableToggle
                        y: 9
                        width: 40
                        height: 24
                        radius: 12
                        color: (settingsVersion >= 0 && backend.getSettingToggle("shadow_enable")) ? "#3d88c4" : "#2b303c"
                        border.color: "#232836"
                        border.width: 1
                        
                        Rectangle {
                            id: shadowEnableKnob
                            x: (settingsVersion >= 0 && backend.getSettingToggle("shadow_enable")) ? 19 : 3
                            y: 3
                            width: 18
                            height: 18
                            radius: 9
                            color: "#eef0f4"
                            
                            Behavior on x { NumberAnimation { duration: 200 } }
                        }
                        
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true
                            onClicked: {
                                var current = backend.getSettingToggle("shadow_enable")
                                backend.setSettingToggle("shadow_enable", !current)
                                if (current && backend.selectedSettingKey === "shadow_quality") {
                                    backend.selectSetting("shadow_enable")
                                }
                            }
                        }
                        
                        Behavior on color { ColorAnimation { duration: 200 } }
                    }
                }
            }
            
            Text {
                text: backend.getSettingShort("shadow_enable")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
        }
        
        Item {
            property bool hovered: hh12.hovered || ch12.hovered
            property string settingKey: "shadow_quality"
            HoverHandler { id: hh12 }
            y: 84
            width: 532
            height: 104
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: (settingsVersion >= 0 && backend.getSettingToggle("shadow_enable")) ? Qt.PointingHandCursor : Qt.ArrowCursor
                hoverEnabled: false
                onClicked: {
                    if (backend.getSettingToggle("shadow_enable")) {
                        backend.selectSetting("shadow_quality")
                    }
                }
            }
        }
        // Setting 2: Shadow Quality (controlled by Dynamic Shadows)
        Column {
            HoverHandler { id: ch12 }
            x: 40
            y: 84 + 6
            spacing: 0
            opacity: (settingsVersion >= 0 && backend.getSettingToggle("shadow_enable")) ? 1.0 : 0.4

            Text {
                text: "Shadow Quality"
                color: backend.selectedSettingKey === "shadow_quality" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 22
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: (settingsVersion >= 0 && backend.getSettingToggle("shadow_enable")) ? backend.getSettingShort("shadow_quality") : "Needs Dynamic Shadows on"
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            StepTrack {
                settingKey: "shadow_quality"
                width: 300
                currentValue: { var _ = settingsVersion; return backend.getSettingValue("shadow_quality") }
                available: { var _ = settingsVersion; return backend.getSettingToggle("shadow_enable") }
                options: [
                    { label: "Low", choice: "Low", value: "Low" },
                    { label: "Medium", choice: "Medium", value: "Medium" },
                    { label: "High", choice: "High", value: "High" }
                ]
            }
            
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }
        
        Item {
            property bool hovered: hh13.hovered || ch13.hovered
            property string settingKey: "csm_enabled"
            HoverHandler { id: hh13 }
            y: 192
            width: 532
            height: 80
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("csm_enabled")
            }
        }
        // Setting 3: Sun Shadows (Master Toggle)
        Column {
            HoverHandler { id: ch13 }
            x: 16
            y: 192 + 6
            spacing: 4

            Row {
                spacing: 0

                Item { width: 452; height: 30
                    Text {
                    text: "Sun Shadows"
                    color: backend.selectedSettingKey === "csm_enabled" ? "#ffffff" : "#d0d3d9"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 24
                    font.weight: Font.Bold
                    
                    }
                }
                
                Item {
                    width: 40
                    height: 30
                    
                    Rectangle {
                        id: csmEnableToggle
                        y: 9
                        width: 40
                        height: 24
                        radius: 12
                        color: (settingsVersion >= 0 && backend.getSettingToggle("csm_enabled")) ? "#3d88c4" : "#2b303c"
                        border.color: "#232836"
                        border.width: 1
                        
                        Rectangle {
                            id: csmEnableKnob
                            x: (settingsVersion >= 0 && backend.getSettingToggle("csm_enabled")) ? 19 : 3
                            y: 3
                            width: 18
                            height: 18
                            radius: 9
                            color: "#eef0f4"
                            
                            Behavior on x { NumberAnimation { duration: 200 } }
                        }
                        
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true
                            onClicked: {
                                var current = backend.getSettingToggle("csm_enabled")
                                backend.setSettingToggle("csm_enabled", !current)
                                if (current && (backend.selectedSettingKey === "csm_coverage" || backend.selectedSettingKey === "csm_cascade_res")) {
                                    backend.selectSetting("csm_enabled")
                                }
                            }
                        }
                        
                        Behavior on color { ColorAnimation { duration: 200 } }
                    }
                }
            }
            
            Text {
                text: backend.getSettingShort("csm_enabled")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
        }
        
        Item {
            property bool hovered: hh14.hovered || ch14.hovered
            property string settingKey: "csm_coverage"
            HoverHandler { id: hh14 }
            y: 276
            width: 532
            height: 104
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: (settingsVersion >= 0 && backend.getSettingToggle("csm_enabled")) ? Qt.PointingHandCursor : Qt.ArrowCursor
                hoverEnabled: false
                onClicked: {
                    if (backend.getSettingToggle("csm_enabled")) {
                        backend.selectSetting("csm_coverage")
                    }
                }
            }
        }
        // Setting 4: Sun Shadow Coverage (controlled by Sun Shadows)
        Column {
            HoverHandler { id: ch14 }
            x: 40
            y: 276 + 6
            spacing: 0
            opacity: (settingsVersion >= 0 && backend.getSettingToggle("csm_enabled")) ? 1.0 : 0.4

            Text {
                text: "Sun Shadow Coverage"
                color: backend.selectedSettingKey === "csm_coverage" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 22
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: (settingsVersion >= 0 && backend.getSettingToggle("csm_enabled")) ? backend.getSettingShort("csm_coverage") : "Needs Sun Shadows on"
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            ChoiceBar {
                settingKey: "csm_coverage"
                segmentWidth: 90
                currentValue: { var _ = settingsVersion; return backend.getSettingValue("csm_coverage") }
                available: { var _ = settingsVersion; return backend.getSettingToggle("csm_enabled") }
                options: [
                    { label: "Low", choice: "Low", value: "1" },
                    { label: "High", choice: "High", value: "2" }
                ]
            }
            
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }
        
        Item {
            property bool hovered: hh15.hovered || ch15.hovered
            property string settingKey: "csm_cascade_res"
            HoverHandler { id: hh15 }
            y: 384
            width: 532
            height: 104
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: (settingsVersion >= 0 && backend.getSettingToggle("csm_enabled")) ? Qt.PointingHandCursor : Qt.ArrowCursor
                hoverEnabled: false
                onClicked: {
                    if (backend.getSettingToggle("csm_enabled")) {
                        backend.selectSetting("csm_cascade_res")
                    }
                }
            }
        }
        // Setting 5: Sun Shadow Resolution (controlled by Sun Shadows)
        Column {
            HoverHandler { id: ch15 }
            x: 40
            y: 384 + 6
            spacing: 0
            opacity: (settingsVersion >= 0 && backend.getSettingToggle("csm_enabled")) ? 1.0 : 0.4

            Text {
                text: "Sun Shadow Resolution"
                color: backend.selectedSettingKey === "csm_cascade_res" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 22
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: (settingsVersion >= 0 && backend.getSettingToggle("csm_enabled")) ? backend.getSettingShort("csm_cascade_res") : "Needs Sun Shadows on"
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            StepTrack {
                settingKey: "csm_cascade_res"
                width: 300
                currentValue: { var _ = settingsVersion; return backend.getSettingValue("csm_cascade_res") }
                available: { var _ = settingsVersion; return backend.getSettingToggle("csm_enabled") }
                options: [
                    { label: "Low", choice: "Low", value: "128" },
                    { label: "Medium", choice: "Medium", value: "512" },
                    { label: "High", choice: "High", value: "1024" }
                ]
            }
            
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }
    }

    
    // EFFECTS TAB CONTENT
    Flickable {
        id: effectsTabFlickable
        // A wheel notch moves a useful distance and interpolates there rather than
        // jumping. Retargets mid-flight so spinning the wheel stays responsive.
        NumberAnimation {
            id: effectsTabFlickableScroll
            target: effectsTabFlickable
            property: "contentY"
            duration: 140
            easing.type: Easing.OutCubic
        }
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse
            onWheel: function (event) {
                var limit = Math.max(0, effectsTabFlickable.contentHeight - effectsTabFlickable.height);
                var base = effectsTabFlickableScroll.running ? effectsTabFlickableScroll.to : effectsTabFlickable.contentY;
                var target = Math.max(0, Math.min(limit, base - event.angleDelta.y / 120 * 130));
                effectsTabFlickableScroll.stop();
                effectsTabFlickableScroll.from = effectsTabFlickable.contentY;
                effectsTabFlickableScroll.to = target;
                effectsTabFlickableScroll.start();
                event.accepted = true;
            }
        }
        x: 264
        y: 120
        width: 532
        height: 800
        visible: currentTab === "effects"
        opacity: visible ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        contentHeight: effectsTabContent.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 3000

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
            background: Rectangle {
                implicitWidth: 4
                color: "transparent"
            }
        }
        
        Item {
            id: effectsTabContent
            width: 500

            Repeater {
                model: [104, 212, 320, 404, 596]
                Rectangle {
                    x: 16; y: modelData; width: 500; height: 1
                    color: "#ffffff"; opacity: 0.05
                }
            }
            height: 800
            Rectangle { x: 26; y: 498; width: 2; height: 94; radius: 1; color: "#ffffff"; opacity: 0.07 }
            Rectangle { x: 26; y: 722; width: 2; height: 70; radius: 1; color: "#ffffff"; opacity: 0.07 }
        
        Item {
            property bool hovered: hh16.hovered || ch16.hovered
            property string settingKey: "particle_cpu_level"
            HoverHandler { id: hh16 }
            y: 0
            width: 532
            height: 104
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("particle_cpu_level")
            }
        }
        // Setting 1: Particle Detail (CPU)
        Column {
            HoverHandler { id: ch16 }
            x: 16
            y: 0 + 6
            spacing: 0

            Text {
                text: "Particle Detail (CPU)"
                color: backend.selectedSettingKey === "particle_cpu_level" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: backend.getSettingShort("particle_cpu_level")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            StepTrack {
                settingKey: "particle_cpu_level"
                width: 300
                currentValue: { var _ = settingsVersion; return backend.getSettingValue("particle_cpu_level") }
                options: [
                    { label: "Low", choice: "Low", value: "0" },
                    { label: "Medium", choice: "Medium", value: "1" },
                    { label: "High", choice: "High", value: "2" }
                ]
            }
        }
        
        Item {
            property bool hovered: hh17.hovered || ch17.hovered
            property string settingKey: "cl_particle_fallback_base"
            HoverHandler { id: hh17 }
            y: 108
            width: 532
            height: 104
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("cl_particle_fallback_base")
            }
        }
        // Setting 2: Particle Fallback Base
        Column {
            HoverHandler { id: ch17 }
            x: 16
            y: 108 + 6
            spacing: 0

            Text {
                text: "Particle Fallback Base"
                color: backend.selectedSettingKey === "cl_particle_fallback_base" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: backend.getSettingShort("cl_particle_fallback_base")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            StepTrack {
                settingKey: "cl_particle_fallback_base"
                width: 380
                currentValue: { var _ = settingsVersion; return backend.getSettingValue("cl_particle_fallback_base") }
                options: [
                    { label: "Very Low", choice: "Very Low", value: "4" },
                    { label: "Low", choice: "Low", value: "3" },
                    { label: "Medium", choice: "Medium", value: "2" },
                    { label: "High", choice: "High", value: "0" }
                ]
            }
        }
        
        Item {
            property bool hovered: hh18.hovered || ch18.hovered
            property string settingKey: "cl_particle_fallback_multiplier"
            HoverHandler { id: hh18 }
            y: 216
            width: 532
            height: 104
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("cl_particle_fallback_multiplier")
            }
        }
        // Setting 3: Particle Fallback Multiplier
        Column {
            HoverHandler { id: ch18 }
            x: 16
            y: 216 + 6
            spacing: 0

            Text {
                text: "Particle Fallback Multiplier"
                color: backend.selectedSettingKey === "cl_particle_fallback_multiplier" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: backend.getSettingShort("cl_particle_fallback_multiplier")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            StepTrack {
                settingKey: "cl_particle_fallback_multiplier"
                width: 300
                currentValue: { var _ = settingsVersion; return backend.getSettingValue("cl_particle_fallback_multiplier") }
                options: [
                    { label: "Aggressive", choice: "Aggressive", value: "3" },
                    { label: "Balanced", choice: "Balanced", value: "2" },
                    { label: "Gentle", choice: "Gentle", value: "1" }
                ]
            }
        }
        
        Item {
            property bool hovered: hh19.hovered || ch19.hovered
            property string settingKey: "cl_gib_allow"
            HoverHandler { id: hh19 }
            y: 324
            width: 532
            height: 80
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("cl_gib_allow")
            }
        }
        // Setting 4: Breakable Debris
        Column {
            HoverHandler { id: ch19 }
            x: 16
            y: 324 + 6
            spacing: 4

            Row {
                spacing: 0

                Item { width: 452; height: 30
                    Text {
                    text: "Breakable Debris"
                    color: backend.selectedSettingKey === "cl_gib_allow" ? "#ffffff" : "#d0d3d9"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 24
                    font.weight: Font.Bold
                    
                    }
                }
                
                Item {
                    width: 40
                    height: 30
                    
                    Rectangle {
                        y: 9
                        width: 40
                        height: 24
                        radius: 12
                        color: (settingsVersion >= 0 && backend.getSettingToggle("cl_gib_allow")) ? "#3d88c4" : "#2b303c"
                        border.color: "#232836"
                        border.width: 1
                        
                        Rectangle {
                            x: (settingsVersion >= 0 && backend.getSettingToggle("cl_gib_allow")) ? 19 : 3
                            y: 3
                            width: 18
                            height: 18
                            radius: 9
                            color: "#eef0f4"
                            
                            Behavior on x { NumberAnimation { duration: 200 } }
                        }
                        
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true
                            onClicked: {
                                var current = backend.getSettingToggle("cl_gib_allow")
                                backend.setSettingToggle("cl_gib_allow", !current)
                            }
                        }
                        
                        Behavior on color { ColorAnimation { duration: 200 } }
                    }
                }
            }
            
            Text {
                text: backend.getSettingShort("cl_gib_allow")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
        }
        
        Item {
            property bool hovered: hh20.hovered || ch20.hovered
            property string settingKey: "r_createmodeldecals"
            HoverHandler { id: hh20 }
            y: 408
            width: 532
            height: 80
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("r_createmodeldecals")
            }
        }
        // Setting 5: Surface Decals (Master Toggle)
        Column {
            HoverHandler { id: ch20 }
            x: 16
            y: 408 + 6
            spacing: 4

            Row {
                spacing: 0

                Item { width: 452; height: 30
                    Text {
                    text: "Surface Decals"
                    color: backend.selectedSettingKey === "r_createmodeldecals" ? "#ffffff" : "#d0d3d9"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 24
                    font.weight: Font.Bold
                    
                    }
                }
                
                Item {
                    width: 40
                    height: 30
                    
                    Rectangle {
                        y: 9
                        width: 40
                        height: 24
                        radius: 12
                        color: (settingsVersion >= 0 && backend.getSettingToggle("r_createmodeldecals")) ? "#3d88c4" : "#2b303c"
                        border.color: "#232836"
                        border.width: 1
                        
                        Rectangle {
                            x: (settingsVersion >= 0 && backend.getSettingToggle("r_createmodeldecals")) ? 19 : 3
                            y: 3
                            width: 18
                            height: 18
                            radius: 9
                            color: "#eef0f4"
                            
                            Behavior on x { NumberAnimation { duration: 200 } }
                        }
                        
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true
                            onClicked: {
                                var current = backend.getSettingToggle("r_createmodeldecals")
                                backend.setSettingToggle("r_createmodeldecals", !current)
                                if (current && backend.selectedSettingKey === "r_decals") {
                                    backend.selectSetting("r_createmodeldecals")
                                }
                            }
                        }
                        
                        Behavior on color { ColorAnimation { duration: 200 } }
                    }
                }
            }
            
            Text {
                text: backend.getSettingShort("r_createmodeldecals")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
        }
        
        Item {
            property bool hovered: hh21.hovered || ch21.hovered
            property string settingKey: "r_decals"
            HoverHandler { id: hh21 }
            y: 492
            width: 532
            height: 104
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: (settingsVersion >= 0 && backend.getSettingToggle("r_createmodeldecals")) ? Qt.PointingHandCursor : Qt.ArrowCursor
                hoverEnabled: false
                onClicked: {
                    if (backend.getSettingToggle("r_createmodeldecals")) {
                        backend.selectSetting("r_decals")
                    }
                }
            }
        }
        // Setting 6: Decal Limit (controlled by Surface Decals)
        Column {
            HoverHandler { id: ch21 }
            x: 40
            y: 492 + 6
            spacing: 0
            opacity: (settingsVersion >= 0 && backend.getSettingToggle("r_createmodeldecals")) ? 1.0 : 0.4

            Text {
                text: "Decal Limit"
                color: backend.selectedSettingKey === "r_decals" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: backend.getSettingShort("r_decals")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            StepTrack {
                settingKey: "r_decals"
                width: 380
                currentValue: { var _ = settingsVersion; return backend.getSettingValue("r_decals") }
                available: { var _ = settingsVersion; return backend.getSettingToggle("r_createmodeldecals") }
                options: [
                    { label: "Off", choice: "Off", value: "0" },
                    { label: "64", choice: "Low", value: "64" },
                    { label: "128", choice: "Medium", value: "128" },
                    { label: "256", choice: "High", value: "256" }
                ]
            }
            
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }
        
        Item {
            property bool hovered: hh22.hovered || ch22.hovered
            property string settingKey: "cl_ragdoll_maxcount"
            HoverHandler { id: hh22 }
            y: 600
            width: 532
            height: 112
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("cl_ragdoll_maxcount")
            }
        }
        // Setting 7: Ragdoll Count
        Column {
            HoverHandler { id: ch22 }
            x: 16
            y: 600 + 6
            spacing: 0

            Text {
                text: "Ragdoll Count"
                color: backend.selectedSettingKey === "cl_ragdoll_maxcount" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: backend.getSettingShort("cl_ragdoll_maxcount")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            Item {
                width: 400
                height: 46
                x: 0
                
                property real sliderValue: {
                    var _ = settingsVersion;
                    return backend.getSettingSlider("cl_ragdoll_maxcount");
                }
                
                // Slider track
                Rectangle {
                    x: 0
                    y: 16
                    width: 400
                    height: 4
                    color: "#1f2533"
                    radius: 2
                }
                
                // Filled portion
                Rectangle {
                    x: 0
                    y: 16
                    width: (parent.sliderValue / 8) * 400
                    height: 4
                    color: "#3d88c4"
                    radius: 2
                    
                    Behavior on width { NumberAnimation { duration: ragdollMouseArea.isDragging ? 90 : 150; easing.type: Easing.OutCubic } }
                }
                
                // Slider handle
                Rectangle {
                    id: ragdollHandle
                    x: (parent.sliderValue / 8) * 400 - 10
                    y: 8
                    width: 20
                    height: 20
                    radius: 10
                    color: "#ffffff"
                    border.color: "#3d88c4"
                    border.width: 4
                    
                    // Its stops are far apart, so the handle glides to the snapped value instead of jumping
                    Behavior on x { NumberAnimation { duration: ragdollMouseArea.isDragging ? 90 : 150; easing.type: Easing.OutCubic } }
                }
                
                // Invisible click area for dragging
                MouseArea {
                    id: ragdollMouseArea
                    anchors.fill: parent
                    anchors.topMargin: isDragging ? -200 : 0
                    anchors.bottomMargin: isDragging ? -200 : 0
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true

                    property bool isDragging: false
                    
                    onPressed: {
                        isDragging = true;
                        updateValue(mouse.x);
                    }
                    
                    onPositionChanged: {
                        if (isDragging) {
                            updateValue(mouse.x);
                        }
                    }
                    
                    onReleased: {
                        isDragging = false;
                        // Snap to nearest integer
                        var currentValue = backend.getSettingSlider("cl_ragdoll_maxcount");
                        var snappedValue = Math.round(currentValue);
                        backend.setSettingSlider("cl_ragdoll_maxcount", snappedValue);
                        if (snappedValue === 0 && backend.selectedSettingKey === "cl_ragdoll_self_collision") {
                            backend.selectSetting("cl_ragdoll_maxcount")
                        }
                    }
                    
                    function updateValue(mouseX) {
                        var newValue = (mouseX / 400) * 8;
                        newValue = Math.max(0, Math.min(8, newValue));
                        backend.setSettingSlider("cl_ragdoll_maxcount", newValue);
                    }
                }
                
                // Value display - hidden at 0 and 8, follows circle not cursor
                Text {
                    x: ragdollHandle.x + 8  // Centered under 24px circle (12 - half of text width)
                    y: 28
                    text: Math.round(parent.sliderValue)
                    color: "#7d8596"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    visible: {
                        var value = Math.round(parent.sliderValue);
                        return value !== 0 && value !== 8;
                    }
                }
                
                // Min/Max labels
                Text {
                    x: 0
                    y: 28
                    text: "0"
                    color: "#7d8596"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }
                
                Text {
                    x: 390
                    y: 28
                    text: "8"
                    color: "#7d8596"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }
            }
        }
        
        Item {
            property bool hovered: hh23.hovered || ch23.hovered
            property string settingKey: "cl_ragdoll_self_collision"
            HoverHandler { id: hh23 }
            y: 716
            width: 532
            height: 80
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: (settingsVersion >= 0 && backend.getSettingSlider("cl_ragdoll_maxcount") > 0) ? Qt.PointingHandCursor : Qt.ArrowCursor
                hoverEnabled: false
                onClicked: {
                    if (backend.getSettingSlider("cl_ragdoll_maxcount") > 0) {
                        backend.selectSetting("cl_ragdoll_self_collision")
                    }
                }
            }
        }
        // Setting 8: Ragdoll Self Collision (controlled by Ragdoll Count)
        Column {
            HoverHandler { id: ch23 }
            x: 40
            y: 716 + 6
            spacing: 4
            opacity: (settingsVersion >= 0 && backend.getSettingSlider("cl_ragdoll_maxcount") > 0) ? 1.0 : 0.4

            Row {
                spacing: 0

                Item { width: 428; height: 30
                    Text {
                    text: "Ragdoll Self Collision"
                    color: backend.selectedSettingKey === "cl_ragdoll_self_collision" ? "#ffffff" : "#d0d3d9"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 24
                    font.weight: Font.Bold
                    
                    }
                }
                
                Item {
                    width: 40
                    height: 30
                    
                    Rectangle {
                        y: 9
                        width: 40
                        height: 24
                        radius: 12
                        color: {
                            var _ = settingsVersion;
                            var ragdollCount = backend.getSettingSlider("cl_ragdoll_maxcount");
                            if (ragdollCount === 0) return "#5b5b5b";
                            return backend.getSettingToggle("cl_ragdoll_self_collision") ? "#3579b1" : "#3a3d45";
                        }
                        border.color: "#2a2d35"
                        border.width: 1
                        
                        Rectangle {
                            x: {
                                var _ = settingsVersion;
                                var ragdollCount = backend.getSettingSlider("cl_ragdoll_maxcount");
                                if (ragdollCount === 0) return 3;
                                return backend.getSettingToggle("cl_ragdoll_self_collision") ? 19 : 3;
                            }
                            y: 3
                            width: 18
                            height: 18
                            radius: 9
                            color: "#eef0f4"
                            
                            Behavior on x { NumberAnimation { duration: 200 } }
                        }
                        
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true
                            enabled: (settingsVersion >= 0 && backend.getSettingSlider("cl_ragdoll_maxcount") > 0)
                            onClicked: {
                                var current = backend.getSettingToggle("cl_ragdoll_self_collision")
                                backend.setSettingToggle("cl_ragdoll_self_collision", !current)
                            }
                        }
                        
                        Behavior on color { ColorAnimation { duration: 200 } }
                    }
                }
            }
            
            Text {
                text: backend.getSettingShort("cl_ragdoll_self_collision")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }
    }
    }
    
    // ==================== PERFORMANCE TAB ====================
    Item {
        id: performanceTabContent
        x: 264
        y: 120
        width: 532
        height: 800
        visible: currentTab === "performance"
        opacity: visible ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 180 } }

        Repeater {
            model: [112, 220]
            Rectangle {
                x: 16; y: modelData; width: 500; height: 1
                color: "#ffffff"; opacity: 0.05
            }
        }
        Rectangle { x: 26; y: 314; width: 2; height: 94; radius: 1; color: "#ffffff"; opacity: 0.07 }

        // Global click handler to close popup when clicking anywhere in the tab
        MouseArea {
            anchors.fill: parent
            z: -1
            propagateComposedEvents: true
            onClicked: mouse.accepted = false
        }
        
        Item {
            property bool hovered: hh24.hovered || ch24.hovered
            property string settingKey: "r_lod_switch_scale"
            HoverHandler { id: hh24 }
            y: 0
            width: 532
            height: 112
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("r_lod_switch_scale")
            }
        }
        // Setting 1: LOD Distance Scale
        Column {
            HoverHandler { id: ch24 }
            x: 16
            y: 0 + 6
            spacing: 0

            Text {
                text: "LOD Distance Scale"
                color: backend.selectedSettingKey === "r_lod_switch_scale" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: backend.getSettingShort("r_lod_switch_scale")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            Item {
                width: 400
                height: 46
                x: 0
                
                property real sliderValue: {
                    var _ = settingsVersion;
                    return backend.getSettingSlider("r_lod_switch_scale");
                }
                
                // Slider track
                Rectangle {
                    x: 0
                    y: 16
                    width: 400
                    height: 4
                    color: "#1f2533"
                    radius: 2
                }
                
                // Filled portion
                Rectangle {
                    x: 0
                    y: 16
                    width: ((parent.sliderValue - 0.6) / (2.0 - 0.6)) * 400
                    height: 4
                    color: "#3d88c4"
                    radius: 2
                    
                    Behavior on width { NumberAnimation { duration: lodMouseArea.isDragging ? 90 : 150; easing.type: Easing.OutCubic } }
                }
                
                // The game's default, 1.0
                Rectangle {
                    x: ((1.0 - 0.6) / (2.0 - 0.6)) * 400 - 1
                    y: 12
                    width: 2
                    height: 12
                    radius: 1
                    color: "#4a5262"
                }

                // Slider handle
                Rectangle {
                    id: lodHandle
                    x: ((parent.sliderValue - 0.6) / (2.0 - 0.6)) * 400 - 10
                    y: 8
                    width: 20
                    height: 20
                    radius: 10
                    color: "#ffffff"
                    border.color: "#3d88c4"
                    border.width: 4
                    
                    // Its stops are far apart, so the handle glides to the snapped value instead of jumping
                    Behavior on x { NumberAnimation { duration: lodMouseArea.isDragging ? 90 : 150; easing.type: Easing.OutCubic } }
                }
                
                // Invisible click area for dragging
                MouseArea {
                    id: lodMouseArea
                    anchors.fill: parent
                    anchors.topMargin: isDragging ? -200 : 0
                    anchors.bottomMargin: isDragging ? -200 : 0
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true

                    property bool isDragging: false
                    
                    onPressed: {
                        isDragging = true;
                        updateValue(mouse.x);
                    }
                    
                    onPositionChanged: {
                        if (isDragging) {
                            updateValue(mouse.x);
                        }
                    }
                    
                    onReleased: {
                        isDragging = false;
                        // Snap to 0.1 increments
                        var currentValue = backend.getSettingSlider("r_lod_switch_scale");
                        var snappedValue = Math.round(currentValue * 10) / 10;
                        backend.setSettingSlider("r_lod_switch_scale", snappedValue);
                    }
                    
                    function updateValue(mouseX) {
                        var ratio = mouseX / 400;
                        var newValue = 0.6 + (ratio * (2.0 - 0.6));
                        newValue = Math.max(0.6, Math.min(2.0, newValue));
                        backend.setSettingSlider("r_lod_switch_scale", newValue);
                    }
                }
                
                // Value display - hidden at min and max
                Text {
                    x: lodHandle.x + 2
                    y: 28
                    text: parent.sliderValue.toFixed(1)
                    color: "#7d8596"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    visible: {
                        var value = Math.round(parent.sliderValue * 10) / 10;
                        return value !== 0.6 && value !== 2.0;
                    }
                }
                
                // Min/Max labels
                Text {
                    x: 0
                    y: 28
                    text: "Near"
                    color: "#7d8596"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }
                
                Text {
                    x: 385
                    y: 28
                    text: "Far"
                    color: "#7d8596"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }
            }
        }
        
        Item {
            property bool hovered: hh25.hovered || ch25.hovered
            property string settingKey: "fadeDistScale"
            HoverHandler { id: hh25 }
            y: 116
            width: 532
            height: 104
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("fadeDistScale")
            }
        }
        // Setting 2: Fade Distance Scale
        Column {
            HoverHandler { id: ch25 }
            x: 16
            y: 116 + 6
            spacing: 0

            Text {
                text: "Fade Distance Scale"
                color: backend.selectedSettingKey === "fadeDistScale" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: backend.getSettingShort("fadeDistScale")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            ChoiceBar {
                settingKey: "fadeDistScale"
                segmentWidth: 90
                currentValue: { var _ = settingsVersion; return backend.getSettingValue("fadeDistScale") }
                options: [
                    { label: "Near", choice: "Near", value: "1" },
                    { label: "Far", choice: "Far", value: "2" }
                ]
            }
        }
        
        Item {
            property bool hovered: hh26.hovered || ch26.hovered
            property string settingKey: "dvs_enable"
            HoverHandler { id: hh26 }
            y: 224
            width: 532
            height: 80
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("dvs_enable")
            }
        }
        // Setting 3: Dynamic Resolution (Master Toggle)
        Column {
            HoverHandler { id: ch26 }
            x: 16
            y: 224 + 6
            spacing: 4

            Row {
                spacing: 0

                Item { width: 452; height: 30
                    Text {
                    text: "Dynamic Resolution"
                    color: backend.selectedSettingKey === "dvs_enable" ? "#ffffff" : "#d0d3d9"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 24
                    font.weight: Font.Bold
                    
                    }
                }
                
                Item {
                    width: 40
                    height: 30
                    
                    Rectangle {
                        y: 9
                        width: 40
                        height: 24
                        radius: 12
                        color: (settingsVersion >= 0 && backend.getSettingToggle("dvs_enable")) ? "#3d88c4" : "#2b303c"
                        border.color: "#232836"
                        border.width: 1
                        
                        Rectangle {
                            x: (settingsVersion >= 0 && backend.getSettingToggle("dvs_enable")) ? 19 : 3
                            y: 3
                            width: 18
                            height: 18
                            radius: 9
                            color: "#eef0f4"
                            
                            Behavior on x { NumberAnimation { duration: 200 } }
                        }
                        
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true
                            onClicked: {
                                var current = backend.getSettingToggle("dvs_enable")
                                backend.setSettingToggle("dvs_enable", !current)
                                if (current && backend.selectedSettingKey === "dvs_target_fps") {
                                    backend.selectSetting("dvs_enable")
                                }
                            }
                        }
                        
                        Behavior on color { ColorAnimation { duration: 200 } }
                    }
                }
            }
            
            Text {
                text: backend.getSettingShort("dvs_enable")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
        }
        
        Item {
            property bool hovered: hh27.hovered || ch27.hovered
            property string settingKey: "dvs_target_fps"
            HoverHandler { id: hh27 }
            y: 308
            width: 532
            height: 104
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: (settingsVersion >= 0 && backend.getSettingToggle("dvs_enable")) ? Qt.PointingHandCursor : Qt.ArrowCursor
                hoverEnabled: false
                onClicked: {
                    if (backend.getSettingToggle("dvs_enable")) {
                        backend.selectSetting("dvs_target_fps")
                    }
                }
            }
        }
        // Setting 4: Target FPS (controlled by Dynamic Resolution)
        Column {
            HoverHandler { id: ch27 }
            x: 40
            y: 308 + 6
            spacing: 0
            opacity: (settingsVersion >= 0 && backend.getSettingToggle("dvs_enable")) ? 1.0 : 0.4

            Text {
                text: "Target FPS"
                color: backend.selectedSettingKey === "dvs_target_fps" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: backend.getSettingShort("dvs_target_fps")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            // Targets Apex's own menu offers (it stops at 100). Custom takes any whole target
            // in that range; a value from elsewhere reads as Custom and is left as it is.
            Row {
                id: targetFpsRow
                spacing: 18
                readonly property bool available: settingsVersion >= 0 && backend.getSettingToggle("dvs_enable")
                readonly property var target: { var _ = settingsVersion; return backend.getTargetFps() }
                property bool customOpen: false
                ChoiceBar {
                    settingKey: "dvs_target_fps"
                    handlesPick: true
                    available: targetFpsRow.available
                    options: [
                        { label: "60", value: "60" },
                        { label: "75", value: "75" },
                        { label: "100", value: "100" },
                        { label: "Custom", value: "custom" }
                    ]
                    currentValue: targetFpsRow.customOpen || targetFpsRow.target.kind === "custom" ? "custom"
                                  : targetFpsRow.target.kind === "preset" ? String(targetFpsRow.target.fps) : ""
                    onPicked: function (option) {
                        if (option.value === "custom") {
                            targetFpsRow.customOpen = true;
                            customFpsInput.text = targetFpsRow.target.fps ? String(targetFpsRow.target.fps) : "";
                            customFpsInput.forceActiveFocus();
                            backend.selectSetting("dvs_target_fps");
                        } else {
                            targetFpsRow.customOpen = false;
                            backend.setTargetFps(parseInt(option.value));
                        }
                    }
                }
                Text {
                    visible: !targetFpsRow.customOpen && targetFpsRow.target.kind === "default"
                    height: 34
                    verticalAlignment: Text.AlignVCenter
                    text: "Game default"
                    color: "#7d8596"
                    opacity: targetFpsRow.available ? 1 : 0.4
                    font.family: "Gilmer Medium"
                    font.pixelSize: 14
                }
                Item {
                    visible: targetFpsRow.customOpen || targetFpsRow.target.kind === "custom"
                    width: 110
                    height: 38
                    opacity: targetFpsRow.available ? 1 : 0.4
                    TextInput {
                        id: customFpsInput
                        width: 44
                        height: parent.height
                        verticalAlignment: TextInput.AlignVCenter
                        horizontalAlignment: TextInput.AlignRight
                        enabled: targetFpsRow.available
                        color: "#ffffff"
                        font.family: "Gilmer Bold"
                        font.pixelSize: 16
                        font.weight: Font.Bold
                        selectByMouse: true
                        validator: IntValidator { bottom: 1; top: 999 }
                        text: targetFpsRow.target.fps ? String(targetFpsRow.target.fps) : ""
                        function commit() {
                            if (text !== "") backend.setTargetFps(parseInt(text));
                            targetFpsRow.customOpen = false;
                            text = Qt.binding(function () { return targetFpsRow.target.fps ? String(targetFpsRow.target.fps) : "" });
                        }
                        Keys.onReturnPressed: focus = false
                        Keys.onEnterPressed: focus = false
                        onActiveFocusChanged: if (!activeFocus) commit()
                        Text {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            visible: customFpsInput.text === "" && !customFpsInput.activeFocus
                            text: "30-100"
                            color: "#5a6070"
                            font.family: "Gilmer Bold"
                            font.pixelSize: 14
                        }
                    }
                    Rectangle {
                        x: 0; y: parent.height - 6
                        width: 44; height: 1
                        color: customFpsInput.activeFocus ? "#3579b1" : "#2e3340"
                    }
                    Text {
                        x: 52
                        anchors.verticalCenter: parent.verticalCenter
                        text: "FPS"
                        color: "#6f7686"
                        font.family: "Gilmer Bold"
                        font.pixelSize: 14
                    }
                }
            }
            
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }
    }
    
    // ==================== DISPLAY TAB ====================
    // Extras spans the settings column and the details panel: it is a utility sheet in
    // two columns, not a settings list with a description beside it
    ExtrasTab {
        id: extrasTabContent
        x: 264
        y: 92
        width: 1140
        height: 916
        visible: currentTab === "extras"
        opacity: visible ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        onChangeFolderRequested: configFolderDialog.open()
        onChangeExeRequested: gameExeDialog.open()
    }
    Flickable {
        id: displayTabFlickable
        // A wheel notch moves a useful distance and interpolates there rather than
        // jumping. Retargets mid-flight so spinning the wheel stays responsive.
        NumberAnimation {
            id: displayTabFlickableScroll
            target: displayTabFlickable
            property: "contentY"
            duration: 140
            easing.type: Easing.OutCubic
        }
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse
            onWheel: function (event) {
                var limit = Math.max(0, displayTabFlickable.contentHeight - displayTabFlickable.height);
                var base = displayTabFlickableScroll.running ? displayTabFlickableScroll.to : displayTabFlickable.contentY;
                var target = Math.max(0, Math.min(limit, base - event.angleDelta.y / 120 * 130));
                displayTabFlickableScroll.stop();
                displayTabFlickableScroll.from = displayTabFlickable.contentY;
                displayTabFlickableScroll.to = target;
                displayTabFlickableScroll.start();
                event.accepted = true;
            }
        }
        x: 264
        y: 120
        width: 532
        height: 800
        visible: currentTab === "display"
        opacity: visible ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        contentHeight: displayTabContent.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 3000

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

    Item {
        id: displayTabContent
        width: parent.width

        // Resolution is the only block that changes height, so everything below follows
        // it rather than sitting at a fixed y. Growing the page beats reserving blank
        // space or floating panels over the settings underneath.
        property real yDisplayMode: resBlock.y + resBlock.height + 14
        property real yVSync: yDisplayMode + 108
        property real yBackbuffer: yVSync + 108
        property real yGamma: yBackbuffer + 108
        property real ySound: yGamma + 116
        height: ySound + 116

        Repeater {
            model: [112,
                    displayTabContent.yDisplayMode - 4,
                    displayTabContent.yVSync - 4,
                    displayTabContent.yBackbuffer - 4,
                    displayTabContent.yGamma - 4,
                    displayTabContent.ySound - 4]
            Rectangle {
                x: 16; y: modelData; width: 500; height: 1
                color: "#ffffff"; opacity: 0.05
            }
        }

        Item {
            property bool hovered: hh28.hovered || ch28.hovered
            property string settingKey: "resolution"
            HoverHandler { id: hh28 }
            y: 116
            width: 532
            height: resBlock.height + 12
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("resolution")
            }
        }
        // Setting 2: Resolution. How stretched, then how much of it to draw.
        Column {
            id: resBlock
            HoverHandler { id: ch28 }
            x: 16
            y: 122
            spacing: 0

            property string mode: { var _ = settingsVersion; return backend.getResolutionMode() }
            property string aspect: { var _ = settingsVersion; return backend.getCurrentAspect() }
            property string quality: { var _ = settingsVersion; return backend.getCurrentQuality() }
            property var nativeRes: { var _ = settingsVersion; return backend.getNativeResolution() }
            property var modes: {
                var _ = settingsVersion;
                var list = [{ key: "native", label: "Native" }];
                if (backend.getStretchAspects(true).length > 0) list.push({ key: "stretched", label: "Stretched" });
                list.push({ key: "custom", label: "Custom" });
                return list;
            }

            // Three stops on one track: same stretch, less drawn as you move right.
            // The visuals sit at the stops, the hit targets tile the whole bar, because
            // an Item placed outside its parent's bounds never receives the click.
            component QualityRail: Item {
                id: rail
                property var options: []
                property int activeIndex: -1
                property int hoverIndex: -1
                signal picked(var option)
                width: 400
                // Two lines: the tier's name, and the size that tier actually sets
                height: 62
                // Each stop carries a size line about 62 wide, so the end stops are held
                // far enough in from the edges for their text to fit on the rail
                readonly property real inset: 44
                property real span: options.length > 1 ? (400 - inset * 2) / (options.length - 1) : 0
                function stopX(i) { return inset + i * span }

                Rectangle {
                    visible: rail.options.length > 1
                    x: rail.inset; y: 9; height: 2; radius: 1
                    width: 400 - rail.inset * 2
                    color: "#1b2030"
                }
                Rectangle {
                    visible: rail.options.length > 1 && rail.activeIndex > 0
                    x: rail.inset; y: 9; height: 2; radius: 1
                    width: rail.activeIndex > 0 ? rail.span * rail.activeIndex : 0
                    color: "#3d88c4"
                    Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                }

                Repeater {
                    model: rail.options
                    delegate: Item {
                        property bool active: rail.activeIndex === index
                        property bool reached: rail.activeIndex >= index
                        property bool hovered: rail.hoverIndex === index
                        x: rail.stopX(index) - 40
                        y: 0
                        width: 80
                        height: rail.height
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 4
                            width: parent.active ? 13 : 11
                            height: width
                            radius: width / 2
                            color: parent.reached ? "#3d88c4" : "#141820"
                            border.color: parent.reached ? "#3d88c4" : (parent.hovered ? "#3d88c4" : "#2a3040")
                            border.width: 1
                            Behavior on color { ColorAnimation { duration: 180 } }
                            Behavior on border.color { ColorAnimation { duration: 180 } }
                            Behavior on width { NumberAnimation { duration: 180 } }
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 24
                            text: modelData.label
                            color: parent.active ? "#ffffff" : (parent.hovered ? "#cdcdcd" : "#7a8290")
                            font.family: "Gilmer Bold"
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            Behavior on color { ColorAnimation { duration: 180 } }
                        }
                        // The size this tier sets, from the same list the rail is built
                        // from, so the name never has to carry the whole explanation and
                        // none of them can be taken for the display's own size.
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 41
                            text: modelData.width + " x " + modelData.height
                            color: parent.active ? "#8a92a2" : (parent.hovered ? "#7a8290" : "#5a6070")
                            font.family: "Gilmer Bold"
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            Behavior on color { ColorAnimation { duration: 180 } }
                        }
                    }
                }

                Repeater {
                    model: rail.options
                    delegate: MouseArea {
                        x: index * (rail.width / rail.options.length)
                        y: 0
                        width: rail.width / rail.options.length
                        height: rail.height
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: rail.hoverIndex = index
                        onExited: if (rail.hoverIndex === index) rail.hoverIndex = -1
                        onClicked: rail.picked(modelData)
                    }
                }
            }

            component MiniLabel: Text {
                color: "#4a4e5a"
                font.family: "Gilmer Bold"
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 2.5
            }

            Text {
                text: "Resolution"
                color: (backend.selectedSettingKey === "defaultres" || backend.selectedSettingKey === "defaultresheight" || backend.selectedSettingKey === "resolution") ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: { var _ = settingsVersion; return "Display: " + resBlock.nativeRes.width + " x " + resBlock.nativeRes.height }
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }

            // More than one display means the window's own is only a guess at the one
            // Apex will open on, so let it be said outright.
            Item {
                width: 500
                height: screenRow.visible ? 34 : 0
                Row {
                    id: screenRow
                    y: 10
                    spacing: 6
                    visible: { var _ = settingsVersion; return backend.getScreens().length > 1 }
                    Repeater {
                        model: { var _ = settingsVersion; return backend.getScreens() }
                        delegate: Rectangle {
                            property bool active: {
                                var _ = settingsVersion;
                                return resBlock.nativeRes.width === modelData.width
                                    && resBlock.nativeRes.height === modelData.height;
                            }
                            width: screenText.width + 20
                            height: 24
                            radius: 6
                            color: active ? "#3d88c4" : (screenHover.containsMouse ? "#1e2330" : "#141820")
                            border.color: active ? "transparent" : "#1e2430"
                            border.width: active ? 0 : 1
                            Behavior on color { ColorAnimation { duration: 150 } }
                            Text {
                                id: screenText
                                anchors.centerIn: parent
                                text: modelData.width + " x " + modelData.height
                                color: active ? "#ffffff" : "#9aa3b2"
                                font.family: "Gilmer Bold"
                                font.pixelSize: 11
                                font.weight: Font.Bold
                            }
                            MouseArea {
                                id: screenHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: backend.setScreenChoice(modelData.name)
                            }
                        }
                    }
                }
            }
            Item { width: 1; height: 12 }

            SegmentBar {
                options: resBlock.modes
                activeIndex: {
                    var _ = settingsVersion;
                    for (var i = 0; i < resBlock.modes.length; i++) {
                        if (resBlock.modes[i].key === resBlock.mode) return i;
                    }
                    return -1;
                }
                labelFor: function (option) { return option.label }
                onPicked: function (option) {
                    if (option.key === "custom") backend.useCustomResolution();
                    else if (option.key === "native") backend.useNative();
                    else backend.useStretched();
                }
            }

            // ---------- Native ----------
            Column {
                visible: resBlock.mode === "native"
                opacity: visible ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutQuad } }
                spacing: 4
                Item { width: 1; height: 12 }
                Text {
                    text: { var _ = settingsVersion; return resBlock.nativeRes.width + " x " + resBlock.nativeRes.height }
                    color: "#ffffff"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 17
                    font.weight: Font.Bold
                }
                Text {
                    text: "Native display resolution"
                    color: "#6f7686"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }
            }

            // ---------- Stretched ----------
            Column {
                visible: resBlock.mode === "stretched"
                opacity: visible ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutQuad } }
                spacing: 0

                Item { width: 1; height: 20 }
                Item {
                    width: 400
                    height: 12
                    MiniLabel { text: "ASPECT RATIO"; anchors.verticalCenter: parent.verticalCenter }
                    Row {
                        id: setupRow
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 5
                        Text {
                            text: "\u24d8"
                            color: setupHover.containsMouse ? "#ffffff" : "#5a6070"
                            font.pixelSize: 12
                            anchors.verticalCenter: parent.verticalCenter
                            Behavior on color { ColorAnimation { duration: 150 } }
                        }
                        Text {
                            text: "Setup"
                            color: setupHover.containsMouse ? "#ffffff" : "#5a6070"
                            font.family: "Gilmer Bold"
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            font.letterSpacing: 1
                            anchors.verticalCenter: parent.verticalCenter
                            Behavior on color { ColorAnimation { duration: 150 } }
                        }
                    }
                    MouseArea {
                        id: setupHover
                        anchors.fill: setupRow
                        anchors.margins: -6
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: resolutionHelp.open_()
                    }
                }
                Item { width: 1; height: 10 }

                Row {
                    spacing: 8
                    Repeater {
                        model: { var _ = settingsVersion; return backend.getStretchAspects(true) }
                        delegate: Rectangle {
                            id: card
                            property bool active: resBlock.aspect === modelData.aspect
                            property real ratio: modelData.height > 0 ? modelData.width / modelData.height : 1.333
                            width: 128
                            height: 78
                            radius: 10
                            color: card.active ? Qt.rgba(0.239, 0.533, 0.769, 0.20) : (cardHover.containsMouse ? "#161b25" : Qt.rgba(1, 1, 1, 0.04))

                            // the display, and this shape sitting inside it
                            Item {
                                y: 12
                                width: 52
                                height: 24
                                anchors.horizontalCenter: parent.horizontalCenter
                                Rectangle {
                                    anchors.centerIn: parent
                                    height: 24
                                    width: Math.round(24 * (resBlock.nativeRes.height > 0 ? resBlock.nativeRes.width / resBlock.nativeRes.height : 1.778))
                                    radius: 2
                                    color: "transparent"
                                    border.color: "#2a3040"
                                    border.width: 1
                                }
                                Rectangle {
                                    anchors.centerIn: parent
                                    height: 24
                                    width: Math.round(24 * card.ratio)
                                    radius: 2
                                    color: card.active ? "#15293b" : "transparent"
                                    border.color: card.active ? "#3d88c4" : "#4a5262"
                                    border.width: 1.5
                                    Behavior on border.color { ColorAnimation { duration: 160 } }
                                }
                            }
                            Text {
                                y: 43
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: modelData.aspect
                                color: card.active ? "#ffffff" : (cardHover.containsMouse ? "#cdcdcd" : "#9a9a9a")
                                font.family: "Gilmer Bold"
                                font.pixelSize: 15
                                font.weight: Font.Bold
                                Behavior on color { ColorAnimation { duration: 160 } }
                            }
                            Text {
                                y: 61
                                anchors.horizontalCenter: parent.horizontalCenter
                                visible: modelData.popular
                                text: "Popular"
                                color: card.active ? "#9fc4e4" : "#5a6070"
                                font.family: "Gilmer Bold"
                                font.pixelSize: 10
                                font.weight: Font.Bold
                            }
                            MouseArea {
                                id: cardHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: backend.useAspect(modelData.aspect)
                            }
                        }
                    }
                }

                Item { width: 1; height: 20 }
                Item {
                    width: 400
                    height: 12
                    MiniLabel { text: "RENDER SIZE"; anchors.verticalCenter: parent.verticalCenter }
                    // Every tier prints its own size under its name, so this would repeat
                    // the selected one. It earns its place only for a size that is not one
                    // of the tiers, where no stop is carrying it.
                    Text {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        visible: resBlock.quality === ""
                        text: { var _ = settingsVersion; return backend.getSettingValue("defaultres") + " x " + backend.getSettingValue("defaultresheight") }
                        color: "#ffffff"
                        font.family: "Gilmer Bold"
                        font.pixelSize: 15
                        font.weight: Font.Bold
                    }
                }
                Item { width: 1; height: 12 }
                QualityRail {
                    options: { var _ = settingsVersion; return backend.getQualityOptions(resBlock.aspect) }
                    activeIndex: {
                        var _ = settingsVersion;
                        var list = backend.getQualityOptions(resBlock.aspect);
                        for (var i = 0; i < list.length; i++) if (list[i].label === resBlock.quality) return i;
                        return -1;
                    }
                    onPicked: function (option) { backend.setResolution(option.width, option.height) }
                }
                // An exact stretched shape that is not one of the three tiers keeps its size
                Text {
                    visible: text !== ""
                    width: 400
                    topPadding: 10
                    text: {
                        var _ = settingsVersion;
                        return resBlock.mode === "stretched" && resBlock.quality === ""
                            ? "Not one of the three sizes, still a " + resBlock.aspect + " stretch. Pick one to change it."
                            : "";
                    }
                    color: "#6f7686"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    wrapMode: Text.WordWrap
                }

                // What is still unmet for this stretched size, each with its own fix
                Column {
                    width: 500
                    Repeater {
                        model: { var _ = settingsVersion; return backend.getResolutionNotices() }
                        delegate: Item {
                            width: 500
                            height: 40
                            Row {
                                y: 12
                                spacing: 10
                                Text {
                                    text: modelData.text
                                    color: "#c8a04a"
                                    font.family: "Gilmer Bold"
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Text {
                                    text: "Fix"
                                    color: fixHover.containsMouse ? "#6aaee4" : "#3d88c4"
                                    font.family: "Gilmer Bold"
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    anchors.verticalCenter: parent.verticalCenter
                                    MouseArea {
                                        id: fixHover
                                        anchors.fill: parent
                                        anchors.margins: -6
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: backend.fixResolutionNotice(modelData.action)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ---------- Custom ----------
            Column {
                visible: resBlock.mode === "custom"
                opacity: visible ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutQuad } }
                spacing: 0
                Item { width: 1; height: 12 }
                Row {
                    spacing: 10
                    Rectangle {
                        width: 96
                        height: 36
                        radius: 8
                        color: "#0f1219"
                        opacity: 0.92
                        border.color: resWidthInput.activeFocus ? "#3579b1" : "#1b2030"
                        border.width: 1
                        TextInput {
                            id: resWidthInput
                            anchors.fill: parent
                            color: "#ffffff"
                            font.family: "Gilmer Bold"
                            font.pixelSize: 15
                            font.weight: Font.Bold
                            horizontalAlignment: TextInput.AlignHCenter
                            verticalAlignment: TextInput.AlignVCenter
                            selectByMouse: true
                            validator: IntValidator { bottom: 0; top: 99999 }
                            property bool edited: false
                            text: { var _ = settingsVersion; return backend.getSettingValue("defaultres") }
                            onTextEdited: edited = true
                            Text {
                                anchors.centerIn: parent
                                visible: parent.text === "" && !parent.activeFocus
                                text: "Not set"
                                color: "#5a6070"
                                font.family: "Gilmer Bold"
                                font.pixelSize: 13
                                font.weight: Font.Bold
                            }
                            Keys.onReturnPressed: focus = false
                            Keys.onEnterPressed: focus = false
                            onActiveFocusChanged: {
                                if (activeFocus) {
                                    backend.selectSetting("defaultres");
                                    return;
                                }
                                // Only a typed value is written, and only while Custom is still the mode:
                                // picking Native or Stretched moves focus out after the new size is set.
                                if (edited && text !== "" && backend.getResolutionMode() === "custom")
                                    backend.setSetting("defaultres", text);
                                edited = false;
                                text = Qt.binding(function () { var _ = settingsVersion; return backend.getSettingValue("defaultres") });
                            }
                        }
                    }
                    Text {
                        text: "\u00d7"
                        color: "#5a6070"
                        font.family: "Gilmer Bold"
                        font.pixelSize: 16
                        font.weight: Font.Bold
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Rectangle {
                        width: 96
                        height: 36
                        radius: 8
                        color: "#0f1219"
                        opacity: 0.92
                        border.color: resHeightInput.activeFocus ? "#3579b1" : "#1b2030"
                        border.width: 1
                        TextInput {
                            id: resHeightInput
                            anchors.fill: parent
                            color: "#ffffff"
                            font.family: "Gilmer Bold"
                            font.pixelSize: 15
                            font.weight: Font.Bold
                            horizontalAlignment: TextInput.AlignHCenter
                            verticalAlignment: TextInput.AlignVCenter
                            selectByMouse: true
                            validator: IntValidator { bottom: 0; top: 99999 }
                            property bool edited: false
                            text: { var _ = settingsVersion; return backend.getSettingValue("defaultresheight") }
                            onTextEdited: edited = true
                            Text {
                                anchors.centerIn: parent
                                visible: parent.text === "" && !parent.activeFocus
                                text: "Not set"
                                color: "#5a6070"
                                font.family: "Gilmer Bold"
                                font.pixelSize: 13
                                font.weight: Font.Bold
                            }
                            Keys.onReturnPressed: focus = false
                            Keys.onEnterPressed: focus = false
                            onActiveFocusChanged: {
                                if (activeFocus) {
                                    backend.selectSetting("defaultresheight");
                                    return;
                                }
                                if (edited && text !== "" && backend.getResolutionMode() === "custom")
                                    backend.setSetting("defaultresheight", text);
                                edited = false;
                                text = Qt.binding(function () { var _ = settingsVersion; return backend.getSettingValue("defaultresheight") });
                            }
                        }
                    }
                }
                Item { width: 1; height: 6 }
                Text {
                    text: "Any size. Narrower than your display and the game letterboxes it unless stretching is on"
                    color: "#6f7686"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    width: 470
                    wrapMode: Text.WordWrap
                }
            }
        }

        Item {
            property bool hovered: hh29.hovered || ch29.hovered
            property string settingKey: "display_mode"
            HoverHandler { id: hh29 }
            y: displayTabContent.yDisplayMode
            width: 532
            height: 104
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("display_mode")
            }
        }
        // Setting 2: Display Mode (3-choice composite)
        Column {
            HoverHandler { id: ch29 }
            x: 16
            y: displayTabContent.yDisplayMode + 6
            spacing: 0

            Text {
                text: "Display Mode"
                color: backend.selectedSettingKey === "display_mode" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: backend.getSettingShort("display_mode")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            ChoiceBar {
                settingKey: "display_mode"
                segmentWidth: 133
                currentValue: { var _ = settingsVersion; return backend.getSettingValue("display_mode") }
                options: [
                    { label: "Fullscreen", choice: "Fullscreen", value: "Fullscreen" },
                    { label: "Borderless", choice: "Borderless Windowed", value: "Borderless" },
                    { label: "Windowed", choice: "Windowed", value: "Windowed" }
                ]
            }
        }
        
        Item {
            property bool hovered: hh30.hovered || ch30.hovered
            property string settingKey: "mat_vsync_mode"
            HoverHandler { id: hh30 }
            y: displayTabContent.yVSync
            width: 532
            height: 104
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("mat_vsync_mode")
            }
        }
        // Setting 3: V-Sync (3-choice)
        Column {
            HoverHandler { id: ch30 }
            x: 16
            y: displayTabContent.yVSync + 6
            spacing: 0

            Text {
                text: "V-Sync"
                color: backend.selectedSettingKey === "mat_vsync_mode" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: backend.getSettingShort("mat_vsync_mode")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            ChoiceBar {
                settingKey: "mat_vsync_mode"
                segmentWidth: 133
                currentValue: { var _ = settingsVersion; return backend.getSettingValue("mat_vsync_mode") }
                options: [
                    { label: "Off", choice: "Off", value: "0" },
                    { label: "Double", choice: "Double Buffered", value: "1" },
                    { label: "Triple", choice: "Triple Buffered", value: "2" }
                ]
            }
        }
        
        Item {
            property bool hovered: hh31.hovered || ch31.hovered
            property string settingKey: "mat_backbuffer_count"
            HoverHandler { id: hh31 }
            y: displayTabContent.yBackbuffer
            width: 532
            height: 104
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("mat_backbuffer_count")
            }
        }
        // Setting 4: Backbuffer Count (2-choice)
        Column {
            HoverHandler { id: ch31 }
            x: 16
            y: displayTabContent.yBackbuffer + 6
            spacing: 0

            Text {
                text: "Backbuffer Count"
                color: backend.selectedSettingKey === "mat_backbuffer_count" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: backend.getSettingShort("mat_backbuffer_count")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            ChoiceBar {
                settingKey: "mat_backbuffer_count"
                segmentWidth: 125
                currentValue: { var _ = settingsVersion; return backend.getSettingValue("mat_backbuffer_count") }
                options: [
                    { label: "Low Latency", choice: "Low Latency", value: "1" },
                    { label: "Smoother", choice: "Smoother", value: "2" }
                ]
            }
        }

        Item {
            property bool hovered: hh32.hovered || ch32.hovered
            property string settingKey: "gamma"
            HoverHandler { id: hh32 }
            y: displayTabContent.yGamma
            width: 532
            height: 112
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("gamma")
            }
        }
        // Setting 5: Gamma (Slider)
        Column {
            HoverHandler { id: ch32 }
            x: 16
            y: displayTabContent.yGamma + 6
            spacing: 0

            Text {
                text: "Gamma"
                color: backend.selectedSettingKey === "gamma" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: backend.getSettingShort("gamma")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            Item {
                width: 400
                height: 46
                x: 0
                
                property real sliderValue: {
                    var _ = settingsVersion;
                    return backend.getSettingSlider("gamma");
                }
                
                // Slider track
                Rectangle {
                    x: 0
                    y: 16
                    width: 400
                    height: 4
                    color: "#1f2533"
                    radius: 2
                }
                
                // Filled portion
                Rectangle {
                    x: 0
                    y: 16
                    width: ((1.75 - parent.sliderValue) / (1.75 - 0.25)) * 400
                    height: 4
                    color: "#3d88c4"
                    radius: 2

                    Behavior on width { enabled: !gammaMouseArea.isDragging; NumberAnimation { duration: 150 } }
                }

                // Slider handle
                Rectangle {
                    id: gammaHandle
                    x: ((1.75 - parent.sliderValue) / (1.75 - 0.25)) * 400 - 10
                    y: 8
                    width: 20
                    height: 20
                    radius: 10
                    color: "#ffffff"
                    border.color: "#3d88c4"
                    border.width: 4
                    
                    Behavior on x { enabled: !gammaMouseArea.isDragging; NumberAnimation { duration: 150 } }
                }
                
                // Invisible click area for dragging
                MouseArea {
                    id: gammaMouseArea
                    anchors.fill: parent
                    anchors.topMargin: isDragging ? -200 : 0
                    anchors.bottomMargin: isDragging ? -200 : 0
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true

                    property bool isDragging: false
                    
                    onPressed: {
                        isDragging = true;
                        updateValue(mouse.x);
                    }
                    
                    onPositionChanged: {
                        if (isDragging) {
                            updateValue(mouse.x);
                        }
                    }
                    
                    onReleased: {
                        isDragging = false;
                        // No snapping - continuous slider
                    }
                    
                    function updateValue(mouseX) {
                        var ratio = mouseX / 400;
                        var newValue = 1.75 - (ratio * (1.75 - 0.25));
                        newValue = Math.max(0.25, Math.min(1.75, newValue));
                        backend.setSettingSlider("gamma", newValue);
                    }
                }
                
                // Value display
                Text {
                    x: gammaHandle.x + 2
                    y: 28
                    text: parent.sliderValue.toFixed(2)
                    color: "#7d8596"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    visible: {
                        var value = Math.round(parent.sliderValue * 100) / 100;
                        return value !== 0.25 && value !== 1.75;
                    }
                }
                
                // Min/Max labels
                Text {
                    x: 0
                    y: 28
                    text: "Darker"
                    color: "#7d8596"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }

                Text {
                    x: 370
                    y: 28
                    text: "Lighter"
                    color: "#7d8596"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }
            }
        }
        // Setting 6: Sound Volume
        Item {
            property bool hovered: hh33.hovered || ch33.hovered
            property string settingKey: "sound_volume"
            HoverHandler { id: hh33 }
            y: displayTabContent.ySound
            width: 532
            height: 112
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("sound_volume")
            }
        }
        Column {
            HoverHandler { id: ch33 }
            x: 16
            y: displayTabContent.ySound + 6
            spacing: 0

            Text {
                text: "Sound Volume"
                color: backend.selectedSettingKey === "sound_volume" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: backend.getSettingShort("sound_volume")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            Item {
                width: 400
                height: 46
                x: 0

                property real sliderValue: {
                    var _ = settingsVersion;
                    return backend.getSettingSlider("sound_volume");
                }

                Rectangle {
                    x: 0
                    y: 16
                    width: 400
                    height: 4
                    color: "#1f2533"
                    radius: 2
                }

                Rectangle {
                    x: 0
                    y: 16
                    width: (parent.sliderValue / 1.0) * 400
                    height: 4
                    color: "#3d88c4"
                    radius: 2
                    Behavior on width { enabled: !volumeMouseArea.isDragging; NumberAnimation { duration: 150 } }
                }

                Rectangle {
                    id: volumeHandle
                    x: (parent.sliderValue / 1.0) * 400 - 10
                    y: 8
                    width: 20
                    height: 20
                    radius: 10
                    color: "#ffffff"
                    border.color: "#3d88c4"
                    border.width: 4
                    Behavior on x { enabled: !volumeMouseArea.isDragging; NumberAnimation { duration: 150 } }
                }

                MouseArea {
                    id: volumeMouseArea
                    anchors.fill: parent
                    anchors.topMargin: isDragging ? -200 : 0
                    anchors.bottomMargin: isDragging ? -200 : 0
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true

                    property bool isDragging: false

                    onPressed: {
                        isDragging = true;
                        updateValue(mouse.x);
                    }
                    onPositionChanged: {
                        if (isDragging) updateValue(mouse.x);
                    }
                    onReleased: {
                        isDragging = false;
                        var currentValue = backend.getSettingSlider("sound_volume");
                        var snappedValue = Math.round(currentValue * 10) / 10;
                        backend.setSettingSlider("sound_volume", snappedValue);
                    }
                    function updateValue(mouseX) {
                        var newValue = (mouseX / 400) * 1.0;
                        newValue = Math.max(0.0, Math.min(1.0, newValue));
                        backend.setSettingSlider("sound_volume", newValue);
                    }
                }

                Text {
                    x: volumeHandle.x + 2
                    y: 28
                    text: parent.sliderValue.toFixed(1)
                    color: "#7d8596"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    visible: {
                        var value = Math.round(parent.sliderValue * 10) / 10;
                        return value !== 0.0 && value !== 1.0;
                    }
                }

                Text {
                    x: 0
                    y: 28
                    text: "0.0"
                    color: "#7d8596"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }

                Text {
                    x: 385
                    y: 28
                    text: "1.0"
                    color: "#7d8596"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }
            }
        }

        // Setting 7: FOV hover background
        Item {
            property bool hovered: hhFov.hovered || chFov.hovered
            property string settingKey: "cl_fov"
            HoverHandler { id: hhFov }
            y: 0
            width: 532
            height: 112
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 0
                anchors.rightMargin: 0
                anchors.topMargin: 0
                anchors.bottomMargin: 0
                color: "#ffffff"
                opacity: mainWindow.rowTint(parent.settingKey, parent.hovered)
                radius: 8
                z: -1
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: false
                onClicked: backend.selectSetting("cl_fov")
            }
        }
        // Setting 7: Field of View (Slider)
        Column {
            HoverHandler { id: chFov }
            x: 16
            y: 0 + 6
            spacing: 0

            Text {
                text: "Field of View (FOV)"
                color: backend.selectedSettingKey === "cl_fov" ? "#ffffff" : "#d0d3d9"
                font.family: "Gilmer Bold"
                font.pixelSize: 24
                font.weight: Font.Bold
            }
            Item { width: 1; height: 4 }
            Text {
                text: backend.getSettingShort("cl_fov")
                color: "#7d8596"
                font.family: "Gilmer Medium"
                font.pixelSize: 14
            }
            Item { width: 1; height: 12 }
            Item {
                width: 400
                height: 46
                x: 0

                property real sliderValue: {
                    var _ = settingsVersion;
                    return backend.getSettingSlider("cl_fov");
                }

                // Slider track
                Rectangle {
                    x: 0
                    y: 16
                    width: 400
                    height: 4
                    color: "#1f2533"
                    radius: 2
                }

                // Filled portion — blue up to 110, red/orange for 110-120
                Rectangle {
                    x: 0
                    y: 16
                    width: Math.min(((parent.sliderValue - 70) / (120 - 70)) * 400, ((110 - 70) / (120 - 70)) * 400)
                    height: 4
                    color: "#3d88c4"
                    radius: 2

                    Behavior on width { enabled: !fovMouseArea.isDragging; NumberAnimation { duration: 150 } }
                }

                // Red/orange portion for 110-120 range
                Rectangle {
                    visible: parent.sliderValue > 110
                    x: ((110 - 70) / (120 - 70)) * 400
                    y: 16
                    width: ((Math.min(parent.sliderValue, 120) - 110) / (120 - 70)) * 400
                    height: 4
                    color: "#e8663a"
                    radius: 2

                    Behavior on width { enabled: !fovMouseArea.isDragging; NumberAnimation { duration: 150 } }
                }

                // "Game Max" marker at 110
                Rectangle {
                    x: ((110 - 70) / (120 - 70)) * 400 - 1
                    y: 10
                    width: 2
                    height: 16
                    color: "#e8663a"
                    opacity: 0.7
                }
                Text {
                    x: ((110 - 70) / (120 - 70)) * 400 - 28
                    y: -6
                    text: "Game Max"
                    color: "#e8663a"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    opacity: 0.8
                }

                // Slider handle
                Rectangle {
                    id: fovHandle
                    x: ((parent.sliderValue - 70) / (120 - 70)) * 400 - 10
                    y: 8
                    width: 20
                    height: 20
                    radius: 10
                    color: "#ffffff"
                    border.color: "#3d88c4"
                    border.width: 4

                    Behavior on x { enabled: !fovMouseArea.isDragging; NumberAnimation { duration: 150 } }
                }

                // Invisible click area for dragging
                MouseArea {
                    id: fovMouseArea
                    anchors.fill: parent
                    anchors.topMargin: isDragging ? -200 : 0
                    anchors.bottomMargin: isDragging ? -200 : 0
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true

                    property bool isDragging: false

                    onPressed: {
                        isDragging = true;
                        updateValue(mouse.x);
                    }

                    onPositionChanged: {
                        if (isDragging) {
                            updateValue(mouse.x);
                        }
                    }

                    onReleased: {
                        isDragging = false;
                    }

                    function updateValue(mouseX) {
                        var ratio = mouseX / 400;
                        var newValue = 70 + (ratio * (120 - 70));
                        newValue = Math.round(Math.max(70, Math.min(120, newValue)));
                        backend.setSettingSlider("cl_fov", newValue);
                    }
                }

                // Value display
                Text {
                    x: fovHandle.x + 2
                    y: 28
                    text: Math.round(parent.sliderValue).toString()
                    color: "#7d8596"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    visible: {
                        var value = Math.round(parent.sliderValue);
                        return value !== 70 && value !== 120;
                    }
                }

                // Min/Max labels
                Text {
                    x: 0
                    y: 28
                    text: "70"
                    color: "#7d8596"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }

                Text {
                    x: 385
                    y: 28
                    text: "120"
                    color: "#7d8596"
                    font.family: "Gilmer Bold"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }
            }
        }
    } // close displayTabContent Item
    } // close displayTabFlickable

    } // close appContent
    } // close appBlurOuter




    // ==================== STARTUP SPLASH ====================
    // Dark card over the app: logo pops in, wordmark fades up, everything shrinks away to reveal the dashboard.
    Rectangle {
        id: splashLayer
        anchors.fill: parent
        color: "#0b0d14"
        radius: 18
        z: 100000
        visible: opacity > 0
        Item {
            id: splashLogo
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -30
            width: 150
            height: 150
            scale: 0.3
            opacity: 0
            Image {
                anchors.fill: parent
                source: Qt.resolvedUrl("assets/logo_mark.svg")
                sourceSize.width: 320
                sourceSize.height: 320
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
            }
        }
        Image {
            id: splashWordmark
            anchors.top: splashLogo.bottom
            anchors.topMargin: 26
            anchors.horizontalCenter: parent.horizontalCenter
            source: Qt.resolvedUrl("assets/element_1.png")
            opacity: 0
        }
        SequentialAnimation {
            running: true
            PauseAnimation { duration: 80 }
            ParallelAnimation {
                NumberAnimation { target: splashLogo; property: "scale"; from: 0.3; to: 1.08; duration: 520; easing.type: Easing.OutCubic }
                NumberAnimation { target: splashLogo; property: "opacity"; from: 0; to: 1; duration: 240 }
            }
            NumberAnimation { target: splashLogo; property: "scale"; to: 1.0; duration: 160; easing.type: Easing.InOutQuad }
            NumberAnimation { target: splashWordmark; property: "opacity"; to: 1; duration: 220 }
            PauseAnimation { duration: 450 }
            ParallelAnimation {
                NumberAnimation { target: splashLogo; property: "scale"; to: 0.7; duration: 300; easing.type: Easing.InQuad }
                NumberAnimation { target: splashLogo; property: "opacity"; to: 0; duration: 260 }
                NumberAnimation { target: splashWordmark; property: "opacity"; to: 0; duration: 200 }
            }
            NumberAnimation { target: splashLayer; property: "opacity"; to: 0; duration: 320; easing.type: Easing.InOutQuad }
            ScriptAction { script: mainWindow.splashActive = false }
        }
        MouseArea { anchors.fill: parent; enabled: splashLayer.opacity > 0.05 }
    }


    // ==================== WHOLE-APP SCALING ====================
    // The layout is drawn at one fixed size and scaled as a single piece, rather than
    // reflowed. main.py picks uiScale so the window takes the same share of the screen
    // height it does on the 1440-tall desktop it was designed on (0.75 on 1080p, 1.5
    // on 4K at 100%), then caps it to the screen's availableGeometry, so a 1366x768
    // panel or a 1080p screen at 150% still fits. One factor on both axes, so nothing
    // is stretched.
    //
    // The visual items are declared as siblings of this and adopted below, which keeps
    // every property on mainWindow where unqualified bindings still resolve to them.
    Item {
        id: uiRoot
        width: 1440
        height: 1024
        transformOrigin: Item.TopLeft
        scale: backend.uiScale

        Component.onCompleted: {
            var kids = [], i;
            for (i = 0; i < mainWindow.contentItem.children.length; i++)
                kids.push(mainWindow.contentItem.children[i]);
            for (i = 0; i < kids.length; i++)
                if (kids[i] !== uiRoot) kids[i].parent = uiRoot;
        }
    }
}
