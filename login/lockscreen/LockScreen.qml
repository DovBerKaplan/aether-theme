import QtQuick
import "aether"

// Aether Lock - the in-session lock screen (kscreenlocker). The same material as the SDDM
// greeter in login/aether-lock, always dark: it must not follow the desktop's light/dark mode.
Item {
    id: root
    property bool debug: false
    property string notification
    signal clearPassword()
    signal notificationRepeated()

    // These are magical properties that kscreenlocker looks for
    property bool viewVisible: false

    LayoutMirroring.enabled: Application.layoutDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true

    implicitWidth: 800
    implicitHeight: 600

    AetherLockUi {
        anchors.fill: parent
        shell: root
    }
}
