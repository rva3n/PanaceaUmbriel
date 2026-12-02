pragma ComponentBehavior: Bound

import QtQuick

// Числа — обычным текстом в Google Sans Flex.
//
// Раньше здесь была сетка 5×7 из кружков: облик Nothing. Теперь цифры
// набраны тем же шрифтом, что и подписи рядом, и отличаются от них только
// размером и насыщенностью. Сетка точек ушла — интерфейс стал спокойнее и
// перестал требовать отдельного начертания.
//
// Свойства value/size/color — прежний API: по ним набирают часы, таймеры,
// проценты и громкость в острове и панелях. gapRatio и charGap остались
// пустыми: раньше ими задавали плотность точек, теперь плотность задаёт
// шрифт, но старые вызовы не должны ломаться.
Text {
    id: dt

    property string value: ""

    // Высота цифры в пикселях — то же, чем меряет обычный текст pixelSize.
    property real size: 14

    // Пережитки точечной сетки: ничего не значат, но вызовы с ними живы.
    property real gapRatio: 0.22
    property real charGap: 0

    text: dt.value
    color: "#ffffff"

    font.family: "Google Sans Flex"
    font.pixelSize: dt.size
    font.weight: Font.Medium
    // Табличные цифры: ширина знака не зависит от того, какая это цифра.
    // Иначе часы в острове каждую секунду меняли ширину, а вместе с ними
    // пересчитывался implicitWidth всей капсулы.
    font.features: ({ "tnum": 1 })
    verticalAlignment: Text.AlignVCenter
    wrapMode: Text.NoWrap
}
