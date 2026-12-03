import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import org.kde.plasma.private.sessions
import org.kde.plasma.private.keyboardindicator as KeyboardIndicator
import org.kde.plasma.workspace.components as PW
import org.kde.kscreenlocker as ScreenLocker
import org.kde.kirigami as Kirigami
import "components"

// Flow: resting lock screen (big clock, wallpaper) -> any key / click -> the wallpaper blurs, the
// clock tucks into the corner, avatar + password slide up -> unlock. Folds back after 30 s idle.
Item {
    id: ui
    property var shell   // LockScreen.qml root: notification / clearPassword / notificationRepeated

    readonly property string fontFamily: "Inter"
    property date now: new Date()
    property bool authOpen: false
    property bool busy: false
    property bool unlocking: false   // set once PAM said yes: the worker is torn down meanwhile and reports a failure we must not show
    property string message: ""
    property bool messageError: false   // red only for a wrong password or an error; PAM's own prompts and hints are plain
    // A passwordless account is let in by the first pass without a prompt: ask for a click instead.
    property bool needsConfirm: false

    readonly property var palette: ({
        text: "#e1e2eb", subtext: "#b9cacb", accent: ui.accent, onAccent: "#0a0c11",
        glass: Qt.rgba(0.04, 0.05, 0.08, 0.45), glassHover: Qt.rgba(0.15, 0.17, 0.21, 0.6),
        glassBorder: Qt.rgba(1, 1, 1, 0.12), menu: Qt.rgba(0.07, 0.08, 0.11, 0.92),
        error: "#ffb4ab", scrim: Qt.rgba(0.04, 0.05, 0.08, 0.35)
    })
    readonly property string userName: kscreenlocker_userName
    readonly property string userImage: kscreenlocker_userImage !== ""
        ? "file://" + kscreenlocker_userImage.split("/").map(encodeURIComponent).join("/") : ""

    function openAuth(initialText) {
        idleTimer.restart()
        authenticator.startAuthenticating()
        if (!authOpen) authOpen = true
        if (initialText) password.text += initialText
        password.forceActiveFocus()
    }
    function closeAuth() {
        authOpen = false
        password.text = ""
        message = ""
        powerMenu.visible = false
        lockFocus.forceActiveFocus()
    }
    function submit() {
        if (busy || !password.text.length) return
        busy = true
        message = ""
        authenticator.respond(password.text)
    }

    Timer { interval: 1000; running: true; repeat: true; onTriggered: ui.now = new Date() }
    Timer { id: idleTimer; interval: 30000; onTriggered: if (password.text === "") ui.closeAuth() }
    // Heart beat keeping the PAM backend alive for as long as the panel is up.
    Timer {
        interval: 1000; repeat: true
        running: ui.authOpen && !authenticator.unlocked
        onTriggered: authenticator.startAuthenticating()
    }

    Connections {
        target: authenticator
        function onFailed(kind) {
            if (kind !== 0 || ui.unlocking) return   // non-interactive authenticators, or the teardown after a success
            if (!ui.busy) { authenticator.startAuthenticating(); return }   // PAM restarting, not a wrong password
            ui.busy = false
            ui.message = "Wrong password"
            ui.messageError = true
            ui.shell.clearPassword()
            password.text = ""
            authenticator.startAuthenticating()
            shake.restart()
            ui.alarm = 1
            alarmFade.restart()
            messageTimer.restart()
        }
        function onSucceeded() {
            ui.unlocking = true
            authenticator.stopAuthenticating()
            if (authenticator.hadPrompt) { exitAnim.start() }
            else { ui.needsConfirm = true; ui.authOpen = true }
        }
        function onInfoMessageChanged() { ui.note(authenticator.infoMessage, false) }
        function onErrorMessageChanged() { ui.note(authenticator.errorMessage, true) }
        function onPromptForSecretChanged() {
            password.forceActiveFocus()
        }
    }
    function note(msg, isError) {
        if (!msg) return
        message = msg
        messageError = isError
        messageTimer.restart()
    }
    Timer { id: messageTimer; interval: 3500; onTriggered: ui.message = "" }

    Connections {
        target: ui.shell
        function onClearPassword() { password.text = "" }
    }

    SessionManagement { id: sessionManagement }
    Connections {
        target: sessionManagement
        function onAboutToSuspend() { password.text = "" }
    }
    KeyboardIndicator.KeyState { id: capsLock; key: Qt.Key_CapsLock }

    // ---------- background ----------
    // The desktop's own wallpaper (plasmoids/org.aether.ribbons), always dark, in the system accent. It
    // is part of the screen, not behind it: it moves with the same curve as the clock and the panel
    // (`open`), quickens while keys are typed or the pointer moves (`energy`), flushes red with a wrong
    // password, and opens out when the session unlocks.
    Rectangle { anchors.fill: parent; color: "#0a0c11" }   // never a white frame while the shader loads

    // 0 resting .. 1 panel open, on the clock's own easing so the three move as one.
    property real open: authOpen ? 1 : 0
    Behavior on open { NumberAnimation { duration: 520; easing.type: Easing.OutQuint } }
    // Recent activity, 0..1: a key adds a kick, the pointer a little, and it settles within a couple of seconds.
    property real energy: 0
    function poke(amount) { energy = Math.min(1, energy + amount) }
    property real alarm: 0   // 1 right after a wrong password, then eases off
    // Not a value-source animation (`NumberAnimation on alarm`): those apply `from` on creation and the screen opened red.
    NumberAnimation { id: alarmFade; target: ui; property: "alarm"; from: 1; to: 0; duration: 900; easing.type: Easing.OutCubic }
    property real unlock: 0  // 0..1 across the unlock transition
    // The accent and the mark's distribution come from a small file aether-accent-sync keeps in the home
    // folder (the greeter's own Kirigami palette is plain grey); until it exists, the brand cyan.
    Loader { id: look; source: "file://@HOME@/.local/share/aether/lock-accent.qml" }
    readonly property color accent: look.item ? look.item.accent : "#00f2fe"
    readonly property color tint: alarm > 0.001 ? Qt.tint(accent, Qt.rgba(1, 0.29, 0.25, alarm)) : accent

    // The shader's clock: it runs slowly at rest and speeds up with the open panel and with activity.
    property real fieldTime: 0
    property real lastTick: Date.now()
    Timer {
        interval: ui.energy > 0.02 || ui.alarm > 0 ? 33 : 100
        repeat: true; running: true
        onTriggered: {
            const t = Date.now(), dt = (t - ui.lastTick) / 1000
            ui.lastTick = t
            ui.fieldTime = (ui.fieldTime + dt * (0.7 + 0.5 * ui.open + 2.2 * ui.energy)) % 100000
            ui.energy = Math.max(0, ui.energy - dt * 0.6)
        }
    }

    Item {
        id: field
        anchors.fill: parent
        layer.enabled: true
        ShaderEffect {
            anchors.fill: parent
            fragmentShader: Qt.resolvedUrl("ribbons.frag.qsb")
            property color accent: ui.tint
            property real dark: 1
            property real aspect: width / Math.max(1, height)
            property real px: 1 / Math.max(1, height)
            property real time: ui.fieldTime
        }
    }
    MultiEffect {
        anchors.fill: parent
        source: field
        autoPaddingEnabled: false
        blurEnabled: true
        blurMax: 64
        blur: ui.open
        saturation: -0.15 * ui.open + 0.25 * ui.unlock
        brightness: 0.12 * ui.unlock
        scale: 1 + 0.06 * ui.open + 0.08 * ui.unlock
    }
    // The mark stays sharp over the blurred field: it rises toward the avatar as the panel opens, kicks
    // with every key, and shakes with the password field when the password is wrong.
    Mark {
        id: mark
        width: Math.round(ui.height * 0.15); height: width
        x: (ui.width - width) / 2 + markShake
        y: (ui.height - height) / 2 - ui.height * 0.10 * ui.open
        spec: look.item ? "" : "aether"
        distro: look.item ? look.item.distro : ""
        accent: ui.tint
        dark: 1
        time: ui.fieldTime
        scale: (1 - 0.18 * ui.open) * (1 + 0.10 * ui.energy) * (1 + 0.25 * ui.unlock)
        opacity: 1 - ui.unlock
        property real markShake: 0
    }
    Rectangle {   // keeps the clock readable over the bright seams
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0.02, 0.03, 0.05, 0.45) }
            GradientStop { position: 0.5; color: "transparent" }
        }
        opacity: 1 - ui.open
    }
    Rectangle {
        anchors.fill: parent
        color: ui.palette.scrim
        opacity: ui.authOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 400 } }
    }

    Item {
        id: stage
        anchors.fill: parent

        // ---------- clock ----------
        Column {
            id: clock
            spacing: -6
            x: ui.authOpen ? 48 : 72
            y: ui.authOpen ? 40 : ui.height * 0.12
            scale: ui.authOpen ? 0.55 : 1.0
            transformOrigin: Item.TopLeft
            Behavior on x { NumberAnimation { duration: 520; easing.type: Easing.OutQuint } }
            Behavior on y { NumberAnimation { duration: 520; easing.type: Easing.OutQuint } }
            Behavior on scale { NumberAnimation { duration: 520; easing.type: Easing.OutQuint } }

            Text {
                text: Qt.formatDate(ui.now, "dddd, MMMM d")
                color: ui.palette.text
                opacity: 0.85
                font.family: ui.fontFamily
                font.pixelSize: 28
                font.weight: Font.Medium
                leftPadding: 6
            }
            Text {
                text: Qt.formatTime(ui.now, "HH:mm")
                color: ui.palette.text
                font.family: ui.fontFamily
                font.pixelSize: 168
                font.weight: Font.DemiBold
                font.letterSpacing: -6
            }
        }

        // Keyboard layout, top right (only when there is more than one).
        Rectangle {
            id: kbPill
            visible: kbSwitcher.hasMultipleKeyboardLayouts
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: 32
            width: kbText.implicitWidth + 40; height: 30; radius: 15
            color: ui.palette.glass
            border.width: 1; border.color: ui.palette.glassBorder
            PW.KeyboardLayoutSwitcher { id: kbSwitcher; anchors.fill: parent; acceptedButtons: Qt.NoButton }
            Row {
                anchors.centerIn: parent
                spacing: 6
                Icon { name: "keyboard"; size: 14; color: ui.palette.text; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    id: kbText
                    text: (kbSwitcher.layoutNames.shortName || "").toUpperCase()
                    color: ui.palette.text
                    font.family: ui.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold
                }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: { kbSwitcher.keyboardLayout.switchToNextLayout(); password.forceActiveFocus() }
            }
        }

        // ---------- resting hint ----------
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 56
            spacing: 10
            opacity: ui.authOpen ? 0 : 1
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 250 } }

            Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: "lock"; size: 20; color: ui.palette.text
                SequentialAnimation on y {
                    loops: Animation.Infinite
                    running: !ui.authOpen
                    NumberAnimation { from: 0; to: -6; duration: 900; easing.type: Easing.InOutSine }
                    NumberAnimation { from: -6; to: 0; duration: 900; easing.type: Easing.InOutSine }
                }
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 140; height: 5; radius: 3
                color: ui.palette.text
                opacity: 0.55
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Press any key or click to unlock"
                color: ui.palette.subtext
                font.family: ui.fontFamily
                font.pixelSize: 13
            }
        }

        // ---------- auth panel ----------
        Column {
            id: auth
            anchors.horizontalCenter: parent.horizontalCenter
            y: ui.authOpen ? ui.height - height - 120 : ui.height + 40
            opacity: ui.authOpen ? 1 : 0
            spacing: 14
            Behavior on y { NumberAnimation { duration: 520; easing.type: Easing.OutQuint } }
            Behavior on opacity { NumberAnimation { duration: 300 } }

            Rectangle {
                id: avatarFrame
                anchors.horizontalCenter: parent.horizontalCenter
                width: 96; height: 96; radius: 48
                color: ui.palette.glass
                border.width: 2
                border.color: ui.palette.accent
                Image {
                    id: face
                    anchors.fill: parent
                    anchors.margins: 3
                    source: ui.userImage
                    fillMode: Image.PreserveAspectCrop
                    visible: false
                }
                Rectangle { id: faceMask; anchors.fill: face; radius: width / 2; visible: false; layer.enabled: true }
                MultiEffect {
                    anchors.fill: face
                    source: face
                    maskEnabled: true
                    maskSource: faceMask
                    visible: face.status === Image.Ready
                }
                Text {
                    anchors.centerIn: parent
                    visible: face.status !== Image.Ready
                    text: ui.userName.charAt(0).toUpperCase()
                    color: ui.palette.text
                    font.family: ui.fontFamily
                    font.pixelSize: 40
                    font.weight: Font.DemiBold
                }
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: ui.userName
                color: ui.palette.text
                font.family: ui.fontFamily
                font.pixelSize: 22
                font.weight: Font.DemiBold
            }

            // Password pill, or a plain button for a passwordless account.
            Item {
                id: pillWrap
                anchors.horizontalCenter: parent.horizontalCenter
                width: 340
                height: 52

                SequentialAnimation {
                    id: shake
                    ParallelAnimation {
                        NumberAnimation { target: pill; property: "x"; to: -14; duration: 50 }
                        NumberAnimation { target: mark; property: "markShake"; to: -14; duration: 50 }
                    }
                    ParallelAnimation {
                        NumberAnimation { target: pill; property: "x"; to: 12; duration: 70 }
                        NumberAnimation { target: mark; property: "markShake"; to: 12; duration: 70 }
                    }
                    ParallelAnimation {
                        NumberAnimation { target: pill; property: "x"; to: -8; duration: 60 }
                        NumberAnimation { target: mark; property: "markShake"; to: -8; duration: 60 }
                    }
                    ParallelAnimation {
                        NumberAnimation { target: pill; property: "x"; to: 5; duration: 60 }
                        NumberAnimation { target: mark; property: "markShake"; to: 5; duration: 60 }
                    }
                    ParallelAnimation {
                        NumberAnimation { target: pill; property: "x"; to: 0; duration: 60 }
                        NumberAnimation { target: mark; property: "markShake"; to: 0; duration: 60 }
                    }
                }

                Rectangle {
                    id: pill
                    width: parent.width; height: parent.height
                    radius: height / 2
                    color: ui.palette.glass
                    border.width: password.activeFocus ? 2 : 1
                    border.color: ui.message && ui.messageError && !ui.needsConfirm ? ui.palette.error
                                 : password.activeFocus ? ui.palette.accent : ui.palette.glassBorder
                    Behavior on border.color { ColorAnimation { duration: 160 } }
                    visible: !ui.needsConfirm

                    TextField {
                        id: password
                        anchors.left: parent.left
                        anchors.right: actions.left
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 22
                        background: null
                        echoMode: reveal.checked ? TextInput.Normal : TextInput.Password
                        passwordCharacter: "●"
                        placeholderText: ui.busy ? "Unlocking…" : "Enter password"
                        placeholderTextColor: ui.palette.subtext
                        color: ui.palette.text
                        selectionColor: ui.palette.accent
                        selectedTextColor: ui.palette.onAccent
                        font.family: ui.fontFamily
                        font.pixelSize: 16
                        font.letterSpacing: reveal.checked ? 0 : 2
                        enabled: !ui.busy
                        onTextEdited: { ui.message = ""; idleTimer.restart(); ui.poke(0.35) }
                        onAccepted: ui.submit()
                        Keys.onEscapePressed: ui.closeAuth()
                    }

                    Row {
                        id: actions
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        GlassButton {
                            id: reveal
                            property bool checked: false
                            width: 40; height: 40
                            palette: ui.palette
                            color: "transparent"; border.width: 0
                            icon: checked ? "eye-off" : "eye"
                            iconSize: 18
                            visible: password.text.length > 0
                            onClicked: { checked = !checked; password.forceActiveFocus() }
                        }
                        GlassButton {
                            width: 40; height: 40
                            palette: ui.palette
                            accent: true
                            icon: "arrow"
                            iconSize: 18
                            opacity: password.text.length > 0 ? 1 : 0
                            scale: password.text.length > 0 ? 1 : 0.6
                            visible: opacity > 0
                            Behavior on opacity { NumberAnimation { duration: 180 } }
                            Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }
                            onClicked: ui.submit()
                        }
                    }
                }

                GlassButton {
                    visible: ui.needsConfirm
                    anchors.centerIn: parent
                    width: 52; height: 52
                    palette: ui.palette
                    accent: true
                    icon: "arrow"
                    onClicked: Qt.quit()
                }
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                height: 18
                text: ui.message ? ui.message : (capsLock.locked ? "Caps Lock is on" : "")
                color: ui.message && ui.messageError ? ui.palette.error : ui.palette.subtext
                font.family: ui.fontFamily
                font.pixelSize: 13
                font.weight: Font.Medium
            }
        }

        // ---------- sleep ----------
        GlassButton {
            id: powerBtn
            visible: sessionManagement.canSuspend
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 32
            palette: ui.palette
            icon: "sleep"
            onClicked: { idleTimer.restart(); sessionManagement.suspend() }
        }
    }

    // ---------- input ----------
    ScreenLocker.ActiveScreenMonitor {
        lockscreenState: ScreenLocker.LockscreenState
        window: ui.Window.window
        onActiveChanged: if (!active && ui.authOpen && password.text === "") ui.closeAuth()
    }
    Item {
        id: lockFocus
        anchors.fill: parent
        z: -1
        focus: true
        Keys.onPressed: (event) => {
            const ignored = [Qt.Key_Escape, Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta,
                             Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_CapsLock, Qt.Key_NumLock, Qt.Key_unknown]
            if (ignored.indexOf(event.key) >= 0) return
            ui.poke(0.35)
            ui.openAuth(event.text && event.text.trim().length ? event.text : "")
            event.accepted = true
        }
    }
    MouseArea {
        anchors.fill: parent
        z: -1
        hoverEnabled: true
        cursorShape: ui.authOpen ? Qt.ArrowCursor : Qt.BlankCursor
        property bool seen: false
        onPositionChanged: { if (seen) ui.poke(0.04); seen = true }   // the first event is the pointer appearing
        onClicked: { ui.openAuth(); password.forceActiveFocus() }
    }

    ParallelAnimation {
        id: exitAnim
        onFinished: Qt.quit()
        NumberAnimation { target: ui; property: "unlock"; to: 1; duration: 350; easing.type: Easing.InCubic }
        NumberAnimation { target: stage; property: "opacity"; to: 0; duration: 300 }
        NumberAnimation { target: stage; property: "scale"; to: 1.06; duration: 350; easing.type: Easing.InCubic }
    }

    Component.onCompleted: lockFocus.forceActiveFocus()
}
