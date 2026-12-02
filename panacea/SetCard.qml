import QtQuick
import QtQuick.Layouts

// Карточка раздела: тёмная плашка со скруглением, внутри — строки настроек.
// Разделительных линий между строками нет, ритм задаёт только шаг отступов.
Rectangle {
    id: card

    property var sys
    default property alias content: inner.data
    property alias spacing: inner.spacing
    property int pad: 16

    Layout.fillWidth: true
    implicitHeight: inner.implicitHeight + pad * 2
    radius: 24
    color: card.sys.colSurfaceHigh
    border.width: 1
    border.color: Qt.rgba(card.sys.colOutline.r, card.sys.colOutline.g,
                          card.sys.colOutline.b, 0.16)

    ColumnLayout {
        id: inner
        anchors.fill: parent
        anchors.margins: card.pad
        spacing: 14
    }
}
