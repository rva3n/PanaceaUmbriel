pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// Строка выбора: подпись слева, справа — сегменты вариантов. Годится для
// коротких списков (2–4 значения); длинные лучше через SetPick.
RowLayout {
    id: sel

    property var sys
    property string label: ""
    // [{ id, text }] — id уходит в настройку, text показывается
    property var options: []
    property string value: ""
    signal picked(string id)

    Layout.fillWidth: true
    spacing: 12

    Text {
        Layout.fillWidth: true
        text: sel.label
        color: sel.sys.colFg
        elide: Text.ElideRight
        font { family: sel.sys.fontBody; pixelSize: sel.sys.fontSize - 1; weight: Font.Medium }
    }

    Rectangle {
        Layout.preferredWidth: segs.implicitWidth + 8
        Layout.preferredHeight: 30
        radius: 15
        color: sel.sys.colSurfaceHighest
        border.width: 1
        border.color: Qt.rgba(sel.sys.colOutline.r, sel.sys.colOutline.g,
                              sel.sys.colOutline.b, 0.3)

        RowLayout {
            id: segs
            anchors.centerIn: parent
            spacing: 2

            Repeater {
                model: sel.options
                Rectangle {
                    id: seg
                    required property var modelData
                    readonly property bool active: sel.value === seg.modelData.id

                    Layout.preferredWidth: segText.implicitWidth + 20
                    Layout.preferredHeight: 24
                    radius: 12
                    color: seg.active
                           ? sel.sys.colPrimaryContainer
                           : (segMa.containsMouse ? sel.sys.colHover : "transparent")
                    Behavior on color { ColorAnimation { duration: sel.sys.animFade } }

                    Text {
                        id: segText
                        anchors.centerIn: parent
                        text: seg.modelData.text
                        color: seg.active ? sel.sys.colOnPrimaryContainer : sel.sys.colOnSurfaceVariant
                        font { family: sel.sys.fontBody; pixelSize: sel.sys.fontSize - 3;
                               weight: seg.active ? Font.Medium : Font.Normal }
                    }

                    MouseArea {
                        id: segMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sel.picked(seg.modelData.id)
                    }
                }
            }
        }
    }
}
