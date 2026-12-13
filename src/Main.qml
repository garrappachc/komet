import QtQuick
import QtQuick.Controls
import QtCore
import org.kde.kirigami as Kirigami
import org.kde.layershell as LayerShell
import org.kde.ksvg as KSvg
import org.kde.taskmanager as TaskManager
import "layout.mjs" as Layout

// Full-width, transparent layer-shell surface anchored to the bottom edge. Only the bar
// (plus the zoom headroom while hovered) accepts input; see komet.setRegions().
Window {
    id: root

    // User settings live in `config` (SettingsWindow.qml); padding is internal.
    readonly property int iconSize: config.iconSize
    readonly property real maxZoom: Math.max(1, config.maxZoom)
    readonly property int spacing: config.spacing
    readonly property int padding: 8
    readonly property int gap: config.gap // distance from the screen edge (floating look)
    readonly property real zoomRadius: config.zoomReach * slot

    readonly property int slot: iconSize + spacing
    readonly property int barHeight: iconSize + 2 * padding
    LayerShell.Window.exclusionZone: config.autoHide ? 0 : gap + barHeight // role itself is set up in main.cpp
    // Pinned apps come first (separateLaunchers), so one gap splits pinned | running.
    readonly property int pinnedCount: {
        let c = 0;
        for (let i = 0; i < repeater.count; i++) {
            c += repeater.itemAt(i)?.pinned ? 1 : 0;
        }
        return c;
    }
    readonly property int sepW: pinnedCount > 0 && pinnedCount < repeater.count ? Math.round(slot / 2) : 0
    readonly property real baseLeft: Math.round((width - repeater.count * slot - sepW) / 2) // whole pixels keep icons sharp

    property real cursor: 0 // in unzoomed coordinates, see layout.mjs
    property real hoverT: hover.hovered ? 1 : 0
    Behavior on hoverT {
        NumberAnimation { duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic }
    }
    readonly property var row: Layout.layout(repeater.count, cursor, hoverT, slot, maxZoom, zoomRadius, pinnedCount, sepW)

    visible: false // shown by main.cpp after the layer-shell role is set
    color: "transparent"
    readonly property int tipRoom: Kirigami.Units.gridUnit * 2 // tooltip above the zoomed icon
    height: tipRoom + gap + barHeight + Math.ceil(iconSize * (maxZoom - 1))

    // Auto-hide: the bar slides off the bottom edge and only a 1 px strip under it stays
    // hoverable, so pushing the pointer against the screen edge brings it back.
    readonly property bool wanted: !config.autoHide || hover.hovered || menu.visible
    property bool revealed: true
    onWantedChanged: {
        if (wanted) {
            hideDelay.stop();
            revealed = true;
        } else {
            hideDelay.restart();
        }
    }
    Component.onCompleted: if (!wanted) hideDelay.start()
    onRevealedChanged: Qt.callLater(syncRegions)
    Timer {
        id: hideDelay
        interval: 400
        onTriggered: root.revealed = false
    }
    property real hideT: revealed ? 0 : 1
    Behavior on hideT {
        NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.InOutCubic }
    }

    function syncRegions() {
        const bar = Qt.rect(bg.x, bg.y + dock.y, bg.width, bg.height);
        const input = !revealed ? Qt.rect(bg.x, height - 1, bg.width, 1)
                    : hover.hovered ? Qt.rect(bg.x, tipRoom, bg.width, height - tipRoom) : bar;
        komet.setRegions(input, bar);
    }

    HoverHandler {
        id: hover
        onPointChanged: root.cursor = point.position.x - root.baseLeft
        onHoveredChanged: Qt.callLater(root.syncRegions)
    }

    TaskManager.ActivityInfo { id: activityInfo }
    TaskManager.VirtualDesktopInfo { id: desktopInfo }

    TaskManager.TasksModel {
        id: tasksModel
        activity: activityInfo.currentActivity
        filterByActivity: true
        virtualDesktop: desktopInfo.currentDesktop
        filterByVirtualDesktop: config.currentDesktopOnly // default off: a dot means "running anywhere"
        groupMode: TaskManager.TasksModel.GroupApplications
        groupInline: false
        sortMode: TaskManager.TasksModel.SortManual
        launchInPlace: true
        separateLaunchers: true // pinned first; move() keeps them apart
        hideActivatedLaunchers: true
    }

    // Pins and settings persist in ~/.config/komet/komet.conf
    Settings {
        id: config
        property alias launchers: tasksModel.launcherList
        property int iconSize: 48
        property int spacing: 12 // ~¼ icon: Linux icons fill their canvas, macOS ones have margins
        property real maxZoom: 1.7
        property int zoomReach: 3 // icons the magnification spreads over, each side
        property int gap: 8
        property bool autoHide: false
        property bool currentDesktopOnly: false
    }

    property SettingsWindow settingsWindow: null
    function openSettings() {
        if (!settingsWindow) {
            settingsWindow = Qt.createComponent("SettingsWindow.qml").createObject(null, { config: config });
        }
        settingsWindow.show();
        settingsWindow.raise();
        settingsWindow.requestActivate();
    }

    Item {
        id: dock
        width: root.width
        height: root.height
        y: Math.round(root.hideT * (root.gap + root.barHeight + shadow.margins.top))
        onYChanged: root.syncRegions()

        KSvg.FrameSvgItem {
            id: shadow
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
        }

        Rectangle { // pinned | running separator
            visible: root.sepW > 0
            x: Math.round(root.baseLeft + root.row.gapX + root.sepW / 2)
            width: 1
            height: Math.round(root.iconSize * 0.75)
            y: Math.round(bg.y + (bg.height - height) / 2)
            color: plasmaTheme.palette.windowText
            opacity: 0.4
        }

        Repeater {
            id: repeater
            model: tasksModel

            delegate: Item {
                id: task
                required property int index
                required property var model
                readonly property real zoom: root.row.scales[index] ?? 1
                readonly property bool pinned: model.IsLauncher === true || model.HasLauncher === true

                function modelIndex() {
                    return tasksModel.makeModelIndex(index);
                }
                // libtaskmanager ignores requestActivate on a group, so do what the stock task
                // manager does: raise the most recently used window, or cycle when already active.
                function activateGroup() {
                    const n = tasksModel.rowCount(modelIndex());
                    const child = i => tasksModel.makeModelIndex(index, i);
                    const data = (i, role) => tasksModel.data(child(i), role);
                    let pick = 0;
                    for (let i = 0; i < n; i++) {
                        if (data(i, TaskManager.AbstractTasksModel.IsActive)) {
                            pick = (i + 1) % n;
                            break;
                        }
                        if (data(i, TaskManager.AbstractTasksModel.LastActivated) > data(pick, TaskManager.AbstractTasksModel.LastActivated)) {
                            pick = i;
                        }
                    }
                    tasksModel.requestActivate(child(pick));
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
                y: root.tipRoom
                height: root.height - root.tipRoom - root.gap // to the top of the zoom, so zoomed icons stay clickable
                onXChanged: publishGeometry()
                Component.onCompleted: Qt.callLater(publishGeometry)

                SequentialAnimation on opacity { // launch feedback
                    running: task.model.IsStartup === true
                    loops: Animation.Infinite
                    alwaysRunToEnd: true
                    NumberAnimation { to: 0.4; duration: Kirigami.Units.longDuration * 2 }
                    NumberAnimation { to: 1; duration: Kirigami.Units.longDuration * 2 }
                }

                // At rest: native-size icon on whole pixels, as sharp as the theme can draw it.
                Kirigami.Icon {
                    id: restIcon
                    visible: !bigIcon.visible
                    x: Math.round((parent.width - width) / 2)
                    y: parent.height - root.padding - height
                    width: root.iconSize
                    height: width
                    source: task.model.decoration
                }

                // Zooming: rendered once at max size and scaled on the GPU from a mipmapped layer,
                // so zooming never re-rasterizes the icon. Only used while this icon is magnified.
                Kirigami.Icon {
                    id: bigIcon
                    readonly property int size: Math.round(root.iconSize * root.maxZoom)
                    visible: task.zoom > 1.001
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: root.padding
                    width: size
                    height: size
                    roundToIconSize: false
                    scale: task.zoom * root.iconSize / size
                    transformOrigin: Item.Bottom
                    layer.enabled: true
                    layer.mipmap: true
                    layer.smooth: true
                    source: task.model.decoration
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

                // Drag to reorder: live, like the stock task manager. The slot under the pointer in
                // unzoomed coordinates is the target (the zoom keeps that point fixed, see layout.mjs).
                // App name, Breeze-styled, drawn in the dock's own headroom: a Popup.Window
                // tooltip is an xdg_popup that grabs the pointer, so the dock never sees it leave.
                HoverHandler { id: iconHover }
                ToolTip {
                    visible: iconHover.hovered && !drag.active && !menu.visible
                    delay: 0 // instant, like macOS
                    text: task.model.AppName || task.model.display || "" // app, not window title
                }

                DragHandler {
                    id: drag
                    target: null
                    yAxis.enabled: false
                    onCentroidChanged: {
                        if (!active) {
                            return;
                        }
                        const u = centroid.scenePosition.x - root.baseLeft;
                        const to = Math.floor((u - Math.min(Math.max(u - root.pinnedCount * root.slot, 0), root.sepW)) / root.slot);
                        if (to !== task.index && to >= 0 && to < repeater.count) {
                            tasksModel.move(task.index, to);
                        }
                    }
                    onActiveChanged: if (!active) tasksModel.syncLaunchers() // persist pinned order
                }

                TapHandler {
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                    onTapped: (point, button) => {
                        if (button === Qt.RightButton) {
                            menu.task = task;
                            menu.popup(task, point.position.x, point.position.y); // Wayland: no global cursor pos
                        } else if (button === Qt.MiddleButton) {
                            tasksModel.requestNewInstance(task.modelIndex());
                        } else if (task.model.IsGroupParent) {
                            task.activateGroup();
                        } else if (task.model.IsWindow && task.model.IsActive) {
                            tasksModel.requestToggleMinimized(task.modelIndex());
                        } else {
                            tasksModel.requestActivate(task.modelIndex());
                        }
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
        MenuSeparator {}
        MenuItem {
            text: "Configure Dock…"
            icon.name: "configure"
            onTriggered: root.openSettings()
        }
    }
}
