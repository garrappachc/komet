import QtQuick
import QtQuick.Controls
import QtCore
import org.kde.kirigami as Kirigami
import org.kde.ksvg as KSvg
import org.kde.taskmanager as TaskManager
import "layout.mjs" as Layout

// Full-width, transparent layer-shell surface anchored to the bottom edge. Only the bar
// (plus the zoom headroom while hovered) accepts input; see komet.setRegions().
Window {
    id: root

    // ponytail: calibration knobs, not a settings UI. Add KConfig + a KCM when someone needs them.
    readonly property int iconSize: 48
    readonly property real maxZoom: 1.7
    readonly property int spacing: 6
    readonly property int padding: 8
    readonly property int gap: 8 // distance from the screen edge (floating look)
    readonly property real zoomRadius: 3 * slot

    readonly property int slot: iconSize + spacing
    readonly property int barHeight: iconSize + 2 * padding
    readonly property int exclusiveZone: gap + barHeight // read once by main.cpp
    readonly property real baseLeft: (width - repeater.count * slot) / 2

    property real cursor: 0 // in unzoomed coordinates, see layout.mjs
    property real hoverT: hover.hovered ? 1 : 0
    Behavior on hoverT {
        NumberAnimation { duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic }
    }
    onWidthChanged: console.log("komet width", width, height, "count", repeater.count)
    readonly property var row: Layout.layout(repeater.count, cursor, hoverT, slot, maxZoom, zoomRadius)

    visible: false // shown by main.cpp after the layer-shell role is set
    color: "transparent"
    height: gap + barHeight + Math.ceil(iconSize * (maxZoom - 1))

    function syncRegions() {
        const bar = Qt.rect(bg.x, bg.y, bg.width, bg.height);
        komet.setRegions(hover.hovered ? Qt.rect(bg.x, 0, bg.width, height) : bar, bar, bg.mask());
    }

    HoverHandler {
        id: hover
        onPointChanged: root.cursor = point.position.x - root.baseLeft
        onHoveredChanged: Qt.callLater(root.syncRegions)
    }

    TaskManager.ActivityInfo { id: activityInfo }

    TaskManager.TasksModel {
        id: tasksModel
        activity: activityInfo.currentActivity
        filterByActivity: true
        filterByVirtualDesktop: false // dock semantics: a dot means "running anywhere"
        groupMode: TaskManager.TasksModel.GroupApplications
        groupInline: false
        sortMode: TaskManager.TasksModel.SortManual
        launchInPlace: true
        separateLaunchers: false
        hideActivatedLaunchers: true
    }

    // Pinned launchers persist in ~/.config/komet/komet.conf
    Settings {
        property alias launchers: tasksModel.launcherList
    }

    KSvg.FrameSvgItem {
        anchors {
            fill: bg
            topMargin: -margins.top
            leftMargin: -margins.left
            rightMargin: -margins.right
            bottomMargin: -margins.bottom
        }
        imagePath: "widgets/panel-background"
        prefix: "shadow"
    }

    KSvg.FrameSvgItem {
        id: bg
        readonly property real hpad: root.padding - root.spacing / 2
        imagePath: "widgets/panel-background"
        x: root.baseLeft + root.row.left - hpad
        y: root.height - root.gap - root.barHeight
        width: root.row.width + 2 * hpad
        height: root.barHeight
        onXChanged: Qt.callLater(root.syncRegions)
        onWidthChanged: Qt.callLater(root.syncRegions)
        onRepaintNeeded: Qt.callLater(root.syncRegions) // theme change: new mask
    }

    Repeater {
        id: repeater
        model: tasksModel

        delegate: Item {
            id: task
            required property int index
            required property var model
            readonly property real zoom: root.row.scales[index] ?? 1

            function modelIndex() {
                return tasksModel.makeModelIndex(index);
            }
            // Tells KWin where this icon is, for the minimize animation.
            function publishGeometry() {
                if (model.IsWindow && root.hoverT === 0) {
                    tasksModel.requestPublishDelegateGeometry(modelIndex(),
                        Qt.rect(x, bg.y + root.padding, width, root.iconSize), task);
                }
            }

            x: root.baseLeft + (root.row.xs[index] ?? 0)
            width: root.slot * zoom
            height: root.height - root.gap // reaches the top so zoomed icons stay clickable
            onXChanged: publishGeometry()
            Component.onCompleted: Qt.callLater(publishGeometry)

            Kirigami.Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: root.padding
                // Rendered once at max size and scaled on the GPU from a mipmapped layer:
                // zooming never re-rasterizes the icon.
                width: root.iconSize * root.maxZoom
                height: width
                roundToIconSize: false
                scale: task.zoom / root.maxZoom
                transformOrigin: Item.Bottom
                layer.enabled: true
                layer.mipmap: true
                layer.smooth: true
                source: task.model.decoration

                SequentialAnimation on opacity { // launch feedback
                    running: task.model.IsStartup === true
                    loops: Animation.Infinite
                    alwaysRunToEnd: true
                    NumberAnimation { to: 0.4; duration: Kirigami.Units.longDuration * 2 }
                    NumberAnimation { to: 1; duration: Kirigami.Units.longDuration * 2 }
                }
            }

            Rectangle { // running indicator
                visible: task.model.IsWindow === true
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 2
                width: 4
                height: 4
                radius: 2
                color: task.model.IsActive ? plasmaTheme.palette.highlight : plasmaTheme.palette.windowText
            }

            TapHandler {
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                onTapped: (point, button) => {
                    if (button === Qt.RightButton) {
                        menu.task = task;
                        menu.popup();
                    } else if (button === Qt.MiddleButton) {
                        tasksModel.requestNewInstance(task.modelIndex());
                    } else if (task.model.IsWindow && task.model.IsActive) {
                        tasksModel.requestToggleMinimized(task.modelIndex());
                    } else {
                        tasksModel.requestActivate(task.modelIndex());
                    }
                }
            }
        }
    }

    Menu {
        id: menu
        property Item task: null
        readonly property var m: task?.model ?? {}
        readonly property bool pinned: task !== null && tasksModel.launcherList.length >= 0 && tasksModel.launcherPosition(m.LauncherUrlWithoutIcon) >= 0
        popupType: Popup.Window // real xdg_popup, not clipped to the dock surface

        MenuItem {
            text: "New Window"
            icon.name: "window-new"
            visible: menu.m.CanLaunchNewInstance === true
            height: visible ? implicitHeight : 0
            onTriggered: tasksModel.requestNewInstance(menu.task.modelIndex())
        }
        MenuItem {
            text: menu.pinned ? "Unpin" : "Pin to Dock"
            icon.name: menu.pinned ? "window-unpin" : "window-pin"
            visible: !!menu.m.LauncherUrlWithoutIcon && menu.m.LauncherUrlWithoutIcon.toString() !== ""
            height: visible ? implicitHeight : 0
            onTriggered: menu.pinned ? tasksModel.requestRemoveLauncher(menu.m.LauncherUrlWithoutIcon)
                                     : tasksModel.requestAddLauncher(menu.m.LauncherUrlWithoutIcon)
        }
        MenuItem {
            text: menu.m.IsGroupParent ? "Close All" : "Close"
            icon.name: "window-close"
            visible: menu.m.IsWindow === true
            height: visible ? implicitHeight : 0
            onTriggered: tasksModel.requestClose(menu.task.modelIndex())
        }
    }
}
