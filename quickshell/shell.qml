//@ pragma UseQApplication
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.SystemTray
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Services.Mpris
import Quickshell.Services.Notifications
import QtQuick

// "Adalar" tasarimi: ekran kenarindan ayrik, yuvarlak kose uc ayri blok.
// Hicbir polling / alt surec yok; her sey olay tabanli, animasyonlar sadece degisimde calisir.
Scope {
    id: root

    // ================= AYARLAR =================
    property string barMode: "normal"      // normal | command
    property string panel: ""              // "" | calendar | volume | media | power | display | quick | wallpaper | launcher
    property string quickTab: "clip"      // "clip" | "notif"
    property string pendingPower: ""
    property bool isDark: true
    property bool caffeine: false          // acik: ekran kilitlenmez, bilgisayar uyumaz
    property bool dnd: false               // acik: yeni bildirim kutusu cikmaz (liste dolmaya devam eder)
    property bool redshift: false          // acik: gece isigi (hyprsunset) aktif
    property bool barVisible: true
    property bool trackFlash: false
    property bool batHovered: false
    property string batWatt: ""

    // Tema degisince duvar kagidini ortadan animasyonla degistir
    property string darkWallpaper:  Quickshell.env("HOME") + "/wallpapers/dark.png"
    property string lightWallpaper: Quickshell.env("HOME") + "/wallpapers/light.png"

    onIsDarkChanged: {
        var wp = isDark ? darkWallpaper : lightWallpaper
        root.currentWallpaper = root.normalizeWallPath(wp)
        Quickshell.execDetached([
            "awww", "img", wp,
            "--transition-type", "grow",
            "--transition-pos", "0.5,0.5",
            "--transition-duration", "0.7",
            "--transition-fps", "60"
        ])
        Quickshell.execDetached(["sh", scriptDir + "theme.sh", isDark ? "dark" : "light"])
    }

    // OSD (ses / parlaklik / kafein / rahatsiz etme gostergesi)
    property bool osdVisible: false
    property bool osdReady: false
    property string osdKind: ""
    property real osdValue: -1             // 0..1 arasi cubuk; -1 = cubuk yok
    property string osdText: ""

    property string fontFamily: "JetBrainsMono Nerd Font"
    property int fontSize: 12

    property int barH: 30                  // ada yuksekligi
    property int padTop: 6                 // ekran ustunden bosluk
    property int padSide: 8                // ekran yanlarindan bosluk
    property int winH: padTop + barH + 4   // seffaf bar penceresinin yuksekligi
    property int popupTop: padTop + barH + 6
    property int radius: 0

    // Renkler + tema gecis animasyonu (duvar kagidiyla senkronize 450ms renk erimesi)
    property color accent:     isDark ? "#a0a0a0" : "#555555"
    property color bgColor:    isDark ? "#e0141414" : "#ebeeeeea"
    property color popupBg:    isDark ? "#f4161616" : "#f6f2f2ee"
    property color fgColor:    isDark ? "#e0e0e0" : "#1a1a1a"
    property color softColor:  isDark ? "#b4b4b4" : "#2a2a2a"
    property color dimColor:   isDark ? "#6e6e6e" : "#8a8a8a"
    property color lineColor:  isDark ? "#2e2e2e" : "#c9c9c3"
    property color trackColor: isDark ? "#333333" : "#cfcfc9"
    property color hoverColor: isDark ? "#242424" : "#e0e0da"
    property color warnColor:  "#e06c6c"

    Behavior on accent     { ColorAnimation { duration: 80; easing.type: Easing.OutCubic } }
    Behavior on bgColor    { ColorAnimation { duration: 80; easing.type: Easing.OutCubic } }
    Behavior on popupBg    { ColorAnimation { duration: 80; easing.type: Easing.OutCubic } }
    Behavior on fgColor    { ColorAnimation { duration: 80; easing.type: Easing.OutCubic } }
    Behavior on softColor  { ColorAnimation { duration: 80; easing.type: Easing.OutCubic } }
    Behavior on dimColor   { ColorAnimation { duration: 80; easing.type: Easing.OutCubic } }
    Behavior on lineColor  { ColorAnimation { duration: 80; easing.type: Easing.OutCubic } }
    Behavior on trackColor { ColorAnimation { duration: 80; easing.type: Easing.OutCubic } }
    Behavior on hoverColor { ColorAnimation { duration: 80; easing.type: Easing.OutCubic } }

    onPanelChanged: {
        pendingPower = ""
        calOffset = 0
        if (panel !== "quick") clipFocusPending = false
        if (panel === "launcher") { barMode = "normal"; launcherQuery = ""; launcherIndex = 0 }
        if (panel === "calendar") {
            calSelectedKey = calDateKey(clock.date)
            if (!calSaveTimer.running) calLoadProc.running = true
        }
    }
    onBarModeChanged: if (barMode !== "normal") panel = ""
    function togglePanel(name) { panel = (panel === name) ? "" : name }

    function showOsd(kind, value, text) {
        osdKind = kind
        osdValue = value
        osdText = text
        osdVisible = true
        osdTimer.restart()
    }
    function toggleCaffeine() { caffeine = !caffeine; showOsd("KAFEİN", -1, caffeine ? "açık" : "kapalı") }
    function toggleDnd() { dnd = !dnd; showOsd("RAHATSIZ ETME", -1, dnd ? "açık" : "kapalı") }
    function toggleRedshift() {
        redshift = !redshift
        if (redshift) {
            Quickshell.execDetached(["sh", "-c", "pgrep -x hyprsunset >/dev/null || hyprsunset -t 4000"])
        } else {
            Quickshell.execDetached(["pkill", "-x", "hyprsunset"])
        }
        showOsd("GECE IŞIĞI", -1, redshift ? "açık" : "kapalı")
    }
    
    property var powerItems: [
        { label: "lock",     cmd: ["hyprlock"],                    confirm: false },
        { label: "suspend",  cmd: ["systemctl", "suspend"],        confirm: false },
        { label: "logout",   cmd: ["hyprctl", "dispatch", "hl.dsp.exit()"], confirm: true  },
        { label: "reboot",   cmd: ["systemctl", "reboot"],         confirm: true  },
        { label: "shutdown", cmd: ["systemctl", "poweroff"],       confirm: true  }
    ]

    // ================= DURUM (servislerden, sifir polling) =================
    SystemClock { id: clock; precision: SystemClock.Minutes }

    // Kafein: acikken hypridle ekrani kilitlemez / bilgisayari uyutmaz
    IdleInhibitor { enabled: root.caffeine; window: bar }

    PwObjectTracker { objects: [Pipewire.defaultAudioSink] }
    property var sink: Pipewire.defaultAudioSink
    property real vol: sink && sink.audio ? sink.audio.volume : 0
    property bool muted: sink && sink.audio ? sink.audio.muted : false

    function setVolume(v) {
        if (!sink || !sink.audio) return
        sink.audio.volume = Math.max(0, Math.min(1.0, v))
    }
    function changeVolume(delta) { setVolume(vol + delta) }
    function toggleMute() { if (sink && sink.audio) sink.audio.muted = !sink.audio.muted }

    // Ses degisince OSD goster (ses paneli aciksa gosterme; acilistaki ilk degisimleri yoksay)
    function osdSes() {
        if (!sink || !sink.audio) return
        var m = sink.audio.muted
        var v = sink.audio.volume
        showOsd("SES", m ? 0 : Math.min(v, 1), m ? "sessiz" : Math.round(v * 100) + "%")
    }
    Timer { interval: 3000; running: true; onTriggered: root.osdReady = true }
    Timer { id: osdTimer; interval: 1500; onTriggered: root.osdVisible = false }
    Connections {
        target: root.sink ? root.sink.audio : null
        function onVolumeChanged() { if (root.osdReady && root.panel !== "volume") root.osdSes() }
        function onMutedChanged() { if (root.osdReady && root.panel !== "volume") root.osdSes() }
    }

    property var bat: UPower.displayDevice
    property int batPct: bat ? Math.round(bat.percentage * 100) : 0
    property bool batCharging: bat ? bat.state === UPowerDeviceState.Charging : false
    property bool batFull: bat ? bat.state === UPowerDeviceState.FullyCharged : false
    property bool batLow: batPct <= 15 && !batCharging && !batFull

    property var player: {
        var ps = Mpris.players.values
        for (var i = 0; i < ps.length; i++)
            if (ps[i].isPlaying) return ps[i]
        return ps.length > 0 ? ps[0] : null
    }
    property string trackText: {
        if (!player || !player.trackTitle) return ""
        return (player.trackArtist ? player.trackArtist + " - " : "") + player.trackTitle
    }

    property real mediaPos: 0
    property real mediaLen: player && player.lengthSupported && player.length > 0 ? player.length : 0

    function fmtTime(sec) {
        if (!sec || isNaN(sec) || sec < 0) return "0:00"
        var s = Math.floor(sec)
        var h = Math.floor(s / 3600)
        var m = Math.floor((s % 3600) / 60)
        var r = s % 60
        var rs = (r < 10 ? "0" : "") + r
        if (h > 0) return h + ":" + (m < 10 ? "0" : "") + m + ":" + rs
        return m + ":" + rs
    }

    function syncMediaPos() {
        if (player && player.positionSupported)
            mediaPos = Math.max(0, player.position)
        else
            mediaPos = 0
    }

    // Konumu dogrudan yaz (MPRIS SetPosition); goreli seek bazi oynaticilarda calismiyor
    function seekMediaTo(sec) {
        if (!player || !player.canSeek || !player.positionSupported) return
        var target = Math.max(0, mediaLen > 0 ? Math.min(mediaLen, sec) : sec)
        player.position = target
        mediaPos = target
    }

    function seekMediaBy(delta) {
        if (!player || !player.canSeek) return
        if (player.positionSupported) seekMediaTo(player.position + delta)
        else player.seek(delta)
    }

    onPlayerChanged: syncMediaPos()
    onTrackTextChanged: {
        if (trackText.length === 0 && panel === "media") panel = ""
        syncMediaPos()
        if (trackText.length > 0) {
            trackFlash = true
            trackFlashTimer.restart()
        } else {
            trackFlash = false
            trackFlashTimer.stop()
        }
    }

    Timer {
        id: trackFlashTimer
        interval: 600
        onTriggered: root.trackFlash = false
    }

    Process {
        id: batWattProc
        command: ["sh", root.scriptDir + "batwatt.sh"]
        stdout: StdioCollector {
            onStreamFinished: {
                var w = text.trim()
                root.batWatt = (w.length > 0 && parseFloat(w) > 0.05) ? w : ""
            }
        }
    }

    Timer {
        interval: 2000
        repeat: true
        running: root.batHovered && root.bat && root.bat.ready
        triggeredOnStart: true
        onTriggered: batWattProc.running = true
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.trackText.length > 0 && root.player !== null && root.player.isPlaying
        triggeredOnStart: true
        onTriggered: root.syncMediaPos()
    }

    // ================= EKRANLAR =================
    // Tek veri kaynagi: "hyprctl monitors -j". Polling yok; sadece kablo olayinda,
    // panel acilinca ve ayar yapilinca bir kez calisir.
    property var monData: []
    property int monitorCount: monData.length
    property bool monOpenPending: false
    property string scriptDir: Quickshell.env("HOME") + "/.config/quickshell/scripts/"

    property string primaryName: {
        var ms = monData
        for (var i = 0; i < ms.length; i++)
            if (ms[i].name.indexOf("eDP") === 0) return ms[i].name
        return ms.length > 0 ? ms[0].name : ""
    }
    // Bar ve paneller hep ana (dahili) ekranda dursun
    property var mainScreen: {
        var s = Quickshell.screens
        for (var i = 0; i < s.length; i++)
            if (s[i].name.indexOf("eDP") === 0) return s[i]
        return s.length > 0 ? s[0] : null
    }

    function parseMonitors(t) {
        var d
        try { d = JSON.parse(t) } catch (e) { return }
        monData = d
        if (d.length > 1 && monOpenPending) { monOpenPending = false; panel = "display" }
        else if (d.length <= 1 && panel === "display") panel = ""
    }
    Process {
        id: monProc
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector { onStreamFinished: root.parseMonitors(text) }
    }
    Timer { id: monRefresh; interval: 1000; onTriggered: monProc.running = true }
    Timer { id: wallTimer; interval: 1500; onTriggered: { root.syncWallpaper(); root.wallCurRetryCount = 0; wallCurProc.running = false; wallCurProc.running = true } }
    Component.onCompleted: { monProc.running = true; sunProc.running = true; calLoadProc.running = true; wallCurProc.running = true; Quickshell.execDetached(["sh", scriptDir + "theme.sh", isDark ? "dark" : "light"]) }
    Connections {
        target: root
        function onPanelChanged() {
            if (root.panel === "display") { monProc.running = true; root.refreshAudioStreams() }
            else if (root.panel === "quick") { brightProc.running = true; profProc.running = true; statsProc.running = true; root.clipFilter = ""; root.refreshClips() }
            else if (root.panel === "media") root.syncMediaPos()
        }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name.indexOf("monitoradded") === 0) {
                root.monOpenPending = true
                wallTimer.restart()
                monRefresh.restart()
            } else if (event.name.indexOf("monitorremoved") === 0) {
                monRefresh.restart()
            }
        }
    }
    function syncWallpaper() { Quickshell.execDetached(["sh", scriptDir + "wall.sh"]) }

    // Ses cikislari (HDMI / DisplayPort dahil)
    property var sinkNodes: {
        var all = Pipewire.nodes.values.filter(n => n.isSink && !n.isStream)
        return all.sort((a, b) => (isExtSink(b) ? 1 : 0) - (isExtSink(a) ? 1 : 0))
    }
    PwObjectTracker { objects: root.sinkNodes }
    function isExtSink(n) { return /hdmi|displayport|\bdp\b/i.test((n.name || "") + " " + (n.description || "")) }

    // ---- Uygulama bazli ses yonlendirme (pactl / pipewire-pulse) ----
    property var paSinks: []
    property var paInputs: []
    property string paError: ""

    function isExtPaSink(s) {
        return /hdmi|displayport|\bdp\b/i.test((s.name || "") + " " + (s.description || ""))
    }

    function paSinkShortName(s) {
        var raw = ((s.name || "") + " " + (s.description || "")).toLowerCase()
        if (/bluez|bluetooth/.test(raw)) return "BT"
        if (/hdmi|displayport|\bdp\b/.test(raw)) {
            var extMonCount = 0, lastExtMon = ""
            for (var i = 0; i < root.monData.length; i++) {
                if (root.monData[i].name.indexOf("eDP") !== 0) {
                    extMonCount++
                    lastExtMon = root.monData[i].name
                }
            }
            var extSinkCount = 0
            for (var j = 0; j < root.paSinks.length; j++) {
                if (root.isExtPaSink(root.paSinks[j])) extSinkCount++
            }
            if (extMonCount === 1 && extSinkCount === 1) return lastExtMon
            return (/displayport|\bdp\b/.test(raw) ? "DP" : "HDMI") + " #" + s.index
        }
        if (/analog|speaker|built-in|dahili/.test(raw)) return "laptop"
        var d = s.description || s.name || "cikis"
        return d.length > 14 ? d.substring(0, 14) + "…" : d
    }

    function paInputTitle(inp) {
        var p = inp.properties || {}
        var app = p["application.name"] || p["application.process.binary"] || p["node.name"] || "Uygulama"
        var media = p["media.name"] || ""
        if (media.length > 0 && media !== "Playback" && media.toLowerCase() !== app.toLowerCase())
            return app + " · " + media
        return app + " (#" + inp.index + ")"
    }

    function refreshAudioStreams() {
        paSinksProc.running = false
        paSinksProc.running = true
        paInputsProc.running = false
        paInputsProc.running = true
    }

    function moveAppToSink(inputId, sinkName) {
        Quickshell.execDetached(["pactl", "move-sink-input", String(inputId), sinkName])
        audioRefreshTimer.restart()
    }

    function toggleAppMute(inputId) {
        Quickshell.execDetached(["pactl", "set-sink-input-mute", String(inputId), "toggle"])
        audioRefreshTimer.restart()
    }

    Timer { id: audioRefreshTimer; interval: 150; onTriggered: root.refreshAudioStreams() }
    Timer {
        interval: 2000
        repeat: true
        running: root.panel === "display"
        onTriggered: root.refreshAudioStreams()
    }

    Process {
        id: paSinksProc
        command: ["pactl", "-f", "json", "list", "sinks"]
        stdout: StdioCollector {
            onStreamFinished: {
                var t = text.trim()
                if (t.length === 0) return
                try {
                    var arr = JSON.parse(t)
                    arr.sort((a, b) => (root.isExtPaSink(b) ? 1 : 0) - (root.isExtPaSink(a) ? 1 : 0) || a.index - b.index)
                    root.paSinks = arr
                    root.paError = ""
                } catch (e) {
                    root.paError = "ses çıkışları okunamadı"
                }
            }
        }
        onExited: (code, status) => {
            if (code !== 0) {
                root.paError = "pactl çalışmadı"
                root.paSinks = []
                root.paInputs = []
            }
        }
    }

    Process {
        id: paInputsProc
        command: ["pactl", "-f", "json", "list", "sink-inputs"]
        stdout: StdioCollector {
            onStreamFinished: {
                var t = text.trim()
                if (t.length === 0) { root.paInputs = []; return }
                try {
                    root.paInputs = JSON.parse(t)
                } catch (e) {}
            }
        }
    }

    // Monitor ayari: scripts/monset.sh (3 yontem dener, /tmp/quickshell-monitor.log'a yazar)
    function applyMon(name, mode, pos, scale, mirrorOf) {
        Quickshell.execDetached(["sh", scriptDir + "monset.sh", name, mode, pos, String(scale), mirrorOf || ""])
        monRefresh.restart()
    }
    function monMode(m) { return m.width + "x" + m.height + "@" + Number(m.refreshRate).toFixed(2) }
    function monAction(m, act, arg) {
        var mode = monMode(m)
        var pos = m.x + "x" + m.y
        var sc = m.scale
        if (act === "mirror")      applyMon(m.name, mode, "auto", sc, primaryName)
        else if (act === "right")  applyMon(m.name, mode, "auto-right", sc)
        else if (act === "left")   applyMon(m.name, mode, "auto-left", sc)
        else if (act === "up")     applyMon(m.name, mode, "auto-up", sc)
        else if (act === "down")   applyMon(m.name, mode, "auto-down", sc)
        else if (act === "reset")  applyMon(m.name, "preferred", "auto", 1)
        else if (act === "scale")  applyMon(m.name, mode, pos, Math.round(Math.max(0.5, Math.min(3, sc + arg)) * 100) / 100)
        else if (act === "mode")   applyMon(m.name, arg, pos, sc)
    }
    // Her cozunurluk bir kez, en yuksek tazeleme hiziyla
    function modeList(m) {
        var best = {}, order = []
        var am = m.availableModes || []
        for (var i = 0; i < am.length; i++) {
            var p = am[i].split("@")
            var hz = parseFloat(p[1]) || 0
            if (!(p[0] in best)) { order.push(p[0]); best[p[0]] = { hz: hz, str: am[i] } }
            else if (hz > best[p[0]].hz) best[p[0]] = { hz: hz, str: am[i] }
        }
        var out = []
        for (var j = 0; j < order.length && j < 8; j++)
            out.push({ label: order[j], mode: best[order[j]].str.replace("Hz", "") })
        return out
    }
    // Su anki cozunurlugun tazeleme hizi secenekleri
    function rateList(m) {
        var cur = m.width + "x" + m.height
        var am = m.availableModes || []
        var out = [], seen = {}
        for (var i = 0; i < am.length; i++) {
            var p = am[i].split("@")
            if (p[0] !== cur) continue
            var hz = parseFloat(p[1]) || 0
            var label = Math.round(hz) + "Hz"
            if (seen[label]) continue
            seen[label] = true
            out.push({ label: label, hz: hz, mode: am[i].replace("Hz", "") })
        }
        return out
    }

    // ================= HIZLI AYARLAR =================
    // Sadece panel acikken calisan kucuk sorgular (arka planda polling yok):
    // parlaklik, guc modu, sistem durumu.
    property bool anyActive: caffeine || dnd || redshift || notifCount > 0
    property real brightness: -1           // -1: brightnessctl yok / okunamadi
    property string powerProfile: ""       // "": power-profiles-daemon yok
    property string statsText: ""

    property string batInfo: {
        if (!bat || !bat.ready) return ""
        var s = batCharging ? bat.timeToFull : bat.timeToEmpty
        if (batFull || !s || s <= 0) return batPct + "%"
        var h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60)
        return batPct + "% · " + (h > 0 ? h + "s " : "") + m + "dk" + (batCharging ? " doluma" : " kaldı")
    }

    property var quickChips: {
        var c = [
            { key: "caffeine", label: "Kafein",        active: caffeine, sub: caffeine ? "ekran uyanık" : "kapalı" },
            { key: "dnd",      label: "Rahatsız etme", active: dnd,      sub: dnd ? "açık" : "kapalı" },
            { key: "theme",    label: "Tema",          active: false,    sub: isDark ? "koyu" : "açık" }
        ]
        if (monitorCount > 1)
            c.push({ key: "display", label: "Ekranlar", active: false, sub: monitorCount + " ekran" })
        return c
    }

    function quickAction(k) {
        if (k === "caffeine") toggleCaffeine()
        else if (k === "dnd") toggleDnd()
        else if (k === "redshift") toggleRedshift()
        else if (k === "theme") isDark = !isDark
        else if (k === "profile") cycleProfile()
        else if (k === "display") panel = "display"
    }

    function setBrightness(v) {
        brightness = Math.max(0.05, Math.min(1, v))
        brightApply.start()                // son degeri 70 ms icinde bir kez uygular
    }
    function cycleProfile() {
        var order = ["power-saver", "balanced", "performance"]
        var i = order.indexOf(powerProfile)
        // Biri desteklenmiyorsa (ornegin performance) siradakine gec
        Quickshell.execDetached(["sh", "-c", 'powerprofilesctl set "$1" 2>/dev/null || powerprofilesctl set "$2"',
            "sh", order[(i + 1) % 3], order[(i + 2) % 3]])
        profRefresh.restart()
    }

    Timer { id: brightApply; interval: 70
        onTriggered: Quickshell.execDetached(["brightnessctl", "set", Math.round(root.brightness * 100) + "%"]) }
    Timer { id: profRefresh; interval: 500; onTriggered: profProc.running = true }
    Timer { interval: 3000; repeat: true; running: root.panel === "quick"; onTriggered: statsProc.running = true }

    Process {
        id: brightProc
        command: ["brightnessctl", "-m"]
        stdout: StdioCollector {
            onStreamFinished: {
                var p = text.trim().split(",")
                if (p.length >= 4 && !isNaN(parseInt(p[3]))) root.brightness = parseInt(p[3]) / 100
            }
        }
    }
    Process {
        id: profProc
        command: ["powerprofilesctl", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                var t = text.trim()
                root.powerProfile = (t === "performance" || t === "balanced" || t === "power-saver") ? t : ""
            }
        }
    }
    property string statRam: ""
    property string statLoad: ""
    property string statTemp: ""

    Timer {
        interval: 4000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: statsProc.running = true
    }

    Process {
        id: statsProc
        command: ["sh", root.scriptDir + "stats.sh"]
        stdout: StdioCollector {
            onStreamFinished: {
                var p = text.trim().split(" ")
                if (p.length >= 3) {
                    root.statRam = p[0] + "%"
                    root.statLoad = p[1] + "%"
                    root.statTemp = parseInt(p[2]) > 0 ? p[2] + "°C" : ""
                    root.statsText = "RAM " + p[0] + "%   CPU " + p[1] + "%" + (parseInt(p[2]) > 0 ? "   " + p[2] + "°C" : "")
                }
            }
        }
    }
    // Quickshell yeniden baslarsa gece isigi acik kalmis olabilir; durumu sureçten oku
    Process {
        id: sunProc
        command: ["pgrep", "-x", "hyprsunset"]
        onExited: (code, status) => root.redshift = (code === 0)
    }

    // Takvim + gunluk kayitlar (~/.local/share/quickshell/calendar.json)
    property int calOffset: 0
    property var calFirst: new Date(clock.date.getFullYear(), clock.date.getMonth() + calOffset, 1)
    property string calFilePath: Quickshell.env("HOME") + "/.local/share/quickshell/calendar.json"
    property var calEvents: ({})
    property string calSelectedKey: calDateKey(clock.date)
    property bool calSavePending: false

    property int calTodayPendingCount: {
        var list = calEvents[calDateKey(clock.date)] || []
        var c = 0
        for (var i = 0; i < list.length; i++) if (list[i] && !list[i].done) c++
        return c
    }
    property int tytDaysLeft: {
        var target = new Date(2027, 5, 19)
        var today = new Date(clock.date.getFullYear(), clock.date.getMonth(), clock.date.getDate())
        return Math.round((target.getTime() - today.getTime()) / 86400000)
    }

    function calDateKey(d) {
        var y = d.getFullYear()
        var m = d.getMonth() + 1
        var day = d.getDate()
        return y + "-" + (m < 10 ? "0" : "") + m + "-" + (day < 10 ? "0" : "") + day
    }
    function calKeyToDate(key) {
        var p = (key || "").split("-")
        if (p.length !== 3) return clock.date
        return new Date(parseInt(p[0], 10), parseInt(p[1], 10) - 1, parseInt(p[2], 10))
    }
    function calClone(obj) {
        var out = {}
        for (var k in obj) out[k] = obj[k]
        return out
    }
    function calSortItems(arr) {
        return arr.slice().sort(function(a, b) {
            var ta = a.time || "", tb = b.time || ""
            if (ta && !tb) return -1
            if (!ta && tb) return 1
            if (ta !== tb) return ta < tb ? -1 : 1
            return 0
        })
    }
    function calItemsFor(key) {
        var arr = calEvents[key]
        return Array.isArray(arr) ? arr : []
    }
    function addCalEvent(key, rawText) {
        var t = (rawText || "").trim()
        if (t.length === 0) return
        var tm = ""
        var body = t
        var m = t.match(/^(\d{1,2})[:.](\d{2})\s+(.+)$/)
        if (m) {
            var hh = parseInt(m[1], 10)
            var mm = parseInt(m[2], 10)
            if (hh >= 0 && hh <= 23 && mm >= 0 && mm <= 59) {
                tm = (hh < 10 ? "0" : "") + hh + ":" + (mm < 10 ? "0" : "") + mm
                body = m[3].trim()
            }
        }
        var next = calClone(calEvents)
        var arr = calItemsFor(key).slice()
        arr.push({
            id: Date.now() + "-" + Math.floor(Math.random() * 10000),
            time: tm,
            text: body,
            done: false
        })
        next[key] = calSortItems(arr)
        calEvents = next
        saveCalEvents()
    }
    function toggleCalEvent(key, id) {
        var arr = calItemsFor(key).slice()
        var found = false
        for (var i = 0; i < arr.length; i++) {
            if (arr[i] && arr[i].id === id) {
                arr[i] = { id: arr[i].id, time: arr[i].time || "", text: arr[i].text, done: !arr[i].done }
                found = true
                break
            }
        }
        if (!found) return
        var next = calClone(calEvents)
        next[key] = arr
        calEvents = next
        saveCalEvents()
    }
    function deleteCalEvent(key, id) {
        var arr = calItemsFor(key).filter(function(item) { return item && item.id !== id })
        var next = calClone(calEvents)
        if (arr.length > 0) next[key] = arr
        else delete next[key]
        calEvents = next
        saveCalEvents()
    }
    function saveCalEvents() {
        calSavePending = true
        calSaveTimer.restart()
    }
    Timer {
        id: calSaveTimer
        interval: 150
        onTriggered: {
            if (calSaveProc.running) { calSaveTimer.restart(); return }
            root.calSavePending = false
            calSaveProc.command = [
                "python3", "-c",
                "import os, sys, tempfile; p=sys.argv[1]; os.makedirs(os.path.dirname(p), exist_ok=True); fd, tmp=tempfile.mkstemp(dir=os.path.dirname(p)); f=os.fdopen(fd, 'w', encoding='utf-8'); f.write(sys.argv[2]); f.close(); os.replace(tmp, p)",
                root.calFilePath,
                JSON.stringify(root.calEvents, null, 2)
            ]
            calSaveProc.running = true
        }
    }
    Process {
        id: calLoadProc
        command: [
            "python3", "-c",
            "import os, sys; p=sys.argv[1]; print(open(p, encoding='utf-8').read() if os.path.exists(p) else '{}')",
            root.calFilePath
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                var t = text.trim()
                if (!t) return
                try {
                    var parsed = JSON.parse(t)
                    if (parsed && typeof parsed === "object" && !Array.isArray(parsed))
                        root.calEvents = parsed
                } catch (e) {}
            }
        }
    }
    Process {
        id: calSaveProc
        onExited: if (root.calSavePending) calSaveTimer.restart()
    }

    // ================= BILDIRIMLER =================
    property var toastNotif: null
    property var lastToast: null
    onToastNotifChanged: if (toastNotif) lastToast = toastNotif
    property var notifList: notifServer.trackedNotifications.values
    property int notifCount: notifList.length

    NotificationServer {
        id: notifServer
        keepOnReload: true
        bodySupported: true
        actionsSupported: true
        imageSupported: false
        onNotification: notification => {
            notification.tracked = true
            // Rahatsiz etme acikken kutu cikmaz (kritik bildirimler haric); liste yine dolar
            if (!root.dnd || notification.urgency === NotificationUrgency.Critical) {
                root.toastNotif = notification
                toastTimer.restart()
            }
        }
    }
    Connections {
        target: root.toastNotif
        function onClosed() { root.toastNotif = null }
    }
    Timer {
        id: toastTimer
        interval: root.toastNotif && root.toastNotif.urgency === NotificationUrgency.Critical ? 10000 : 5000
        onTriggered: root.toastNotif = null
    }
    function clearNotifs() {
        var l = notifList.slice()
        for (var i = 0; i < l.length; i++) l[i].dismiss()
        toastNotif = null
    }

    // ================= WALLPAPER SECICI =================
    property var wallList: []
    property int wallIndex: 0
    property string currentWallpaper: ""
    property int wallCurRetryCount: 0

    function normalizeWallPath(path) {
        var s = (path || "").trim()
        if (s.indexOf("~/") === 0)
            s = Quickshell.env("HOME") + s.substring(1)
        s = s.replace(/\/+/g, "/")
        if (s.length > 1 && s.charAt(s.length - 1) === "/")
            s = s.substring(0, s.length - 1)
        return s
    }

    function fileUrl(path) {
        return "file://" + path.split("/").map(encodeURIComponent).join("/")
    }

    function applyWallpaper(path) {
        if (!path || path.length === 0) return
        root.currentWallpaper = root.normalizeWallPath(path)
        root.wallCurRetryCount = 0
        wallCurRetryTimer.stop()
        Quickshell.execDetached(["sh", root.scriptDir + "set-wallpaper.sh", path])
        root.panel = ""
    }

    function refreshWallpapers() {
        root.wallCurRetryCount = 0
        wallCurProc.running = false
        wallCurProc.running = true
        wallListProc.running = false
        wallListProc.running = true
    }

    Timer {
        id: wallCurRetryTimer
        interval: 1000
        onTriggered: {
            wallCurProc.running = false
            wallCurProc.running = true
        }
    }

    Process {
        id: wallCurProc
        command: ["sh", "-c", "f=\"$HOME/.cache/current-wallpaper\"; if [ -s \"$f\" ]; then cat \"$f\"; else awww query 2>/dev/null | sed -nE 's/.*image:[[:space:]]*//p' | head -n 1; fi"]
        stdout: StdioCollector {
            onStreamFinished: {
                var cur = root.normalizeWallPath(text)
                if (cur.length > 0) {
                    root.currentWallpaper = cur
                    root.wallCurRetryCount = 0
                    wallCurRetryTimer.stop()
                    var idx = -1
                    for (var i = 0; i < root.wallList.length; i++) {
                        if (root.normalizeWallPath(root.wallList[i]) === cur) {
                            idx = i
                            break
                        }
                    }
                    if (idx >= 0) root.wallIndex = idx
                } else if (root.wallCurRetryCount < 5) {
                    root.wallCurRetryCount += 1
                    wallCurRetryTimer.restart()
                }
            }
        }
    }

    Process {
        id: wallListProc
        command: ["sh", root.scriptDir + "list-wallpapers.sh"]
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = text.split("\n")
                var out = []
                for (var i = 0; i < lines.length; i++) {
                    var t = lines[i].trim()
                    if (t.length > 0) out.push(t)
                }
                root.wallList = out
                var cur = root.normalizeWallPath(root.currentWallpaper)
                var idx = -1
                for (var j = 0; j < out.length; j++) {
                    if (root.normalizeWallPath(out[j]) === cur) {
                        idx = j
                        break
                    }
                }
                root.wallIndex = idx >= 0 ? idx : 0
            }
        }
    }

    // ================= PANO GECMISI (cliphist) =================
    property var clipItems: []
    property string clipFilter: ""
    property var filteredClipItems: {
        var q = clipFilter.trim().toLowerCase()
        if (q.length === 0) return clipItems
        var out = []
        for (var i = 0; i < clipItems.length; i++) {
            if (clipItems[i].toLowerCase().indexOf(q) >= 0)
                out.push(clipItems[i])
        }
        return out
    }

    function refreshClips() {
        clipListProc.running = false
        clipListProc.running = true
    }

    function selectClip(rawLine) {
        if (!rawLine || rawLine.length === 0) return
        var escaped = rawLine.replace(/'/g, "'\\''")
        Quickshell.execDetached(["sh", "-c", "printf '%s\\n' '" + escaped + "' | cliphist decode | wl-copy"])
        root.showOsd("PANO", -1, "kopyalandı")
        root.panel = ""
    }

    function wipeClips() {
        Quickshell.execDetached(["sh", "-c", "cliphist wipe"])
        root.clipItems = []
        root.clipFilter = ""
    }

    Process {
        id: clipListProc
        command: ["sh", "-c", "cliphist list 2>/dev/null | head -n 40"]
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = text.split("\n")
                var out = []
                for (var i = 0; i < lines.length; i++) {
                    var t = lines[i].replace(/\r$/, "")
                    if (t.trim().length > 0) out.push(t)
                }
                root.clipItems = out
                if (root.clipFocusPending && root.panel === "quick" && out.length > 0) clipFocusTimer.restart()
            }
        }
    }


    // ================= SEKIL DEGISTIREN ADA YARDIMCILARI =================
    property bool clipFocusPending: false
    property string launcherQuery: ""
    property int launcherIndex: 0

    property var launcherApps: {
        var q = launcherQuery.trim().toLowerCase()
        var vals = DesktopEntries.applications ? DesktopEntries.applications.values : []
        var exact = []
        var pref = []
        var sub = []
        for (var i = 0; i < vals.length; i++) {
            var e = vals[i]
            if (!e || e.noDisplay || !e.name) continue
            var nm = e.name.toLowerCase()
            var gn = e.genericName ? e.genericName.toLowerCase() : ""
            var cm = e.comment ? e.comment.toLowerCase() : ""
            var id = e.id ? e.id.toLowerCase() : ""
            var kw = ""
            if (e.keywords && e.keywords.length) {
                for (var k = 0; k < e.keywords.length; k++)
                    kw += " " + e.keywords[k].toLowerCase()
            }
            if (q.length === 0) {
                pref.push(e)
            } else if (nm === q) {
                exact.push(e)
            } else if (nm.indexOf(q) === 0 || id.indexOf(q) === 0) {
                pref.push(e)
            } else if (nm.indexOf(q) >= 0 || gn.indexOf(q) >= 0 || cm.indexOf(q) >= 0 || id.indexOf(q) >= 0 || kw.indexOf(q) >= 0) {
                sub.push(e)
            }
        }
        var byName = function(a, b) { return a.name.toLowerCase().localeCompare(b.name.toLowerCase()) }
        exact.sort(byName)
        pref.sort(byName)
        sub.sort(byName)
        return exact.concat(pref).concat(sub).slice(0, 60)
    }

    onLauncherQueryChanged: launcherIndex = 0

    function launchEntry(entry) {
        if (!entry) return
        root.panel = ""
        root.launcherQuery = ""
        if (entry.runInTerminal && entry.command && entry.command.length > 0) {
            var cmd = ["foot", "-e"].concat(entry.command)
            if (entry.workingDirectory && entry.workingDirectory.length > 0)
                Quickshell.execDetached({ command: cmd, workingDirectory: entry.workingDirectory })
            else
                Quickshell.execDetached(cmd)
        } else {
            entry.execute()
        }
    }

    function toggleClipboard() {
        if (root.panel === "quick" && clipSearchInput.activeFocus) {
            root.panel = ""
        } else {
            root.quickTab = "clip"
            root.clipFocusPending = true
            if (root.panel !== "quick") {
                root.panel = "quick"
            } else if (root.clipItems.length > 0) {
                clipFocusTimer.restart()
            }
        }
    }

    Timer {
        id: clipFocusTimer
        interval: 45
        onTriggered: {
            if (root.panel === "quick" && root.clipItems.length > 0) {
                clipSearchInput.forceActiveFocus()
                root.clipFocusPending = false
            }
        }
    }

    // Sarki adindan deterministik dag sirti profili (0..1 dizisi)
    function ridgeProfile(seedText, count) {
        var h = 2166136261 >>> 0
        var s = seedText && seedText.length > 0 ? seedText : "default-track"
        for (var i = 0; i < s.length; i++) {
            h ^= s.charCodeAt(i)
            h = Math.imul(h, 16777619) >>> 0
        }
        function rand() {
            h = (Math.imul(h, 1664525) + 1013904223) >>> 0
            return h / 4294967296
        }
        var p1 = 0.16 + rand() * 0.22, a1 = 0.45 + rand() * 0.35, w1 = 0.08 + rand() * 0.09
        var p2 = 0.42 + rand() * 0.22, a2 = 0.55 + rand() * 0.40, w2 = 0.07 + rand() * 0.09
        var p3 = 0.68 + rand() * 0.22, a3 = 0.38 + rand() * 0.42, w3 = 0.08 + rand() * 0.10
        var f1 = 10 + rand() * 8, ph1 = rand() * Math.PI * 2
        var f2 = 23 + rand() * 14, ph2 = rand() * Math.PI * 2
        var raw = []
        var maxV = 0.001
        for (var j = 0; j < count; j++) {
            var t = j / (count - 1)
            var env = Math.sin(Math.PI * t)
            var m = a1 * Math.exp(-Math.pow((t - p1) / w1, 2))
                  + a2 * Math.exp(-Math.pow((t - p2) / w2, 2))
                  + a3 * Math.exp(-Math.pow((t - p3) / w3, 2))
            var jag = 0.08 * Math.sin(t * f1 + ph1) + 0.045 * Math.sin(t * f2 + ph2) + (rand() - 0.5) * 0.06
            var v = Math.max(0.06, (0.14 + m * 0.85 + jag) * (0.35 + 0.65 * Math.pow(env, 0.55)))
            raw.push(v)
            if (v > maxV) maxV = v
        }
        var out = []
        for (var k = 0; k < count; k++) {
            var prev = raw[Math.max(0, k - 1)]
            var curr = raw[k]
            var next = raw[Math.min(count - 1, k + 1)]
            out.push(Math.min(1, (prev * 0.18 + curr * 0.64 + next * 0.18) / maxV))
        }
        return out
    }

    // ================= IPC =================
    IpcHandler {
        target: "bar"
        function setMode(mode: string): void { root.barMode = mode }
        function toggleTheme(): void { root.isDark = !root.isDark }
        function togglePanel(name: string): void { root.togglePanel(name) }
        function toggleClipboard(): void { root.toggleClipboard() }
        function clearNotifications(): void { root.clearNotifs() }
        function toggleCaffeine(): void { root.toggleCaffeine() }
        function toggleDnd(): void { root.toggleDnd() }
        function toggleRedshift(): void { root.toggleRedshift() }
        function refreshWallpaper(): void {
            root.wallCurRetryCount = 0
            wallCurProc.running = false
            wallCurProc.running = true
        }
        function toggleBar(): void {
            root.barVisible = !root.barVisible
            if (!root.barVisible) root.panel = ""
        }
        // quickshell ipc call bar osd brightness 40%
        function osd(kind: string, value: string): void {
            var n = parseInt(value)
            if (kind === "brightness" && !isNaN(n))
                root.showOsd("PARLAKLIK", Math.max(0, Math.min(1, n / 100)), n + "%")
        }
    }

    // ================= BAR (seffaf pencere + 3 ada) =================
    PanelWindow {
        screen: root.mainScreen
        id: bar
        anchors { top: true; left: true; right: true }
        implicitHeight: root.winH
        color: "transparent"
        exclusionMode: root.barVisible ? ExclusionMode.Auto : ExclusionMode.Ignore
        mask: Region { item: barInputArea }
        property bool entered: false
        Timer { interval: 40; running: true; onTriggered: bar.entered = true }
        property bool showing: entered && root.barVisible

        Item {
            id: barInputArea
            x: 0; y: 0
            width: root.barVisible ? parent.width : 0
            height: root.barVisible ? parent.height : 0
        }

        WlrLayershell.keyboardFocus: root.barMode !== "normal"
            ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        // ---------- EN SOL ADA: Arch simgesi (tikla = hizli ayarlar / bildirim merkezi) ----------
        Rectangle {
            id: archIsland
            anchors { left: parent.left; leftMargin: root.padSide; top: parent.top; topMargin: root.padTop }
            height: root.barH
            width: root.barH + 6
            radius: root.radius
            color: root.panel === "quick" ? root.hoverColor : root.bgColor
            border.width: 1
            border.color: root.panel === "quick" ? root.accent : root.lineColor
            opacity: bar.showing ? 1 : 0
            transform: Translate {
                y: bar.showing ? 0 : -(root.barH + root.padTop + 10)
                Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutQuint } }
            }
            Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

            Text {
                anchors.centerIn: parent
                text: "󰣇"
                color: (root.panel === "quick" || root.anyActive) ? root.accent : root.softColor
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: root.fontSize + 4
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.togglePanel("quick")
            }
        }

        // ---------- SOL ADA: masaustleri / komut girisi ----------
        Rectangle {
            id: leftIsland
            anchors { left: archIsland.right; leftMargin: 8; top: parent.top; topMargin: root.padTop }
            height: root.barH
            width: leftRow.implicitWidth + 28
            radius: root.radius
            color: root.bgColor
            border.width: 1
            border.color: root.barMode !== "normal" ? root.accent : root.lineColor
            opacity: bar.showing ? 1 : 0
            transform: Translate {
                y: bar.showing ? 0 : -(root.barH + root.padTop + 10)
                Behavior on y { NumberAnimation { duration: 270; easing.type: Easing.OutQuint } }
            }
            Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

            Behavior on width        { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation  { duration: 80 } }

            Row {
                id: leftRow
                anchors.centerIn: parent
                spacing: 12

                // Masaustu noktalari: aktif olan sayili hap seklinde
                Row {
                    visible: root.barMode === "normal"
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6

                    Repeater {
                        model: 9
                        delegate: Rectangle {
                            property int n: index + 1
                            property bool focused: Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id === n : false
                            property bool occupied: {
                                var ws = Hyprland.workspaces.values
                                for (var i = 0; i < ws.length; i++)
                                    if (ws[i].id === n) return true
                                return false
                            }
                            visible: focused || occupied
                            anchors.verticalCenter: parent.verticalCenter
                            width: focused ? 24 : 7
                            height: focused ? 16 : 7
                            radius: height / 2
                            color: focused ? root.accent : root.dimColor

                            Behavior on width  { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }
                            Behavior on height { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }
                            Behavior on color  { ColorAnimation  { duration: 80 } }

                            Text {
                                visible: parent.focused
                                anchors.centerIn: parent
                                text: parent.n
                                color: root.isDark ? "#101010" : "#ffffff"
                                font.family: root.fontFamily
                                font.pixelSize: root.fontSize - 2
                                font.bold: true
                            }

                            MouseArea {
                                anchors { fill: parent; margins: -3 }
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.focus({ workspace = '" + parent.n + "' })"])
                                onWheel: wheel => Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.focus({ workspace = '" + (wheel.angleDelta.y > 0 ? "e-1" : "e+1") + "' })"])
                            }
                        }
                    }
                }
                // Komut modu
                Text {
                    visible: root.barMode !== "normal"
                    anchors.verticalCenter: parent.verticalCenter
                    text: ">"
                    color: root.accent
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                    font.bold: true
                }
                TextInput {
                    id: cmdInput
                    visible: root.barMode !== "normal"
                    anchors.verticalCenter: parent.verticalCenter
                    width: 280
                    color: root.fgColor
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                    onVisibleChanged: if (visible) forceActiveFocus()

                    onAccepted: {
                        Quickshell.execDetached(["bash", root.scriptDir + "cmd.sh", "command", text])
                        text = ""
                        root.barMode = "normal"
                    }
                    Keys.onEscapePressed: {
                        text = ""
                        root.barMode = "normal"
                    }
                }
            }
        }


        // ---------- AYRI SISTEM ADASI: RAM | CPU% | SICAKLIK (JetBrainsMono Nerd Font) ----------
        Rectangle {
            opacity: (bar.showing && root.barMode === "normal" && root.statRam.length > 0) ? 1 : 0
            visible: opacity > 0.01
            anchors { left: leftIsland.right; leftMargin: 8; top: parent.top; topMargin: root.padTop }
            height: root.barH
            width: sysIslandRow.implicitWidth + 24
            radius: root.radius
            color: root.bgColor
            border.width: 1
            border.color: root.lineColor
            transform: Translate {
                y: bar.showing ? 0 : -(root.barH + root.padTop + 10)
                Behavior on y { NumberAnimation { duration: 300; easing.type: Easing.OutQuint } }
            }
            Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

            Behavior on width { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }

            Row {
                id: sysIslandRow
                anchors.centerIn: parent
                spacing: 12

                // RAM
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 5
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: ""
                        color: root.accent
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: root.fontSize + 1
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.statRam
                        color: root.softColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 1
                    }
                }

                // CPU %
                Row {
                    visible: root.statLoad.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 5
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: ""
                        color: root.accent
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: root.fontSize + 1
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.statLoad
                        color: root.softColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 1
                    }
                }

                // Sicaklik
                Row {
                    visible: root.statTemp.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 5
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: ""
                        color: parseInt(root.statTemp) >= 75 ? root.warnColor : root.accent
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: root.fontSize + 1
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.statTemp
                        color: parseInt(root.statTemp) >= 75 ? root.warnColor : root.softColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 1
                    }
                }
            }
        }


        // ---------- SAG ADA: ekran* | ses | pil | guc ----------  (*sadece harici ekranda)
        Rectangle {
            anchors { right: parent.right; rightMargin: root.padSide; top: parent.top; topMargin: root.padTop }
            height: root.barH
            width: rightRow.implicitWidth + 28
            radius: root.radius
            color: root.bgColor
            border.width: 1
            border.color: root.lineColor
            opacity: bar.showing ? 1 : 0
            transform: Translate {
                y: bar.showing ? 0 : -(root.barH + root.padTop + 10)
                Behavior on y { NumberAnimation { duration: 320; easing.type: Easing.OutQuint } }
            }
            Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

            Behavior on width { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }

            Row {
                id: rightRow
                anchors.centerIn: parent
                height: root.barH
                spacing: 12

                // Ekranlar: harici ekran bagliyken gorunur. tik = ekran + ses paneli
                Item {
                    visible: root.monitorCount > 1
                    anchors.verticalCenter: parent.verticalCenter
                    width: 16; height: 14

                    Rectangle {
                        x: 0; y: 1; width: 16; height: 10; radius: 0
                        color: root.panel === "display" ? root.accent : "transparent"
                        border.width: 1
                        border.color: root.panel === "display" ? root.accent : root.softColor
                    }
                    Rectangle { x: 5; y: 12; width: 6; height: 1; color: root.softColor }

                    MouseArea {
                        anchors { fill: parent; margins: -3 }
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.togglePanel("display")
                    }
                }
                Rectangle {
                    visible: root.monitorCount > 1
                    anchors.verticalCenter: parent.verticalCenter
                    width: 1; height: 12; color: root.lineColor
                }

                // Ses: mini cubuk + yuzde. tik = slider, tekerlek = ayar, orta = sessiz, sag = pulsemixer
                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    width: volRow.implicitWidth
                    height: root.barH

                    Row {
                        id: volRow
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 36; height: 4; radius: 0
                            color: root.trackColor
                            Rectangle {
                                width: parent.width * (root.muted ? 0 : Math.min(root.vol, 1))
                                height: parent.height
                                radius: 0
                                color: root.accent
                                Behavior on width { NumberAnimation { duration: 80 } }
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.muted ? "mute" : Math.round(root.vol * 100)
                            color: root.muted ? root.dimColor : root.softColor
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize - 1
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => {
                            if (mouse.button === Qt.MiddleButton) root.toggleMute()
                            else if (mouse.button === Qt.RightButton)
                                Quickshell.execDetached(["foot", "--app-id=tui-float", "-e", "pulsemixer"])
                            else root.togglePanel("volume")
                        }
                        onWheel: wheel => root.changeVolume(wheel.angleDelta.y > 0 ? 0.05 : -0.05)
                    }
                }
                Rectangle {
                    visible: root.bat && root.bat.ready
                    anchors.verticalCenter: parent.verticalCenter
                    width: 1; height: 12; color: root.lineColor
                }

                // Pil: cizilmis simge + yuzde (tik = gece isigi / hyprsunset ac/kapat)
                Item {
                    visible: root.bat && root.bat.ready
                    anchors.verticalCenter: parent.verticalCenter
                    width: batRow.implicitWidth
                    height: root.barH

                    Row {
                        id: batRow
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 7

                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 25; height: 12

                            Rectangle {
                                width: 22; height: 12; radius: 0
                                color: "transparent"
                                border.width: 1
                                border.color: root.batLow ? root.warnColor
                                            : root.redshift ? "#e5a96c" : root.dimColor

                                Rectangle {
                                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: 2 }
                                    width: Math.max(2, (parent.width - 4) * root.batPct / 100)
                                    radius: 0
                                    color: root.batLow ? root.warnColor
                                         : (root.batCharging || root.batFull) ? root.accent : root.softColor
                                }
                            }
                            Rectangle {
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                width: 2; height: 5; radius: 0
                                color: root.batLow ? root.warnColor
                                     : root.redshift ? "#e5a96c" : root.dimColor
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.batPct + "%"
                            color: root.batLow ? root.warnColor : root.batCharging ? root.accent : root.softColor
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize - 1
                        }
                    }

                    MouseArea {
                        id: batMouse
                        hoverEnabled: true
                        onContainsMouseChanged: root.batHovered = containsMouse
                        anchors { fill: parent; margins: -3 }
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.toggleRedshift()
                    }
                }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 1; height: 12; color: root.lineColor
                }

                // Guc
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: ""
                    color: root.panel === "power" ? root.warnColor : root.softColor
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: root.fontSize
                    MouseArea {
                        anchors { fill: parent; margins: -3 }
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.togglePanel("power")
                    }
                }
            }
        }
    }

    // ================= SEKIL DEGISTIREN ORTA ADA (saat / muzik / OSD / bildirim / baslatici) =================
    PanelWindow {
        id: centerWin
        screen: root.mainScreen
        WlrLayershell.layer: WlrLayer.Overlay

        property string mode: {
            if (root.panel === "launcher") return "launcher"
            if (root.osdVisible) return "osd"
            if (root.toastNotif !== null && root.panel !== "quick" && root.panel !== "calendar" && root.panel !== "media" && root.panel !== "wallpaper")
                return "toast"
            if (root.trackText.length > 0) return "music"
            return "clock"
        }
        property bool hasTrack: root.trackText.length > 0
        property bool islandShown: root.barVisible || mode === "osd" || mode === "toast" || mode === "launcher"
        property bool isCriticalToast: mode === "toast" && root.lastToast && root.lastToast.urgency === NotificationUrgency.Critical

        property int targetW: {
            if (mode === "launcher") return 440
            if (mode === "toast") return 380
            if (mode === "osd") return Math.max(250, Math.min(380, osdRow.implicitWidth + 36))
            if (mode === "music") return Math.max(150, centerMusicRow.implicitWidth + 34)
            return Math.max(140, clockRow.implicitWidth + 34)
        }
        property int targetH: {
            if (mode === "launcher") return Math.min(350, launcherCol.implicitHeight + 24)
            if (mode === "toast") return Math.max(54, toastCol.implicitHeight + 24)
            if (mode === "osd") return 36
            return root.barH
        }

        WlrLayershell.keyboardFocus: mode === "launcher" ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        onModeChanged: {
            if (mode === "launcher") {
                centerHideTimer.stop()
                launcherInput.text = ""
                launcherFocusTimer.restart()
            }
        }
        onIslandShownChanged: {
            if (islandShown) centerHideTimer.stop()
            else centerHideTimer.restart()
        }
        Timer { id: centerHideTimer; interval: 220 }
        Timer {
            id: launcherFocusTimer
            interval: 45
            onTriggered: if (centerWin.mode === "launcher") launcherInput.forceActiveFocus()
        }

        visible: islandShown || centerHideTimer.running
        anchors { top: true }
        margins { top: root.padTop }
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: 460
        implicitHeight: 380
        color: "transparent"

        // Sadece gorunur adanin alanina tiklama alir; bosluk arkadaki pencerelere gecer
        Item {
            id: centerHit
            x: morphIsland.x
            y: centerWin.islandShown ? morphIsland.y : 0
            width: centerWin.islandShown ? morphIsland.width : 0
            height: centerWin.islandShown ? morphIsland.height : 0
        }
        mask: Region { item: centerHit }

        Rectangle {
            id: morphIsland
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top }
            width: centerWin.targetW
            height: centerWin.targetH
            radius: root.radius
            clip: true
            color: {
                if (centerWin.mode === "toast" || centerWin.mode === "osd" || centerWin.mode === "launcher")
                    return root.isDark ? "#f7111111" : "#faf5f5f1"
                return islandHover.hovered ? root.hoverColor : root.bgColor
            }
            border.width: 1
            border.color: {
                if (root.trackFlash && centerWin.mode === "music") return root.fgColor
                if (centerWin.isCriticalToast) return root.warnColor
                if (centerWin.mode === "launcher" || centerWin.mode === "osd" || islandHover.hovered || root.panel === "calendar" || root.panel === "media")
                    return root.accent
                return root.lineColor
            }
            opacity: centerWin.islandShown ? 1 : 0
            transform: Translate {
                y: centerWin.islandShown ? 0 : -(root.barH + root.padTop + 14)
                Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutQuint } }
            }

            Behavior on width        { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
            Behavior on height       { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
            Behavior on opacity      { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on color        { ColorAnimation  { duration: 120 } }
            Behavior on border.color { ColorAnimation  { duration: 120 } }

            HoverHandler { id: islandHover }

            // Sol kenarda bildirim vurgu seridi (kritik = kirmizi)
            Rectangle {
                visible: centerWin.mode === "toast"
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                width: 3
                color: centerWin.isCriticalToast ? root.warnColor : root.accent
            }

            // 1) SAAT + TARIH
            Row {
                id: clockRow
                anchors.centerIn: parent
                spacing: 12
                opacity: centerWin.mode === "clock" ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 0
                    Text {
                        text: Qt.formatDateTime(clock.date, "hh")
                        color: root.fgColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize + 3
                    }
                    Text {
                        text: ":"
                        color: root.dimColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize + 3
                    }
                    Text {
                        text: Qt.formatDateTime(clock.date, "mm")
                        color: root.fgColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize + 3
                    }
                }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 1; height: 12
                    color: root.lineColor
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: islandHover.hovered
                        ? Qt.formatDateTime(clock.date, "dddd d MMMM yyyy")
                        : Qt.formatDateTime(clock.date, "ddd d MMM").toLocaleUpperCase()
                    color: islandHover.hovered ? root.fgColor : root.softColor
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize - 2
                    font.letterSpacing: islandHover.hovered ? 0 : 1
                }

                Rectangle {
                    visible: false
                    anchors.verticalCenter: parent.verticalCenter
                    width: 4; height: 4; radius: 0
                    color: root.accent
                }
            }

            // 2) MUZIK + MINI EKOLAYZER
            Row {
                id: centerMusicRow
                anchors.centerIn: parent
                spacing: 8
                opacity: centerWin.mode === "music" ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    height: 11

                    Repeater {
                        model: [
                            { minH: 3, maxH: 11, dur: 340, restH: 4 },
                            { minH: 4, maxH: 10, dur: 260, restH: 8 },
                            { minH: 3, maxH: 11, dur: 410, restH: 5 }
                        ]
                        delegate: Rectangle {
                            id: eqBar
                            property bool playing: root.player !== null && root.player.isPlaying
                            anchors.bottom: parent.bottom
                            width: 2; radius: 0
                            height: playing ? modelData.minH : modelData.restH
                            color: playing ? root.accent : root.dimColor

                            Behavior on height {
                                enabled: !eqBar.playing
                                NumberAnimation { duration: 80; easing.type: Easing.OutCubic }
                            }
                            SequentialAnimation on height {
                                running: eqBar.playing
                                loops: Animation.Infinite
                                NumberAnimation { to: modelData.maxH; duration: modelData.dur; easing.type: Easing.InOutSine }
                                NumberAnimation { to: modelData.minH; duration: modelData.dur; easing.type: Easing.InOutSine }
                            }
                        }
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.trackText
                    color: root.player && root.player.isPlaying ? root.fgColor : root.softColor
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize - 1
                    elide: Text.ElideRight
                    width: Math.min(implicitWidth, 240)
                }
            }

            // Muzik ilerleme cizgisi (alt kenarda 2 px)
            Rectangle {
                id: centerProgTrack
                visible: centerWin.mode === "music" && root.mediaLen > 0
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 1; rightMargin: 1; bottomMargin: 1 }
                height: islandSeek.containsMouse ? 4 : 2
                color: islandSeek.containsMouse ? root.trackColor : "transparent"

                Rectangle {
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                    width: parent.width * Math.max(0, Math.min(1, root.mediaPos / root.mediaLen))
                    color: root.player && root.player.isPlaying ? root.accent : root.dimColor
                    Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation  { duration: 180 } }
                }
            }

            // 3) OSD (ses / parlaklik / kafein / rahatsiz etme / gece isigi / pano)
            Row {
                id: osdRow
                anchors.centerIn: parent
                spacing: 12
                opacity: centerWin.mode === "osd" ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.osdKind
                    color: root.softColor
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize - 2
                    font.letterSpacing: 1
                }
                Rectangle {
                    visible: root.osdValue >= 0
                    anchors.verticalCenter: parent.verticalCenter
                    width: 112; height: 5; radius: 0
                    color: root.trackColor
                    Rectangle {
                        width: parent.width * Math.max(0, Math.min(1, root.osdValue))
                        height: parent.height; radius: 0
                        color: root.accent
                        Behavior on width { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.osdText
                    color: root.fgColor
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                    font.bold: true
                }
            }

            // 4) BILDIRIM (TOAST) - artirilmis okunabilirlik ve kontrast
            Column {
                id: toastCol
                x: 16
                y: 12
                width: 380 - 32
                spacing: 3
                opacity: centerWin.mode === "toast" ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                Item {
                    width: toastCol.width
                    height: 15
                    Text {
                        anchors { left: parent.left; right: dismissHint.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        text: root.lastToast && root.lastToast.appName ? root.lastToast.appName.toLocaleUpperCase() : "BİLDİRİM"
                        color: centerWin.isCriticalToast ? root.warnColor : root.accent
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 2
                        font.letterSpacing: 1
                        elide: Text.ElideRight
                    }
                    Text {
                        id: dismissHint
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: "kapat"
                        color: root.dimColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 3
                    }
                }
                Text {
                    width: toastCol.width
                    text: root.lastToast ? root.lastToast.summary : ""
                    color: root.fgColor
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                    font.bold: true
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                }
                Text {
                    visible: text.length > 0
                    width: toastCol.width
                    text: root.lastToast ? root.lastToast.body : ""
                    color: root.softColor
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize - 1
                    wrapMode: Text.WordWrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                }
            }

            // 5) YERLESIK UYGULAMA BASLATICI (DesktopEntries)
            Column {
                id: launcherCol
                x: 12
                y: 12
                width: 440 - 24
                spacing: 8
                opacity: centerWin.mode === "launcher" ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                Rectangle {
                    width: launcherCol.width
                    height: 30
                    radius: 0
                    color: root.hoverColor
                    border.width: 1
                    border.color: launcherInput.activeFocus ? root.accent : root.lineColor

                    Row {
                        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                        spacing: 8

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: ">"
                            color: root.accent
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize
                            font.bold: true
                        }

                        TextInput {
                            id: launcherInput
                            width: parent.width - 20
                            anchors.verticalCenter: parent.verticalCenter
                            color: root.fgColor
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize
                            clip: true
                            onTextChanged: root.launcherQuery = text
                            Keys.onEscapePressed: root.panel = ""
                            Keys.onDownPressed: {
                                if (launcherList.count > 0) {
                                    root.launcherIndex = Math.min(launcherList.count - 1, root.launcherIndex + 1)
                                    launcherList.positionViewAtIndex(root.launcherIndex, ListView.Contain)
                                }
                            }
                            Keys.onUpPressed: {
                                if (launcherList.count > 0) {
                                    root.launcherIndex = Math.max(0, root.launcherIndex - 1)
                                    launcherList.positionViewAtIndex(root.launcherIndex, ListView.Contain)
                                }
                            }
                            Keys.onTabPressed: {
                                if (launcherList.count > 0) {
                                    root.launcherIndex = (root.launcherIndex + 1) % launcherList.count
                                    launcherList.positionViewAtIndex(root.launcherIndex, ListView.Contain)
                                }
                            }
                            Keys.onBacktabPressed: {
                                if (launcherList.count > 0) {
                                    root.launcherIndex = (root.launcherIndex - 1 + launcherList.count) % launcherList.count
                                    launcherList.positionViewAtIndex(root.launcherIndex, ListView.Contain)
                                }
                            }
                            onAccepted: {
                                if (root.launcherApps.length > 0)
                                    root.launchEntry(root.launcherApps[Math.min(root.launcherIndex, root.launcherApps.length - 1)])
                            }

                            Text {
                                visible: launcherInput.text.length === 0
                                anchors.verticalCenter: parent.verticalCenter
                                text: "uygulama ara..."
                                color: root.dimColor
                                font.family: root.fontFamily
                                font.pixelSize: root.fontSize - 1
                            }
                        }
                    }
                }

                Rectangle { width: launcherCol.width; height: 1; color: root.lineColor }

                Text {
                    visible: root.launcherApps.length === 0
                    width: launcherCol.width
                    height: 28
                    verticalAlignment: Text.AlignVCenter
                    horizontalAlignment: Text.AlignHCenter
                    text: "eşleşen uygulama yok"
                    color: root.dimColor
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize - 1
                }

                ListView {
                    id: launcherList
                    visible: root.launcherApps.length > 0
                    width: launcherCol.width
                    height: Math.min(266, root.launcherApps.length * 38)
                    clip: true
                    spacing: 2
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.launcherApps
                    currentIndex: root.launcherIndex

                    delegate: Rectangle {
                        id: appRow
                        property bool active: index === root.launcherIndex
                        width: launcherList.width
                        height: 36
                        radius: 0
                        color: active ? root.hoverColor : "transparent"
                        border.width: active ? 1 : 0
                        border.color: root.lineColor

                        Rectangle {
                            visible: appRow.active
                            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                            width: 2
                            color: root.accent
                        }

                        Item {
                            id: appIconBox
                            anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                            width: 18; height: 18

                            Text {
                                anchors.centerIn: parent
                                visible: appIconImg.status !== Image.Ready
                                text: "󰣆"
                                color: appRow.active ? root.accent : root.dimColor
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 13
                            }
                            Image {
                                id: appIconImg
                                anchors.fill: parent
                                visible: status === Image.Ready
                                source: modelData && modelData.icon ? Quickshell.iconPath(modelData.icon) : ""
                                sourceSize: Qt.size(36, 36)
                                asynchronous: true
                                cache: true
                            }
                        }

                        Column {
                            anchors { left: appIconBox.right; leftMargin: 10; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            spacing: 0

                            Text {
                                width: parent.width
                                text: modelData ? modelData.name : ""
                                color: appRow.active ? root.fgColor : root.softColor
                                font.family: root.fontFamily
                                font.pixelSize: root.fontSize - 1
                                font.bold: appRow.active
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                            }
                            Text {
                                visible: text.length > 0
                                width: parent.width
                                text: modelData ? (modelData.genericName || modelData.comment || "") : ""
                                color: root.dimColor
                                font.family: root.fontFamily
                                font.pixelSize: root.fontSize - 3
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: root.launcherIndex = index
                            onClicked: root.launchEntry(modelData)
                        }
                    }
                }
            }

            // Saat / muzik tiklamalari
            MouseArea {
                anchors.fill: parent
                enabled: centerWin.mode === "clock" || centerWin.mode === "music"
                visible: enabled
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton) {
                        root.togglePanel("calendar")
                    } else if (mouse.button === Qt.MiddleButton) {
                        if (centerWin.hasTrack && root.player) root.player.togglePlaying()
                    } else {
                        root.togglePanel(centerWin.hasTrack ? "media" : "calendar")
                    }
                }
            }

            // Alt kenar: tikla = sarkiyi o noktaya al
            MouseArea {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 8
                visible: centerWin.mode === "music" && root.mediaLen > 0 && root.player !== null && root.player.canSeek
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: true
                id: islandSeek
                onClicked: mouse => root.seekMediaTo(mouse.x / width * root.mediaLen)
            }

            // Bildirim tiklamasi: kapat
            MouseArea {
                anchors.fill: parent
                enabled: centerWin.mode === "toast"
                visible: enabled
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toastNotif = null
            }
        }
    }

    // ================= DISARI TIKLAMA / ESC ILE PANEL KAPATMA =================
    PanelWindow {
        id: dismissWin
        screen: root.mainScreen
        visible: root.panel !== ""
        anchors { top: true; bottom: true; left: true; right: true }
        margins { top: root.winH }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: (root.panel !== "" && root.panel !== "wallpaper" && root.panel !== "calendar" && root.panel !== "quick" && root.panel !== "launcher" && root.barMode === "normal")
            ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        onVisibleChanged: if (visible) dismissCatch.forceActiveFocus()

        Item {
            id: dismissCatch
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: root.panel = ""

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onClicked: root.panel = ""
            }
        }
    }

    // ================= TAKVIM (saatin altinda, ortada) =================
    PanelWindow {
        id: calWin
        screen: root.mainScreen
        WlrLayershell.layer: WlrLayer.Overlay
        property bool shown: root.panel === "calendar"
        property int maxCardHeight: Math.max(320, (root.mainScreen ? root.mainScreen.height : 768) - root.popupTop - 20)

        WlrLayershell.keyboardFocus: shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        onShownChanged: {
            if (shown) {
                calClose.stop()
                calCard.forceActiveFocus()
            } else {
                calClose.restart()
            }
        }
        Timer { id: calClose; interval: 190 }
        visible: shown || calClose.running
        anchors { top: true }
        margins { top: root.popupTop }
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: 340
        implicitHeight: Math.min(calCol.implicitHeight + 28, maxCardHeight)
        color: "transparent"

        Rectangle {
            id: calCard
            anchors.fill: parent
            enabled: calWin.shown
            focus: true
            Keys.onEscapePressed: root.panel = ""
            radius: root.radius
            color: root.popupBg
            border.width: 1
            border.color: root.lineColor
            transformOrigin: Item.Top
            opacity: calWin.shown ? 1 : 0
            scale: calWin.shown ? 1 : 0.95
            Behavior on opacity { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }
            Behavior on scale   { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }

            Column {
                id: calCol
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 14 }
                spacing: 8

                // Ust bolum: baslik + gun adlari + ay izgarasi (tekerlek sadece buradan ay degistirir)
                Item {
                    width: calCol.width
                    height: calNavCol.implicitHeight

                    Column {
                        id: calNavCol
                        width: parent.width
                        spacing: 7

                        Item {
                            width: calNavCol.width
                            height: 26

                            Text {
                                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                text: "‹"
                                color: root.softColor
                                font.family: root.fontFamily
                                font.pixelSize: root.fontSize + 6
                                MouseArea {
                                    anchors { fill: parent; margins: -6 }
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.calOffset -= 1
                                }
                            }

                            Text {
                                anchors.centerIn: parent
                                text: Qt.formatDate(root.calFirst, "MMMM yyyy")
                                color: root.fgColor
                                font.family: root.fontFamily
                                font.pixelSize: root.fontSize
                                font.bold: true
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.calOffset = 0
                                        root.calSelectedKey = root.calDateKey(clock.date)
                                    }
                                }
                            }

                            Row {
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                spacing: 10

                                Rectangle {
                                    visible: root.calOffset !== 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: todayBtnTxt.implicitWidth + 10
                                    height: 18
                                    radius: 0
                                    color: todayBtnMouse.containsMouse ? root.hoverColor : "transparent"
                                    border.width: 1
                                    border.color: todayBtnMouse.containsMouse ? root.accent : root.lineColor

                                    Text {
                                        id: todayBtnTxt
                                        anchors.centerIn: parent
                                        text: "bugün"
                                        color: root.softColor
                                        font.family: root.fontFamily
                                        font.pixelSize: root.fontSize - 3
                                    }
                                    MouseArea {
                                        id: todayBtnMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.calOffset = 0
                                            root.calSelectedKey = root.calDateKey(clock.date)
                                        }
                                    }
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "›"
                                    color: root.softColor
                                    font.family: root.fontFamily
                                    font.pixelSize: root.fontSize + 6
                                    MouseArea {
                                        anchors { fill: parent; margins: -6 }
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.calOffset += 1
                                    }
                                }
                            }
                        }

                        // Gun adlari (pazartesi baslar: Pzt, Sal, ...)
                        Row {
                            width: calNavCol.width
                            Repeater {
                                model: 7
                                delegate: Text {
                                    width: calNavCol.width / 7
                                    horizontalAlignment: Text.AlignHCenter
                                    text: Qt.locale().dayName((index + 1) % 7, Locale.ShortFormat)
                                    color: root.dimColor
                                    font.family: root.fontFamily
                                    font.pixelSize: root.fontSize - 2
                                }
                            }
                        }

                        // Gun izgarasi (6 x 7)
                        Grid {
                            width: calNavCol.width
                            columns: 7
                            rowSpacing: 2

                            Repeater {
                                model: 42
                                delegate: Rectangle {
                                    id: dayCell
                                    property var d: new Date(root.calFirst.getFullYear(), root.calFirst.getMonth(),
                                                             1 - ((root.calFirst.getDay() + 6) % 7) + index)
                                    property bool inMonth: d.getMonth() === root.calFirst.getMonth()
                                    property bool isToday: root.calDateKey(d) === root.calDateKey(clock.date)

                                    width: calNavCol.width / 7
                                    height: 30
                                    color: isToday ? root.fgColor : "transparent"

                                    Text {
                                        anchors.centerIn: parent
                                        text: dayCell.d.getDate()
                                        color: dayCell.isToday ? (root.isDark ? "#101010" : "#ffffff")
                                             : dayCell.inMonth ? root.softColor : root.dimColor
                                        opacity: dayCell.inMonth || dayCell.isToday ? 1.0 : 0.4
                                        font.family: root.fontFamily
                                        font.pixelSize: root.fontSize - 1
                                        font.bold: dayCell.isToday
                                    }
                                }
                            }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.NoButton
                        onWheel: wheel => root.calOffset += (wheel.angleDelta.y > 0 ? -1 : 1)
                    }
                }

                Rectangle { width: calCol.width; height: 1; color: root.lineColor; visible: root.tytDaysLeft >= 0 }

                // TYT geri sayimi
                Row {
                    visible: root.tytDaysLeft >= 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 10

                    Text {
                        id: tytNum
                        text: root.tytDaysLeft === 0 ? "bugün" : root.tytDaysLeft
                        color: root.fgColor
                        font.family: root.fontFamily
                        font.pixelSize: 36
                        font.bold: true
                    }
                    Text {
                        anchors.verticalCenter: tytNum.verticalCenter
                        text: root.tytDaysLeft === 0 ? "TYT" : "gün kaldı\nTYT · 19 Haziran"
                        color: root.dimColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 1
                    }
                }
            }
        }
    }

    // ================= EKRAN + SES PANELI =================
    PanelWindow {
        id: dispWin
        screen: root.mainScreen
        WlrLayershell.layer: WlrLayer.Overlay
        property bool shown: root.panel === "display"
        property int maxCardHeight: Math.max(260, (root.mainScreen ? root.mainScreen.height : 768) - root.popupTop - 24)
        onShownChanged: if (shown) dispClose.stop(); else dispClose.restart()
        Timer { id: dispClose; interval: 190 }
        visible: shown || dispClose.running
        anchors { top: true; right: true }
        margins { top: root.popupTop; right: root.padSide }
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: 360
        implicitHeight: Math.min(dispCol.implicitHeight + 32, maxCardHeight)
        color: "transparent"

        Rectangle {
            id: dispCard
            anchors.fill: parent
            enabled: dispWin.shown
            radius: root.radius
            color: root.popupBg
            border.width: 1
            border.color: root.lineColor
            transformOrigin: Item.TopRight
            opacity: dispWin.shown ? 1 : 0
            scale: dispWin.shown ? 1 : 0.95
            Behavior on opacity { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }
            Behavior on scale   { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }

            Flickable {
                id: dispFlick
                anchors { fill: parent; margins: 16 }
                contentWidth: width
                contentHeight: dispCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: dispCol
                    width: dispFlick.width
                    spacing: 12

                    Item {
                        width: dispCol.width
                        height: 16
                        Text {
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            text: "DISPLAYS"
                            color: root.dimColor
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize - 2
                            font.letterSpacing: 1
                        }
                        Text {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            text: "duvar kağıdını eşitle"
                            color: root.accent
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize - 2
                            MouseArea {
                                anchors { fill: parent; margins: -3 }
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.syncWallpaper()
                            }
                        }
                    }

                    // ---- Her monitor icin ----
                    Repeater {
                        model: root.monData
                        delegate: Column {
                            id: monBlock
                            property var m: modelData
                            property bool isPrimary: m.name === root.primaryName
                            property var modes: root.modeList(m)
                            property var rates: root.rateList(m)
                            width: dispCol.width
                            spacing: 7

                            Item {
                                width: monBlock.width
                                height: 16
                                Text {
                                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                    text: monBlock.m.name + (monBlock.isPrimary ? "  (ana)" : "")
                                    color: root.fgColor
                                    font.family: root.fontFamily
                                    font.pixelSize: root.fontSize
                                    font.bold: true
                                }
                                Text {
                                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                    text: monBlock.m.width + "x" + monBlock.m.height + "  ×" + monBlock.m.scale
                                    color: root.dimColor
                                    font.family: root.fontFamily
                                    font.pixelSize: root.fontSize - 1
                                }
                            }

                            Flow {
                                visible: !monBlock.isPrimary
                                width: monBlock.width
                                spacing: 14
                                Repeater {
                                    model: [
                                        { label: "yansıt", act: "mirror" }, { label: "sağ", act: "right" },
                                        { label: "sol", act: "left" },     { label: "üst", act: "up" },
                                        { label: "alt", act: "down" },     { label: "sıfırla", act: "reset" }
                                    ]
                                    delegate: Text {
                                        text: modelData.label
                                        color: modelData.act === "reset" ? root.warnColor : root.softColor
                                        font.family: root.fontFamily
                                        font.pixelSize: root.fontSize - 1
                                        MouseArea {
                                            anchors { fill: parent; margins: -3 }
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.monAction(monBlock.m, modelData.act, 0)
                                        }
                                    }
                                }
                            }

                            Row {
                                spacing: 12
                                Text {
                                    text: "ölçek"
                                    color: root.dimColor
                                    font.family: root.fontFamily
                                    font.pixelSize: root.fontSize - 1
                                }
                                Text {
                                    text: "−"
                                    color: root.accent
                                    font.family: root.fontFamily
                                    font.pixelSize: root.fontSize + 2
                                    MouseArea {
                                        anchors { fill: parent; margins: -4 }
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.monAction(monBlock.m, "scale", -0.25)
                                    }
                                }
                                Text {
                                    text: monBlock.m.scale
                                    color: root.fgColor
                                    font.family: root.fontFamily
                                    font.pixelSize: root.fontSize - 1
                                }
                                Text {
                                    text: "+"
                                    color: root.accent
                                    font.family: root.fontFamily
                                    font.pixelSize: root.fontSize + 2
                                    MouseArea {
                                        anchors { fill: parent; margins: -4 }
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.monAction(monBlock.m, "scale", 0.25)
                                    }
                                }
                            }

                            Flow {
                                width: monBlock.width
                                spacing: 12
                                Repeater {
                                    model: monBlock.modes
                                    delegate: Text {
                                        property bool cur: modelData.label === monBlock.m.width + "x" + monBlock.m.height
                                        text: modelData.label
                                        color: cur ? root.accent : root.softColor
                                        font.family: root.fontFamily
                                        font.pixelSize: root.fontSize - 2
                                        font.bold: cur
                                        MouseArea {
                                            anchors { fill: parent; margins: -3 }
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.monAction(monBlock.m, "mode", modelData.mode)
                                        }
                                    }
                                }
                            }

                            Flow {
                                visible: monBlock.rates.length > 1
                                width: monBlock.width
                                spacing: 12
                                Repeater {
                                    model: monBlock.rates
                                    delegate: Text {
                                        property bool cur: Math.abs(modelData.hz - monBlock.m.refreshRate) < 0.5
                                        text: modelData.label
                                        color: cur ? root.accent : root.softColor
                                        font.family: root.fontFamily
                                        font.pixelSize: root.fontSize - 2
                                        font.bold: cur
                                        MouseArea {
                                            anchors { fill: parent; margins: -3 }
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.monAction(monBlock.m, "mode", modelData.mode)
                                        }
                                    }
                                }
                            }

                            Rectangle { width: monBlock.width; height: 1; color: root.lineColor }
                        }
                    }

                    // ---- Ses cikislari ----
                    Text {
                        text: "AUDIO OUTPUT"
                        color: root.dimColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 2
                        font.letterSpacing: 1
                    }

                    Repeater {
                        model: root.sinkNodes
                        delegate: Column {
                            id: sinkBlock
                            property var node: modelData
                            property bool isDefault: root.sink === node
                            property real v: node.audio ? node.audio.volume : 0
                            property bool mt: node.audio ? node.audio.muted : false
                            width: dispCol.width
                            spacing: 6

                            Item {
                                width: sinkBlock.width
                                height: 16
                                Text {
                                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                    width: parent.width - 120
                                    text: (root.isExtSink(sinkBlock.node) ? "▣ " : "") + (sinkBlock.node.description || sinkBlock.node.name)
                                    color: sinkBlock.isDefault ? root.fgColor : root.softColor
                                    font.family: root.fontFamily
                                    font.pixelSize: root.fontSize - 1
                                    font.bold: sinkBlock.isDefault
                                    elide: Text.ElideRight
                                }
                                Row {
                                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                    spacing: 12
                                    Text {
                                        text: sinkBlock.mt ? "unmute" : "mute"
                                        color: root.softColor
                                        font.family: root.fontFamily
                                        font.pixelSize: root.fontSize - 2
                                        MouseArea {
                                            anchors { fill: parent; margins: -3 }
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: if (sinkBlock.node.audio) sinkBlock.node.audio.muted = !sinkBlock.node.audio.muted
                                        }
                                    }
                                    Text {
                                        text: sinkBlock.isDefault ? "● varsayılan" : "varsayılan yap"
                                        color: sinkBlock.isDefault ? root.accent : root.softColor
                                        font.family: root.fontFamily
                                        font.pixelSize: root.fontSize - 2
                                        MouseArea {
                                            anchors { fill: parent; margins: -3 }
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: Pipewire.preferredDefaultAudioSink = sinkBlock.node
                                        }
                                    }
                                }
                            }

                            Item {
                                width: sinkBlock.width
                                height: 16
                                Rectangle {
                                    id: sTrack
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width
                                    height: 5
                                    radius: 0
                                    color: root.trackColor
                                    Rectangle {
                                        width: parent.width * (sinkBlock.mt ? 0 : Math.min(sinkBlock.v, 1))
                                        height: parent.height
                                        radius: 0
                                        color: sinkBlock.mt ? root.dimColor : root.accent
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    function setV(x) {
                                        if (sinkBlock.node.audio)
                                            sinkBlock.node.audio.volume = Math.max(0, Math.min(1.0, x / width))
                                    }
                                    onPressed: mouse => setV(mouse.x)
                                    onPositionChanged: mouse => { if (pressed) setV(mouse.x) }
                                    onWheel: wheel => {
                                        if (sinkBlock.node.audio)
                                            sinkBlock.node.audio.volume = Math.max(0, Math.min(1.0, sinkBlock.v + (wheel.angleDelta.y > 0 ? 0.05 : -0.05)))
                                    }
                                }
                            }
                        }
                    }

                    // ---- Uygulama bazli ses yonlendirme ----
                    Rectangle { width: dispCol.width; height: 1; color: root.lineColor }

                    Item {
                        width: dispCol.width
                        height: 16
                        Text {
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            text: root.paInputs.length > 0 ? "APP AUDIO (" + root.paInputs.length + ")" : "APP AUDIO"
                            color: root.dimColor
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize - 2
                            font.letterSpacing: 1
                        }
                        Text {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            text: "yenile"
                            color: root.accent
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize - 2
                            MouseArea {
                                anchors { fill: parent; margins: -3 }
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.refreshAudioStreams()
                            }
                        }
                    }

                    Text {
                        visible: root.paError.length > 0
                        width: dispCol.width
                        text: root.paError
                        color: root.warnColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 2
                        wrapMode: Text.WordWrap
                    }

                    Text {
                        visible: root.paError.length === 0 && root.paInputs.length === 0
                        text: "şu an ses oynatan uygulama yok"
                        color: root.dimColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 1
                    }

                    Repeater {
                        model: root.paInputs
                        delegate: Column {
                            id: appBlock
                            property var inp: modelData
                            width: dispCol.width
                            spacing: 6

                            Item {
                                width: appBlock.width
                                height: 16
                                Text {
                                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                    width: parent.width - 58
                                    text: root.paInputTitle(appBlock.inp)
                                    color: appBlock.inp.mute ? root.dimColor : root.fgColor
                                    font.family: root.fontFamily
                                    font.pixelSize: root.fontSize - 1
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                }
                                Text {
                                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                    text: appBlock.inp.mute ? "unmute" : "mute"
                                    color: appBlock.inp.mute ? root.warnColor : root.softColor
                                    font.family: root.fontFamily
                                    font.pixelSize: root.fontSize - 2
                                    MouseArea {
                                        anchors { fill: parent; margins: -3 }
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.toggleAppMute(appBlock.inp.index)
                                    }
                                }
                            }

                            Flow {
                                width: appBlock.width
                                spacing: 6
                                Repeater {
                                    model: root.paSinks
                                    delegate: Rectangle {
                                        id: sinkChip
                                        property var sinkObj: modelData
                                        property bool isCurrent: appBlock.inp.sink === sinkObj.index
                                        width: sinkChipText.implicitWidth + 14
                                        height: 22
                                        radius: root.radius
                                        color: isCurrent
                                            ? (root.isDark ? "#2a2a2a" : "#e2e2dc")
                                            : (sinkChipMouse.containsMouse ? root.hoverColor : "transparent")
                                        border.width: 1
                                        border.color: isCurrent ? root.accent : (sinkChipMouse.containsMouse ? root.softColor : root.lineColor)

                                        Text {
                                            id: sinkChipText
                                            anchors.centerIn: parent
                                            text: (root.isExtPaSink(sinkChip.sinkObj) ? "▣ " : "") + root.paSinkShortName(sinkChip.sinkObj)
                                            color: sinkChip.isCurrent ? root.fgColor : root.softColor
                                            font.family: root.fontFamily
                                            font.pixelSize: root.fontSize - 2
                                            font.bold: sinkChip.isCurrent
                                        }

                                        MouseArea {
                                            id: sinkChipMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.moveAppToSink(appBlock.inp.index, sinkChip.sinkObj.name)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                visible: dispFlick.contentHeight > dispFlick.height
                anchors { right: parent.right; rightMargin: 3 }
                width: 2
                opacity: 0.92
                y: dispFlick.contentHeight > 0
                    ? 16 + Math.max(0, Math.min(dispFlick.height - height, (dispFlick.contentY / dispFlick.contentHeight) * dispFlick.height))
                    : 16
                height: dispFlick.contentHeight > 0
                    ? Math.max(20, (dispFlick.height / dispFlick.contentHeight) * dispFlick.height)
                    : 0
                color: root.dimColor
            }
        }
    }

    // ================= HIZLI AYARLAR + BILDIRIM PANELI =================
    PanelWindow {
        id: quickWin
        screen: root.mainScreen
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        property bool shown: root.panel === "quick"
        onShownChanged: {
            if (shown) {
                quickClose.stop()
                if (root.clipFocusPending) {
                    root.quickTab = "clip"
                    if (root.clipItems.length > 0) clipFocusTimer.restart()
                } else {
                    quickCard.forceActiveFocus()
                }
            } else {
                quickClose.restart()
            }
        }
        Timer { id: quickClose; interval: 190 }
        visible: shown || quickClose.running
        anchors { top: true; left: true }
        margins { top: root.popupTop; left: root.padSide }
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: 344
        implicitHeight: quickCol.implicitHeight + 28
        color: "transparent"

        Rectangle {
            id: quickCard
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: root.panel = ""
            enabled: quickWin.shown
            radius: root.radius
            color: root.popupBg
            border.width: 1
            border.color: root.lineColor
            transformOrigin: Item.TopLeft
            opacity: quickWin.shown ? 1 : 0
            scale: quickWin.shown ? 1 : 0.96
            Behavior on opacity { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
            Behavior on scale   { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

            Column {
                id: quickCol
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 14 }
                spacing: 10

                // UST SATIR: Baslik + Renk Damlaligi + Pil
                Item {
                    width: quickCol.width
                    height: 20

                    Row {
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        spacing: 8
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "HIZLI AYARLAR"
                            color: root.dimColor
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize - 2
                            font.letterSpacing: 1
                        }
                        Rectangle {
                            width: 22; height: 18; radius: 0
                            color: pickMouse.containsMouse ? root.hoverColor : "transparent"
                            border.width: 1
                            border.color: pickMouse.containsMouse ? root.accent : root.lineColor
                            Text {
                                anchors.centerIn: parent
                                text: "\uf1fb"
                                color: pickMouse.containsMouse ? root.fgColor : root.softColor
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: root.fontSize - 2
                            }
                            MouseArea {
                                id: pickMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.panel = ""
                                    Quickshell.execDetached(["sh", root.scriptDir + "pick-color.sh"])
                                }
                            }
                        }
                    }

                    Text {
                        visible: root.batInfo.length > 0
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: root.batInfo
                        color: root.batLow ? root.warnColor : root.softColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 2
                    }
                }

                // HIZLI ANAHTARLAR (2 sutun, sol vurgu seritli)
                Grid {
                    columns: 3
                    spacing: 6
                    Repeater {
                        model: root.quickChips
                        delegate: Rectangle {
                            width: (quickCol.width - 12) / 3
                            height: 42
                            radius: 0
                            color: modelData.active
                                ? (chipMouse.containsMouse ? root.hoverColor : (root.isDark ? "#1e1e1e" : "#e6e6e0"))
                                : (chipMouse.containsMouse ? root.hoverColor : "transparent")
                            border.width: 1
                            border.color: modelData.active ? root.accent : root.lineColor
                            Behavior on color        { ColorAnimation { duration: 90 } }
                            Behavior on border.color { ColorAnimation { duration: 90 } }

                            Rectangle {
                                visible: modelData.active
                                anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                                width: 2
                                color: root.accent
                            }

                            Column {
                                anchors { left: parent.left; leftMargin: 10; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                spacing: 1
                                Text {
                                    width: parent.width
                                    text: modelData.label
                                    color: modelData.active ? root.fgColor : root.softColor
                                    font.family: root.fontFamily
                                    font.pixelSize: root.fontSize - 1
                                    font.bold: modelData.active
                                    elide: Text.ElideRight
                                }
                                Text {
                                    width: parent.width
                                    text: modelData.sub
                                    color: modelData.active ? root.accent : root.dimColor
                                    font.family: root.fontFamily
                                    font.pixelSize: root.fontSize - 3
                                    elide: Text.ElideRight
                                }
                            }
                            MouseArea {
                                id: chipMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.quickAction(modelData.key)
                            }
                        }
                    }
                }

                // KAYDIRICILAR: Ses + Parlaklik (kompakt)
                Column {
                    width: quickCol.width
                    spacing: 8

                    // Ses
                    Item {
                        width: quickCol.width
                        height: 22
                        Text {
                            id: qVolIcon
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            width: 18
                            text: root.muted ? "󰖁" : "󰕾"
                            color: root.muted ? root.dimColor : root.accent
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: root.fontSize + 1
                            MouseArea {
                                anchors { fill: parent; margins: -3 }
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleMute()
                            }
                        }
                        Item {
                            anchors { left: qVolIcon.right; leftMargin: 8; right: qVolPct.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            height: 18
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width; height: 4; color: root.trackColor
                                Rectangle {
                                    width: parent.width * (root.muted ? 0 : Math.max(0, Math.min(1, root.vol)))
                                    height: parent.height; color: root.muted ? root.dimColor : root.accent
                                }
                            }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                x: Math.max(0, Math.min(parent.width - width, parent.width * (root.muted ? 0 : Math.min(1, root.vol)) - width / 2))
                                width: 8; height: 10; color: root.fgColor
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onPressed: mouse => root.setVolume(mouse.x / width)
                                onPositionChanged: mouse => { if (pressed) root.setVolume(mouse.x / width) }
                                onWheel: wheel => root.changeVolume(wheel.angleDelta.y > 0 ? 0.05 : -0.05)
                            }
                        }
                        Text {
                            id: qVolPct
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            width: 34; horizontalAlignment: Text.AlignRight
                            text: root.muted ? "off" : Math.round(root.vol * 100) + "%"
                            color: root.muted ? root.dimColor : root.fgColor
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize - 2
                        }
                    }

                    // Parlaklik (brightnessctl yoksa gizli)
                    Item {
                        visible: root.brightness >= 0
                        width: quickCol.width
                        height: 22
                        Text {
                            id: qBriIcon
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            width: 18
                            text: "󰃠"
                            color: root.accent
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: root.fontSize + 1
                        }
                        Item {
                            anchors { left: qBriIcon.right; leftMargin: 8; right: qBriPct.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            height: 18
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width; height: 4; color: root.trackColor
                                Rectangle {
                                    width: parent.width * Math.max(0, root.brightness)
                                    height: parent.height; color: root.accent
                                }
                            }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                x: Math.max(0, Math.min(parent.width - width, parent.width * Math.max(0, root.brightness) - width / 2))
                                width: 8; height: 10; color: root.fgColor
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onPressed: mouse => root.setBrightness(mouse.x / width)
                                onPositionChanged: mouse => { if (pressed) root.setBrightness(mouse.x / width) }
                                onWheel: wheel => root.setBrightness(root.brightness + (wheel.angleDelta.y > 0 ? 0.05 : -0.05))
                            }
                        }
                        Text {
                            id: qBriPct
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            width: 34; horizontalAlignment: Text.AlignRight
                            text: Math.round(root.brightness * 100) + "%"
                            color: root.fgColor
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize - 2
                        }
                    }
                }

                // Sistem durumu (ince tek satir)
                Text {
                    visible: root.statsText.length > 0
                    width: quickCol.width
                    text: root.statsText
                    color: root.dimColor
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize - 3
                    elide: Text.ElideRight
                }

                // TRAY: sol tik = ac, sag tik = menu, orta tik = ikincil eylem
                Column {
                    id: trayBox
                    width: quickCol.width
                    spacing: 6
                    visible: SystemTray.items.values.length > 0

                    property var openItem: null      // menusu acik olan tray ogesi
                    property var subMenus: []        // acilan alt menu zinciri
                    // Uygulama kapanirsa menusu de kapansin
                    property bool menuOpen: openItem !== null && SystemTray.items.values.indexOf(openItem) >= 0

                    function closeMenu() { subMenus = []; openItem = null }
                    function toggleMenu(item) {
                        var same = openItem === item
                        closeMenu()
                        if (!same && item.hasMenu) openItem = item
                    }

                    Connections {
                        target: root
                        function onPanelChanged() { trayBox.closeMenu() }
                    }

                    Flow {
                        width: parent.width
                        spacing: 6
                        Repeater {
                            model: SystemTray.items
                            delegate: Rectangle {
                                id: trayBtn
                                width: 30; height: 30; radius: 0
                                property bool current: trayBox.openItem === modelData
                                color: trayMouse.containsMouse || current ? root.hoverColor : "transparent"
                                border.width: 1
                                border.color: current ? root.accent : root.lineColor

                                Image {
                                    anchors.centerIn: parent
                                    width: 16; height: 16
                                    sourceSize.width: 32; sourceSize.height: 32
                                    source: modelData.icon
                                }
                                MouseArea {
                                    id: trayMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: mouse => {
                                        if (mouse.button === Qt.MiddleButton) modelData.secondaryActivate()
                                        // nm-applet sol tikta bir sey yapmaz, menusunu ac
                                        else if (mouse.button === Qt.RightButton || modelData.onlyMenu || modelData.id === "nm-applet")
                                            trayBox.toggleMenu(modelData)
                                        else { modelData.activate(); root.panel = "" }
                                    }
                                }
                            }
                        }
                    }

                    QsMenuOpener {
                        id: trayOpener
                        menu: !trayBox.menuOpen ? null
                            : trayBox.subMenus.length > 0 ? trayBox.subMenus[trayBox.subMenus.length - 1]
                            : trayBox.openItem.menu
                    }

                    // Menu: panelin icinde acilir, uzunsa kaydirilir
                    Rectangle {
                        visible: trayBox.menuOpen
                        width: parent.width
                        height: Math.min(menuCol.implicitHeight, 190) + 8
                        color: "transparent"
                        border.width: 1
                        border.color: root.lineColor

                        Flickable {
                            anchors { fill: parent; margins: 4 }
                            clip: true
                            contentWidth: width
                            contentHeight: menuCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds

                            Column {
                                id: menuCol
                                width: parent.width

                                // Alt menuden geri don
                                Rectangle {
                                    visible: trayBox.subMenus.length > 0
                                    width: parent.width; height: 24
                                    color: backMouse.containsMouse ? root.hoverColor : "transparent"
                                    Text {
                                        anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                                        text: "‹ geri"
                                        color: root.dimColor
                                        font.family: root.fontFamily
                                        font.pixelSize: root.fontSize - 2
                                    }
                                    MouseArea {
                                        id: backMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: trayBox.subMenus = trayBox.subMenus.slice(0, -1)
                                    }
                                }

                                Repeater {
                                    model: trayOpener.children
                                    delegate: Rectangle {
                                        width: menuCol.width
                                        height: modelData.isSeparator ? 7 : 24
                                        color: !modelData.isSeparator && modelData.enabled && entryMouse.containsMouse
                                             ? root.hoverColor : "transparent"

                                        Rectangle {
                                            visible: modelData.isSeparator
                                            anchors.centerIn: parent
                                            width: parent.width - 8; height: 1
                                            color: root.lineColor
                                        }
                                        Text {
                                            visible: !modelData.isSeparator
                                            anchors { left: parent.left; leftMargin: 8; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                            text: (modelData.checkState === Qt.Checked ? "✓ " : "") + modelData.text
                                                  + (modelData.hasChildren ? "  ›" : "")
                                            color: modelData.enabled ? root.softColor : root.dimColor
                                            font.family: root.fontFamily
                                            font.pixelSize: root.fontSize - 2
                                            elide: Text.ElideRight
                                        }
                                        MouseArea {
                                            id: entryMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            enabled: !modelData.isSeparator && modelData.enabled
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (modelData.hasChildren) trayBox.subMenus = trayBox.subMenus.concat([modelData])
                                                else { modelData.triggered(); root.panel = "" }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle { width: quickCol.width; height: 1; color: root.lineColor }

                // SEKME CUBUGU: PANO | BILDIRIMLER
                Item {
                    width: quickCol.width
                    height: 24

                    Row {
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        spacing: 6

                        Rectangle {
                            width: tabClipTxt.implicitWidth + 16; height: 22
                            color: root.quickTab === "clip" ? root.hoverColor : "transparent"
                            border.width: 1
                            border.color: root.quickTab === "clip" ? root.accent : root.lineColor
                            Text {
                                id: tabClipTxt
                                anchors.centerIn: parent
                                text: root.clipItems.length > 0 ? "Pano (" + root.clipItems.length + ")" : "Pano"
                                color: root.quickTab === "clip" ? root.fgColor : root.dimColor
                                font.family: root.fontFamily
                                font.pixelSize: root.fontSize - 2
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.quickTab = "clip"
                            }
                        }

                        Rectangle {
                            width: tabNotifTxt.implicitWidth + 16; height: 22
                            color: root.quickTab === "notif" ? root.hoverColor : "transparent"
                            border.width: 1
                            border.color: root.quickTab === "notif" ? root.accent : root.lineColor
                            Text {
                                id: tabNotifTxt
                                anchors.centerIn: parent
                                text: root.notifCount > 0 ? "Bildirim (" + root.notifCount + ")" : "Bildirim"
                                color: root.quickTab === "notif" ? root.fgColor : root.dimColor
                                font.family: root.fontFamily
                                font.pixelSize: root.fontSize - 2
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.quickTab = "notif"
                            }
                        }
                    }

                    Row {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: 8
                        Text {
                            visible: root.quickTab === "clip"
                            text: "yenile"
                            color: root.softColor
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize - 2
                            MouseArea {
                                anchors { fill: parent; margins: -3 }
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.refreshClips()
                            }
                        }
                        Text {
                            visible: (root.quickTab === "clip" && root.clipItems.length > 0) || (root.quickTab === "notif" && root.notifCount > 0)
                            text: "temizle"
                            color: root.accent
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize - 2
                            MouseArea {
                                anchors { fill: parent; margins: -3 }
                                cursorShape: Qt.PointingHandCursor
                                onClicked: if (root.quickTab === "clip") root.wipeClips(); else root.clearNotifs()
                            }
                        }
                    }
                }

                // SEKME 1: PANO GECMISI
                Column {
                    visible: root.quickTab === "clip"
                    width: quickCol.width
                    spacing: 6

                    Rectangle {
                        visible: root.clipItems.length > 0
                        width: quickCol.width
                        height: 24
                        color: root.hoverColor
                        border.width: 1
                        border.color: clipSearchInput.activeFocus ? root.accent : root.lineColor

                        TextInput {
                            id: clipSearchInput
                            anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                            verticalAlignment: TextInput.AlignVCenter
                            color: root.fgColor
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize - 1
                            clip: true
                            onTextChanged: root.clipFilter = text
                            Keys.onReturnPressed: if (root.filteredClipItems.length > 0) root.selectClip(root.filteredClipItems[0])
                            Keys.onEnterPressed: if (root.filteredClipItems.length > 0) root.selectClip(root.filteredClipItems[0])
                            Keys.onEscapePressed: {
                                if (text.length > 0) text = ""
                                else root.panel = ""
                            }
                            Text {
                                visible: clipSearchInput.text.length === 0
                                anchors.verticalCenter: parent.verticalCenter
                                text: "panoda ara..."
                                color: root.dimColor
                                font.family: root.fontFamily
                                font.pixelSize: root.fontSize - 2
                            }
                        }
                    }

                    Text {
                        visible: root.filteredClipItems.length === 0
                        text: root.clipItems.length === 0 ? "pano geçmişi boş" : "eşleşen kayıt yok"
                        color: root.dimColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 2
                    }

                    Item {
                        visible: root.filteredClipItems.length > 0
                        width: quickCol.width
                        height: Math.min(clipListCol.implicitHeight, 190)

                        Flickable {
                            id: clipFlick
                            anchors.fill: parent
                            contentWidth: width
                            contentHeight: clipListCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            Column {
                                id: clipListCol
                                width: clipFlick.width
                                spacing: 4
                                Repeater {
                                    model: root.filteredClipItems
                                    delegate: Rectangle {
                                        property string rawEntry: modelData
                                        property string cleanEntry: {
                                            var tabIdx = rawEntry.indexOf("\t")
                                            var body = tabIdx >= 0 ? rawEntry.substring(tabIdx + 1) : rawEntry
                                            return body.replace(/\s+/g, " ").trim()
                                        }
                                        width: clipListCol.width
                                        height: 24
                                        color: clipItemMouse.containsMouse ? root.hoverColor : "transparent"
                                        border.width: 1
                                        border.color: clipItemMouse.containsMouse ? root.accent : "transparent"
                                        Text {
                                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 8 }
                                            text: parent.cleanEntry
                                            color: clipItemMouse.containsMouse ? root.fgColor : root.softColor
                                            font.family: root.fontFamily
                                            font.pixelSize: root.fontSize - 2
                                            elide: Text.ElideRight
                                            textFormat: Text.PlainText
                                        }
                                        MouseArea {
                                            id: clipItemMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.selectClip(parent.rawEntry)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // SEKME 2: BILDIRIM MERKEZI
                Column {
                    visible: root.quickTab === "notif"
                    width: quickCol.width
                    spacing: 6

                    Text {
                        visible: root.notifCount === 0
                        text: "bildirim yok"
                        color: root.dimColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 2
                    }

                    Item {
                        visible: root.notifCount > 0
                        width: quickCol.width
                        height: Math.min(notifListCol.implicitHeight, 210)

                        Flickable {
                            id: notifFlick
                            anchors.fill: parent
                            contentWidth: width
                            contentHeight: notifListCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            Column {
                                id: notifListCol
                                width: notifFlick.width
                                spacing: 6
                                Repeater {
                                    model: root.notifCount
                                    delegate: Rectangle {
                                        property var n: root.notifList[root.notifCount - 1 - index]
                                        width: notifListCol.width
                                        height: entryCol.implicitHeight + 12
                                        color: root.hoverColor
                                        border.width: 1
                                        border.color: root.lineColor
                                        Column {
                                            id: entryCol
                                            x: 10; y: 6
                                            width: parent.width - 20
                                            spacing: 2
                                            Item {
                                                width: entryCol.width
                                                height: appLabel.implicitHeight
                                                Text {
                                                    id: appLabel
                                                    text: n ? n.appName : ""
                                                    color: root.accent
                                                    font.family: root.fontFamily
                                                    font.pixelSize: root.fontSize - 2
                                                }
                                                Text {
                                                    anchors.right: parent.right
                                                    text: "×"
                                                    color: root.softColor
                                                    font.family: root.fontFamily
                                                    font.pixelSize: root.fontSize - 1
                                                    MouseArea {
                                                        anchors { fill: parent; margins: -4 }
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: if (n) n.dismiss()
                                                    }
                                                }
                                            }
                                            Text {
                                                width: entryCol.width
                                                text: n ? n.summary : ""
                                                color: root.fgColor
                                                font.family: root.fontFamily
                                                font.pixelSize: root.fontSize - 1
                                                font.bold: true
                                                elide: Text.ElideRight
                                                textFormat: Text.PlainText
                                            }
                                            Text {
                                                visible: text.length > 0
                                                width: entryCol.width
                                                text: n ? n.body : ""
                                                color: root.dimColor
                                                font.family: root.fontFamily
                                                font.pixelSize: root.fontSize - 2
                                                wrapMode: Text.WordWrap
                                                maximumLineCount: 2
                                                elide: Text.ElideRight
                                                textFormat: Text.PlainText
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ================= SES PANELI =================
    PanelWindow {
        id: volWin
        screen: root.mainScreen
        WlrLayershell.layer: WlrLayer.Overlay
        property bool shown: root.panel === "volume"
        onShownChanged: if (shown) volClose.stop(); else volClose.restart()
        Timer { id: volClose; interval: 190 }
        visible: shown || volClose.running
        anchors { top: true; right: true }
        margins { top: root.popupTop; right: root.padSide }
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: 240
        implicitHeight: volCol.implicitHeight + 32
        color: "transparent"

        Rectangle {
            id: volCard
            anchors.fill: parent
            enabled: volWin.shown
            radius: root.radius
            color: root.popupBg
            border.width: 1
            border.color: root.lineColor
            transformOrigin: Item.TopRight
            opacity: volWin.shown ? 1 : 0
            scale: volWin.shown ? 1 : 0.95
            Behavior on opacity { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }
            Behavior on scale   { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }

            Column {
                id: volCol
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 16 }
                spacing: 12

                Item {
                    width: volCol.width
                    height: 16
                    Text {
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        text: "VOLUME"
                        color: root.dimColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 2
                        font.letterSpacing: 1
                    }
                    Text {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: root.muted ? "mute" : Math.round(root.vol * 100) + "%"
                        color: root.fgColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize
                        font.bold: true
                    }
                }

                // Surukle-birak slider
                Item {
                    width: volCol.width
                    height: 20

                    Rectangle {
                        id: track
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        height: 6
                        radius: 0
                        color: root.trackColor

                        Rectangle {
                            width: parent.width * (root.muted ? 0 : Math.min(root.vol, 1))
                            height: parent.height
                            radius: 0
                            color: root.muted ? root.dimColor : root.accent
                        }
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        x: track.width * (root.muted ? 0 : Math.min(root.vol, 1)) - width / 2
                        width: 12; height: 12; radius: 0
                        color: root.fgColor
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onPressed: mouse => root.setVolume(mouse.x / width)
                        onPositionChanged: mouse => { if (pressed) root.setVolume(mouse.x / width) }
                        onWheel: wheel => root.changeVolume(wheel.angleDelta.y > 0 ? 0.05 : -0.05)
                    }
                }

                Row {
                    spacing: 20
                    Text {
                        text: root.muted ? "unmute" : "mute"
                        color: root.softColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 1
                        MouseArea {
                            anchors { fill: parent; margins: -3 }
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.toggleMute()
                        }
                    }
                    Text {
                        text: "mixer"
                        color: root.softColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 1
                        MouseArea {
                            anchors { fill: parent; margins: -3 }
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Quickshell.execDetached(["foot", "--app-id=tui-float", "-e", "pulsemixer"])
                                root.panel = ""
                            }
                        }
                    }
                }
            }
        }
    }

    // ================= MUZIK PANELI (ortada, barin altinda) =================
    PanelWindow {
        id: mediaWin
        screen: root.mainScreen
        WlrLayershell.layer: WlrLayer.Overlay
        property bool shown: root.panel === "media" && root.player !== null && root.trackText.length > 0
        onShownChanged: {
            if (shown) {
                mediaClose.stop()
                root.syncMediaPos()
            } else {
                mediaClose.restart()
            }
        }
        Timer { id: mediaClose; interval: 190 }
        visible: shown || mediaClose.running
        anchors { top: true }
        margins { top: root.popupTop }
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: 380
        implicitHeight: mediaCol.implicitHeight + 28
        color: "transparent"

        Rectangle {
            id: mediaCard
            anchors.fill: parent
            enabled: mediaWin.shown
            radius: root.radius
            color: root.popupBg
            border.width: 1
            border.color: root.lineColor
            transformOrigin: Item.Top
            opacity: mediaWin.shown ? 1 : 0
            scale: mediaWin.shown ? 1 : 0.95
            Behavior on opacity { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }
            Behavior on scale   { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }

            Column {
                id: mediaCol
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 14 }
                spacing: 12

                // Ust satir: durum + saat/takvim kisayolu
                Item {
                    width: mediaCol.width
                    height: 20

                    Text {
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        text: root.player ? root.player.identity : ""
                        color: root.dimColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 2
                    }

                    Rectangle {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        width: calBtnRow.implicitWidth + 12
                        height: 20
                        radius: 0
                        color: calBtnMouse.containsMouse ? root.hoverColor : "transparent"
                        border.width: 1
                        border.color: calBtnMouse.containsMouse ? root.accent : root.lineColor

                        Row {
                            id: calBtnRow
                            anchors.centerIn: parent
                            spacing: 6

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: Qt.formatDateTime(clock.date, "hh:mm")
                                color: root.softColor
                                font.family: root.fontFamily
                                font.pixelSize: root.fontSize - 2
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "󰃭"
                                color: calBtnMouse.containsMouse ? root.fgColor : root.accent
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: root.fontSize - 1
                            }
                        }

                        MouseArea {
                            id: calBtnMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.panel = "calendar"
                        }
                    }
                }

                // Kapak + sarki bilgileri
                Row {
                    width: mediaCol.width
                    spacing: 14

                    Rectangle {
                        width: 108; height: 108
                        color: root.hoverColor
                        border.width: 1
                        border.color: root.lineColor

                        Text {
                            anchors.centerIn: parent
                            visible: coverImg.status !== Image.Ready
                            text: "󰎈"
                            color: root.dimColor
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 36
                        }
                        Image {
                            id: coverImg
                            anchors { fill: parent; margins: 1 }
                            visible: status === Image.Ready
                            source: root.player && root.player.trackArtUrl ? root.player.trackArtUrl : ""
                            fillMode: Image.PreserveAspectCrop
                            sourceSize: Qt.size(216, 216)
                            asynchronous: true
                        }
                    }

                    Column {
                        width: mediaCol.width - 108 - 14
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 5

                        Text {
                            width: parent.width
                            text: root.player && root.player.trackTitle ? root.player.trackTitle : root.trackText
                            textFormat: Text.PlainText
                            color: root.fgColor
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize + 4
                            font.bold: true
                            wrapMode: Text.Wrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                        }
                        Text {
                            visible: text.length > 0
                            width: parent.width
                            text: root.player && root.player.trackArtist ? root.player.trackArtist : ""
                            textFormat: Text.PlainText
                            color: root.softColor
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize
                            elide: Text.ElideRight
                        }
                        Text {
                            visible: text.length > 0
                            width: parent.width
                            text: root.player && root.player.trackAlbum ? root.player.trackAlbum : ""
                            textFormat: Text.PlainText
                            color: root.dimColor
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize - 2
                            elide: Text.ElideRight
                        }
                    }
                }

                // Ilerleme cubugu + zamanlar (uzunluk destekleniyorsa)
                Column {
                    visible: root.mediaLen > 0
                    width: mediaCol.width
                    spacing: 4

                    Item {
                        id: progressSlider
                        width: mediaCol.width
                        height: 46
                        property bool dragging: false
                        property real dragRatio: 0
                        property real shownRatio: dragging
                            ? dragRatio
                            : (root.mediaLen > 0 ? Math.max(0, Math.min(1, root.mediaPos / root.mediaLen)) : 0)
                        property var ridgePts: root.ridgeProfile(root.trackText, 76)

                        onRidgePtsChanged: ridgeCanvas.requestPaint()
                        onShownRatioChanged: ridgeCanvas.requestPaint()
                        onWidthChanged: ridgeCanvas.requestPaint()
                        onHeightChanged: ridgeCanvas.requestPaint()

                        Connections {
                            target: root
                            function onAccentChanged() { ridgeCanvas.requestPaint() }
                            function onTrackColorChanged() { ridgeCanvas.requestPaint() }
                            function onFgColorChanged() { ridgeCanvas.requestPaint() }
                        }

                        Canvas {
                            id: ridgeCanvas
                            anchors.fill: parent
                            onPaint: {
                                var ctx = getContext("2d")
                                var w = width
                                var h = height
                                ctx.clearRect(0, 0, w, h)
                                var pts = progressSlider.ridgePts
                                if (!pts || pts.length < 2) return

                                var baseY = h - 4
                                var amp = h - 8
                                var splitX = Math.max(0, Math.min(w, w * progressSlider.shownRatio))

                                function traceCurve() {
                                    ctx.beginPath()
                                    for (var i = 0; i < pts.length; i++) {
                                        var px = (i / (pts.length - 1)) * w
                                        var py = baseY - pts[i] * amp
                                        if (i === 0) ctx.moveTo(px, py)
                                        else ctx.lineTo(px, py)
                                    }
                                }

                                // Tam sirt cizgisi (sönük)
                                ctx.strokeStyle = root.trackColor
                                ctx.lineWidth = 1.2
                                ctx.lineJoin = "round"
                                traceCurve()
                                ctx.stroke()

                                // Taban cizgisi
                                ctx.fillStyle = root.trackColor
                                ctx.fillRect(0, baseY, w, 1)

                                // Calinan bolum (vurgulu ince dolgu + parlak sirt cizgisi)
                                if (splitX > 0.5) {
                                    ctx.save()
                                    ctx.beginPath()
                                    ctx.rect(0, 0, splitX, h)
                                    ctx.clip()

                                    traceCurve()
                                    ctx.lineTo(w, baseY)
                                    ctx.lineTo(0, baseY)
                                    ctx.closePath()
                                    ctx.globalAlpha = 0.22
                                    ctx.fillStyle = root.accent
                                    ctx.fill()

                                    ctx.globalAlpha = 1.0
                                    ctx.strokeStyle = root.accent
                                    ctx.lineWidth = 1.6
                                    traceCurve()
                                    ctx.stroke()

                                    ctx.fillStyle = root.accent
                                    ctx.fillRect(0, baseY, splitX, 1.5)
                                    ctx.restore()
                                }
                            }
                        }

                        // Dikey konum isaretleyicisi
                        Item {
                            visible: root.player !== null && root.player.canSeek
                            x: Math.max(0, Math.min(parent.width - 2, parent.width * progressSlider.shownRatio - 1))
                            width: 2
                            height: parent.height
                            Rectangle {
                                anchors { top: parent.top; topMargin: 2; bottom: parent.bottom; bottomMargin: 2; horizontalCenter: parent.horizontalCenter }
                                width: 2
                                color: root.fgColor
                            }
                            Rectangle {
                                anchors { bottom: parent.bottom; bottomMargin: 1; horizontalCenter: parent.horizontalCenter }
                                width: 6; height: 4; radius: 0
                                color: root.fgColor
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: root.player !== null && root.player.canSeek && root.mediaLen > 0
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onPressed: mouse => {
                                progressSlider.dragging = true
                                progressSlider.dragRatio = Math.max(0, Math.min(1, mouse.x / width))
                            }
                            onPositionChanged: mouse => {
                                if (pressed)
                                    progressSlider.dragRatio = Math.max(0, Math.min(1, mouse.x / width))
                            }
                            onReleased: {
                                root.seekMediaTo(progressSlider.dragRatio * root.mediaLen)
                                progressSlider.dragging = false
                            }
                            onCanceled: progressSlider.dragging = false
                            onWheel: wheel => root.seekMediaBy(wheel.angleDelta.y > 0 ? 5 : -5)
                        }
                    }

                    Item {
                        width: mediaCol.width
                        height: 14

                        Text {
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            text: root.fmtTime(progressSlider.dragging ? progressSlider.dragRatio * root.mediaLen : root.mediaPos)
                            color: root.dimColor
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize - 2
                        }

                        Text {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            text: root.fmtTime(root.mediaLen)
                            color: root.dimColor
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize - 2
                        }
                    }
                }

                Rectangle { width: mediaCol.width; height: 1; color: root.lineColor }

                // Kontrol tuslari: onceki | -10 | oynat/duraklat | +10 | sonraki
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 28

                    Text {
                        property bool canAct: root.player !== null && root.player.canGoPrevious
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰒮"
                        color: prevMouse.containsMouse && canAct ? root.fgColor : root.softColor
                        opacity: canAct ? 1.0 : 0.35
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: root.fontSize + 5
                        MouseArea {
                            id: prevMouse
                            anchors { fill: parent; margins: -5 }
                            hoverEnabled: true
                            enabled: parent.canAct
                            cursorShape: parent.canAct ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: if (root.player) root.player.previous()
                        }
                    }

                    Text {
                        property bool canAct: root.player !== null && root.player.canSeek
                        anchors.verticalCenter: parent.verticalCenter
                        text: "-10"
                        color: rwMouse.containsMouse && canAct ? root.fgColor : root.dimColor
                        opacity: canAct ? 1.0 : 0.35
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 2
                        MouseArea {
                            id: rwMouse
                            anchors { fill: parent; margins: -5 }
                            hoverEnabled: true
                            enabled: parent.canAct
                            cursorShape: parent.canAct ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: root.seekMediaBy(-10)
                        }
                    }

                    Rectangle {
                        property bool canAct: root.player !== null && root.player.canTogglePlaying
                        anchors.verticalCenter: parent.verticalCenter
                        width: 56
                        height: 34
                        radius: 0
                        color: playMouse.containsMouse && canAct ? root.softColor : root.fgColor
                        border.width: 1
                        border.color: canAct ? root.accent : root.lineColor
                        opacity: canAct ? 1.0 : 0.35

                        Text {
                            anchors.centerIn: parent
                            text: root.player && root.player.isPlaying ? "󰏤" : "󰐊"
                            color: root.isDark ? "#101010" : "#ffffff"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: root.fontSize + 8
                        }
                        MouseArea {
                            id: playMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: parent.canAct
                            cursorShape: parent.canAct ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: if (root.player) root.player.togglePlaying()
                        }
                    }

                    Text {
                        property bool canAct: root.player !== null && root.player.canSeek
                        anchors.verticalCenter: parent.verticalCenter
                        text: "+10"
                        color: ffMouse.containsMouse && canAct ? root.fgColor : root.dimColor
                        opacity: canAct ? 1.0 : 0.35
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 2
                        MouseArea {
                            id: ffMouse
                            anchors { fill: parent; margins: -5 }
                            hoverEnabled: true
                            enabled: parent.canAct
                            cursorShape: parent.canAct ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: root.seekMediaBy(10)
                        }
                    }

                    Text {
                        property bool canAct: root.player !== null && root.player.canGoNext
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰒭"
                        color: nextMouse.containsMouse && canAct ? root.fgColor : root.softColor
                        opacity: canAct ? 1.0 : 0.35
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: root.fontSize + 5
                        MouseArea {
                            id: nextMouse
                            anchors { fill: parent; margins: -5 }
                            hoverEnabled: true
                            enabled: parent.canAct
                            cursorShape: parent.canAct ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: if (root.player) root.player.next()
                        }
                    }
                }
            }
        }
    }

    // ================= GUC MENUSU =================
    PanelWindow {
        id: powerWin
        screen: root.mainScreen
        WlrLayershell.layer: WlrLayer.Overlay
        property bool shown: root.panel === "power"
        onShownChanged: if (shown) powerClose.stop(); else powerClose.restart()
        Timer { id: powerClose; interval: 190 }
        visible: shown || powerClose.running
        anchors { top: true; right: true }
        margins { top: root.popupTop; right: root.padSide }
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: 180
        implicitHeight: powerCol.implicitHeight + 12
        color: "transparent"

        Rectangle {
            id: powerCard
            anchors.fill: parent
            enabled: powerWin.shown
            radius: root.radius
            color: root.popupBg
            border.width: 1
            border.color: root.lineColor
            transformOrigin: Item.TopRight
            opacity: powerWin.shown ? 1 : 0
            scale: powerWin.shown ? 1 : 0.95
            Behavior on opacity { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }
            Behavior on scale   { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }

            Column {
                id: powerCol
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 6 }
                spacing: 2

                Repeater {
                    model: root.powerItems
                    delegate: Rectangle {
                        width: powerCol.width
                        height: 28
                        radius: 0
                        color: itemMouse.containsMouse ? root.hoverColor : "transparent"
                        property bool pending: root.pendingPower === modelData.label

                        Text {
                            anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                            text: parent.pending ? modelData.label + "?  tekrar tikla" : modelData.label
                            color: parent.pending ? root.warnColor : root.softColor
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize - 1
                        }
                        MouseArea {
                            id: itemMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (modelData.confirm && root.pendingPower !== modelData.label) {
                                    root.pendingPower = modelData.label
                                    return
                                }
                                Quickshell.execDetached(modelData.cmd)
                                root.panel = ""
                            }
                        }
                    }
                }
            }
        }
    }


    // ================= PIL TOOLTIP (anlik watt + kalan sure) =================
    PanelWindow {
        id: batTipWin
        screen: root.mainScreen
        WlrLayershell.layer: WlrLayer.Overlay
        property bool shown: root.batHovered && root.barVisible && root.bat && root.bat.ready
            && root.panel !== "power" && root.panel !== "volume" && root.panel !== "display"
        onShownChanged: if (shown) batTipClose.stop(); else batTipClose.restart()
        Timer { id: batTipClose; interval: 200 }
        visible: shown || batTipClose.running
        anchors { top: true; right: true }
        margins { top: root.popupTop; right: root.padSide + 14 }
        exclusionMode: ExclusionMode.Ignore
        mask: Region {}
        implicitWidth: batTipText.implicitWidth + 20
        implicitHeight: 28
        color: "transparent"

        Rectangle {
            anchors.fill: parent
            radius: root.radius
            color: root.popupBg
            border.width: 1
            border.color: root.lineColor
            opacity: batTipWin.shown ? 1 : 0
            transform: Translate {
                y: batTipWin.shown ? 0 : -8
                Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutQuint } }
            }
            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

            Text {
                id: batTipText
                anchors.centerIn: parent
                text: (root.batInfo.length > 0 ? root.batInfo : (root.batPct + "%"))
                    + (root.batWatt.length > 0 ? " · " + root.batWatt : "")
                color: root.batLow ? root.warnColor : root.softColor
                font.family: root.fontFamily
                font.pixelSize: root.fontSize - 2
            }
        }
    }

    // ================= WALLPAPER SECICI PANELI (ortada, SUPER + W) =================
    PanelWindow {
        id: wallWin
        screen: root.mainScreen
        WlrLayershell.layer: WlrLayer.Overlay
        property bool shown: root.panel === "wallpaper"
        onShownChanged: {
            if (shown) {
                wallClose.stop()
                wallFlick.contentY = 0
                root.refreshWallpapers()
                wallFocus.forceActiveFocus()
            } else {
                wallClose.restart()
            }
        }
        onVisibleChanged: if (visible && shown) wallFocus.forceActiveFocus()
        Timer { id: wallClose; interval: 260 }
        visible: shown || wallClose.running
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: shown
            ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        implicitWidth: 712
        implicitHeight: wallCol.implicitHeight + 32
        color: "transparent"

        Rectangle {
            id: wallCard
            anchors.fill: parent
            enabled: wallWin.shown
            radius: root.radius
            color: root.popupBg
            border.width: 1
            border.color: root.lineColor
            transformOrigin: Item.Center
            opacity: wallWin.shown ? 1 : 0
            scale: wallWin.shown ? 1 : 0.97
            transform: Translate {
                y: wallWin.shown ? 0 : -14
                Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutQuint } }
            }
            Behavior on opacity { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
            Behavior on scale   { NumberAnimation { duration: 240; easing.type: Easing.OutQuint } }

            Item {
                id: wallFocus
                anchors.fill: parent
                focus: true

                function ensureVisible(idx) {
                    var row = Math.floor(idx / 3)
                    var topY = row * 158
                    var botY = topY + 148
                    if (topY < wallFlick.contentY)
                        wallFlick.contentY = topY
                    else if (botY > wallFlick.contentY + wallFlick.height)
                        wallFlick.contentY = botY - wallFlick.height
                }

                // Kart bosluguna tiklamalarin arkaya gecmesini engelle
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                }

                Keys.onPressed: event => {
                    var n = root.wallList.length
                    if (event.key === Qt.Key_Escape) {
                        root.panel = ""
                        event.accepted = true
                    } else if (event.key === Qt.Key_R) {
                        root.refreshWallpapers()
                        event.accepted = true
                    } else if (n === 0) {
                        return
                    } else if (event.key === Qt.Key_Right || event.key === Qt.Key_L) {
                        root.wallIndex = Math.min(n - 1, root.wallIndex + 1)
                        ensureVisible(root.wallIndex)
                        event.accepted = true
                    } else if (event.key === Qt.Key_Left || event.key === Qt.Key_H) {
                        root.wallIndex = Math.max(0, root.wallIndex - 1)
                        ensureVisible(root.wallIndex)
                        event.accepted = true
                    } else if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
                        root.wallIndex = Math.min(n - 1, root.wallIndex + 3)
                        ensureVisible(root.wallIndex)
                        event.accepted = true
                    } else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
                        root.wallIndex = Math.max(0, root.wallIndex - 3)
                        ensureVisible(root.wallIndex)
                        event.accepted = true
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        root.applyWallpaper(root.wallList[root.wallIndex])
                        event.accepted = true
                    }
                }

                Column {
                    id: wallCol
                    anchors { top: parent.top; left: parent.left; right: parent.right; margins: 16 }
                    spacing: 12

                    Item {
                        width: wallCol.width
                        height: 18

                        Text {
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            text: "WALLPAPERS" + (root.wallList.length > 0 ? " (" + root.wallList.length + ")" : "")
                            color: root.dimColor
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize - 2
                            font.letterSpacing: 1
                        }

                        Row {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            spacing: 14

                            Text {
                                text: "yenile"
                                color: refMouse.containsMouse ? root.fgColor : root.accent
                                font.family: root.fontFamily
                                font.pixelSize: root.fontSize - 2
                                MouseArea {
                                    id: refMouse
                                    anchors { fill: parent; margins: -3 }
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.refreshWallpapers()
                                }
                            }

                            Text {
                                text: "×"
                                color: closeMouse.containsMouse ? root.fgColor : root.softColor
                                font.family: root.fontFamily
                                font.pixelSize: root.fontSize
                                MouseArea {
                                    id: closeMouse
                                    anchors { fill: parent; margins: -4 }
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.panel = ""
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: root.wallList.length === 0
                        width: wallCol.width
                        height: 84
                        radius: 0
                        color: "transparent"
                        border.width: 1
                        border.color: root.lineColor

                        Text {
                            anchors.centerIn: parent
                            text: "~/wallpapers klasöründe görsel bulunamadı"
                            color: root.dimColor
                            font.family: root.fontFamily
                            font.pixelSize: root.fontSize - 1
                        }
                    }

                    Item {
                        visible: root.wallList.length > 0
                        width: wallCol.width
                        height: Math.min(wallGrid.implicitHeight, 306)

                        Flickable {
                            id: wallFlick
                            anchors.fill: parent
                            contentWidth: width
                            contentHeight: wallGrid.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            Grid {
                                id: wallGrid
                                columns: 3
                                columnSpacing: 10
                                rowSpacing: 10

                                Repeater {
                                    model: root.wallList
                                    delegate: Rectangle {
                                        property string wpPath: modelData
                                        property string wpName: wpPath.substring(wpPath.lastIndexOf("/") + 1)
                                        property bool isSel: index === root.wallIndex
                                        property bool isCur: root.normalizeWallPath(wpPath) === root.normalizeWallPath(root.currentWallpaper)
                                        width: 220
                                        height: 148
                                        radius: 0
                                        color: (tileMouse.containsMouse || isSel) ? root.hoverColor : "transparent"
                                        border.width: 1
                                        border.color: isSel ? root.fgColor : isCur ? root.accent : tileMouse.containsMouse ? root.accent : root.lineColor
                                        Behavior on color        { ColorAnimation { duration: 130 } }
                                        Behavior on border.color { ColorAnimation { duration: 130 } }

                                        Rectangle {
                                            anchors { top: parent.top; left: parent.left; right: parent.right; margins: 1 }
                                            height: 123
                                            color: root.trackColor
                                            clip: true

                                            Image {
                                                anchors.fill: parent
                                                source: root.fileUrl(wpPath)
                                                fillMode: Image.PreserveAspectCrop
                                                sourceSize: Qt.size(360, 204)
                                                asynchronous: true
                                                cache: true
                                            }
                                        }

                                        Text {
                                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 7; rightMargin: 7; bottomMargin: 5 }
                                            text: (isCur ? "● " : "") + wpName
                                            color: isCur ? root.fgColor : isSel ? root.softColor : root.dimColor
                                            font.family: root.fontFamily
                                            font.pixelSize: root.fontSize - 2
                                            elide: Text.ElideRight
                                        }

                                        MouseArea {
                                            id: tileMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onEntered: root.wallIndex = index
                                            onClicked: root.applyWallpaper(wpPath)
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            visible: wallFlick.contentHeight > wallFlick.height
                            anchors.right: parent.right
                            width: 2
                            opacity: 0.6
                            y: wallFlick.contentHeight > 0
                                ? Math.max(0, Math.min(parent.height - height, (wallFlick.contentY / wallFlick.contentHeight) * parent.height))
                                : 0
                            height: wallFlick.contentHeight > 0
                                ? Math.max(20, (wallFlick.height / wallFlick.contentHeight) * parent.height)
                                : 0
                            color: root.dimColor
                        }
                    }

                    Text {
                        visible: root.wallList.length > 0
                        width: wallCol.width
                        horizontalAlignment: Text.AlignRight
                        text: "oklar / hjkl: seç   enter / tık: uygula   r: yenile   esc: kapat"
                        color: root.dimColor
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize - 2
                    }
                }
            }
        }
    }
}
