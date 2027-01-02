import QtQuick
import QtQuick.Layouts
import wormhole
import ".."
import "../effects"

Item {
    id: menuRoot

    property Item attachTo
    property bool expanded: false
    property string deviceName: ""
    property string devicePath: ""
    property string mountPoint: ""
    property bool isHidden: false
    property bool isMounted: false
    property bool isRemovable: false
    property bool isSystem: false

    readonly property bool canUnmount: {
        if (!isMounted) return true;
        if (isSystem || mountPoint.length === 0) return false;
        const home = FileUtils.home;
        if (mountPoint === "/" || mountPoint === home || mountPoint.startsWith(home + "/"))
            return false;
        return mountPoint !== "/home" && !mountPoint.startsWith("/home/")
            && mountPoint !== "/boot" && !mountPoint.startsWith("/boot/")
            && mountPoint !== "/efi" && !mountPoint.startsWith("/efi/");
    }

    parent: {
        const win = attachTo?.Window.window;
        return win ? win.contentItem : null;
    }
    anchors.fill: parent
    visible: expanded
    z: 1000

    // mapToItem is not reactive; force position updates when ancestor geometry changes
    readonly property real transformSync: {
        let sync = 0;
        let item = attachTo;
        while (item && item !== menuRoot) {
            sync += item.x + item.y + item.width + item.height + item.scale + item.rotation;
            item = item.parent;
        }
        return sync;
    }

    readonly property var scrollParent: {
        let item = attachTo;
        while (item) {
            if (item.contentY !== undefined && item.contentHeight !== undefined)
                return item;
            item = item.parent;
        }
        return null;
    }

    Connections {
        target: menuRoot.expanded ? menuRoot.scrollParent : null
        ignoreUnknownSignals: true

        function onContentYChanged(): void {
            menuRoot.expanded = false;
        }

        function onContentXChanged(): void {
            menuRoot.expanded = false;
        }
    }

    component OptionRow: StyledRect {
        id: optionItem

        property var menu
        property string label
        property string iconName
        signal triggered

        Layout.fillWidth: true
        implicitWidth: optionRow.implicitWidth + Tokens.padding.medium * 2
        implicitHeight: optionRow.implicitHeight + Tokens.padding.medium * 2
        radius: Tokens.rounding.medium
        color: "transparent"

        StateLayer {
            radius: parent.radius
            onClicked: {
                if (optionItem.menu) optionItem.menu.expanded = false;
                optionItem.triggered();
            }
        }

        RowLayout {
            id: optionRow
            anchors.fill: parent
            anchors.margins: Tokens.padding.medium
            spacing: Tokens.spacing.small

            MaterialIcon {
                Layout.alignment: Qt.AlignVCenter
                text: optionItem.iconName
                color: Colours.palette.m3onSurfaceVariant
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                text: optionItem.label
                color: Colours.palette.m3onSurface
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: menuRoot.expanded = false
    }

    Elevation {
        id: elevation

        x: {
            menuRoot.transformSync; // force updates
            const a = menuRoot.attachTo;
            const p = menuRoot.parent;
            if (!a || !p) return 0;
            const gap = Tokens.padding.extraSmall;
            const px = a.mapToItem(p, a.width - width, 0).x;
            return Math.max(gap, Math.min(px, p.width - width - gap));
        }
        y: {
            menuRoot.transformSync; // force updates
            const a = menuRoot.attachTo;
            const p = menuRoot.parent;
            if (!a || !p) return 0;
            const gap = Tokens.spacing.extraSmall;
            const margin = Tokens.padding.extraSmall;
            const below = a.mapToItem(p, 0, a.height).y + gap;
            if (below + height <= p.height - margin)
                return below;
            const above = a.mapToItem(p, 0, 0).y - height - gap;
            if (above >= margin)
                return above;
            return Math.max(margin, p.height - height - margin);
        }

        radius: Tokens.rounding.large
        level: 2
        implicitWidth: Math.max(200, optionsCol.implicitWidth + Tokens.padding.extraSmall * 2)
        implicitHeight: optionsCol.implicitHeight + Tokens.padding.extraSmall * 2

        StyledRect {
            anchors.fill: parent
            radius: parent.radius
            color: Colours.palette.m3surfaceContainerLow

            ColumnLayout {
                id: optionsCol
                anchors.fill: parent
                anchors.margins: Tokens.padding.extraSmall
                spacing: 0

                OptionRow {
                    menu: menuRoot
                    label: menuRoot.isHidden ? qsTr("Unhide") : qsTr("Hide")
                    iconName: menuRoot.isHidden ? "visibility" : "visibility_off"
                    onTriggered: DriveManager.toggleDeviceHidden(menuRoot.devicePath, menuRoot.deviceName, menuRoot.isSystem)
                }

                OptionRow {
                    menu: menuRoot
                    visible: !menuRoot.isMounted || menuRoot.canUnmount
                    label: menuRoot.isMounted ? qsTr("Unmount") : qsTr("Mount")
                    iconName: menuRoot.isMounted ? "logout" : "login"
                    onTriggered: {
                        if (menuRoot.isMounted)
                            DriveManager.unmountDevice(menuRoot.devicePath);
                        else
                            DriveManager.mountDevice(menuRoot.devicePath, -1);
                    }
                }

                OptionRow {
                    menu: menuRoot
                    visible: menuRoot.isRemovable
                    label: qsTr("Safely remove")
                    iconName: "eject"
                    onTriggered: DriveManager.ejectDevice(menuRoot.devicePath)
                }
            }
        }
    }
}
