import QtQuick
import QtQuick.Layouts

// Шапка раздела: кружок с иконкой, название и строка о том, чем раздел
// занимается. Стоит над карточками и повторяет их скругление.
Rectangle {
    id: head

    property var sys
    property string glyph: ""
    property string title: ""
    property string sub: ""

    Layout.fillWidth: true
    implicitHeight: body.implicitHeight + 44
    radius: 24
    color: head.sys.colSurfaceHigh
    border.width: 1
    border.color: Qt.rgba(head.sys.colOutline.r, head.sys.colOutline.g,
                          head.sys.colOutline.b, 0.16)

    ColumnLayout {
        id: body
        anchors.centerIn: parent
        width: parent.width - 48
        spacing: 10

        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: 58
            Layout.preferredHeight: 58
            radius: 29
            color: head.sys.colPrimaryContainer

            Text {
                anchors.centerIn: parent
                text: head.glyph
                color: head.sys.colOnPrimaryContainer
                font { family: head.sys.fontFam; pixelSize: 26 }
            }
        }

        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: head.title
            color: head.sys.colFg
            font { family: head.sys.fontDisplay; pixelSize: head.sys.fontSize + 6; weight: Font.DemiBold }
        }

        Text {
            Layout.fillWidth: true
            visible: head.sub.length > 0
            horizontalAlignment: Text.AlignHCenter
            text: head.sub
            color: head.sys.colOnSurfaceVariant
            wrapMode: Text.WordWrap
            font { family: head.sys.fontBody; pixelSize: head.sys.fontSize - 3 }
        }
    }
}
