import QtQuick
import QtQuick.Layouts
import Quickshell.Wayland
import qs.Common
import qs.Modals.Common
import qs.Modules.Plugins
import qs.Services
import qs.Widgets

PluginComponent {
    id: root

    // DetailHost creates a second widget instance without injecting pluginId or
    // pluginService. Resolve the daemon through the DMS singleton so both the
    // collapsed tile and expanded detail bind to the same persistent Store.
    readonly property var backend: PluginService.pluginDaemonInstances["modemManager"] || null
    property string selectedModemId: pluginData.selectedModemId || ""
    property string newProfileName: ""
    property string newProfileApn: ""
    property string newProfileUsername: ""
    property string newProfilePassword: ""
    property bool newProfileAutoConfig: false
    property bool newProfileAllowRoaming: true
    property bool newProfileAutoconnect: true
    property bool controlCenterFocusReleased: false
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
        if (pluginService) pluginService.savePluginData(pluginId, "selectedModemId", stableId);
    }

    function modemOptions() { return backend ? backend.modems.map(m => backend.modemLabel(m)) : []; }
    function selectByLabel(label) {
        if (!backend) return;
        const modem = backend.modems.find(m => backend.modemLabel(m) === label);
        if (modem) selectModem(modem.stableId);
    }

    function profileClicked(profile) {
        if (!backend || !selectedModem || backend.busy) return;
        if (backend.isActive(profile.uuid, selectedModem.interfaceName))
            backend.disconnect(selectedModem.interfaceName, profile.uuid);
        else
            backend.activate(profile.uuid, selectedModem.interfaceName);
    }

    function openAddDialog() {
        newProfileName = "";
        newProfileApn = "";
        newProfileUsername = "";
        newProfilePassword = "";
        newProfileAutoConfig = false;
        newProfileAllowRoaming = true;
        newProfileAutoconnect = true;
        if (backend) backend.errorMessage = "";
        releaseControlCenterFocus();
        addProfileModal.open();
    }

    function closeAddDialog() {
        addProfileModal.close();
    }

    function releaseControlCenterFocus() {
        const popout = PopoutService.controlCenterPopout;
        if (!popout || controlCenterFocusReleased) return;
        popout.customKeyboardFocus = WlrKeyboardFocus.None;
        controlCenterFocusReleased = true;
    }

    function restoreControlCenterFocus() {
        const popout = PopoutService.controlCenterPopout;
        if (!popout || !controlCenterFocusReleased) return;
        popout.customKeyboardFocus = Qt.binding(function () {
            return popout.anyModalOpen ? WlrKeyboardFocus.None : null;
        });
        controlCenterFocusReleased = false;
    }

    function saveNewProfile() {
        if (!backend || backend.busy) return;
        backend.saveProfile({
            name: newProfileName,
            apn: newProfileApn,
            autoConfig: newProfileAutoConfig,
            username: newProfileAutoConfig ? "" : newProfileUsername,
            password: newProfileAutoConfig ? "" : newProfilePassword,
            allowRoaming: newProfileAllowRoaming,
            autoconnect: newProfileAutoconnect,
            autoconnectPriority: 0,
            metered: "unknown",
            networkId: "",
            mtu: "",
            passwordChanged: !newProfileAutoConfig && newProfilePassword.length > 0
        });
    }

    ccWidgetIcon: backend && backend.wwanEnabled ? "signal_cellular_alt" : "signal_cellular_off"
    ccWidgetPrimaryText: "Mobile Network"
    ccWidgetSecondaryText: {
        if (!backend || (backend.refreshing && !selectedModem)) return "Scanning…";
        if (!selectedModem) return "No modem found";
        const connected = backend.activeUuidFor(selectedModem.interfaceName);
        if (connected) return (selectedModem.operatorName || "Connected") + " · " + selectedModem.signal + "%";
        return selectedModem.operatorName || "Disconnected";
    }
    ccWidgetIsActive: backend ? backend.wwanEnabled : false
    onCcWidgetToggled: if (backend) backend.setRadio(!backend.wwanEnabled)

    Connections {
        target: backend
        function onRefreshed() { root.ensureSelection(); }
        function onOperationCompleted(success, operation, uuid) {
            if (success && operation === "save") root.closeAddDialog();
        }
    }

    Component.onDestruction: restoreControlCenterFocus()

    ccDetailContent: Component {
        Rectangle {
            implicitHeight: content.implicitHeight + Theme.spacingM * 2
            radius: Theme.cornerRadius
            color: Theme.surfaceContainerHigh

            Column {
                id: content
                anchors.fill: parent
                anchors.margins: Theme.spacingM
                spacing: Theme.spacingS

                RowLayout {
                    width: parent.width
                    StyledText { Layout.fillWidth: true; text: "Mobile Network"; color: Theme.surfaceText; font.pixelSize: Theme.fontSizeLarge; font.weight: Font.Medium }
                    DankButton {
                        text: "Add Profile"
                        iconName: "add"
                        buttonHeight: 36
                        horizontalPadding: Theme.spacingM
                        backgroundColor: Theme.withAlpha(Theme.surfaceContainerHigh, 0)
                        textColor: Theme.primary
                        enabled: !backend.busy
                        onClicked: root.openAddDialog()
                    }
                    DankActionButton { iconName: "refresh"; enabled: !backend.refreshing && !backend.busy; onClicked: backend.refresh() }
                    DankActionButton {
                        iconName: "settings"
                        onClicked: { PopoutService.closeControlCenter(); PopoutService.openSettingsWithTab("plugins"); }
                    }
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
                    text: root.selectedModem ? ((root.selectedModem.operatorName || "No network") + " · " + root.selectedModem.signal + "%" + (root.selectedModem.access ? " · " + root.selectedModem.access.toUpperCase() : "")) : ""
                    color: Theme.surfaceVariantText
                    font.pixelSize: Theme.fontSizeSmall
                    elide: Text.ElideRight
                }

                StyledText { visible: backend.errorMessage.length > 0; width: parent.width; text: backend.errorMessage; color: Theme.error; wrapMode: Text.WordWrap }
                StyledText { visible: !backend.refreshing && backend.modems.length === 0; width: parent.width; text: "No modem detected. Profiles can still be managed in Settings."; color: Theme.surfaceVariantText; wrapMode: Text.WordWrap }

                Repeater {
                    model: backend.profiles
                    Rectangle {
                        required property var modelData
                        readonly property bool connected: root.selectedModem && backend.isActive(modelData.uuid, root.selectedModem.interfaceName)
                        width: parent.width
                        height: 58
                        radius: Theme.cornerRadius
                        color: mouse.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainer
                        border.width: connected ? 2 : 1
                        border.color: connected ? Theme.primary : Theme.outlineStrong

                        RowLayout {
                            anchors.fill: parent; anchors.margins: Theme.spacingS
                            Column {
                                Layout.fillWidth: true
                                StyledText { width: parent.width; text: modelData.name; color: Theme.surfaceText; font.weight: Font.Medium; elide: Text.ElideRight }
                                StyledText { width: parent.width; text: modelData.autoConfig ? "Automatic APN" : (modelData.apn || "No APN"); color: Theme.surfaceVariantText; font.pixelSize: Theme.fontSizeSmall; elide: Text.ElideRight }
                            }
                            StyledText {
                                text: backend.pendingUuid === modelData.uuid ? (backend.pendingAction === "disconnect" ? "Disconnecting…" : "Connecting…") : (parent.parent.connected ? "Connected" : "")
                                color: Theme.primary; font.pixelSize: Theme.fontSizeSmall
                            }
                        }
                        MouseArea { id: mouse; anchors.fill: parent; hoverEnabled: true; enabled: !!root.selectedModem && !backend.busy; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: root.profileClicked(modelData) }
                    }
                }

            }
        }
    }

    DankModal {
        id: addProfileModal

        layerNamespace: "dms:mobile-network-add-profile"
        keepPopoutsOpen: true
        allowStacking: true
        modalWidth: 420
        modalHeight: contentLoader.item ? contentLoader.item.implicitHeight + Theme.spacingL * 2 : 520
        enableShadow: true
        onBackgroundClicked: root.closeAddDialog()
        onDialogClosed: root.restoreControlCenterFocus()
        onOpened: Qt.callLater(function () {
            if (contentLoader.item && contentLoader.item.nameInputRef)
                contentLoader.item.nameInputRef.forceActiveFocus();
        })

        content: Component {
            FocusScope {
                anchors.fill: parent
                implicitHeight: addColumn.implicitHeight
                focus: true

                property alias nameInputRef: profileNameInput

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        root.saveNewProfile();
                        event.accepted = true;
                    }
                }

                Column {
                    id: addColumn
                    anchors.fill: parent
                    anchors.margins: Theme.spacingL
                    spacing: Theme.spacingM

                    RowLayout {
                        width: parent.width
                        StyledText {
                            Layout.fillWidth: true
                            text: "Add Mobile Profile"
                            color: Theme.surfaceText
                            font.pixelSize: Theme.fontSizeLarge
                            font.weight: Font.Medium
                        }
                        DankActionButton {
                            iconName: "close"
                            onClicked: root.closeAddDialog()
                        }
                    }

                    Column {
                        width: parent.width
                        spacing: Theme.spacingXS
                        StyledText { text: "Profile name"; color: Theme.surfaceText }
                        DankTextField {
                            id: profileNameInput
                            width: parent.width
                            placeholderText: "China Mobile"
                            text: root.newProfileName
                            onTextChanged: root.newProfileName = text
                        }
                    }

                    Column {
                        width: parent.width
                        spacing: Theme.spacingXS
                        StyledText { text: "APN"; color: Theme.surfaceText }
                        DankTextField {
                            width: parent.width
                            placeholderText: "cmnet"
                            enabled: !root.newProfileAutoConfig
                            text: root.newProfileApn
                            onTextChanged: root.newProfileApn = text
                        }
                    }

                    DankToggle {
                        width: parent.width
                        text: "Automatic APN configuration"
                        checked: root.newProfileAutoConfig
                        onToggled: value => root.newProfileAutoConfig = value
                    }

                    RowLayout {
                        width: parent.width
                        spacing: Theme.spacingM

                        Column {
                            Layout.fillWidth: true
                            spacing: Theme.spacingXS
                            StyledText { text: "Username"; color: Theme.surfaceText }
                            DankTextField {
                                width: parent.width
                                placeholderText: "Optional"
                                enabled: !root.newProfileAutoConfig
                                text: root.newProfileUsername
                                onTextChanged: root.newProfileUsername = text
                            }
                        }

                        Column {
                            Layout.fillWidth: true
                            spacing: Theme.spacingXS
                            StyledText { text: "Password"; color: Theme.surfaceText }
                            DankTextField {
                                width: parent.width
                                placeholderText: "Optional"
                                enabled: !root.newProfileAutoConfig
                                echoMode: TextInput.Password
                                text: root.newProfilePassword
                                onTextChanged: root.newProfilePassword = text
                            }
                        }
                    }

                    RowLayout {
                        width: parent.width
                        spacing: Theme.spacingM
                        DankToggle {
                            Layout.fillWidth: true
                            text: "Allow roaming"
                            checked: root.newProfileAllowRoaming
                            onToggled: value => root.newProfileAllowRoaming = value
                        }
                        DankToggle {
                            Layout.fillWidth: true
                            text: "Autoconnect"
                            checked: root.newProfileAutoconnect
                            onToggled: value => root.newProfileAutoconnect = value
                        }
                    }

                    StyledText {
                        visible: backend && backend.errorMessage.length > 0
                        width: parent.width
                        text: backend ? backend.errorMessage : ""
                        color: Theme.error
                        wrapMode: Text.WordWrap
                    }

                    RowLayout {
                        width: parent.width
                        Item { Layout.fillWidth: true }
                        DankButton { text: "Cancel"; onClicked: root.closeAddDialog() }
                        DankButton {
                            text: backend && backend.busy ? "Saving…" : "Save"
                            iconName: "save"
                            enabled: backend && !backend.busy
                            onClicked: root.saveNewProfile()
                        }
                    }
                }
            }
        }
    }
}
