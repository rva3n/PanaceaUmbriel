import QtQuick
import QtQuick.Layouts

// Заголовок группы внутри карточки: «TYPE», «SHAPE & DEPTH».
// Мелкий, разрежённый, приглушённый — он делит карточку, но не спорит
// со строками настроек.
Text {
    id: cap

    property var sys

    Layout.fillWidth: true
    Layout.topMargin: 4
    color: cap.sys.colOnSurfaceVariant
    font {
        family: cap.sys.fontBody
        pixelSize: cap.sys.fontSize - 5
        letterSpacing: 1.2
        capitalization: Font.AllUppercase
        weight: Font.DemiBold
    }
}
