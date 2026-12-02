pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io

// Выбор обоев во весь экран: карусель, где выбранные обои стоят по центру,
// а соседние уходят по бокам вглубь. Раньше это был узкий список под пилюлей
// — картинку в нём было почти не видно, а выбирают обои всё-таки глазами.
//
// Ход каруселью считается в дробных «позициях» (pos): каждая карточка знает
// своё расстояние до центра и по нему сама решает, насколько уменьшиться,
// побледнеть и сдвинуть картинку внутри рамки. Последнее и даёт параллакс:
// рамка едет быстрее, чем её содержимое.
Item {
    id: view
    property var sys

    // дробная позиция карусели; целевая — target, между ними анимация
    property real pos: 0
    property int  target: 0
    Behavior on pos {
        NumberAnimation { duration: 420; easing.type: Easing.OutQuint }
    }
    onTargetChanged: view.pos = view.target

    property string applying: ""
    // Листал ли человек сам. Пока нет — держим фокус на текущих обоях, даже
    // если список успел обновиться: открывая меню, ищут именно то, что стоит.
    property bool userScrolled: false

    // Вкладка: "still" — обычные обои, "live" — видео. Модель, скрипт и
    // подписи меняются вместе с ней, карусель остаётся той же.
    property string mode: "still"
    // Источник: "wallhaven" — случайная подборка из сети, "local" — свои
    // файлы. Wallhaven открывается по умолчанию, локальные остаются вкладкой.
    property string source: "wallhaven"
    readonly property bool remote: view.source === "wallhaven"
    property int whPage: 1
    property bool whLoading: false
    property bool whAppending: false
    property bool whReady: false
    property string whError: ""
    property string whActiveId: ""
    // Онлайн-лента живых обоев: адрес лежит в cfg, а здесь — только
    // состояние разговора со скриптом, чтобы кнопка не запускала второй
    // загрузчик и было что показать под полем.
    property bool   feedBusy: false
    property string feedStatus: ""
    property bool   feedError: false
    // Накопитель колеса: мышь и тачпад сыплют десятками мелких событий, и по
    // одной карточке на каждое лента пролетала мимо. Шагаем, только когда
    // накопилось на щелчок (120 единиц), и не чаще одного шага за паузу.
    property real wheelAcc: 0
    readonly property bool live: view.mode === "live"
    // Открыто ли меню. Отдельным свойством, а не прямо sys.wallsOpen: пока
    // выбранные обои вставляются, меню уже «закрыто» для анимаций, но окно
    // ещё живёт — иначе оно мигало обратно перед исчезновением.
    readonly property bool open: view.sys.wallsOpen && view.applying.length === 0

    readonly property int cardW: Math.round(Math.min(width * 0.44, 760))
    readonly property int cardH: Math.round(cardW * 9 / 16)
    // шаг между карточками: меньше ширины, поэтому соседи заглядывают из-за краёв
    readonly property real step: cardW * 0.62

    ListModel { id: walls }

    focus: true
    Component.onCompleted: {
        reload(); view.target = 0; forceActiveFocus();
        // Прогрев локальных миниатюр нужен только для своей вкладки: на
        // Wallhaven карусель открывается без ffmpeg на три сотни файлов.
        if (!view.remote) warmDelay.restart();
        view.updateActive();
    }

    Keys.onEscapePressed: view.sys.closeWalls()
    Keys.onLeftPressed:   view.move(-1)
    Keys.onRightPressed:  view.move(1)
    Keys.onUpPressed:     view.move(-1)
    Keys.onDownPressed:   view.move(1)
    Keys.onReturnPressed: view.activate()
    Keys.onEnterPressed:  view.activate()
    Keys.onSpacePressed:  view.activate()
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Home) { view.target = 0; event.accepted = true; }
        else if (event.key === Qt.Key_End) {
            view.target = Math.max(0, walls.count - 1); event.accepted = true;
        }
    }

    function move(d) {
        if (walls.count === 0) return;
        view.userScrolled = true;
        var next = view.target + d;
        // За последней карточкой случайной подборки — ещё одна порция:
        // Right на краю подгружает новый батч, а не просто упирается.
        if (view.remote && d > 0 && next >= walls.count) {
            view.nextBatch();
            return;
        }
        view.target = Math.max(0, Math.min(walls.count - 1, next));
    }
    function activate() {
        if (view.target < 0 || view.target >= walls.count) return;
        var w = walls.get(view.target);
        if (w.wActive) { view.sys.closeWalls(); return; }
        if (w.wRemote) { view.applyRemote(w); return; }
        view.apply(w.wPath);
    }

    // Обновление модели на месте: совпавшие строки только правим, лишние
    // убираем с конца. Карточки не пересоздаются, поэтому картинки не мигают
    // и не грузятся заново, а прокрутка не сбрасывается на первые обои.
    function applyRows(rows, act) {
        var first = walls.count === 0;
        for (var i = 0; i < rows.length; i++) {
            if (i < walls.count) walls.set(i, rows[i]);
            else                 walls.append(rows[i]);
        }
        while (walls.count > rows.length) walls.remove(walls.count - 1);
        // Пока не листали — стоим на текущих обоях. Список обновляется и на
        // открытии, и после прогрева миниатюр, и раньше фокус после этого
        // уезжал в непонятное место.
        if (view.target >= walls.count) {
            view.target = Math.max(0, walls.count - 1);
        }
    }

    // Список читает корень (sys.wallList / sys.liveList) — здесь только
    // раскладываем его в модель. Открытие поэтому мгновенное: данные уже есть.
    //
    // Режим можно передать явно. Это важно при переключении вкладки: внутри
    // обработчика onModeChanged привязка live ещё отдаёт ПРЕЖНЕЕ значение, и
    // список брался от старой вкладки — картинки на «живых» и наоборот.
    function reload(liveOverride) {
        var isLive = liveOverride === undefined ? view.live : liveOverride;
        if (view.remote && !isLive) { view.loadWh(true); return; }
        var rows = ((isLive ? view.sys.liveList : view.sys.wallList) || []).slice();
        if (!isLive) rows.sort(function(a, b) {
            function priority(w) { return /^nothing/i.test(w.wName) ? 0 : 1; }
            return priority(a) - priority(b);
        });
        // Единый набор полей для модели: карточки не пересоздаются при
        // переключении источника, поэтому у локальных строк тоже должны быть
        // роли Wallhaven (пустые).
        var out = [];
        for (var k = 0; k < rows.length; k++) {
            var r = rows[k];
            out.push({
                wName: r.wName, wThumb: r.wThumb, wActive: r.wActive,
                wOwn: r.wOwn, wPath: r.wPath,
                wRemote: false, wId: "", wUrl: r.wPath
            });
        }
        var act = -1;
        for (var i = 0; i < out.length; i++) if (out[i].wActive) act = i;
        view.applyRows(out, act);
    }
    Connections {
        target: view.sys
        function onWallListChanged() { if (!view.live && !view.remote) view.reload(); }
        function onLiveListChanged() { if (view.live && !view.remote) view.reload(); }
    }
    onModeChanged: {
        var isLive = view.mode === "live";
        // Wallhaven показывает только картинки: режим видео к нему не
        // относится, а смена вкладки источника уже сама перезагрузит модель.
        if (view.remote) {
            if (isLive) view.mode = "still";
            return;
        }
        view.userScrolled = false;
        view.reload(isLive);
        view.target = 0;
        if (isLive) liveWarmDelay.restart();
        if (isLive && view.sys.cfg.liveFeedAuto
                && String(view.sys.cfg.liveFeedUrl).length)
            feedAutoDelay.restart();
    }
    onSourceChanged: {
        view.userScrolled = false;
        view.target = 0;
        if (view.remote) {
            view.mode = "still";
            view.loadWh(true);
        } else {
            view.reload();
            warmDelay.restart();
        }
    }

    // Прогрев миниатюр для новых обоев — уже после того, как карусель
    // открылась и что-то показала. Когда закончит, перечитываем список: те
    // карточки, что грузились из исходников, переедут на миниатюры.
    Process {
        id: pWarm
        command: ["sh", "-c", view.sys.scriptDir + "/themes.sh warm"]
        // Пока идёт прогрев, подхватываем уже готовые миниатюры: ждать все
        // три сотни ffmpeg до первого обновления — это минуты.
        onRunningChanged: {
            if (running) warmPoll.restart();
            else { warmPoll.stop(); view.sys.refreshWalls(); }
        }
    }
    Timer {
        id: warmPoll
        interval: 2500
        repeat: true
        onTriggered: if (view.sys.wallsOpen) view.sys.refreshWalls();
                     else pWarm.running = false;
    }
    Timer {
        id: warmDelay
        interval: 900
        onTriggered: pWarm.running = true
    }

    // Постеры для видео: кадр из середины каждого. Тоже после открытия —
    // вытаскивать кадры из десятка файлов синхронно значит ждать.
    Process {
        id: pLiveWarm
        command: ["bash", view.sys.liveWallScript, "warm"]
        onRunningChanged: if (!running) view.sys.refreshLiveWalls()
    }
    Timer {
        id: liveWarmDelay
        interval: 700
        onTriggered: pLiveWarm.running = true
    }

    // Онлайн-лента. Скрипт сам читает liveFeedUrl из settings.json, качает
    // видео в папку живых обоев и пишет манифест — оболочке остаётся
    // перечитать список. Поэтому после успеха карусель остаётся на «живых».
    Process {
        id: pFeed
        command: ["bash", view.sys.liveWallScript, "feed"]
        property string outText: ""
        property string errText: ""
        stdout: StdioCollector { onStreamFinished: pFeed.outText = text.trim() }
        stderr: StdioCollector { onStreamFinished: pFeed.errText = text.trim() }
        onRunningChanged: view.feedBusy = running
        onExited: (code, status) => {
            var lines = pFeed.outText.split("\n").filter(function(s) { return s.length > 0; });
            if (code === 0) {
                view.feedError = false;
                view.feedStatus = lines.length ? lines[lines.length - 1]
                                               : view.sys.tr("Лента обновлена");
                view.sys.refreshLiveWalls();
                liveWarmDelay.restart();
            } else {
                var errs = pFeed.errText.split("\n").filter(function(s) { return s.length > 0; });
                view.feedError = true;
                view.feedStatus = errs.length ? errs[0]
                                              : view.sys.tr("Не удалось обновить ленту");
            }
            pFeed.outText = "";
            pFeed.errText = "";
        }
    }
    function updateFeed() {
        if (pFeed.running) return;
        view.feedStatus = view.sys.tr("Загрузка…");
        view.feedError = false;
        pFeed.outText = "";
        pFeed.errText = "";
        pFeed.running = true;
    }
    Timer {
        id: feedAutoDelay
        interval: 400
        onTriggered: if (view.live && view.sys.cfg.liveFeedAuto) view.updateFeed()
    }

    // ------------------------------------------------------------- Wallhaven
    // Список и миниатюры готовит wallhaven.sh: API отдаёт случайную подборку
    // SFW, а картинки скрипт складывает в кеш. Активные обои узнаём по пути в
    // файле состояния — том же, что читает кроссфейд.
    FileView {
        id: whState
        path: Quickshell.env("HOME") + "/.config/panacea/wallpaper"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onTextChanged: view.updateActive()
        onLoaded: view.updateActive()
    }
    function updateActive() {
        var m = /\$wallpaper\s*=\s*(.+)/.exec(whState.text() || "");
        var id = "";
        if (m) {
            var mm = /\/wallhaven\/([^\/]+)\.jpg\s*$/.exec(String(m[1]).trim());
            if (mm) id = mm[1];
        }
        if (id !== view.whActiveId) view.whActiveId = id;
    }
    function markActive() {
        for (var i = 0; i < walls.count; i++) {
            var w = walls.get(i);
            var active = w.wRemote && w.wId === view.whActiveId;
            if (active !== w.wActive) walls.setProperty(i, "wActive", active);
        }
    }
    onWhActiveIdChanged: view.markActive()

    Process {
        id: pWhList
        command: []
        property var batch: []
        stdout: SplitParser {
            onRead: line => {
                var p = line.trim().split("|");
                if (p.length < 4 || p[0].length === 0) return;
                pWhList.batch.push({
                    wName:   "Wallhaven " + p[3],
                    wThumb:  p[1],
                    wActive: p[0] === view.whActiveId,
                    wOwn:    false,
                    wPath:   p[2],
                    wRemote: true,
                    wId:     p[0],
                    wUrl:    p[2]
                });
            }
        }
        onExited: (code, status) => {
            view.whLoading = false;
            // Пока список грузился, могли уйти на локальную вкладку: её
            // строки затирать нельзя.
            if (!view.remote) { pWhList.batch = []; return; }
            var rows = pWhList.batch;
            pWhList.batch = [];
            if (code !== 0 || rows.length === 0) {
                view.whAppending = false;
                view.whError = view.sys.tr("Wallhaven недоступен");
                view.whReady = true;
                if (walls.count === 0) view.applyRows([], -1);
                return;
            }
            view.whError = "";
            view.whReady = true;
            if (view.whAppending && walls.count > 0) {
                // Догрузка в конец: повторы между случайными страницами
                // отбрасываем по id.
                var seen = {};
                for (var i = 0; i < walls.count; i++) seen[walls.get(i).wId] = true;
                for (var j = 0; j < rows.length; j++) {
                    if (seen[rows[j].wId]) continue;
                    walls.append(rows[j]);
                    seen[rows[j].wId] = true;
                }
            } else {
                view.applyRows(rows, -1);
            }
            view.whAppending = false;
            view.target = Math.max(0, Math.min(walls.count - 1, view.target));
        }
    }
    function loadWh(reset) {
        if (reset) {
            view.whPage = 1;
            view.whAppending = false;
            view.whReady = false;
            view.whError = "";
        }
        view.whLoading = true;
        // Уже идёт загрузка — её результат и покажем; перезапуск только
        // плодил бы гонку двух ответов API.
        if (pWhList.running) return;
        pWhList.batch = [];
        pWhList.command = ["bash", view.sys.scriptDir + "/wallhaven.sh",
                           "list", String(view.whPage)];
        pWhList.running = true;
    }
    // Правый край списка: ещё одна случайная страница в конец карусели.
    function nextBatch() {
        if (!view.remote || view.whLoading) return;
        view.whAppending = true;
        view.whPage += 1;
        view.loadWh(false);
    }

    // Полный файл скачивается отдельно от списка: только для выбранных
    // обоев. После загрузки путь уходит в тот же themes.sh set, что и у
    // локальных, — вместе с awww и matugen.
    Process {
        id: pGet
        command: []
        property string localPath: ""
        stdout: SplitParser {
            onRead: line => {
                var s = line.trim();
                if (s.length) pGet.localPath = s;
            }
        }
        onExited: (code, status) => {
            var path = pGet.localPath;
            pGet.localPath = "";
            if (code === 0 && path.length) {
                view.runSet(path);
            } else {
                // Старые обои остаются на месте: скачивание не удалось.
                view.sys.endThemeFade();
                view.sys.wallsApplying = false;
                view.applying = "";
                view.sys.sayToast(view.sys.tr("Обои"),
                                  view.sys.tr("Не удалось скачать обои"));
            }
        }
    }
    function applyRemote(w) {
        if (view.applying.length) return;
        view.applying = w.wId;
        view.sys.wallsApplying = true;
        view.sys.startThemeFade();
        view.sys.closeWalls();
        pGet.localPath = "";
        pGet.command = ["bash", view.sys.scriptDir + "/wallhaven.sh",
                        "get", w.wId, w.wUrl];
        pGet.running = true;
    }

    Process {
        id: pSet
        // Обои уже на месте: гасим кроссфейд. «applying» держим до конца —
        // пока скрипт работает, карусель заново не открыть.
        onRunningChanged: {
            if (running) return;
            view.sys.endThemeFade();
            view.sys.wallsApplying = false;
            view.applying = "";
            view.updateActive();
        }
    }
    Timer {
        id: applyDelay
        // Старый снимок должен успеть показаться до подмены обоев: если
        // скрипт перепишет фон в том же кадре, новый мелькнёт раньше него.
        interval: 40
        onTriggered: pSet.running = true
    }
    // Анимация закрытия и затемнение убраны: на смене обоев они выглядели
    // рвано, лучше закрывать карусель сразу. Старый closeAfter/resetAfterClose
    // только держал тёмную накладку поверх смены.
    // На каждое открытие встаём на текущие обои: возвращаться к тому месту,
    // где листали в прошлый раз, незачем — глазами ищут «а что стоит сейчас».
    Connections {
        target: view.sys
        function onWallsOpenChanged() {
            if (view.sys.wallsOpen) {
                view.userScrolled = false; view.target = 0;
                // Каждое открытие — свежая случайная подборка.
                if (view.remote) view.loadWh(true);
            }
        }
    }
    function jumpToActive() {
        for (var i = 0; i < walls.count; i++) {
            if (walls.get(i).wActive) { view.target = i; view.pos = i; return; }
        }
    }

    // Применяем по полному пути, а не по имени: в подкаталогах обоев имена
    // повторяются, и по имени можно было поставить не ту картинку.
    function apply(path) {
        view.applying = path;
        view.sys.wallsApplying = true;
        // снимок нынешних обоев ДО скрипта: после него на диске уже новый путь
        view.sys.startThemeFade();
        // Карусель убираем сразу: затемнение не должно висеть поверх смены.
        view.sys.closeWalls();
        view.runSet(path);
    }
    function runSet(path) {
        pSet.command = view.live
            ? ["bash", view.sys.liveWallScript, "set", path]
            : ["sh", "-c", view.sys.scriptDir + "/themes.sh set \"$1\"", "_", path];
        applyDelay.restart();
    }

    // имя в читаемом виде: dark_mountains -> Dark mountains
    function pretty(n) {
        var s = String(n).replace(/_/g, " ");
        return s.charAt(0).toUpperCase() + s.slice(1);
    }

    // Превращение острова в меню: подложка начинает ровно там, где висит
    // пилюля (она на это время спрятана), и растягивается до кромок. Поэтому
    // меню читается как развернувшийся остров, а не как отдельное окно.
    Rectangle {
        id: morph
        color: "#111112"
        z: -1
        x:      view.open ? 0 : view.sys.pillRectX
        y:      view.open ? 0 : view.sys.pillRectY
        width:  view.open ? view.width  : Math.max(8, view.sys.pillRectW)
        height: view.open ? view.height : Math.max(8, view.sys.pillRectH)
        radius: view.open ? 0 : Math.min(width, height) / 2
        opacity: view.open ? 0.97 : 0.96
        visible: view.sys.wallsOpen

        Behavior on x      { NumberAnimation { duration: view.sys.animMs; easing.type: Easing.OutQuint } }
        Behavior on y      { NumberAnimation { duration: view.sys.animMs; easing.type: Easing.OutQuint } }
        Behavior on width  { NumberAnimation { duration: view.sys.animMs; easing.type: Easing.OutQuint } }
        Behavior on height { NumberAnimation { duration: view.sys.animMs; easing.type: Easing.OutQuint } }
        Behavior on radius { NumberAnimation { duration: view.sys.animMs; easing.type: Easing.OutQuint } }
        Behavior on opacity { NumberAnimation { duration: view.sys.animMs } }
    }

    Grid {
        anchors.right: parent.right
        anchors.rightMargin: Math.round(view.width * 0.07)
        anchors.top: parent.top
        anchors.topMargin: Math.round(view.height * 0.075)
        columns: 12; spacing: 5
        opacity: view.open ? 0.38 : 0
        Repeater {
            model: 36
            Rectangle {
                required property int index
                width: 3; height: 3; radius: 1.5
                color: index === 35 ? (view.sys ? view.sys.colOn : "#d0bcff") : "#77777a"
            }
        }
    }

    // клик по пустому месту закрывает — как у обзора столов
    MouseArea {
        anchors.fill: parent
        onClicked: view.sys.closeWalls()
        onWheel: wheel => {
            var d = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : -wheel.angleDelta.x;
            if (d === 0) return;
            // при смене направления копить заново, иначе прежний остаток
            // сначала уводит ленту в прежнюю сторону
            if ((d > 0) !== (view.wheelAcc > 0)) view.wheelAcc = 0;
            // ограничиваем запас: резкий рывок не должен ставить в очередь
            // десяток шагов, которые потом доигрываются сами
            view.wheelAcc = Math.max(-240, Math.min(240, view.wheelAcc + d));
            if (wheelCool.running || Math.abs(view.wheelAcc) < 120) return;
            view.wheelAcc += view.wheelAcc > 0 ? -120 : 120;
            view.move(view.wheelAcc > 0 ? -1 : (view.wheelAcc < 0 ? 1 : (d > 0 ? -1 : 1)));
            wheelCool.restart();
        }
    }

    // пауза между шагами: карточка успевает доехать до центра
    Timer { id: wheelCool; interval: 130 }

    // ------------------------------------------------------------- заголовок
    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Math.round(view.height * 0.075)
        spacing: 5
        opacity: view.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: view.sys.animMs } }

        Text {
            Layout.alignment: Qt.AlignHCenter
            text: view.live ? view.sys.tr("Живые обои") : view.sys.tr("Обои")
            color: "#f2f2f2"
            font {
                family: view.sys.fontFam
                pixelSize: view.sys.fontSize + 12; bold: true
            }
        }
        // Источник: случайная подборка Wallhaven или свои файлы. Главный
        // переключатель, поэтому стоит первым; «картинки/видео» ниже
        // остаются только для локальных обоев.
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 12
            spacing: 8

            Repeater {
                model: [
                    { s: "wallhaven", t: "Wallhaven" },
                    { s: "local",     t: view.sys.tr("Локальные") }
                ]
                Rectangle {
                    id: srcBtn
                    required property var modelData
                    readonly property bool picked: view.source === srcBtn.modelData.s

                    Layout.preferredWidth: srcTxt.implicitWidth + 30
                    Layout.preferredHeight: 34
                    radius: 17
                    color: srcBtn.picked ? "#e8e8e8" : (srcMa.containsMouse ? "#353538" : "#222224")
                    border.color: srcBtn.picked ? "#e8e8e8" : "#39393c"
                    border.width: 1
                    Behavior on color { ColorAnimation { duration: 160 } }
                    Behavior on border.color { ColorAnimation { duration: 160 } }

                    Text {
                        id: srcTxt
                        anchors.centerIn: parent
                        text: srcBtn.modelData.t
                        color: srcBtn.picked ? "#171719" : "#b8b8bb"
                        font {
                            family: view.sys.fontFam
                            pixelSize: view.sys.fontSize - 3
                            bold: srcBtn.picked
                        }
                        Behavior on color { ColorAnimation { duration: 160 } }
                    }
                    MouseArea {
                        id: srcMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: view.source = srcBtn.modelData.s
                    }
                }
            }
        }

        // Вкладки: картинки и видео. Карусель у них одна и та же — меняется
        // только источник строк и скрипт, который ставит фон.
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 8
            spacing: 8
            visible: !view.remote

            Repeater {
                model: [
                    { m: "still", t: view.sys.tr("Обои") },
                    { m: "live",  t: view.sys.tr("Живые обои") }
                ]
                Rectangle {
                    id: tabBtn
                    required property var modelData
                    readonly property bool picked: view.mode === tabBtn.modelData.m

                    Layout.preferredWidth: tabTxt.implicitWidth + 34
                    Layout.preferredHeight: 38
                    radius: 12
                    color: tabBtn.picked ? "#e8e8e8" : (tabMa.containsMouse ? "#353538" : "#222224")
                    border.color: tabBtn.picked ? "#e8e8e8" : "#39393c"
                    border.width: 1
                    Behavior on color { ColorAnimation { duration: 160 } }
                    Behavior on border.color { ColorAnimation { duration: 160 } }

                    Text {
                        id: tabTxt
                        anchors.centerIn: parent
                        text: tabBtn.modelData.t
                        color: tabBtn.picked ? "#171719" : "#b8b8bb"
                        font {
                            family: view.sys.fontFam
                            pixelSize: view.sys.fontSize - 2
                            bold: tabBtn.picked
                        }
                        Behavior on color { ColorAnimation { duration: 160 } }
                    }
                    MouseArea {
                        id: tabMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: view.mode = tabBtn.modelData.m
                    }
                }
            }
        }

        Text {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 6
            text: walls.count
                  ? (view.target + 1) + " / " + walls.count
                  : view.remote
                    ? view.whError.length
                      ? view.whError
                      : view.whReady ? view.sys.tr("Ничего не найдено")
                                     : view.sys.tr("Читаю…")
                    : (view.live ? view.sys.liveListReady : view.sys.wallListReady)
                      ? (view.live ? view.sys.tr("Папка живых обоев пуста")
                                   : view.sys.tr("Обоев не найдено"))
                      : view.sys.tr("Читаю…")
            color: view.sys.colMuted
            font { family: view.sys.fontFam; pixelSize: view.sys.fontSize - 2 }
        }
    }

    // -------------------------------------------------------------- карусель
    Item {
        id: reel
        anchors.fill: parent
        // Появляется вслед за подложкой, а при применении тает — на экране
        // остаётся только карточка, разворачивающаяся во весь экран.
        opacity: view.open ? 1 : 0
        scale: view.open ? 1 : 0.94
        Behavior on opacity { NumberAnimation { duration: view.sys.animMs } }
        Behavior on scale {
            NumberAnimation { duration: view.sys.animMs; easing.type: Easing.OutQuint }
        }

        Repeater {
            model: walls

            Item {
                id: card
                required property int    index
                required property string wName
                required property string wThumb
                required property bool   wActive
                required property bool   wOwn
                required property string wPath

                // расстояние до центра в карточках: дробное, пока идёт ход
                readonly property real d: card.index - view.pos
                readonly property real ad: Math.abs(card.d)
                readonly property bool centered: card.ad < 0.5

                width: view.cardW
                height: view.cardH
                x: reel.width / 2 - width / 2 + card.d * view.step
                y: reel.height / 2 - height / 2 + 22
                // дальние карточки мельче и бледнее — получается глубина
                scale: Math.max(0.5, 1 - card.ad * 0.16)
                opacity: Math.max(0, 1 - card.ad * 0.34)
                visible: card.ad < 4.2
                z: Math.round(100 - card.ad * 10)

                // clip у прямоугольника режет по его РАМКЕ, а не по радиусу:
                // из скруглённой карточки торчали острые углы обоев. Поэтому
                // содержимое рисуется в невидимый слой и накрывается маской
                // со скруглением, а рамка ложится сверху.
                Item {
                    id: frame
                    anchors.fill: parent
                    readonly property int r: 16
                    z: 1

                    Item {
                        id: shot
                        anchors.fill: parent
                        visible: false
                        layer.enabled: true

                        Rectangle { anchors.fill: parent; color: "#000000" }

                    // Параллакс: картинка шире рамки и едет в обратную сторону.
                    // Рамка ушла на step, картинка — только на часть его, и
                    // содержимое будто отстаёт от движения.
                    Image {
                        id: img
                        width: frame.width * 1.28
                        height: frame.height
                        x: -(frame.width * 0.14) + card.d * (view.step * 0.22)
                        // Грузим только то, что видно рядом с центром: иначе Qt
                        // берётся декодировать все три сотни разом, и открытие
                        // тянется секунды.
                        source: (card.ad < 5 && card.wThumb.indexOf("/") === 0)
                                ? "file://" + card.wThumb : ""
                        fillMode: Image.PreserveAspectCrop
                        // Пока миниатюры нет, сюда приходит исходник на 4K и
                        // больше. Без sourceSize Qt держал бы в памяти сотни
                        // полноразмерных кадров — по одному на карточку.
                        sourceSize.width: Math.round(view.cardW * 1.4)
                        asynchronous: true
                        cache: true
                        smooth: true
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity {
                            NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
                        }
                    }

                    // пока картинка грузится — мягкая пульсация вместо пустоты
                    Rectangle {
                        id: pulse
                        anchors.fill: parent
                        visible: img.status === Image.Loading
                        color: Qt.rgba(1, 1, 1, 0.06)
                        // именно по id: внутри анимации parent — null
                        SequentialAnimation on opacity {
                            running: pulse.visible
                            loops: Animation.Infinite
                            NumberAnimation { to: 0.35; duration: 620 }
                            NumberAnimation { to: 1.0;  duration: 620 }
                        }
                    }

                    // затемнение у боковых: центр должен читаться главным
                    Rectangle {
                        anchors.fill: parent
                        color: "#000000"
                        opacity: Math.min(0.55, card.ad * 0.3)
                    }
                    }

                    // маска: белое там, где картинку видно
                    Item {
                        id: cardMask
                        anchors.fill: parent
                        visible: false
                        layer.enabled: true
                        Rectangle {
                            anchors.fill: parent
                            radius: frame.r
                            color: "#ffffff"
                        }
                    }

                    MultiEffect {
                        anchors.fill: parent
                        source: shot
                        maskEnabled: true
                        maskSource: cardMask
                    }

                    // рамка поверх маски: под ней она обрезалась бы вместе с
                    // картинкой и выглядела тоньше на скруглениях
                    Rectangle {
                        anchors.fill: parent
                        radius: frame.r
                        color: "transparent"
                        border.color: card.wActive ? (view.sys ? view.sys.colOn : "#d0bcff")
                                    : card.centered ? Qt.rgba(1, 1, 1, 0.55)
                                                    : Qt.rgba(1, 1, 1, 0.10)
                        border.width: card.centered || card.wActive ? 2 : 1
                        Behavior on border.color { ColorAnimation { duration: 200 } }
                    }

                    // подпись — только у центральной, чтобы не рябило.
                    // Живёт вне маски: внутри неё кнопки не получали бы клики.
                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 62
                        radius: frame.r
                        opacity: card.centered ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 200 } }
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0) }
                            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.72) }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 18
                            anchors.rightMargin: 14
                            anchors.bottomMargin: 4
                            spacing: 10

                            Text {
                                Layout.fillWidth: true
                                text: view.pretty(card.wName)
                                color: view.sys.colFg
                                elide: Text.ElideRight
                                font {
                                    family: view.sys.fontFam
                                    pixelSize: view.sys.fontSize + 1; bold: true
                                }
                            }

                            // отметка «стоят сейчас»
                            Rectangle {
                                Layout.preferredWidth: 26
                                Layout.preferredHeight: 26
                                radius: 13
                                visible: card.wActive && view.applying.length === 0
                                color: view.sys ? view.sys.colOn : "#d0bcff"
                                Text {
                                    anchors.centerIn: parent
                                    text: String.fromCodePoint(0xF012C)
                                    color: "#ffffff"
                                    font { family: view.sys.fontFam; pixelSize: 13 }
                                }
                            }

                            // корзина — только у своих обоев
                            Rectangle {
                                Layout.preferredWidth: 26
                                Layout.preferredHeight: 26
                                radius: 13
                                visible: card.wOwn && !card.wActive
                                color: delMa.containsMouse ? view.sys.colCrit
                                                           : Qt.rgba(1, 1, 1, 0.12)
                                Behavior on color { ColorAnimation { duration: 140 } }
                                Text {
                                    anchors.centerIn: parent
                                    text: String.fromCodePoint(0xF01B4)
                                    color: delMa.containsMouse ? "#ffffff" : view.sys.colMuted
                                    font { family: view.sys.fontFam; pixelSize: 13 }
                                }
                                MouseArea {
                                    id: delMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: view.removeWall(card.wName)
                                }
                            }
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    // боковую сначала ставим в центр, и только потом применяем
                    onClicked: {
                        if (card.centered) view.activate();
                        else { view.userScrolled = true; view.target = card.index; }
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------ лента
    // Поле адреса и кнопка обновления — только на вкладке «Живые обои».
    // Сам список остаётся каруселью: после загрузки скрипт кладёт видео в
    // ту же папку, и sys.refreshLiveWalls() достраивает карточки.
    ColumnLayout {
        id: feedPanel
        visible: view.live
        opacity: view.open ? 1 : 0
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Math.round(view.height * 0.08) + 50
        spacing: 6
        Behavior on opacity { NumberAnimation { duration: view.sys.animMs } }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 8

            Rectangle {
                id: feedBox
                Layout.preferredWidth: Math.round(Math.min(520, view.width * 0.42))
                Layout.preferredHeight: 36
                radius: 12
                color: Qt.rgba(1, 1, 1, 0.06)
                border.width: 1
                border.color: feedInput.activeFocus ? view.sys.colOn : view.sys.colLine
                Behavior on border.color { ColorAnimation { duration: 160 } }

                TextInput {
                    id: feedInput
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: Text.AlignVCenter
                    clip: true
                    selectByMouse: true
                    selectionColor: view.sys.colPrimary
                    selectedTextColor: view.sys.colOnPrimary
                    color: view.sys.colFg
                    text: view.sys.cfg.liveFeedUrl
                    font { family: view.sys.fontBody; pixelSize: view.sys.fontSize - 2 }
                    onEditingFinished: {
                        view.sys.cfg.liveFeedUrl = feedInput.text.trim();
                        view.sys.saveCfg();
                    }
                    // Enter в поле — то же, что кнопка: адрес уже сохранён.
                    onAccepted: {
                        view.sys.cfg.liveFeedUrl = feedInput.text.trim();
                        view.sys.saveCfg();
                        view.updateFeed();
                    }

                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: feedInput.text.length === 0
                        text: view.sys.tr("Адрес JSON-ленты с видео")
                        color: view.sys.colMuted
                        elide: Text.ElideRight
                        font: feedInput.font
                    }
                }
            }

            Rectangle {
                id: feedBtn
                Layout.preferredWidth: Math.max(112, feedBtnTxt.implicitWidth + 26)
                Layout.preferredHeight: 36
                radius: 12
                enabled: !view.feedBusy
                opacity: enabled ? 1 : 0.55
                color: feedBtnMa.containsMouse && enabled
                       ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.06)
                border.width: 1
                border.color: feedBtnMa.containsMouse && enabled
                              ? view.sys.colOn : view.sys.colLine
                Behavior on color { ColorAnimation { duration: 160 } }
                Behavior on border.color { ColorAnimation { duration: 160 } }
                Behavior on opacity { NumberAnimation { duration: view.sys.animFade } }

                Text {
                    id: feedBtnTxt
                    anchors.centerIn: parent
                    text: view.feedBusy ? view.sys.tr("Обновляю…")
                                        : view.sys.tr("Обновить")
                    color: view.sys.colFg
                    font { family: view.sys.fontBody; pixelSize: view.sys.fontSize - 3 }
                }
                MouseArea {
                    id: feedBtnMa
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: feedBtn.enabled
                    cursorShape: Qt.PointingHandCursor
                    onClicked: view.updateFeed()
                }
            }
        }

        Text {
            Layout.alignment: Qt.AlignHCenter
            Layout.maximumWidth: feedBox.width + 120
            visible: text.length > 0
            text: view.feedStatus
            color: view.feedError ? view.sys.colCrit : view.sys.colMuted
            elide: Text.ElideRight
            font { family: view.sys.fontBody; pixelSize: view.sys.fontSize - 3 }
        }
    }

    // --------------------------------------------------------------- подсказки
    RowLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Math.round(view.height * 0.08)
        spacing: 22
        opacity: view.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: view.sys.animMs } }

        Repeater {
            model: [
                { k: "← →",   t: view.sys.tr("выбрать") },
                { k: "Enter", t: view.sys.tr("поставить") },
                { k: "Esc",   t: view.sys.tr("закрыть") }
            ]
            RowLayout {
                id: rowlayout
                required property var modelData
                spacing: 7
                Rectangle {
                    Layout.preferredWidth: hintKey.implicitWidth + 16
                    Layout.preferredHeight: 26
                    radius: 8
                    color: Qt.rgba(1, 1, 1, 0.10)
                    Text {
                        id: hintKey
                        anchors.centerIn: parent
                        text: rowlayout.modelData.k
                        color: view.sys.colFg
                        font { family: view.sys.fontFam; pixelSize: view.sys.fontSize - 3 }
                    }
                }
                Text {
                    text: rowlayout.modelData.t
                    color: view.sys.colMuted
                    font { family: view.sys.fontFam; pixelSize: view.sys.fontSize - 3 }
                }
            }
        }

        // Папка живых обоев: складывать видео надо именно туда, поэтому её
        // открывает проводник — искать путь руками не нужно.
        Rectangle {
            visible: view.live
            // Ширина по содержимому, но не уже прежней: она была подобрана на
            // глаз под русскую надпись, и на другом языке текст вылезал за
            // края плашки.
            Layout.preferredWidth: Math.max(196, liveRow.implicitWidth + 24)
            Layout.preferredHeight: 38
            radius: 13
            color: folderMa.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.06)
            border.color: folderMa.containsMouse ? view.sys.colOn : view.sys.colLine
            border.width: 1
            Behavior on color { ColorAnimation { duration: 160 } }
            Behavior on border.color { ColorAnimation { duration: 160 } }

            RowLayout {
                id: liveRow
                anchors.centerIn: parent
                spacing: 8
                Text {
                    text: String.fromCodePoint(0xF024B)
                    color: folderMa.containsMouse ? view.sys.colOn : view.sys.colMuted
                    font { family: view.sys.fontFam; pixelSize: 16 }
                }
                Text {
                    text: view.sys.tr("Папка живых обоев")
                    color: folderMa.containsMouse ? view.sys.colFg : view.sys.colMuted
                    font { family: view.sys.fontFam; pixelSize: view.sys.fontSize - 3 }
                }
            }
            MouseArea {
                id: folderMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: view.sys.openLiveFolder()
            }
        }

        // свои обои — через проводник, как и раньше
        Rectangle {
            visible: !view.live
            // Ширина по содержимому, но не уже прежней: она была подобрана на
            // глаз под русскую надпись, и на другом языке текст вылезал за
            // края плашки.
            Layout.preferredWidth: Math.max(156, ownRow.implicitWidth + 24)
            Layout.preferredHeight: 38
            radius: 13
            color: addMa.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.06)
            border.color: addMa.containsMouse ? view.sys.colOn : view.sys.colLine
            border.width: 1
            Behavior on color { ColorAnimation { duration: 160 } }
            Behavior on border.color { ColorAnimation { duration: 160 } }

            RowLayout {
                id: ownRow
                anchors.centerIn: parent
                spacing: 8
                Text {
                    text: String.fromCodePoint(0xF0415)
                    color: addMa.containsMouse ? view.sys.colOn : view.sys.colMuted
                    font { family: view.sys.fontFam; pixelSize: 16 }
                }
                Text {
                    text: view.sys.tr("Свои обои")
                    color: addMa.containsMouse ? view.sys.colFg : view.sys.colMuted
                    font { family: view.sys.fontFam; pixelSize: view.sys.fontSize - 3 }
                }
            }
            MouseArea {
                id: addMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: view.sys.startWallpaperPick()
            }
        }
    }

    // ------------------------------------------------------ удаление своих
    Process { id: pDel }
    function removeWall(name) {
        pDel.command = ["sh", "-c",
            view.sys.scriptDir + "/themes.sh del \"$1\"", "_", name];
        pDel.running = true;
        delTimer.restart();
    }
    Timer {
        id: delTimer
        interval: 250
        onTriggered: view.sys.refreshWalls()
    }

    // Свои обои приходят из проводника уже путём — имя спрашивать незачем,
    // оно берётся из имени файла.
    Process {
        id: pAdd
        onRunningChanged: if (!running) {
            view.sys.wallpaperPick = "";
            view.sys.refreshWalls();
            // themes.sh add тоже прогоняет adaptive-colors.py — обновляем
            // цвета острова сразу, не перезапуская его.
            view.sys.reloadAdaptivePal();
        }
    }
    onVisibleChanged: if (visible) view.takePick()
    function takePick() {
        if (view.sys.wallpaperPick.length === 0) return;
        pAdd.command = ["sh", "-c",
            view.sys.scriptDir + "/themes.sh add \"$1\"", "_", view.sys.wallpaperPick];
        pAdd.running = true;
    }
    Connections {
        target: view.sys
        function onWallpaperPickChanged() { view.takePick(); }
    }
}
