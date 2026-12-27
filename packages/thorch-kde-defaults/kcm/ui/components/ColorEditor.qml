import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Dialogs
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

ColumnLayout {
    id: root

    required property string title
    required property int red
    required property int green
    required property int blue
    property int brightness: 255
    readonly property string hex: "#" + hexByte(red) + hexByte(green) + hexByte(blue)

    signal colorEdited(int red, int green, int blue)

    function hexByte(value) {
        return value.toString(16).toUpperCase().padStart(2, "0");
    }

    function parseHex(text) {
        const match = /^#?([0-9a-f]{6})$/i.exec(text.trim());
        return match ? "#" + match[1].toUpperCase() : "";
    }

    function editHex(text) {
        const parsed = parseHex(text);
        if (parsed === "" || parsed === hex)
            return;

        const rgb = parseInt(parsed.slice(1), 16);
        colorEdited(rgb >> 16, (rgb >> 8) & 255, rgb & 255);
    }

    spacing: Kirigami.Units.largeSpacing
    Layout.fillWidth: true
    onHexChanged: {
        if (parseHex(hexField.text) !== hex)
            hexField.text = hex;
    }

    QQC2.Label {
        Layout.fillWidth: true
        font.bold: true
        text: root.title
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.largeSpacing

        Rectangle {
            Layout.preferredWidth: Kirigami.Units.gridUnit * 4
            Layout.preferredHeight: Kirigami.Units.gridUnit * 4
            radius: 8
            color: Qt.rgba(root.red * root.brightness / 65025, root.green * root.brightness / 65025, root.blue * root.brightness / 65025, 1)
            border.color: Kirigami.Theme.disabledTextColor
        }

        ColumnLayout {
            Layout.fillWidth: true

            RowLayout {
                Layout.fillWidth: true

                QQC2.TextField {
                    id: hexField

                    Accessible.name: qsTr("%1 hex value").arg(root.title)
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 6
                    inputMethodHints: Qt.ImhNoPredictiveText
                    maximumLength: 7
                    text: root.hex
                    onTextEdited: root.editHex(text)
                    onEditingFinished: text = root.hex
                }

                QQC2.Button {
                    icon.name: "color-picker"
                    text: qsTr("Pick color")
                    onClicked: {
                        colorDialog.selectedColor = root.hex;
                        colorDialog.open();
                    }
                }
            }

            QQC2.Label {
                Layout.fillWidth: true
                color: Kirigami.Theme.disabledTextColor
                text: qsTr("Preview includes current brightness.")
                wrapMode: Text.Wrap
            }
        }
    }

    ColorChannelControl {
        accentColor: "#D94A4A"
        label: qsTr("Red")
        value: root.red
        onValueEdited: value => {
            return root.colorEdited(value, root.green, root.blue);
        }
    }

    ColorChannelControl {
        accentColor: "#38B26D"
        label: qsTr("Green")
        value: root.green
        onValueEdited: value => {
            return root.colorEdited(root.red, value, root.blue);
        }
    }

    ColorChannelControl {
        accentColor: "#3D7CFF"
        label: qsTr("Blue")
        value: root.blue
        onValueEdited: value => {
            return root.colorEdited(root.red, root.green, value);
        }
    }

    ColorDialog {
        id: colorDialog

        title: root.title
        onAccepted: root.editHex(selectedColor.toString())
    }
}
