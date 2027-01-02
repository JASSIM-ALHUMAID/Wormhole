import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import wormhole
import "../"
import "../containers"

StyledRect {
    id: root

    required property var dialog

    implicitWidth: sizes.sidebarWidth
    implicitHeight: 600

    property string driveError: ""

    function showDriveError(message) {
        if (!message || message.length === 0) return;
        root.driveError = message;
        driveErrorTimer.restart();
    }

    Sizes {
        id: sizes
    }

    color: Colours.tPalette.m3surfaceContainer

    Component.onCompleted: DriveManager.activate()
    Component.onDestruction: DriveManager.deactivate()

    Timer {
        id: driveErrorTimer
        interval: 6000
        onTriggered: root.driveError = ""
    }

    Connections {
        target: DriveManager

        function onOperationFailed(error) {
            root.showDriveError(error);
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.padding.medium
        spacing: Tokens.spacing.extraSmall

        Item {
            Layout.fillWidth: true
            implicitHeight: 28
            Layout.topMargin: Tokens.padding.extraSmall / 2
            Layout.bottomMargin: Tokens.spacing.small

            StyledText {
                anchors.centerIn: parent
                text: qsTr("Places")
                color: Colours.palette.m3onSurface
                font: Tokens.font.body.builders.large.weight(Font.Bold).build()
            }
        }

        VerticalFadeFlickable {
            id: flickable
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentHeight: contentCol.implicitHeight
            clip: true
            fadeAmount: 0.08

            ScrollBar.vertical: StyledScrollBar {
                flickable: flickable
            }

            ColumnLayout {
                id: contentCol
                width: flickable.width
                spacing: Tokens.spacing.small

                // Section 1: Places & Bookmarks
                Repeater {
                    model: PlacesModel

                    delegate: StyledRect {
                        id: placeItem

                        required property int index
                        required property string name
                        required property string path
                        required property string iconName
                        required property bool isDevice
                        required property bool isTrash
                        required property bool isCustom
                        required property string freeSpaceFormatted

                        readonly property bool selected: root.dialog.currentPath === placeItem.path

                        Layout.fillWidth: true
                        implicitHeight: placeRow.implicitHeight + Tokens.padding.small * 2

                        radius: Tokens.rounding.full
                        color: "transparent"

                        // Selection highlight
                        Rectangle {
                            anchors.fill: parent
                            radius: Tokens.rounding.full
                            color: Colours.palette.m3secondaryContainer
                            opacity: placeItem.selected ? 1.0 : 0.0
                            Behavior on opacity {
                                Anim { type: Anim.FastEffects }
                            }
                        }

                        RowLayout {
                            id: placeRow

                            anchors.fill: parent
                            anchors.margins: Tokens.padding.small
                            anchors.leftMargin: Tokens.padding.medium
                            anchors.rightMargin: Tokens.padding.medium
                            spacing: Tokens.spacing.medium

                            MaterialIcon {
                                text: placeItem.iconName
                                color: placeItem.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                                pointSize: AppController.placesIconSize
                                fill: placeItem.selected ? 1 : 0

                                Behavior on color { CAnim {} }
                                Behavior on fill { Anim { type: Anim.DefaultEffects } }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: placeItem.name
                                color: placeItem.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                                font: Tokens.font.body.small
                                elide: Text.ElideRight
                            }
                        }

                        StateLayer {
                            id: placeHover
                            anchors.fill: parent
                            radius: Tokens.rounding.full
                            color: placeItem.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface

                            onClicked: {
                                root.dialog.cwd = root.dialog.pathToCwd(placeItem.path);
                            }
                        }
                    }
                }

                // Section 2: Devices / Drives Header
                Item {
                    Layout.fillWidth: true
                    visible: DriveManager.totalCount > 0
                    implicitHeight: devicesLabel.implicitHeight + Tokens.padding.small
                    Layout.topMargin: Tokens.spacing.medium
                    Layout.bottomMargin: Tokens.spacing.extraSmall

                    StyledText {
                        id: devicesLabel
                        anchors.centerIn: parent
                        text: qsTr("Devices")
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.body.builders.large.weight(Font.Bold).build()
                    }

                    // Reveal manually hidden and auto-hidden system/boot partitions
                    Item {
                        id: hiddenToggle
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: 28
                        implicitHeight: 28

                        StateLayer {
                            id: hiddenToggleHover
                            radius: Tokens.rounding.full
                            disabled: DriveManager.hiddenCount === 0 && !DriveManager.showHiddenDevices
                            onClicked: DriveManager.showHiddenDevices = !DriveManager.showHiddenDevices
                        }

                        MaterialIcon {
                            anchors.centerIn: parent
                            text: DriveManager.showHiddenDevices ? "visibility" : "visibility_off"
                            color: DriveManager.showHiddenDevices
                                ? Colours.palette.m3primary
                                : (DriveManager.hiddenCount > 0 ? Colours.palette.m3onSurfaceVariant : Colours.palette.m3outline)
                            opacity: DriveManager.showHiddenDevices || DriveManager.hiddenCount > 0 ? 1 : 0.5
                            fill: DriveManager.showHiddenDevices ? 1 : 0
                        }

                        StyledToolTip {
                            text: DriveManager.showHiddenDevices ? qsTr("Hide hidden devices") : qsTr("Show hidden devices")
                            visible: hiddenToggleHover.containsMouse && !hiddenToggleHover.disabled
                        }
                    }
                }

                // Section 2: Devices / Drives List
                Repeater {
                    model: DriveManager

                    delegate: StyledRect {
                        id: driveItem

                        required property int index
                        required property string name
                        required property string devicePath
                        required property string mountPoint
                        required property string sizeFormatted
                        required property string fsType
                        required property string model
                        required property bool isMounted
                        required property bool isRemovable
                        required property bool isSystem
                        required property bool isHidden
                        required property real bytesFree
                        required property real bytesTotal
                        required property string freeSpaceFormatted

                        readonly property bool selected: driveItem.isMounted && driveItem.mountPoint.length > 0 && root.dialog.currentPath === driveItem.mountPoint

                        function openMenu() {
                            driveMenu.expanded = true;
                        }

                        Layout.fillWidth: true
                        implicitHeight: driveRow.implicitHeight + Tokens.padding.small * 2

                        radius: Tokens.rounding.full
                        color: "transparent"

                        // Selection highlight
                        Rectangle {
                            anchors.fill: parent
                            radius: Tokens.rounding.full
                            color: Colours.palette.m3secondaryContainer
                            opacity: driveItem.selected ? 1.0 : 0.0
                            Behavior on opacity {
                                Anim { type: Anim.FastEffects }
                            }
                        }

                        StateLayer {
                            id: driveHover
                            anchors.fill: parent
                            radius: Tokens.rounding.full
                            color: driveItem.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                            acceptedButtons: Qt.LeftButton | Qt.RightButton

                            onPressed: e => {
                                if (e.button === Qt.LeftButton)
                                    driveHover.press(e.x, e.y);
                            }

                            onClicked: e => {
                                if (e.button === Qt.RightButton) {
                                    driveItem.openMenu();
                                    return;
                                }
                                if (driveItem.isMounted && driveItem.mountPoint && driveItem.mountPoint.length > 0) {
                                    root.dialog.cwd = root.dialog.pathToCwd(driveItem.mountPoint);
                                } else {
                                    DriveManager.mountDevice(driveItem.devicePath, -1);
                                }
                            }

                            StyledToolTip {
                                text: {
                                    let details;
                                    if (driveItem.isMounted && driveItem.bytesTotal > 0) {
                                        let used = driveItem.bytesTotal - driveItem.bytesFree;
                                        let percent = Math.round((used / driveItem.bytesTotal) * 100);
                                        details = qsTr("Used: %1\nFree: %2\nTotal: %3 (%4% used)")
                                            .arg(FileUtils.formatSize(used))
                                            .arg(FileUtils.formatSize(driveItem.bytesFree))
                                            .arg(FileUtils.formatSize(driveItem.bytesTotal))
                                            .arg(percent);
                                    } else if (driveItem.isMounted) {
                                        details = qsTr("Mounted at: %1\nSize: %2").arg(driveItem.mountPoint).arg(driveItem.sizeFormatted);
                                    } else {
                                        details = qsTr("Unmounted\nSize: %1").arg(driveItem.sizeFormatted);
                                    }
                                    return details + (driveItem.isHidden ? "\n" + qsTr("Hidden") : "");
                                }
                                visible: driveHover.containsMouse && !driveMenu.expanded
                            }
                        }

                        RowLayout {
                            id: driveRow

                            anchors.fill: parent
                            anchors.margins: Tokens.padding.small
                            anchors.leftMargin: Tokens.padding.medium
                            anchors.rightMargin: Tokens.padding.small
                            spacing: Tokens.spacing.medium

                            MaterialIcon {
                                text: driveItem.isRemovable ? "usb" : "hard_drive"
                                color: driveItem.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                                opacity: driveItem.isHidden ? 0.5 : 1
                                pointSize: AppController.placesIconSize
                                fill: driveItem.selected ? 1 : 0

                                Behavior on color { CAnim {} }
                                Behavior on fill { Anim { type: Anim.DefaultEffects } }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                opacity: driveItem.isHidden ? 0.55 : 1

                                StyledText {
                                    Layout.fillWidth: true
                                    text: driveItem.name
                                    color: driveItem.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                                    font: Tokens.font.body.small
                                    elide: Text.ElideRight
                                }

                                // Visual Storage Bar
                                StyledRect {
                                    Layout.fillWidth: true
                                    implicitHeight: 4
                                    radius: Tokens.rounding.full
                                    color: Qt.alpha(Colours.palette.m3outline, 0.25)
                                    clip: true
                                    visible: driveItem.isMounted && driveItem.bytesTotal > 0

                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        width: Math.max(4, parent.width * (driveItem.bytesTotal > 0 ? (driveItem.bytesTotal - driveItem.bytesFree) / driveItem.bytesTotal : 0))
                                        radius: Tokens.rounding.full
                                        color: ((driveItem.bytesTotal - driveItem.bytesFree) / driveItem.bytesTotal) > 0.9
                                            ? Colours.palette.m3error
                                            : (driveItem.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3primary)

                                        Behavior on width {
                                            Anim { type: Anim.FastEffects }
                                        }
                                    }
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    visible: !driveItem.isMounted || driveItem.bytesTotal === 0
                                    text: `${driveItem.fsType} (${driveItem.sizeFormatted})`
                                    color: Colours.palette.m3outline
                                    font: Tokens.font.label.small
                                    elide: Text.ElideRight
                                }
                            }

                            MaterialIcon {
                                visible: driveItem.isHidden
                                Layout.alignment: Qt.AlignVCenter
                                text: "visibility_off"
                                color: Colours.palette.m3onSurfaceVariant
                            }

                            Item {
                                id: moreButton
                                Layout.preferredWidth: 28
                                Layout.preferredHeight: 28
                                Layout.alignment: Qt.AlignVCenter
                                opacity: driveHover.containsMouse || moreHover.containsMouse || driveMenu.expanded ? 1 : 0
                                enabled: opacity > 0.01

                                Behavior on opacity {
                                    Anim { type: Anim.FastEffects }
                                }

                                StateLayer {
                                    id: moreHover
                                    radius: Tokens.rounding.full
                                    onClicked: driveItem.openMenu()
                                }

                                MaterialIcon {
                                    anchors.centerIn: parent
                                    text: "more_vert"
                                    color: Colours.palette.m3onSurfaceVariant
                                }

                                StyledToolTip {
                                    text: qsTr("Device options")
                                    visible: moreHover.containsMouse && !driveMenu.expanded
                                }
                            }
                        }

                        DriveOptionsMenu {
                            id: driveMenu
                            attachTo: moreButton
                            deviceName: driveItem.name
                            devicePath: driveItem.devicePath
                            mountPoint: driveItem.mountPoint
                            isHidden: driveItem.isHidden
                            isMounted: driveItem.isMounted
                            isRemovable: driveItem.isRemovable
                            isSystem: driveItem.isSystem
                        }
                    }
                }
            }
        }
    }

    StyledRect {
        id: driveErrorToast

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Tokens.padding.medium
        z: 20
        visible: root.driveError.length > 0
        implicitHeight: driveErrorText.implicitHeight + Tokens.padding.small * 2
        radius: Tokens.rounding.medium
        color: Colours.palette.m3errorContainer

        StyledText {
            id: driveErrorText

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.padding.small
            text: root.driveError
            color: Colours.palette.m3onErrorContainer
            wrapMode: Text.Wrap
            maximumLineCount: 4
            elide: Text.ElideRight
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.driveError = ""
        }
    }
}
