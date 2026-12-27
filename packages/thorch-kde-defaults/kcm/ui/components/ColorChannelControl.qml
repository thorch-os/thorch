import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

ColumnLayout {
    id: root

    required property string label
    required property color accentColor
    property int value: 0
    property int from: 0
    property int to: 255

    signal valueEdited(int value)

    spacing: Kirigami.Units.smallSpacing
    Layout.fillWidth: true

    RowLayout {
        Layout.fillWidth: true

        QQC2.Label {
            Layout.fillWidth: true
            font.bold: true
            text: root.label
        }

        QQC2.Label {
            text: String(root.value)
        }
    }

    QQC2.Slider {
        id: slider

        Layout.fillWidth: true
        from: root.from
        to: root.to
        stepSize: 1
        palette.highlight: root.accentColor
        onMoved: root.valueEdited(Math.round(value))

        Binding {
            target: slider
            property: "value"
            value: root.value
            when: !slider.pressed
        }
    }
}
