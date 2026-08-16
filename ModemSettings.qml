import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Modules.Plugins
import qs.Widgets

PluginSettings {
    id: root
    pluginId: "modemManager"

    readonly property var backend: pluginService && pluginService.pluginDaemonInstances && pluginService.pluginDaemonInstances[pluginId]
        ? pluginService.pluginDaemonInstances[pluginId] : null
    property string selectedModemId: ""
    property string editingUuid: ""
    property string deleteConfirmUuid: ""
    property bool editorOpen: false
    property bool draftAutoConfig: false
    property bool draftAllowRoaming: true
    property bool draftAutoconnect: true
    property bool draftPasswordChanged: false
    property string draftMetered: "unknown"

    readonly property var selectedModem: {
        if (!backend || !backend.modems.length) return null;
        const match = backend.modems.find(m => m.stableId === selectedModemId);
        return match || backend.modems[0];
    }

    function ensureSelection() {
        if (!backend || !backend.modems.length) return;
        if (!backend.modems.some(m => m.stableId === selectedModemId)) selectModem(backend.modems[0].stableId);
    }

    function selectModem(stableId) {
        selectedModemId = stableId;
        saveValue("selectedModemId", stableId);
    }

    function modemOptions() { return backend ? backend.modems.map(m => backend.modemLabel(m)) : []; }
    function selectByLabel(label) {
        if (!backend) return;
        const modem = backend.modems.find(m => backend.modemLabel(m) === label);
        if (modem) selectModem(modem.stableId);
    }

    function profileClicked(profile) {
        if (!backend || !selectedModem || backend.busy) return;
        if (backend.isActive(profile.uuid, selectedModem.interfaceName)) backend.disconnect(selectedModem.interfaceName, profile.uuid);
        else backend.activate(profile.uuid, selectedModem.interfaceName);
    }

    function beginAdd() {
        editingUuid = "";
        nameInput.text = ""; apnInput.text = ""; usernameInput.text = ""; passwordInput.text = "";
        priorityInput.text = "0"; networkInput.text = ""; mtuInput.text = "";
        draftAutoConfig = false; draftAllowRoaming = true; draftAutoconnect = true;
        draftPasswordChanged = false; draftMetered = "unknown"; editorOpen = true;
    }

    function beginEdit(profile) {
        editingUuid = profile.uuid;
        nameInput.text = profile.name; apnInput.text = profile.apn; usernameInput.text = profile.username;
        passwordInput.text = ""; priorityInput.text = String(profile.autoconnectPriority || 0);
        networkInput.text = profile.networkId || ""; mtuInput.text = profile.mtu || "";
        draftAutoConfig = profile.autoConfig; draftAllowRoaming = profile.allowRoaming;
        draftAutoconnect = profile.autoconnect; draftPasswordChanged = false;
        draftMetered = profile.metered || "unknown"; editorOpen = true;
    }

    function saveDraft() {
        if (!backend) return;
        backend.saveProfile({
            uuid: editingUuid, name: nameInput.text, autoConfig: draftAutoConfig,
            apn: apnInput.text, username: usernameInput.text, password: passwordInput.text,
            passwordChanged: draftPasswordChanged, allowRoaming: draftAllowRoaming,
            autoconnect: draftAutoconnect, autoconnectPriority: Number(priorityInput.text || 0),
            metered: draftMetered, networkId: networkInput.text, mtu: mtuInput.text
        });
    }

    Component.onCompleted: {
        selectedModemId = loadValue("selectedModemId", "");
    }

    Connections {
        target: backend
        function onRefreshed() { root.ensureSelection(); }
        function onOperationCompleted(success, operation, uuid) {
            if (success && operation === "save") root.editorOpen = false;
            if (success && operation === "delete") root.deleteConfirmUuid = "";
        }
    }

    StyledText { width: parent.width; text: "Mobile Network"; color: Theme.surfaceText; font.pixelSize: Theme.fontSizeLarge; font.weight: Font.Bold }

    RowLayout {
        width: parent.width
        StyledText {
            Layout.fillWidth: true
            text: backend.refreshing ? "Refreshing NetworkManager and modem state…" : (backend.modems.length ? "Select a profile to connect the selected modem." : "No modem detected. You can still manage profiles.")
            color: Theme.surfaceVariantText; font.pixelSize: Theme.fontSizeSmall; wrapMode: Text.WordWrap
        }
        DankActionButton { iconName: "refresh"; enabled: !backend.refreshing && !backend.busy; onClicked: backend.refresh() }
    }

    DankDropdown {
        visible: backend.modems.length > 1
        width: parent.width
        text: "Modem device"
        options: root.modemOptions()
        currentValue: root.selectedModem ? backend.modemLabel(root.selectedModem) : ""
        onValueChanged: value => root.selectByLabel(value)
    }

    StyledText {
        visible: !!root.selectedModem
        width: parent.width
        text: root.selectedModem ? (backend.modemLabel(root.selectedModem) + " · " + (root.selectedModem.interfaceName || "No NetworkManager interface")) : ""
        color: Theme.surfaceVariantText; font.pixelSize: Theme.fontSizeSmall
    }

    StyledText { visible: backend.errorMessage.length > 0; width: parent.width; text: backend.errorMessage; color: Theme.error; wrapMode: Text.WordWrap }
    StyledText { visible: backend.statusMessage.length > 0 && !backend.errorMessage; width: parent.width; text: backend.statusMessage; color: Theme.primary; wrapMode: Text.WordWrap }

    RowLayout {
        width: parent.width
        StyledText { Layout.fillWidth: true; text: "Profiles"; color: Theme.surfaceText; font.pixelSize: Theme.fontSizeMedium; font.weight: Font.Bold }
        DankButton { text: "Add Profile"; iconName: "add"; enabled: !backend.busy; onClicked: root.beginAdd() }
    }

    Repeater {
        model: backend.profiles
        Rectangle {
            required property var modelData
            readonly property bool connected: root.selectedModem && backend.isActive(modelData.uuid, root.selectedModem.interfaceName)
            width: parent.width
            height: 68
            radius: Theme.cornerRadius
            color: cardMouse.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainer
            border.width: connected ? 2 : 1
            border.color: connected ? Theme.primary : Theme.outlineStrong

            MouseArea { id: cardMouse; anchors.fill: parent; hoverEnabled: true; enabled: !!root.selectedModem && !backend.busy; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: root.profileClicked(modelData) }

            RowLayout {
                anchors.fill: parent; anchors.margins: Theme.spacingS
                Column {
                    Layout.fillWidth: true
                    StyledText { width: parent.width; text: modelData.name; color: Theme.surfaceText; font.weight: Font.Medium; elide: Text.ElideRight }
                    StyledText { width: parent.width; text: (modelData.autoConfig ? "Automatic APN" : (modelData.apn || "No APN")) + (modelData.autoconnect ? " · Autoconnect" : ""); color: Theme.surfaceVariantText; font.pixelSize: Theme.fontSizeSmall; elide: Text.ElideRight }
                }
                StyledText {
                    text: backend.pendingUuid === modelData.uuid ? (backend.pendingAction === "disconnect" ? "Disconnecting…" : "Working…") : (parent.parent.connected ? "Connected" : "")
                    color: Theme.primary; font.pixelSize: Theme.fontSizeSmall
                }
                DankActionButton { iconName: "edit"; enabled: !backend.busy; onClicked: root.beginEdit(modelData) }
                DankActionButton { iconName: "delete"; iconColor: Theme.error; enabled: !backend.busy; onClicked: root.deleteConfirmUuid = modelData.uuid }
            }
        }
    }

    Rectangle {
        visible: root.deleteConfirmUuid.length > 0
        width: parent.width
        height: confirmRow.implicitHeight + Theme.spacingM * 2
        radius: Theme.cornerRadius
        color: Theme.surfaceContainerHigh
        RowLayout {
            id: confirmRow; anchors.fill: parent; anchors.margins: Theme.spacingM
            StyledText { Layout.fillWidth: true; text: "Delete this NetworkManager profile? An active connection may be interrupted."; color: Theme.surfaceText; wrapMode: Text.WordWrap }
            DankButton { text: "Cancel"; onClicked: root.deleteConfirmUuid = "" }
            DankButton { text: "Delete"; textColor: Theme.error; onClicked: backend.deleteProfile(root.deleteConfirmUuid) }
        }
    }

    Column {
        visible: root.editorOpen
        width: parent.width
        spacing: Theme.spacingS

        StyledText { text: root.editingUuid ? "Edit Profile" : "Add Profile"; color: Theme.surfaceText; font.pixelSize: Theme.fontSizeMedium; font.weight: Font.Bold }

        GridLayout {
            width: parent.width
            columns: width >= 620 ? 2 : 1
            columnSpacing: Theme.spacingM; rowSpacing: Theme.spacingS

            Column { Layout.fillWidth: true; StyledText { text: "Profile name *"; color: Theme.surfaceText } DankTextField { id: nameInput; width: parent.width; placeholderText: "China Mobile" } }
            Column { Layout.fillWidth: true; StyledText { text: "APN *"; color: Theme.surfaceText } DankTextField { id: apnInput; width: parent.width; enabled: !root.draftAutoConfig; placeholderText: "cmnet" } }
            DankToggle { Layout.fillWidth: true; text: "Automatic APN configuration"; checked: root.draftAutoConfig; onToggled: value => root.draftAutoConfig = value }
            DankToggle { Layout.fillWidth: true; text: "Allow roaming"; checked: root.draftAllowRoaming; onToggled: value => root.draftAllowRoaming = value }
            Column { Layout.fillWidth: true; StyledText { text: "Username"; color: Theme.surfaceText } DankTextField { id: usernameInput; width: parent.width; enabled: !root.draftAutoConfig; placeholderText: "Optional" } }
            Column {
                Layout.fillWidth: true
                StyledText { text: root.editingUuid ? "Password (blank keeps existing)" : "Password"; color: Theme.surfaceText }
                DankTextField { id: passwordInput; width: parent.width; enabled: !root.draftAutoConfig; echoMode: TextInput.Password; placeholderText: "Optional"; onTextChanged: root.draftPasswordChanged = true }
            }
            DankToggle { Layout.fillWidth: true; text: "Autoconnect"; checked: root.draftAutoconnect; onToggled: value => root.draftAutoconnect = value }
            Column { Layout.fillWidth: true; StyledText { text: "Autoconnect priority"; color: Theme.surfaceText } DankTextField { id: priorityInput; width: parent.width; placeholderText: "0"; validator: IntValidator {} } }
            DankDropdown { Layout.fillWidth: true; text: "Metered"; options: ["unknown", "yes", "no"]; currentValue: root.draftMetered; onValueChanged: value => root.draftMetered = value }
            Item { Layout.fillWidth: true; implicitHeight: 1 }
            Column { Layout.fillWidth: true; StyledText { text: "Network ID (MCC/MNC)"; color: Theme.surfaceText } DankTextField { id: networkInput; width: parent.width; placeholderText: "Optional"; validator: RegularExpressionValidator { regularExpression: /\d{0,6}/ } } }
            Column { Layout.fillWidth: true; StyledText { text: "MTU"; color: Theme.surfaceText } DankTextField { id: mtuInput; width: parent.width; placeholderText: "Automatic"; validator: IntValidator { bottom: 1 } } }
        }

        RowLayout {
            width: parent.width
            DankButton { visible: !!root.editingUuid; text: "Clear Password"; onClicked: { passwordInput.text = ""; root.draftPasswordChanged = true; } }
            Item { Layout.fillWidth: true }
            DankButton { text: "Cancel"; onClicked: root.editorOpen = false }
            DankButton { text: backend.busy ? "Saving…" : "Save"; iconName: "save"; enabled: !backend.busy; onClicked: root.saveDraft() }
        }
    }
}
