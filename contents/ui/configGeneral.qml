import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    id: configPage

    property alias cfg_showQueue: showQueueCheck.checked
    property alias cfg_queueVisibleCount: queueCountSpin.value
    property alias cfg_autoClearUrl: autoClearCheck.checked
    property alias cfg_appendWhenPlaying: appendCheck.checked
    property alias cfg_autoPlayRelated: autoPlayCheck.checked
    property string cfg_browserName: "firefox"

    readonly property var browsers: ["firefox", "chromium", "brave", "chrome", "vivaldi"]

    Kirigami.FormLayout {
        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Playback & Queue"
        }

        QQC2.CheckBox {
            id: appendCheck
            Kirigami.FormData.label: "Queue behavior:"
            text: "Append new links to queue when already playing"
        }

        QQC2.CheckBox {
            id: autoPlayCheck
            text: "Auto-play random related track (YouTube Radio)"
        }

        QQC2.CheckBox {
            id: autoClearCheck
            text: "Auto-clear input field after submitting"
        }

        QQC2.ComboBox {
            id: browserCombo
            Kirigami.FormData.label: "Cookies browser:"
            model: configPage.browsers
            currentIndex: Math.max(0, configPage.browsers.indexOf(configPage.cfg_browserName))
            onActivated: configPage.cfg_browserName = currentText
        }

        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Appearance"
        }

        QQC2.CheckBox {
            id: showQueueCheck
            Kirigami.FormData.label: "Queue list:"
            text: "Show upcoming and previous tracks"
        }

        QQC2.SpinBox {
            id: queueCountSpin
            Kirigami.FormData.label: "Visible queue items:"
            from: 2
            to: 10
            stepSize: 1
            enabled: showQueueCheck.checked
        }
    }
}
