pragma ComponentBehavior: Bound

import QtQuick

// Погодный значок — значок шрифта Material Symbols Rounded.
//
// Точки остались у чисел и подписей, а погода взята из шрифта значков: он
// уже установлен в системе, и рисунок в нём ровнее любой самодельной сетки.
// Имя значка ("sunny", "cloud", ...) шрифт заменяет глифом по лигатуре из
// обязательного набора rlig, поэтому отдельная таблица кодов не нужна.
//
// Точечного запасного варианта нет: если шрифта не окажется, на его месте
// будет пустота, а не чужой рисунок. Ставить вместо значка облако из точек
// значило бы держать вторую, заведомо худшую копию ради редкого случая.
Item {
    id: ico

    // Код вида "04d" от OpenWeatherMap: первые две цифры — погода, третья
    // буква — время суток. Ночь отличается только у ясного неба и у
    // небольшой облачности: остальные рисунки в шрифте одни на оба случая.
    property string code: ""
    property real size: 16
    // Оставлен ради прежних вызовов: у шрифтового значка промежутков между
    // точками нет, и значение ни на что не влияет.
    property real gapRatio: 0.22
    property color color: "#ffffff"

    readonly property string glyphName: {
        var s = String(ico.code);
        var k = s.slice(0, 2);
        var isNight = s.length >= 3 && s[2] === "n";
        return k === "01" ? (isNight ? "clear_night" : "sunny")
             : k === "02" ? (isNight ? "partly_cloudy_night" : "partly_cloudy_day")
             : (k === "03" || k === "04") ? "cloud"
             : (k === "09" || k === "10") ? "rainy"
             : k === "11" ? "thunderstorm"
             : k === "13" ? "weather_snowy"
             : k === "50" ? "foggy"
             // Незнакомый код — облако: сервис завёл новый вид погоды, и
             // облако врёт меньше, чем пустое место или солнце.
             : "cloud";
    }

    // Кегль заметно больше высоты: рисунок занимает около двух третей
    // квадрата глифа, и без прибавки значок выглядел бы мельче соседних
    // цифр. Множитель подобран по прежней точечной сетке — она была ровно в
    // высоту size, — поэтому поле внутри глифа его и съедает.
    readonly property real pixelSize: ico.size * 1.3

    implicitWidth: ico.size
    implicitHeight: ico.size

    Text {
        anchors.centerIn: parent
        text: ico.glyphName
        color: ico.color
        font {
            family: "Material Symbols Rounded"
            pixelSize: ico.pixelSize
            weight: Font.Medium
        }
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }
}
