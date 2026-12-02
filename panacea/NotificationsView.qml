pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

// Все уведомления, что приходили, одним списком, и режим «не беспокоить».
Item {
    id: view
    property var sys

    implicitHeight: col.implicitHeight

    focus: true
    Component.onCompleted: forceActiveFocus()
    // Esc возвращает к плиткам, а не закрывает пилюлю целиком: страницу
    // открыли из quick settings, туда же логично и вернуться.
    function goBack() { view.sys.page = "main"; return true; }
    Keys.onEscapePressed: view.goBack()

    ColumnLayout {
        id: col
        width: parent.width
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Text {
                Layout.fillWidth: true
                text: view.sys.tr("Уведомления")
                color: view.sys.colFg
                font { family: view.sys.fontDisplay; pixelSize: view.sys.fontSize + 2; bold: true }
            }

            // не беспокоить
            Rectangle {
                // Ширина по содержимому, но не уже прежней: она была подобрана на
                // глаз под русскую надпись, и на другом языке текст вылезал за
                // края плашки.
                Layout.preferredWidth: Math.max(132, dndRow.implicitWidth + 24)
                Layout.preferredHeight: 30
                radius: height / 2
                color: view.sys.dnd
                       ? view.sys.colPrimaryContainer
                       : (dndMa.containsMouse ? view.sys.colSurfaceHighest : view.sys.colSurfaceHigh)
                border.color: view.sys.dnd ? view.sys.colPrimary : view.sys.colOutlineVariant
                border.width: 1
                Behavior on color { ColorAnimation { duration: 160 } }
                Behavior on border.color { ColorAnimation { duration: 160 } }

                RowLayout {
                    id: dndRow
                    anchors.centerIn: parent
                    spacing: 7
                    Text {
                        text: String.fromCodePoint(view.sys.dnd ? 0xF009B : 0xF009A)
                        color: view.sys.dnd ? view.sys.colOnPrimaryContainer
                                            : view.sys.colOnSurfaceVariant
                        font { family: view.sys.fontFam; pixelSize: view.sys.iconSize - 4 }
                    }
                    Text {
                        text: view.sys.tr("Не беспокоить")
                        color: view.sys.dnd ? view.sys.colOnPrimaryContainer
                                            : view.sys.colOnSurfaceVariant
                        font { family: view.sys.fontBody; pixelSize: view.sys.fontSize - 4 }
                    }
                }
                MouseArea {
                    id: dndMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: view.sys.toggleDnd()
                }
            }

            // очистить историю
            Rectangle {
                Layout.preferredWidth: 90
                Layout.preferredHeight: 30
                radius: height / 2
                visible: view.sys.notifications.count > 0
                color: clearMa.containsMouse ? view.sys.colSurfaceHighest : view.sys.colSurfaceHigh
                Behavior on color { ColorAnimation { duration: 150 } }
                Text {
                    anchors.centerIn: parent
                    text: view.sys.tr("Очистить")
                    color: view.sys.colOnSurfaceVariant
                    font { family: view.sys.fontBody; pixelSize: view.sys.fontSize - 4 }
                }
                MouseArea {
                    id: clearMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: view.sys.clearNotifications()
                }
            }
        }

        // Один список на всё. Раньше страница делилась на «Активные» и
        // «Историю»: одно и то же уведомление показывалось дважды, а разница
        // между разделами человеку ничего не давала — карточка остаётся
        // видимой, пока её не убрали, и это всё, что нужно знать.
        ListView {
            id: list
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(contentHeight, 420)
            clip: true
            spacing: 6
            model: view.sys.notifications
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: 3000

            ScrollBar.vertical: ScrollBar {
                policy: ScrollBar.AsNeeded
                contentItem: Rectangle {
                    radius: 2
                    color: Qt.rgba(view.sys.colOutlineVariant.r, view.sys.colOutlineVariant.g,
                                   view.sys.colOutlineVariant.b, 0.5)
                }
            }

            delegate: Rectangle {
                id: row
                required property int index
                required property int nId
                required property string nSummary
                required property string nBody
                required property string nApp
                required property string nImage
                required property bool   nUrgent
                required property string nTime

                width: list.width
                height: inner.implicitHeight + 20
                radius: 24
                color: rowMa.containsMouse ? view.sys.colSurfaceHighest : view.sys.colSurfaceHigh
                border.color: row.nUrgent
                              ? Qt.rgba(view.sys.colCrit.r, view.sys.colCrit.g,
                                        view.sys.colCrit.b, 0.55)
                              : Qt.rgba(view.sys.colOutlineVariant.r, view.sys.colOutlineVariant.g,
                                        view.sys.colOutlineVariant.b, 0.5)
                border.width: 1
                Behavior on color { ColorAnimation { duration: 140 } }

                RowLayout {
                    id: inner
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 11

                    Rectangle {
                        Layout.preferredWidth: 30
                        Layout.preferredHeight: 30
                        Layout.alignment: Qt.AlignTop
                        radius: width / 2
                        color: row.nUrgent
                               ? Qt.rgba(view.sys.colCrit.r, view.sys.colCrit.g,
                                         view.sys.colCrit.b, 0.18)
                               : view.sys.colSecondaryContainer
                        Image {
                            id: rowIcon
                            anchors.fill: parent
                            anchors.margins: 5
                            source: row.nImage
                            // не Ready — значит не открылась: пусть лучше будет
                            // свой значок, чем клетчатый прямоугольник Qt
                            visible: source !== "" && status === Image.Ready
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                        }
                        Text {
                            anchors.centerIn: parent
                            visible: !rowIcon.visible
                            text: String.fromCodePoint(row.nUrgent ? 0xF0026 : 0xF009A)
                            color: row.nUrgent ? view.sys.colCrit : view.sys.colOnSecondaryContainer
                            font { family: view.sys.fontFam; pixelSize: view.sys.iconSize - 4 }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                Layout.fillWidth: true
                                text: row.nSummary
                                color: view.sys.colFg
                                elide: Text.ElideRight
                                font { family: view.sys.fontBody; pixelSize: view.sys.fontSize - 2; bold: true }
                            }
                            Text {
                                text: row.nApp + "  " + row.nTime
                                color: Qt.rgba(view.sys.colOnSurfaceVariant.r,
                                               view.sys.colOnSurfaceVariant.g,
                                               view.sys.colOnSurfaceVariant.b, 0.75)
                                font { family: view.sys.fontBody; pixelSize: view.sys.fontSize - 5 }
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: row.nBody.length > 0
                            text: row.nBody
                            color: view.sys.colOnSurfaceVariant
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            // тело уведомления может содержать разметку —
                            // см. bodyMarkupSupported в shell.qml
                            textFormat: Text.StyledText
                            font { family: view.sys.fontBody; pixelSize: view.sys.fontSize - 4 }
                        }
                    }

                    Text {
                        Layout.alignment: Qt.AlignTop
                        text: "×"
                        color: delMa.containsMouse ? view.sys.colCrit : view.sys.colOnSurfaceVariant
                        font { family: view.sys.fontFam; pixelSize: view.sys.fontSize }
                        Behavior on color { ColorAnimation { duration: 150 } }
                        MouseArea {
                            id: delMa
                            anchors.fill: parent
                            anchors.margins: -6
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: view.sys.forgetNotification(row.index)
                        }
                    }
                }

                MouseArea {
                    id: rowMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    // Клик открывает повод уведомления: приложение само
                    // разворачивает нужный чат, а Hyprland перелистывает на
                    // тот стол, где это приложение живёт.
                    onClicked: view.sys.activateNotification(row.nId)
                }
            }
        }

        Text {
            Layout.fillWidth: true
            visible: view.sys.notifications.count === 0
            text: view.sys.dnd ? view.sys.tr("Режим «не беспокоить» включён")
                               : view.sys.tr("Пока ничего нет")
            color: view.sys.colOnSurfaceVariant
            horizontalAlignment: Text.AlignHCenter
            font { family: view.sys.fontBody; pixelSize: view.sys.fontSize - 2 }
        }
    }
}
