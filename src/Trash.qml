import QtQuick
import QtQuick.Controls
import QtCore
import Qt.labs.folderlistmodel
import org.kde.kirigami as Kirigami

// Trash slot at the right end of the dock: empty/full icon, opens trash:/ in Dolphin,
// takes file drops (Main.qml's dockDrop calls trashUrls), menu with Open / Empty Trash.
Item {
    id: trash
    required property var dock // the root Window, for iconSize/padding/maxZoom
    property bool dropHovered: false
    readonly property bool menuOpen: menu.visible
    readonly property real zoom: width / dock.slot
    // ponytail: home trash only; trashes on other mounts ($topdir/.Trash-$uid) aren't watched.
    property url dir: StandardPaths.writableLocation(StandardPaths.GenericDataLocation) + "/Trash/files"
    // A missing folder makes FolderListModel list the working directory instead, so only
    // trust the count while it really shows the trash (which may not exist yet).
    // (It changes `folder` without a signal: status/count make this binding re-read it.)
    readonly property bool watching: files.status === FolderListModel.Ready && files.count >= 0
                                     && files.folder.toString() === dir.toString()
    readonly property int itemCount: watching ? files.count : 0
    readonly property string iconName: itemCount > 0 ? "user-trash-full" : "user-trash"

    FolderListModel {
        id: files
        folder: trash.dir
        showDirs: true
        showHidden: true
        showDotAndDotDot: false
        showOnlyReadable: false
    }
    Timer { // until the first file is trashed, the folder doesn't exist: look again
        running: !trash.watching
        interval: 5000
        repeat: true
        onTriggered: files.folder = trash.dir
    }

    function open() {
        komet.startDetached(["dolphin", "trash:/"]);
    }
    function trashUrls(urls) {
        komet.exec(["kioclient", "move"].concat(urls.map(u => u.toString())).concat(["trash:/"]),
                   (code, out, err) => { if (code !== 0) console.warn("trash: kioclient move failed:", err); });
    }
    function emptyTrash() {
        komet.exec(["kdialog", "--title", "Empty Trash", "--continue-label", "Empty Trash",
                    "--warningcontinuecancel",
                    "Do you really want to empty the trash? All items will be permanently deleted."],
                   code => {
                       if (code === 0) {
                           komet.exec(["ktrash6", "--empty"], (c, out, err) => { if (c !== 0) console.warn("trash: ktrash6 failed:", err); });
                       }
                   });
    }

    // Same two-icon trick as the app icons in Main.qml: sharp at rest, mipmapped when zoomed.
    Kirigami.Icon {
        visible: trash.zoom <= 1.001
        x: Math.round((parent.width - width) / 2)
        y: parent.height - trash.dock.padding - height
        width: trash.dock.iconSize
        height: width
        source: trash.iconName
    }
    Kirigami.Icon {
        readonly property int size: Math.round(trash.dock.iconSize * trash.dock.maxZoom)
        visible: trash.zoom > 1.001
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: trash.dock.padding
        width: size
        height: size
        roundToIconSize: false
        scale: trash.zoom * trash.dock.iconSize / size
        transformOrigin: Item.Bottom
        layer.enabled: true
        layer.mipmap: true
        layer.smooth: true
        source: trash.iconName
    }

    Rectangle { // drop target highlight
        visible: trash.dropHovered
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: trash.dock.padding / 2
        width: trash.width - trash.dock.spacing / 2
        height: width
        radius: Kirigami.Units.cornerRadius
        color: komet.highlightColor
        opacity: 0.3
    }

    HoverHandler { id: iconHover }
    ToolTip { // inside the surface, see AGENTS.md
        visible: (iconHover.hovered || trash.dropHovered) && !menu.visible
        delay: 0
        text: trash.dropHovered ? "Move to Trash"
            : trash.itemCount > 0 ? `Trash (${trash.itemCount} ${trash.itemCount === 1 ? "item" : "items"})` : "Trash (empty)"
    }

    TapHandler {
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onTapped: (point, button) => {
            if (button === Qt.RightButton) {
                menu.popup(trash, point.position.x, point.position.y);
            } else {
                trash.open();
            }
        }
    }

    Menu {
        id: menu
        popupType: Popup.Window
        MenuItem {
            text: "Open"
            icon.name: "document-open-folder"
            onTriggered: trash.open()
        }
        MenuItem {
            text: "Empty Trash"
            icon.name: "trash-empty"
            enabled: trash.itemCount > 0
            onTriggered: trash.emptyTrash()
        }
    }
}
