import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtCore
import wormhole
import "components"
import "components/controls"
import "components/filedialog"
import "dialogs"

Window {
    id: window

    readonly property bool isFullscreenOverlay: AppController.dialogMode === AppController.Screenshot
    readonly property bool isDaemon: AppController.dialogMode === AppController.None
    readonly property bool isDark: !Colours.light
    property bool applyingDialogGeometry: false
    property bool geometryApplyQueued: false
    property real appliedDialogWidth: -1
    property real appliedDialogHeight: -1

    visible: AppController.dialogMode !== AppController.None
    title: AppController.title.length > 0 ? AppController.title : qsTr("Wormhole")
    color: isFullscreenOverlay ? "transparent" : Colours.tPalette.m3surface

    flags: isFullscreenOverlay
           ? (Qt.Window | Qt.FramelessWindowHint | Qt.BypassWindowManagerHint)
           : (Qt.Dialog | Qt.WindowTitleHint | Qt.WindowCloseButtonHint)

    width: 680
    height: 520
    minimumWidth: 0
    minimumHeight: 0

    Settings {
        id: dialogSettings

        category: "dialogs"
        property int fileDialogWidth: 0
        property int fileDialogHeight: 0
    }

    function dialogPreferredWidthFor(item) {
        if (!item) return 680;
        if (item.dialogPreferredWidth !== undefined && item.dialogPreferredWidth > 0)
            return item.dialogPreferredWidth;
        return item.implicitWidth > 0 ? item.implicitWidth : 680;
    }

    function itemRemembersDialogSize(item) {
        return !!item && item["dialogRememberSize"] === true;
    }

    function dialogPreferredHeightFor(item) {
        if (!item) return 520;
        if (item.dialogPreferredHeight !== undefined && item.dialogPreferredHeight > 0)
            return item.dialogPreferredHeight;
        return item.implicitHeight > 0 ? item.implicitHeight : 520;
    }

    function dialogSizeDiffersFromApplied() {
        if (appliedDialogWidth < 0 || appliedDialogHeight < 0)
            return false;
        return Math.abs(window.width - appliedDialogWidth) >= 1
            || Math.abs(window.height - appliedDialogHeight) >= 1;
    }

    function dialogMinimumWidthFor(item) {
        if (!item || item.dialogMinimumWidth === undefined) return 0;
        return Math.max(0, item.dialogMinimumWidth);
    }

    function dialogMinimumHeightFor(item) {
        if (!item || item.dialogMinimumHeight === undefined) return 0;
        return Math.max(0, item.dialogMinimumHeight);
    }

    function availableScreenGeometry() {
        const geometry = AppController.availableGeometryForWindow(window);
        if (geometry && geometry.width > 0 && geometry.height > 0)
            return geometry;
        return Qt.rect(0, 0, 1280, 720);
    }

    function centerDialogOnScreen(geometry) {
        const available = geometry ? geometry : availableScreenGeometry();
        window.x = Math.round(available.x + (available.width - window.width) / 2);
        window.y = Math.round(available.y + (available.height - window.height) / 2);
    }

    function applyDialogGeometry() {
        const item = activeLoader.item;

        if (isFullscreenOverlay) {
            window.applyingDialogGeometry = true;
            window.minimumWidth = 0;
            window.minimumHeight = 0;
            window.width = Screen.width;
            window.height = Screen.height;
            window.applyingDialogGeometry = false;
            if (window.visibility !== Window.FullScreen)
                window.showFullScreen();
            return;
        }

        // A maximized/fullscreen state survives hiding the window. Clear it even
        // while hidden so the next normal dialog is not reopened maximized.
        AppController.clearMaximizedOrFullscreenState(window);
        if (window.visibility === Window.FullScreen || window.visibility === Window.Maximized)
            window.showNormal();

        if (!item) {
            window.applyingDialogGeometry = true;
            window.minimumWidth = 0;
            window.minimumHeight = 0;
            window.applyingDialogGeometry = false;
            return;
        }

        const remember = itemRemembersDialogSize(item);
        let preferredWidth = dialogPreferredWidthFor(item);
        let preferredHeight = dialogPreferredHeightFor(item);
        if (remember && dialogSettings.fileDialogWidth > 0)
            preferredWidth = dialogSettings.fileDialogWidth;
        if (remember && dialogSettings.fileDialogHeight > 0)
            preferredHeight = dialogSettings.fileDialogHeight;

        const screenGeometry = availableScreenGeometry();
        const availableWidth = screenGeometry.width;
        const availableHeight = screenGeometry.height;
        const maximumWidth = Math.max(1, availableWidth * 0.9);
        const maximumHeight = Math.max(1, availableHeight * 0.85);
        const minimumWidth = Math.min(dialogMinimumWidthFor(item), availableWidth);
        const minimumHeight = Math.min(dialogMinimumHeightFor(item), availableHeight);
        const targetWidth = Math.round(Math.min(availableWidth,
            Math.max(minimumWidth, Math.min(preferredWidth, maximumWidth))));
        const targetHeight = Math.round(Math.min(availableHeight,
            Math.max(minimumHeight, Math.min(preferredHeight, maximumHeight))));

        window.applyingDialogGeometry = true;
        window.minimumWidth = Math.round(minimumWidth);
        window.minimumHeight = Math.round(minimumHeight);
        window.appliedDialogWidth = targetWidth;
        window.appliedDialogHeight = targetHeight;
        window.width = targetWidth;
        window.height = targetHeight;
        window.applyingDialogGeometry = false;
        centerDialogOnScreen(screenGeometry);
    }

    function scheduleApplyDialogGeometry() {
        if (geometryApplyQueued) return;
        geometryApplyQueued = true;
        Qt.callLater(function() {
            window.geometryApplyQueued = false;
            window.applyDialogGeometry();
        });
    }

    function saveDialogSizeNow() {
        const item = activeLoader.item;
        if (isFullscreenOverlay || !itemRemembersDialogSize(item))
            return;
        if (!dialogSizeDiffersFromApplied())
            return;
        if (window.visibility === Window.Maximized || window.visibility === Window.FullScreen)
            return;
        if (window.width <= 0 || window.height <= 0)
            return;
        dialogSettings.fileDialogWidth = Math.round(window.width);
        dialogSettings.fileDialogHeight = Math.round(window.height);
    }

    function scheduleSaveDialogSize() {
        if (window.applyingDialogGeometry || !window.visible || isFullscreenOverlay)
            return;
        const item = activeLoader.item;
        if (!itemRemembersDialogSize(item))
            return;
        if (!dialogSizeDiffersFromApplied())
            return;
        saveDialogSizeTimer.restart();
    }

    Timer {
        id: saveDialogSizeTimer
        interval: 250
        onTriggered: window.saveDialogSizeNow()
    }

    onWidthChanged: scheduleSaveDialogSize()
    onHeightChanged: scheduleSaveDialogSize()
    onIsFullscreenOverlayChanged: scheduleApplyDialogGeometry()
    onScreenChanged: if (window.visible) window.scheduleApplyDialogGeometry()

    function finishDialog(results, status) {
        console.log("finishDialog called: status=", status, "portalHandle=", AppController.portalHandle, "results=", JSON.stringify(results))
        saveDialogSizeNow();
        if (AppController.portalHandle.length > 0) {
            console.log("finishDialog: calling finishPortalRequest")
            AppController.finishPortalRequest(AppController.portalHandle, status, results);
            AppController.portalHandle = "";
            AppController.dialogMode = AppController.None;
        } else {
            console.log("finishDialog: standalone mode")
            if (status === 0)
                AppController.accept(results);
            else
                AppController.reject();
            Qt.quit();
        }
    }

    Component.onCompleted: {
        if (isFullscreenOverlay)
            window.showFullScreen();
        scheduleApplyDialogGeometry();
    }

    // Closing the window is the same as cancelling, so the app that asked gets its answer
    onClosing: close => {
        close.accepted = false;
        finishDialog({}, 1);
    }

    onVisibleChanged: {
        if (visible)
            scheduleApplyDialogGeometry();
    }

    Connections {
        target: activeLoader

        function onItemChanged(): void {
            window.scheduleApplyDialogGeometry();
        }
    }

    Connections {
        target: window.screen
        ignoreUnknownSignals: true

        function onWidthChanged(): void {
            if (window.visible)
                window.scheduleApplyDialogGeometry();
        }

        function onHeightChanged(): void {
            if (window.visible)
                window.scheduleApplyDialogGeometry();
        }
    }

    // The only Escape shortcut: a second one on the same key would stop both from working
    Shortcut {
        sequence: "Escape"
        enabled: window.visible
        context: Qt.ApplicationShortcut
        onActivated: {
            finishDialog({}, 1);
        }
    }

    Loader {
        id: activeLoader
        anchors.fill: parent

        sourceComponent: {
            switch (AppController.dialogMode) {
            case AppController.ScreenCast:
                return screenChooserComp;
            case AppController.Screenshot:
                return screenshotComp;
            case AppController.AppChooser:
                return appChooserComp;
            case AppController.Access:
                return accessComp;
            case AppController.Account:
                return accountComp;
            case AppController.DynamicLauncher:
                return dynamicLauncherComp;
            case AppController.Wallpaper:
                return wallpaperComp;
            case AppController.FileChooser:
                return fileChooserComp;
            default:
                return null;
            }
        }
    }

    Component {
        id: screenChooserComp
        ScreenChooserDialog {
            onAccepted: (result) => window.finishDialog(result, 0)
            onRejected: window.finishDialog({}, 1)
        }
    }

    Component {
        id: screenshotComp
        ScreenshotDialog {
            onAccepted: (result) => window.finishDialog(result, 0)
            onRejected: window.finishDialog({}, 1)
        }
    }

    Component {
        id: appChooserComp
        AppChooserDialog {
            onAccepted: (result) => window.finishDialog(result, 0)
            onRejected: window.finishDialog({}, 1)
        }
    }

    Component {
        id: accessComp
        AccessDialog {
            onAccepted: (result) => window.finishDialog(result, 0)
            onRejected: window.finishDialog({}, 1)
        }
    }

    Component {
        id: accountComp
        AccountDialog {
            onAccepted: (result) => window.finishDialog(result, 0)
            onRejected: window.finishDialog({}, 1)
        }
    }

    Component {
        id: dynamicLauncherComp
        DynamicLauncherDialog {
            onAccepted: (result) => window.finishDialog(result, 0)
            onRejected: window.finishDialog({}, 1)
        }
    }

    Component {
        id: wallpaperComp
        WallpaperDialog {
            onAccepted: (result) => window.finishDialog(result, 0)
            onRejected: window.finishDialog({}, 1)
        }
    }

    Component {
        id: fileChooserComp
        FileDialog {
            onAccepted: path => { console.log("FileDialog onAccepted: path=", path); window.finishDialog({ "uris": AppController.buildSelectedUris(path) }, 0) }
            onRejected: { console.log("FileDialog onRejected"); window.finishDialog({}, 1) }
        }
    }
}
