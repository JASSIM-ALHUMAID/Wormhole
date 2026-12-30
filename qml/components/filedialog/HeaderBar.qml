import QtQuick
import QtQuick.Layouts
import wormhole
import "../"
import "../controls"

StyledRect {
    id: root

    required property var dialog

    implicitWidth: inner.implicitWidth + Tokens.padding.medium * 2
    implicitHeight: inner.implicitHeight + Tokens.padding.medium * 2

    color: Colours.tPalette.m3surfaceContainer

    RowLayout {
        id: inner

        anchors.fill: parent
        anchors.margins: Tokens.padding.medium
        spacing: Tokens.spacing.small

        Item {
            implicitWidth: implicitHeight
            implicitHeight: upIcon.implicitHeight + Tokens.padding.small

            StateLayer {
                id: upFolderHover
                radius: Tokens.rounding.medium
                disabled: root.dialog.cwd.length <= 1
                onClicked: {
                    if (root.dialog.cwd.length > 1) {
                        let newCwd = root.dialog.cwd.slice(0, root.dialog.cwd.length - 1);
                        root.dialog.cwd = newCwd;
                    }
                }
            }

            MaterialIcon {
                id: upIcon

                anchors.centerIn: parent
                text: "drive_folder_upload"
                color: root.dialog.cwd.length <= 1 ? Colours.palette.m3outline : Colours.palette.m3onSurface
                grade: 200
            }

            StyledToolTip {
                text: qsTr("Go up")
                visible: upFolderHover.containsMouse && !upFolderHover.disabled
            }
        }

        StyledRect {
            Layout.fillWidth: true

            radius: Tokens.rounding.medium
            color: Colours.tPalette.m3surfaceContainerHigh

            implicitHeight: pathComponents.implicitHeight + pathComponents.anchors.margins * 2

            RowLayout {
                id: pathComponents

                anchors.fill: parent
                anchors.margins: Tokens.padding.extraSmall / 2
                anchors.leftMargin: 0

                spacing: Tokens.spacing.small

                Repeater {
                    model: root.dialog.cwd

                    RowLayout {
                        id: folder

                        required property string modelData
                        required property int index

                        spacing: 0

                        Loader {
                            Layout.rightMargin: Tokens.spacing.small
                            active: folder.index > 0
                            sourceComponent: StyledText {
                                text: "/"
                                color: Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.body.builders.small.weight(Font.Bold).build()
                            }
                        }

                        Item {
                            implicitWidth: (homeIcon.active ? homeIcon.implicitWidth : (rootIcon.active ? rootIcon.implicitWidth : 0)) + ((homeIcon.active || rootIcon.active) ? Tokens.padding.extraSmall : 0) + folderName.implicitWidth + Tokens.padding.medium * 2
                            implicitHeight: folderName.implicitHeight + Tokens.padding.small

                            Loader {
                                anchors.fill: parent
                                active: folder.index < root.dialog.cwd.length - 1
                                sourceComponent: StateLayer {
                                    onClicked: {
                                        root.dialog.cwd = root.dialog.cwd.slice(0, folder.index + 1);
                                    }

                                    radius: Tokens.rounding.medium
                                }
                            }

                            Loader {
                                id: homeIcon

                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: Tokens.padding.medium

                                active: folder.index === 0 && folder.modelData === "Home"
                                sourceComponent: MaterialIcon {
                                    text: "home"
                                    color: root.dialog.cwd.length === 1 ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant
                                    fill: 1
                                }
                            }

                            Loader {
                                id: rootIcon

                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: Tokens.padding.medium

                                active: folder.index === 0 && folder.modelData === ""
                                sourceComponent: MaterialIcon {
                                    text: "hard_drive"
                                    color: root.dialog.cwd.length === 1 ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant
                                    fill: 1
                                }
                            }

                            StyledText {
                                id: folderName

                                anchors.left: homeIcon.active ? homeIcon.right : (rootIcon.active ? rootIcon.right : parent.left)
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: (homeIcon.active || rootIcon.active) ? Tokens.padding.extraSmall : Tokens.padding.medium

                                text: (folder.index === 0 && folder.modelData === "") ? qsTr("Root") : (folder.index === 0 && root.dialog.inRecent) ? qsTr("Recent") : folder.modelData
                                color: folder.index < root.dialog.cwd.length - 1 ? Colours.palette.m3onSurfaceVariant : Colours.palette.m3onSurface
                                font: Tokens.font.body.builders.small.weight(Font.Bold).build()
                            }
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                }
            }
        }

        // New folder
        Item {
            id: newFolderButton

            visible: !root.dialog.currentPath.startsWith("recent:")
            implicitWidth: implicitHeight
            implicitHeight: newFolderIcon.implicitHeight + Tokens.padding.small

            StateLayer {
                id: newFolderHover
                radius: Tokens.rounding.medium
                onClicked: root.dialog.createFolder()
            }

            MaterialIcon {
                id: newFolderIcon

                anchors.centerIn: parent
                text: "create_new_folder"
                color: Colours.palette.m3onSurface
            }

            StyledToolTip {
                text: qsTr("New folder (Ctrl+Shift+N)")
                visible: newFolderHover.containsMouse
            }
        }

        // Sort menu. Recent files always stay newest first, so there is nothing to sort there
        Item {
            id: sortButton

            visible: !root.dialog.currentPath.startsWith("recent:")
            implicitWidth: implicitHeight
            implicitHeight: sortIcon.implicitHeight + Tokens.padding.small

            StateLayer {
                id: sortHover
                radius: Tokens.rounding.medium
                onClicked: {
                    sortMenu.active = sortMenu.items.find(i => i.field === AppController.sortField) ?? null;
                    sortMenu.expanded = !sortMenu.expanded;
                }
            }

            MaterialIcon {
                id: sortIcon

                anchors.centerIn: parent
                text: "sort"
                color: Colours.palette.m3onSurface
            }

            StyledToolTip {
                text: qsTr("Sort by")
                visible: sortHover.containsMouse && !sortMenu.expanded
            }

            Menu {
                id: sortMenu

                attachTo: sortButton
                marginY: Tokens.spacing.extraSmall

                items: [
                    SortItem {
                        text: qsTr("Name")
                        icon: "sort_by_alpha"
                        field: FileSystemModel.SortByName
                    },
                    SortItem {
                        text: qsTr("Date modified")
                        icon: "schedule"
                        field: FileSystemModel.SortByDate
                        descendingFirst: true
                    },
                    SortItem {
                        text: qsTr("Size")
                        icon: "database"
                        field: FileSystemModel.SortBySize
                        descendingFirst: true
                    },
                    SortItem {
                        text: qsTr("Type")
                        icon: "category"
                        field: FileSystemModel.SortByType
                    }
                ]
            }
        }

        // View mode toggle
        Item {
            implicitWidth: implicitHeight
            implicitHeight: viewModeIcon.implicitHeight + Tokens.padding.small

            StateLayer {
                id: viewModeHover
                radius: Tokens.rounding.medium
                onClicked: {
                    AppController.viewMode = AppController.viewMode === 0 ? 1 : 0;
                }
            }

            MaterialIcon {
                id: viewModeIcon

                anchors.centerIn: parent
                text: root.dialog.viewMode === 0 ? "view_list" : "grid_view"
                color: Colours.palette.m3onSurface
            }

            StyledToolTip {
                text: root.dialog.viewMode === 0 ? qsTr("List view (Ctrl+2)") : qsTr("Grid view (Ctrl+1)")
                visible: viewModeHover.containsMouse
            }
        }

        // Hidden files toggle
        Item {
            implicitWidth: implicitHeight
            implicitHeight: hiddenIcon.implicitHeight + Tokens.padding.small

            StateLayer {
                id: hiddenHover
                radius: Tokens.rounding.medium
                onClicked: {
                    root.dialog.showHidden = !root.dialog.showHidden;
                }
            }

            MaterialIcon {
                id: hiddenIcon

                anchors.centerIn: parent
                text: root.dialog.showHidden ? "visibility" : "visibility_off"
                color: root.dialog.showHidden ? Colours.palette.m3primary : Colours.palette.m3outline
                fill: root.dialog.showHidden ? 1 : 0
            }

            StyledToolTip {
                text: root.dialog.showHidden ? qsTr("Hide hidden files (Ctrl+H)") : qsTr("Show hidden files (Ctrl+H)")
                visible: hiddenHover.containsMouse
            }
        }
    }

    // Picking the current field again flips its order
    component SortItem: MenuItem {
        required property int field
        property bool descendingFirst
        readonly property bool current: AppController.sortField === field

        trailingIcon: !current ? "" : AppController.sortDescending ? "arrow_downward" : "arrow_upward"
        onClicked: AppController.setSort(field, current ? !AppController.sortDescending : descendingFirst)
    }
}
