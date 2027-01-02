import QtQuick
import QtQuick.Layouts
import wormhole
import "../"

StyledRect {
    id: root

    property var cwd: ["Home"]
    readonly property string currentPath: cwdToPath(cwd)
    // Recent is a list of files from all over, not a folder that can be picked or saved into
    readonly property bool inRecent: currentPath.startsWith("recent:")
    property string initialDirectory: AppController.initialDirectory
    property string filterLabel: AppController.filterLabel
    property var filters: AppController.filters
    property string title: AppController.title || qsTr("Select a file")
    property bool showHidden: AppController.showHidden
    property bool directoryOnly: AppController.directoryOnly
    readonly property bool saveMode: AppController.saveMode
    property string saveName: AppController.suggestedName
    readonly property string savePath: currentPath === "/" ? "/" + saveName : currentPath + "/" + saveName
    readonly property bool saveWouldOverwrite: saveMode && !directoryOnly && saveName.length > 0 && AppController.fileExists(savePath)
    property real zoomLevel: 80
    property int viewMode: AppController.viewMode

    // Preferred and minimum geometry for the window hosting this dialog.
    readonly property real dialogPreferredWidth: 1000
    readonly property real dialogPreferredHeight: 600
    readonly property real dialogMinimumWidth: 780
    readonly property real dialogMinimumHeight: 460
    readonly property bool dialogRememberSize: true

    signal accepted(string path)
    signal rejected()

    function pathToCwd(fullPath) {
        if (!fullPath || fullPath === "") return ["Home"];
        if (fullPath.startsWith("recent:")) return [fullPath];
        let home = FileUtils.home;
        if (fullPath === home) return ["Home"];
        if (fullPath.startsWith(home + "/")) {
            let sub = fullPath.substring(home.length + 1).split("/").filter(s => s.length > 0);
            return ["Home"].concat(sub);
        }
        let parts = fullPath.split("/").filter(s => s.length > 0);
        return [""].concat(parts);
    }

    function cwdToPath(cwdArr) {
        if (!cwdArr || cwdArr.length === 0) return FileUtils.home;
        if (cwdArr[0] === "Home") {
            if (cwdArr.length === 1) return FileUtils.home;
            return FileUtils.home + "/" + cwdArr.slice(1).join("/");
        } else if (cwdArr[0] === "") {
            return "/" + cwdArr.slice(1).join("/");
        } else {
            return cwdArr.join("/");
        }
    }

    function createFolder() {
        if (inRecent) return;
        const created = FileUtils.createDirectory(currentPath);
        if (created.length > 0)
            console.log("Created folder:", created);
    }

    readonly property bool selectionValid: {
        const file = folderContents.currentItem?.modelData;
        if (directoryOnly) {
            return !inRecent || (file?.isDir ?? false);
        }
        if (!file)
            return false;
        if (file.isDir)
            return false;
        return AppController.matchesFilters(file.name, filters);
    }

    Component.onCompleted: {
        if (AppController.initialDirectory && AppController.initialDirectory.length > 0) {
            cwd = pathToCwd(AppController.initialDirectory);
        }
    }

    Connections {
        target: AppController
        // The name field writes back to saveName, which breaks saveName's binding to
        // suggestedName. Pick up the name of each new save request explicitly.
        function onSuggestedNameChanged() {
            if (AppController.saveMode)
                root.saveName = AppController.suggestedName;
        }
        function onInitialDirectoryChanged() {
            if (AppController.initialDirectory && AppController.initialDirectory.length > 0) {
                root.cwd = root.pathToCwd(AppController.initialDirectory);
            }
        }
    }

    Connections {
        target: DriveManager
        function onDeviceMounted(mountPoint, tabIndex) {
            if (mountPoint && mountPoint.length > 0) {
                root.cwd = root.pathToCwd(mountPoint);
            }
        }
        function onDeviceUnmounted(devicePath, mountPoint) {
            if (!mountPoint || mountPoint.length === 0)
                return;
            const path = root.currentPath;
            const prefix = mountPoint.endsWith("/") ? mountPoint : mountPoint + "/";
            if (path === mountPoint || path.startsWith(prefix))
                root.cwd = ["Home"];
        }
    }

    Shortcut {
        sequence: "Ctrl+H"
        enabled: root.visible
        context: Qt.ApplicationShortcut
        onActivated: root.showHidden = !root.showHidden
    }

    Shortcut {
        sequence: "Ctrl+Shift+N"
        enabled: root.visible && !root.inRecent
        context: Qt.ApplicationShortcut
        onActivated: root.createFolder()
    }

    Shortcut {
        sequence: "Alt+."
        enabled: root.visible
        context: Qt.ApplicationShortcut
        onActivated: root.showHidden = !root.showHidden
    }

    Shortcut {
        sequence: "Alt+Up"
        enabled: root.visible
        context: Qt.ApplicationShortcut
        onActivated: {
            if (root.cwd.length > 1) {
                root.cwd = root.cwd.slice(0, root.cwd.length - 1);
            }
        }
    }

    Shortcut {
        sequence: "Ctrl+="
        enabled: root.visible
        context: Qt.ApplicationShortcut
        onActivated: root.zoomLevel = Math.min(180, root.zoomLevel + 16)
    }

    Shortcut {
        sequence: "Ctrl++"
        enabled: root.visible
        context: Qt.ApplicationShortcut
        onActivated: root.zoomLevel = Math.min(180, root.zoomLevel + 16)
    }

    Shortcut {
        sequence: "Ctrl+-"
        enabled: root.visible
        context: Qt.ApplicationShortcut
        onActivated: root.zoomLevel = Math.max(48, root.zoomLevel - 16)
    }

    Shortcut {
        sequence: "Ctrl+0"
        enabled: root.visible
        context: Qt.ApplicationShortcut
        onActivated: root.zoomLevel = 80
    }

    Shortcut {
        sequence: "Ctrl+1"
        enabled: root.visible
        context: Qt.ApplicationShortcut
        onActivated: AppController.viewMode = 0
    }

    Shortcut {
        sequence: "Ctrl+2"
        enabled: root.visible
        context: Qt.ApplicationShortcut
        onActivated: AppController.viewMode = 1
    }

    Connections {
        target: AppController
        function onViewModeChanged() {
            root.viewMode = AppController.viewMode;
        }
    }

    implicitWidth: dialogPreferredWidth
    implicitHeight: dialogPreferredHeight
    color: Colours.tPalette.m3surface

    RowLayout {
        anchors.fill: parent
        spacing: 0

        Sidebar {
            Layout.fillHeight: true
            dialog: root
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            HeaderBar {
                Layout.fillWidth: true
                dialog: root
            }

            FolderContents {
                id: folderContents

                Layout.fillWidth: true
                Layout.fillHeight: true
                dialog: root
            }

            DialogButtons {
                Layout.fillWidth: true
                dialog: root
                folder: folderContents
            }
        }
    }
}
