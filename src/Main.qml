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
    readonly property int trashSepW: repeater.count > 0 ? Math.round(slot / 2) : 0 // apps | trash
    readonly property int slotCount: repeater.count + 1 // the trash is the last slot
    readonly property real baseLeft: Math.round((width - slotCount * slot - sepW - trashSepW) / 2) // whole pixels keep icons sharp

    property real cursor: 0 // in unzoomed coordinates, see layout.mjs
    // A drag (files onto the trash) counts as hovering: it reveals the dock and zooms it.
    readonly property bool pointerIn: hover.hovered || dockDrop.containsDrag
    property real hoverT: pointerIn ? 1 : 0
    Behavior on hoverT {
        NumberAnimation { duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic }
    }
    readonly property var row: Layout.layout(slotCount, cursor, hoverT, slot, maxZoom, zoomRadius,
                                             [[pinnedCount, sepW], [repeater.count, trashSepW]])

    visible: false // shown by main.cpp after the layer-shell role is set
    color: "transparent"
    // Transparent room above the zoomed icons: tooltips, and the window previews if enabled.
    readonly property int tipRoom: Math.max(Kirigami.Units.gridUnit * 2,
                                            config.previews ? previews.fullHeight + Kirigami.Units.smallSpacing : 0)
    height: tipRoom + gap + barHeight + Math.ceil(iconSize * (maxZoom - 1))

    // Auto-hide: the bar slides off the bottom edge and only a 1 px strip under it stays
    // hoverable, so pushing the pointer against the screen edge brings it back.
    readonly property bool wanted: !config.autoHide || pointerIn || menu.visible || trash.menuOpen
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
        const shown = previews.visible ? Qt.rect(previews.x, previews.y + dock.y, previews.width, previews.height) : Qt.rect(0, 0, 0, 0);
        let input = !revealed ? Qt.rect(bg.x, height - 1, bg.width, 1)
                  : pointerIn ? Qt.rect(bg.x, tipRoom, bg.width, height - tipRoom) : bar;
        if (previews.visible) { // one rect covering the bar column and the previews
            const left = Math.min(input.x, shown.x), top = Math.min(input.y, shown.y);
            input = Qt.rect(left, top, Math.max(input.x + input.width, shown.x + shown.width) - left,
                            Math.max(input.y + input.height, shown.y + shown.height) - top);
        }
        komet.setRegions(input, bar, shown);
    }

    // Window previews: after a short hover on a running app, then instantly while moving
    // between running apps; they stay while the pointer is on them.
    property Item previewTask: null // the delegate whose windows are shown
    property Item previewCandidate: null
    function hoverTask(task, on) {
        if (on && config.previews && task.model.IsWindow === true) {
            previewClose.stop();
            previewCandidate = task;
            if (previewTask) {
                previewTask = task;
            } else {
                previewOpen.restart();
            }
        } else if (on) {
            closePreviews();
        } else if (task === previewCandidate) {
            previewOpen.stop();
            previewCandidate = null;
            previewClose.restart();
        }
    }
    function closePreviews() {
        previewOpen.stop();
        previewCandidate = null;
        previewTask = null;
    }
    Timer {
        id: previewOpen
        interval: Kirigami.Units.toolTipDelay
        onTriggered: root.previewTask = root.previewCandidate
    }
    Timer {
        id: previewClose
        interval: Kirigami.Units.longDuration
        onTriggered: if (!previews.hovered && !root.previewCandidate) root.previewTask = null
    }

    HoverHandler {
        id: hover
        // Above the zoom band (on the previews or tooltips) the zoom stays where it was.
        onPointChanged: if (point.position.y >= root.tipRoom) root.cursor = point.position.x - root.baseLeft
        onHoveredChanged: Qt.callLater(root.syncRegions)
    }
    onPointerInChanged: Qt.callLater(syncRegions)

    // Covers the whole surface so a drag reaches the 1 px auto-hide strip and reveals the
    // dock; only a drop on the trash is taken (Trash.qml).
    DropArea {
        id: dockDrop
        anchors.fill: parent
        onPositionChanged: drag => root.cursor = drag.x - root.baseLeft
        onDropped: drop => {
            if (drop.hasUrls && trash.contains(trash.mapFromItem(dockDrop, drop.x, drop.y))) {
                trash.trashUrls(drop.urls);
                drop.accept(Qt.MoveAction);
            } else {
                drop.accepted = false;
            }
        }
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
        // Pins live in config.launchers. Not an alias: Settings would read the model's list
        // while it is still empty and save that, wiping the pins (Plasma binds the same way).
        launcherList: config.launchers
        onLauncherListChanged: {
            if (config.launchers.toString() !== launcherList.toString()) {
                config.launchers = launcherList;
            }
            // Pins set from outside (another screen's dock, through komet.conf) don't move a
            // running app in front of the separator by themselves; flipping this re-sorts.
            separateLaunchers = false;
            separateLaunchers = true;
        }
    }

    // Pins and settings persist in ~/.config/komet/komet.conf
    Settings {
        id: config
        property list<string> launchers: []
        property int iconSize: 48
        property int spacing: 12 // ~¼ icon: Linux icons fill their canvas, macOS ones have margins
        property real maxZoom: 1.7
        property int zoomReach: 3 // icons the magnification spreads over, each side
        property int gap: 8
        property bool autoHide: false
        property bool currentDesktopOnly: false
        property bool previews: true
    }

    // Launch bounce (see the task delegate): app id -> launch time, and one hop's shape.
    // Off when the system's animation speed is "instant".
    property var launches: ({})
    readonly property real bounceAir: Kirigami.Units.longDuration * 2.4 // up + down
    readonly property real bounceCycle: bounceAir > 0 ? bounceAir + Kirigami.Units.shortDuration : 0
    function bounceShape(p) { // 0..1 of a cycle -> height 0..1: a thrown-ball arc, then rest
        const q = p * bounceCycle / bounceAir;
        return q < 1 ? 4 * q * (1 - q) : 0;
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
            x: Math.round(root.baseLeft + root.row.gapXs[0] + root.sepW / 2)
            width: 1
            height: Math.round(root.iconSize * 0.75)
            y: Math.round(bg.y + (bg.height - height) / 2)
            color: komet.textColor
            opacity: 0.4
        }

        Rectangle { // apps | trash separator
            visible: root.trashSepW > 0
            x: Math.round(root.baseLeft + root.row.gapXs[1] + root.trashSepW / 2)
            width: 1
            height: Math.round(root.iconSize * 0.75)
            y: Math.round(bg.y + (bg.height - height) / 2)
            color: komet.textColor
            opacity: 0.4
        }

        Trash {
            id: trash
            dock: root
            dropHovered: dockDrop.containsDrag && contains(mapFromItem(dockDrop, dockDrop.drag.x, dockDrop.drag.y))
            x: root.baseLeft + (root.row.xs[repeater.count] ?? 0)
            width: root.slot * (root.row.scales[repeater.count] ?? 1)
            y: root.tipRoom
            height: root.height - root.tipRoom - root.gap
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
                Component.onCompleted: {
                    Qt.callLater(publishGeometry);
                    if (starting) {
                        root.launches[appKey] = Date.now();
                    } else {
                        finishBounce();
                    }
                }

                // Launch feedback: bounce, like macOS, while Plasma reports the app starting.
                // The bounce is a function of the launch time (root.launches), so when the
                // window's delegate replaces the startup one it carries on mid-air and lands
                // at the end of that hop; fast apps still get one whole hop.
                readonly property string appKey: model.AppId ?? ""
                readonly property bool starting: model.IsStartup === true
                readonly property real bounceHeight: Math.min(root.iconSize / 2, root.tipRoom + Math.ceil(root.iconSize * (root.maxZoom - 1)))
                property real lift: 0
                property real bounceEnd: 0 // ms since epoch; 0 = not finishing a bounce
                onStartingChanged: if (starting) root.launches[appKey] = Date.now()
                function finishBounce() { // called when this (window) delegate appears
                    const start = root.launches[appKey];
                    if (start && !starting && Date.now() - start < 60000) {
                        const c = root.bounceCycle;
                        bounceEnd = start + c * Math.max(1, Math.ceil((Date.now() - start) / c));
                    }
                }
                FrameAnimation {
                    running: (task.starting || task.bounceEnd > 0) && root.bounceCycle > 0
                    onTriggered: {
                        const now = Date.now(), start = root.launches[task.appKey] ?? now;
                        if (!task.starting && now >= task.bounceEnd) { // landed
                            task.lift = 0;
                            task.bounceEnd = 0;
                            delete root.launches[task.appKey];
                            return;
                        }
                        task.lift = task.bounceHeight * root.bounceShape(((now - start) % root.bounceCycle) / root.bounceCycle);
                    }
                }

                // At rest: native-size icon on whole pixels, as sharp as the theme can draw it.
                Kirigami.Icon {
                    id: restIcon
                    transform: Translate { y: -Math.round(task.lift) }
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
                    transform: Translate { y: -Math.round(task.lift) }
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
                    color: task.model.IsActive ? komet.highlightColor : komet.textColor
                }

                // Drag to reorder: live, like the stock task manager. The slot under the pointer in
                // unzoomed coordinates is the target (the zoom keeps that point fixed, see layout.mjs).
                // App name, Breeze-styled, drawn in the dock's own headroom: a Popup.Window
                // tooltip is an xdg_popup that grabs the pointer, so the dock never sees it leave.
                HoverHandler {
                    id: iconHover
                    onHoveredChanged: root.hoverTask(task, hovered)
                }
                ToolTip {
                    visible: iconHover.hovered && !drag.active && !menu.visible && root.previewTask !== task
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
                    onActiveChanged: active ? root.closePreviews() : tasksModel.syncLaunchers() // persist pinned order
                }

                TapHandler {
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                    onTapped: (point, button) => {
                        root.closePreviews();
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

        Previews {
            id: previews
            tasks: tasksModel
            task: root.previewTask
            visible: task !== null
            maxWidth: root.width
            x: task ? Math.max(Kirigami.Units.smallSpacing, Math.min(root.width - width - Kirigami.Units.smallSpacing,
                                                                  Math.round(task.x + task.width / 2 - width / 2))) : 0
            y: root.tipRoom - height // just above the zoom band
            onActivated: root.closePreviews()
            onHoveredChanged: hovered ? previewClose.stop() : previewClose.restart()
            onVisibleChanged: Qt.callLater(root.syncRegions)
            onXChanged: if (visible) Qt.callLater(root.syncRegions)
            onWidthChanged: if (visible) Qt.callLater(root.syncRegions)
        }
    }

    Menu {
        id: menu
        property Item task: null
        readonly property var m: task?.model ?? {}
        readonly property bool pinned: task !== null && tasksModel.launcherList.length >= 0 && tasksModel.launcherPosition(m?.LauncherUrlWithoutIcon) >= 0
        popupType: Popup.Window // real xdg_popup, not clipped to the dock surface

        MenuItem {
            text: "New Window"
            icon.name: "window-new"
            visible: menu.m?.CanLaunchNewInstance === true
            height: visible ? implicitHeight : 0
            onTriggered: tasksModel.requestNewInstance(menu.task.modelIndex())
        }
        MenuItem {
            text: menu.pinned ? "Unpin" : "Pin to Dock"
            icon.name: menu.pinned ? "window-unpin" : "window-pin"
            visible: !!menu.m?.LauncherUrlWithoutIcon && menu.m?.LauncherUrlWithoutIcon.toString() !== ""
            height: visible ? implicitHeight : 0
            onTriggered: menu.pinned ? tasksModel.requestRemoveLauncher(menu.m?.LauncherUrlWithoutIcon)
                                     : tasksModel.requestAddLauncher(menu.m?.LauncherUrlWithoutIcon)
        }
        MenuItem {
            text: menu.m?.IsGroupParent ? "Close All" : "Close"
            icon.name: "window-close"
            visible: menu.m?.IsWindow === true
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
