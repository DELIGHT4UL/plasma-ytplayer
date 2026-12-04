import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import QtQuick.Effects
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    // === CONFIGURATION ===
    readonly property bool cfgShowQueue: Plasmoid.configuration.showQueue
    readonly property int cfgQueueCount: Plasmoid.configuration.queueVisibleCount || 4
    readonly property bool cfgAutoClearUrl: Plasmoid.configuration.autoClearUrl
    readonly property bool cfgAppendWhenPlaying: Plasmoid.configuration.appendWhenPlaying
    readonly property bool cfgAutoPlayRelated: Plasmoid.configuration.autoPlayRelated
    readonly property string cfgBrowser: Plasmoid.configuration.browserName || "firefox"

    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    implicitWidth: 365
    implicitHeight: 280

    property string playerState: "stopped"
    property string currentTrackId: ""
    property string trackTitle: "Paste YouTube URL or channel name"
    property string trackArtist: ""
    property string thumbUrl: ""
    property int volumeVal: 75
    property real posSec: 0
    property real durSec: 0
    property int plIndex: 1
    property int plCount: 1
    property int currentIndex: 0
    property bool showUrlBar: true
    property bool draggingVol: false
    property var queueList: []
    property bool autoPlayActive: cfgAutoPlayRelated

    readonly property color accentColor: Kirigami.Theme.highlightColor
    readonly property color textPrimary: Kirigami.Theme.textColor
    readonly property color textMuted: Qt.rgba(textPrimary.r, textPrimary.g, textPrimary.b, 0.68)
    readonly property color trackColor: Qt.rgba(textPrimary.r, textPrimary.g, textPrimary.b, 0.16)
    readonly property color accentTint: Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.25)
    readonly property color inputBg: Qt.rgba(
        Kirigami.Theme.backgroundColor.r,
        Kirigami.Theme.backgroundColor.g,
        Kirigami.Theme.backgroundColor.b,
        0.60
    )

    readonly property string helperScript: {
        var raw = Qt.resolvedUrl("../scripts/yt-player.py").toString();
        return raw.replace(/^file:\/\//, "");
    }

    onCfgAutoPlayRelatedChanged: {
        autoPlayActive = cfgAutoPlayRelated;
        runCmd("autoplay " + (autoPlayActive ? "1" : "0"));
    }

    function resetPlayerUi(statusText) {
        playerState = "stopped";
        currentTrackId = "";
        trackTitle = statusText || "Paste YouTube URL or channel name";
        trackArtist = "";
        thumbUrl = "";
        posSec = 0;
        durSec = 0;
        plIndex = 1;
        plCount = 1;
        currentIndex = 0;
        queueList = [];
    }

    function formatTime(sec) {
        var s = Math.max(0, Math.floor(sec));
        var m = Math.floor(s / 60);
        var rem = s % 60;
        return m + ":" + (rem < 10 ? "0" + rem : rem);
    }

    function visibleQueueWindow() {
        var total = queueList.length;
        if (total === 0) return [];
        var limit = Math.max(1, cfgQueueCount);
        var cur = Math.max(0, Math.min(total - 1, currentIndex));

        var prevKeep = Math.min(cur, Math.max(1, Math.floor((limit - 1) / 2)));
        var start = Math.max(0, Math.min(cur - prevKeep, total - limit));
        var end = Math.min(total, start + limit);
        return queueList.slice(start, end);
    }

    Plasma5Support.DataSource {
        id: runner
        engine: "executable"
        connectedSources: []

        onNewData: function(sourceName, data) {
            var out = (data["stdout"] || "").trim();
            if (sourceName.endsWith(" status")) {
                if (out.startsWith("{")) {
                    try {
                        var st = JSON.parse(out);
                        var nextState = st.state || "stopped";
                        if (nextState === "playing" || nextState === "paused") {
                            root.playerState = nextState;
                            var newId = st.id || "";
                            root.currentTrackId = newId;
                            root.trackTitle = st.title || "YouTube Audio";
                            root.trackArtist = st.artist || "";
                            var nextThumb = st.thumb || (newId !== "" ? "https://i.ytimg.com/vi/" + newId + "/hqdefault.jpg" : "");
                            if (root.thumbUrl !== nextThumb) {
                                root.thumbUrl = nextThumb;
                            }
                            if (!root.draggingVol) {
                                root.volumeVal = st.volume;
                            }
                            root.posSec = st.pos || 0;
                            root.durSec = st.duration || 0;
                            root.plIndex = st.plIndex || 1;
                            root.plCount = st.plCount || 1;
                            root.currentIndex = st.currentIndex || 0;
                            root.queueList = st.queue || [];
                        } else if (nextState === "loading") {
                            root.playerState = "loading";
                            root.trackTitle = "Loading YouTube stream...";
                            root.trackArtist = "";
                            root.plIndex = 1;
                            root.plCount = 1;
                            root.queueList = [];
                        } else {
                            var errMsg = (st.error && st.error !== "")
                                         ? st.error
                                         : "Paste YouTube URL or channel name";
                            root.resetPlayerUi(errMsg);
                        }
                    } catch (e) {}
                }
            }
            disconnectSource(sourceName);
        }
    }

    function runCmd(args) {
        runner.connectSource("python3 \"" + helperScript + "\" " + args);
    }

    function submitInput(rawInput) {
        var clean = rawInput.trim().replace(/'/g, "'\\''");
        if (clean === "") return;

        var isActive = (root.playerState === "playing" || root.playerState === "paused" || root.playerState === "loading");
        if (!isActive || !root.cfgAppendWhenPlaying) {
            if (isActive) {
                runCmd("stop");
            }
            root.resetPlayerUi("Loading YouTube stream...");
            root.playerState = "loading";
        }

        if (root.cfgAutoClearUrl) {
            urlInput.text = "";
        }
        root.showUrlBar = false;
        var apFlag = root.autoPlayActive ? "1" : "0";
        runner.connectSource("python3 \"" + helperScript + "\" play '" + clean + "' " + apFlag + " " + root.cfgBrowser);
    }

    Timer {
        interval: 600
        running: true
        repeat: true
        onTriggered: root.runCmd("status")
    }

    Item {
        anchors.fill: parent

        ColumnLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 8
            spacing: 10

            // 1. Header
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                    text: (root.playerState === "playing" || root.playerState === "paused") && root.plCount > 1
                          ? "NOW PLAYING · " + root.plIndex + " / " + root.plCount
                          : "NOW PLAYING"
                    color: root.textMuted
                    font.pixelSize: 10
                    font.bold: true
                    font.letterSpacing: 1.1
                    style: Text.Outline
                    styleColor: Qt.rgba(0, 0, 0, 0.35)
                    Layout.fillWidth: true
                }

                // Auto-play related toggle
                Rectangle {
                    Layout.preferredWidth: 22
                    Layout.preferredHeight: 22
                    radius: 11
                    color: root.autoPlayActive ? root.accentTint : "transparent"

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: 13
                        height: 13
                        source: "media-playlist-shuffle-symbolic"
                        isMask: true
                        color: root.autoPlayActive ? root.accentColor : root.textMuted
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.autoPlayActive = !root.autoPlayActive;
                            root.runCmd("autoplay " + (root.autoPlayActive ? "1" : "0"));
                        }
                    }
                }

                // Toggle URL / Channel input bar
                Rectangle {
                    Layout.preferredWidth: 22
                    Layout.preferredHeight: 22
                    radius: 11
                    color: linkBtnArea.containsMouse ? root.accentTint : "transparent"

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: 13
                        height: 13
                        source: "link-symbolic"
                        isMask: true
                        color: linkBtnArea.containsMouse ? root.accentColor : root.textMuted
                    }

                    MouseArea {
                        id: linkBtnArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.showUrlBar = !root.showUrlBar;
                            if (root.showUrlBar) urlInput.forceActiveFocus();
                        }
                    }
                }
            }

            // Divider
            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: root.trackColor
            }

            // 2. Input bar (Video URL, Playlist URL, Channel URL or Channel Name)
            RowLayout {
                Layout.fillWidth: true
                visible: root.showUrlBar || root.playerState === "stopped"
                spacing: 6

                QQC2.TextField {
                    id: urlInput
                    Layout.fillWidth: true
                    Layout.preferredHeight: 28
                    placeholderText: "Video / playlist URL or channel name..."
                    color: root.textPrimary
                    selectionColor: root.accentColor
                    font.pixelSize: 11
                    selectByMouse: true
                    background: Rectangle {
                        radius: 6
                        color: root.inputBg
                        border.color: urlInput.activeFocus ? root.accentColor : root.trackColor
                        border.width: 1
                    }
                    onAccepted: root.submitInput(text)
                }

                Rectangle {
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    radius: 6
                    color: playUrlArea.containsMouse ? root.accentColor : root.accentTint

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: 13
                        height: 13
                        source: (root.playerState === "playing" || root.playerState === "paused") && root.cfgAppendWhenPlaying
                                ? "list-add-symbolic"
                                : "media-playback-start-symbolic"
                        isMask: true
                        color: root.textPrimary
                    }

                    MouseArea {
                        id: playUrlArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.submitInput(urlInput.text)
                    }
                }
            }

            // 3. Main player controls
            RowLayout {
                Layout.fillWidth: true
                spacing: 14

                Item {
                    Layout.preferredWidth: 64
                    Layout.preferredHeight: 64

                    Rectangle {
                        id: avatarMask
                        anchors.fill: parent
                        radius: 32
                        visible: false
                        layer.enabled: true
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 32
                        color: root.trackColor
                        border.color: root.accentTint
                        border.width: 1
                        visible: coverImg.status !== Image.Ready

                        Kirigami.Icon {
                            anchors.centerIn: parent
                            width: 24
                            height: 24
                            source: "folder-music-symbolic"
                            isMask: true
                            color: root.accentColor
                        }
                    }

                    Item {
                        id: coverContainer
                        anchors.fill: parent
                        visible: false

                        Image {
                            id: coverImg
                            anchors.centerIn: parent
                            width: parent.width * 1.36
                            height: parent.height * 1.36
                            source: root.thumbUrl
                            cache: false
                            fillMode: Image.PreserveAspectCrop

                            onStatusChanged: {
                                if (status === Image.Error && root.thumbUrl.indexOf("hqdefault.jpg") !== -1) {
                                    root.thumbUrl = root.thumbUrl.replace("hqdefault.jpg", "mqdefault.jpg");
                                }
                            }
                        }
                    }

                    MultiEffect {
                        anchors.fill: parent
                        source: coverContainer
                        maskEnabled: true
                        maskSource: avatarMask
                        visible: root.thumbUrl !== "" && coverImg.status === Image.Ready
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: root.trackTitle
                            color: root.accentColor
                            font.pixelSize: 13
                            font.bold: true
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                            style: Text.Outline
                            styleColor: Qt.rgba(0, 0, 0, 0.35)
                        }

                        Rectangle {
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 22
                            radius: 11
                            visible: root.thumbUrl !== ""
                            color: openWebArea.containsMouse ? root.accentTint : "transparent"

                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: 13
                                height: 13
                                source: "globe-symbolic"
                                isMask: true
                                color: openWebArea.containsMouse ? root.accentColor : root.textMuted
                            }

                            MouseArea {
                                id: openWebArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.runCmd("open")
                            }
                        }
                    }

                    Text {
                        text: root.trackArtist
                        visible: text !== ""
                        color: root.textMuted
                        font.pixelSize: 11
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                        style: Text.Outline
                        styleColor: Qt.rgba(0, 0, 0, 0.35)
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        spacing: 8

                        Rectangle {
                            id: progBar
                            Layout.fillWidth: true
                            Layout.preferredHeight: 4
                            radius: 2
                            color: root.trackColor

                            Rectangle {
                                height: parent.height
                                radius: 2
                                color: root.accentColor
                                width: root.durSec > 0
                                       ? Math.min(parent.width, parent.width * (root.posSec / root.durSec))
                                       : 0
                            }

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -4
                                cursorShape: Qt.PointingHandCursor
                                onClicked: function(mouse) {
                                    if (root.durSec > 0) {
                                        var pct = Math.max(0, Math.min(100, (mouse.x / progBar.width) * 100));
                                        root.runCmd("seek " + pct.toFixed(1));
                                    }
                                }
                            }
                        }

                        Text {
                            text: root.formatTime(root.posSec) + " / " + root.formatTime(root.durSec)
                            color: root.textMuted
                            font.pixelSize: 10
                            style: Text.Outline
                            styleColor: Qt.rgba(0, 0, 0, 0.35)
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        spacing: 6

                        Rectangle {
                            Layout.preferredWidth: 24
                            Layout.preferredHeight: 24
                            radius: 12
                            color: prevArea.containsMouse ? root.accentTint : "transparent"
                            Kirigami.Icon {
                                anchors.centerIn: parent; width: 13; height: 13
                                source: "media-skip-backward-symbolic"; isMask: true
                                color: prevArea.containsMouse ? root.accentColor : root.textPrimary
                            }
                            MouseArea { id: prevArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd("prev") }
                        }

                        Rectangle {
                            Layout.preferredWidth: 28
                            Layout.preferredHeight: 28
                            radius: 14
                            color: playArea.containsMouse ? root.accentColor : root.accentTint
                            border.color: root.accentColor
                            border.width: 1
                            Kirigami.Icon {
                                anchors.centerIn: parent; width: 14; height: 14
                                source: root.playerState === "playing" ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                                isMask: true; color: root.textPrimary
                            }
                            MouseArea { id: playArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd("toggle") }
                        }

                        Rectangle {
                            Layout.preferredWidth: 24
                            Layout.preferredHeight: 24
                            radius: 12
                            color: nextArea.containsMouse ? root.accentTint : "transparent"
                            Kirigami.Icon {
                                anchors.centerIn: parent; width: 13; height: 13
                                source: "media-skip-forward-symbolic"; isMask: true
                                color: nextArea.containsMouse ? root.accentColor : root.textPrimary
                            }
                            MouseArea { id: nextArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd("next") }
                        }

                        Rectangle {
                            Layout.preferredWidth: 24
                            Layout.preferredHeight: 24
                            radius: 12
                            color: stopArea.containsMouse ? root.accentTint : "transparent"
                            Kirigami.Icon {
                                anchors.centerIn: parent; width: 12; height: 12
                                source: "media-playback-stop-symbolic"; isMask: true
                                color: stopArea.containsMouse ? root.accentColor : root.textMuted
                            }
                            MouseArea {
                                id: stopArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.runCmd("stop");
                                    root.resetPlayerUi("Paste YouTube URL or channel name");
                                }
                            }
                        }

                        Item { Layout.fillWidth: true }

                        Row {
                            Layout.preferredWidth: 11
                            Layout.preferredHeight: 11
                            spacing: 2

                            Repeater {
                                model: [
                                    { h: 5, threshold: 1 },
                                    { h: 8, threshold: 35 },
                                    { h: 11, threshold: 70 }
                                ]
                                Rectangle {
                                    width: 2.5
                                    height: modelData.h
                                    radius: 1
                                    anchors.bottom: parent.bottom
                                    color: root.volumeVal >= modelData.threshold ? root.accentColor : root.trackColor
                                }
                            }
                        }

                        Rectangle {
                            id: volBar
                            Layout.preferredWidth: 62
                            Layout.preferredHeight: 4
                            radius: 2
                            color: root.trackColor

                            Rectangle {
                                height: parent.height
                                radius: 2
                                color: root.accentColor
                                width: parent.width * (root.volumeVal / 100.0)
                            }

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -6
                                cursorShape: Qt.PointingHandCursor
                                onPressed: function(mouse) {
                                    root.draggingVol = true;
                                    updateVol(mouse.x);
                                }
                                onPositionChanged: function(mouse) {
                                    if (pressed) updateVol(mouse.x);
                                }
                                onReleased: {
                                    root.draggingVol = false;
                                }
                                function updateVol(mx) {
                                    var pct = Math.max(0, Math.min(100, Math.round((mx / volBar.width) * 100)));
                                    root.volumeVal = pct;
                                    root.runCmd("vol " + pct);
                                }
                            }
                        }
                    }
                }
            }

            // 4. Queue (previous + current + upcoming)
            ColumnLayout {
                Layout.fillWidth: true
                Layout.topMargin: 4
                spacing: 5
                visible: root.cfgShowQueue && root.queueList.length > 1

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: root.trackColor
                }

                Text {
                    text: "QUEUE"
                    color: root.textMuted
                    font.pixelSize: 9
                    font.bold: true
                    font.letterSpacing: 1.1
                    style: Text.Outline
                    styleColor: Qt.rgba(0, 0, 0, 0.35)
                }

                Repeater {
                    model: root.visibleQueueWindow()

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        property bool isActive: !!modelData.isCurrent
                        property bool isPrev: modelData.index < root.currentIndex

                        Text {
                            text: isActive ? "▶" : ((modelData.index + 1) + ".")
                            color: isActive || queueHover.containsMouse ? root.accentColor : root.textMuted
                            opacity: isPrev && !queueHover.containsMouse ? 0.65 : 1.0
                            font.pixelSize: 10
                            font.bold: true
                            style: Text.Outline
                            styleColor: Qt.rgba(0, 0, 0, 0.35)
                        }

                        Text {
                            text: modelData.title
                            color: isActive || queueHover.containsMouse ? root.accentColor : root.textPrimary
                            opacity: isPrev && !queueHover.containsMouse ? 0.65 : 1.0
                            font.pixelSize: 11
                            font.bold: isActive
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                            style: Text.Outline
                            styleColor: Qt.rgba(0, 0, 0, 0.35)

                            MouseArea {
                                id: queueHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (isActive) {
                                        root.runCmd("toggle");
                                    } else {
                                        root.runCmd("jump " + modelData.index);
                                    }
                                }
                            }
                        }

                        Text {
                            text: modelData.duration > 0 ? root.formatTime(modelData.duration) : ""
                            color: isActive ? root.accentColor : root.textMuted
                            opacity: isPrev ? 0.65 : 1.0
                            font.pixelSize: 10
                            style: Text.Outline
                            styleColor: Qt.rgba(0, 0, 0, 0.35)
                        }
                    }
                }
            }
        }
    }
}
