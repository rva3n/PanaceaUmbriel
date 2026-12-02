import QtQuick
import QtQuick.Layouts

// Строка с тумблером: подпись слева, переключатель справа.
// Пояснение под подписью необязательное — без него строка остаётся в одну
// линию и не разъезжает по высоте.
RowLayout {
    id: row

    property var sys
    property string label: ""
    property string sub: ""
    property bool on: false
    signal toggled(bool value)

    Layout.fillWidth: true
    spacing: 12

    TapHandler {
        acceptedButtons: Qt.LeftButton
        onTapped: row.toggled(!row.on)
    }
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 2

        Text {
            Layout.fillWidth: true
            text: row.label
            color: row.sys.colFg
            elide: Text.ElideRight
            font { family: row.sys.fontBody; pixelSize: row.sys.fontSize - 1; weight: Font.Medium }
        }
        Text {
            Layout.fillWidth: true
            visible: row.sub.length > 0
            text: row.sub
            color: row.sys.colOnSurfaceVariant
            wrapMode: Text.WordWrap
            font { family: row.sys.fontBody; pixelSize: row.sys.fontSize - 4 }
        }
    }

    Rectangle {
        id: track
        Layout.preferredWidth: 52
        Layout.preferredHeight: 32
        Layout.alignment: Qt.AlignVCenter
        radius: 16
        color: row.on ? row.sys.colPrimary : row.sys.colSurfaceHighest
        border.width: row.on ? 0 : 1
        border.color: Qt.rgba(row.sys.colOutline.r, row.sys.colOutline.g,
                              row.sys.colOutline.b, 0.5)
        Behavior on color { ColorAnimation { duration: row.sys.animFade } }

        Rectangle {
            id: knob
            width: 24
            height: 24
            radius: 12
            y: 4
            x: row.on ? track.width - width - 4 : 4
            color: row.on ? row.sys.colOnPrimary : row.sys.colOutline
            Behavior on x { NumberAnimation { duration: row.sys.animHover; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: row.sys.animFade } }
        }

    }
}
