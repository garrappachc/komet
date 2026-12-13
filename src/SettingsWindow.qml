import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Changes apply live and persist immediately (QtCore.Settings in Main.qml).
QQC2.ApplicationWindow {
    id: win
    required property var config

    title: "Configure Komet"
    transientParent: null // the dock is a layer surface, not an xdg toplevel
    width: Kirigami.Units.gridUnit * 28
    height: form.implicitHeight + 2 * Kirigami.Units.largeSpacing
    minimumWidth: form.implicitWidth + 2 * Kirigami.Units.largeSpacing
    minimumHeight: height

    Kirigami.FormLayout {
        id: form
        anchors.fill: parent
        anchors.margins: Kirigami.Units.largeSpacing

        QQC2.SpinBox {
            wheelEnabled: true
            Kirigami.FormData.label: "Icon size:"
            from: 24
            to: 128
            stepSize: 4
            value: win.config.iconSize
            textFromValue: v => v + " px"
            onValueModified: win.config.iconSize = value
        }

        QQC2.SpinBox {
            wheelEnabled: true
            Kirigami.FormData.label: "Icon spacing:"
            from: 0
            to: 32
            stepSize: 2
            value: win.config.spacing
            textFromValue: v => v + " px"
            onValueModified: win.config.spacing = value
        }

        RowLayout {
            Kirigami.FormData.label: "Magnification:"
            QQC2.Slider {
                id: zoom
                from: 1
                to: 2.5
                stepSize: 0.05
                value: win.config.maxZoom
                onMoved: win.config.maxZoom = value
            }
            QQC2.Label {
                Layout.minimumWidth: Kirigami.Units.gridUnit * 3
                text: zoom.value <= 1 ? "Off" : Math.round(zoom.value * 100) + "%"
            }
        }

        QQC2.SpinBox {
            wheelEnabled: true
            Kirigami.FormData.label: "Magnification reach:"
            enabled: win.config.maxZoom > 1
            from: 1
            to: 6
            value: win.config.zoomReach
            textFromValue: v => v === 1 ? "1 icon" : v + " icons"
            onValueModified: win.config.zoomReach = value
        }

        QQC2.SpinBox {
            wheelEnabled: true
            Kirigami.FormData.label: "Distance from screen edge:"
            from: 0
            to: 64
            value: win.config.gap
            textFromValue: v => v + " px"
            onValueModified: win.config.gap = value
        }

        QQC2.CheckBox {
            Kirigami.FormData.label: "Visibility:"
            text: "Hide automatically"
            checked: win.config.autoHide
            onToggled: win.config.autoHide = checked
        }

        Kirigami.Separator {
            Kirigami.FormData.isSection: true
        }

        QQC2.CheckBox {
            Kirigami.FormData.label: "Running apps:"
            text: "Only from the current virtual desktop"
            checked: win.config.currentDesktopOnly
            onToggled: win.config.currentDesktopOnly = checked
        }

        QQC2.CheckBox {
            text: "Show window previews on hover"
            checked: win.config.previews
            onToggled: win.config.previews = checked
        }
    }
}
