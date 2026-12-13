import QtQuick
import QtQuick.Controls
import org.kde.kirigami as Kirigami
import org.kde.ksvg as KSvg
import org.kde.pipewire as PipeWire
import org.kde.taskmanager as TaskManager

// Live thumbnails of a running app's windows, shown above its icon (Main.qml decides when).
// Drawn inside the dock's own surface: a popup window would grab the pointer. The streams
// (KWin screencasts over PipeWire) exist only while this is visible; without PipeWire each
// thumbnail falls back to the app icon.
Item {
    id: previews
    required property var tasks // the TasksModel
    property Item task: null // the app's delegate in Main.qml
    readonly property bool hovered: hoverArea.hovered
    signal activated()

    readonly property int pad: Kirigami.Units.largeSpacing
    readonly property int gap: Kirigami.Units.smallSpacing * 2
    readonly property int labelHeight: Math.ceil(Kirigami.Units.gridUnit * 1.4)
    readonly property int baseThumbWidth: Kirigami.Units.gridUnit * 11
    // Shrink thumbnails when many windows wouldn't fit the screen width.
    readonly property int thumbWidth: Math.min(baseThumbWidth,
        Math.floor((maxWidth - 2 * pad + gap) / Math.max(1, windows.length)) - gap)
    readonly property int thumbHeight: Math.round(thumbWidth * 9 / 16)
    property real maxWidth: 1920
    // Height with full-size thumbnails: the room Main.qml reserves above the dock.
    readonly property int fullHeight: 2 * pad + labelHeight + gap + Math.round(baseThumbWidth * 9 / 16) + labelHeight

    // One entry per window: the task itself, or each child of a group.
    readonly property var windows: {
        if (!task) {
            return [];
        }
        const m = task.model;
        const ids = m.WinIdList; // read so this re-runs when windows come and go
        const index = task.modelIndex();
        if (!m.IsGroupParent) {
            return [{ index: index, title: m.display ?? "", uuid: ids?.[0] ?? "" }];
        }
        const list = [];
        for (let i = 0; i < tasks.rowCount(index); i++) {
            const child = tasks.makeModelIndex(task.index, i);
            const childIds = tasks.data(child, TaskManager.AbstractTasksModel.WinIdList);
            list.push({ index: child, title: tasks.data(child, Qt.DisplayRole) ?? "", uuid: childIds?.[0] ?? "" });
        }
        return list;
    }

    width: Math.max(header.implicitWidth, windows.length * (thumbWidth + gap) - gap) + 2 * pad
    height: 2 * pad + labelHeight + gap + thumbHeight + labelHeight

    HoverHandler { id: hoverArea }

    KSvg.FrameSvgItem { // same look as the dock
        anchors {
            fill: parent
            topMargin: -margins.top
            leftMargin: -margins.left
            rightMargin: -margins.right
            bottomMargin: -margins.bottom
        }
        imagePath: "widgets/panel-background"
        prefix: "shadow"
    }
    KSvg.FrameSvgItem {
        anchors.fill: parent
        imagePath: "widgets/panel-background"
    }

    Label {
        id: header
        x: previews.pad
        y: previews.pad
        height: previews.labelHeight
        verticalAlignment: Text.AlignVCenter
        text: previews.task?.model.AppName || previews.task?.model.display || ""
        font.bold: true
        color: komet.textColor
    }

    Row {
        x: previews.pad
        y: previews.pad + previews.labelHeight + previews.gap
        spacing: previews.gap

        Repeater {
            model: previews.windows

            delegate: Item {
                id: tile
                required property var modelData
                width: previews.thumbWidth
                height: previews.thumbHeight + previews.labelHeight

                Rectangle { // hover highlight
                    anchors.fill: parent
                    anchors.margins: -Kirigami.Units.smallSpacing
                    radius: Kirigami.Units.cornerRadius
                    color: komet.highlightColor
                    opacity: tileHover.hovered ? 0.25 : 0
                }

                Item {
                    id: frame
                    width: parent.width
                    height: previews.thumbHeight

                    TaskManager.ScreencastingRequest {
                        id: cast
                        uuid: tile.modelData.uuid
                    }
                    PipeWire.PipeWireSourceItem {
                        id: stream
                        readonly property real ratio: streamSize.width > 0 && streamSize.height > 0 ? streamSize.width / streamSize.height : 16 / 9
                        anchors.centerIn: parent
                        width: Math.min(parent.width, parent.height * ratio)
                        height: width / ratio
                        nodeId: cast.nodeId
                        visible: nodeId > 0
                    }
                    Kirigami.Icon { // no stream (yet): the app icon
                        anchors.centerIn: parent
                        width: Kirigami.Units.iconSizes.huge
                        height: width
                        visible: !stream.visible
                        source: previews.task?.model.decoration ?? ""
                    }
                }

                Label {
                    anchors.top: frame.bottom
                    width: parent.width
                    height: previews.labelHeight
                    verticalAlignment: Text.AlignVCenter
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: tile.modelData.title
                    color: komet.textColor
                }

                HoverHandler { id: tileHover }
                TapHandler {
                    onTapped: {
                        previews.tasks.requestActivate(tile.modelData.index);
                        previews.activated();
                    }
                }
            }
        }
    }
}
