import QtQuick
import QtQuick.Layouts
import qs.Common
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
    property bool adding: false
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
            if (success && operation === "save") root.adding = false;
        }
    }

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

                DankButton { visible: !root.adding; text: "Add Profile"; iconName: "add"; onClicked: root.adding = true }

                Column {
                    visible: root.adding
                    width: parent.width
                    spacing: Theme.spacingS
                    DankTextField { id: quickName; width: parent.width; placeholderText: "Profile name" }
                    DankTextField { id: quickApn; width: parent.width; placeholderText: "APN" }
                    RowLayout {
                        width: parent.width
                        Item { Layout.fillWidth: true }
                        DankButton { text: "Cancel"; onClicked: root.adding = false }
                        DankButton {
                            text: "Save"; iconName: "save"; enabled: !backend.busy
                            onClicked: backend.saveProfile({ name: quickName.text, apn: quickApn.text, autoConfig: false, username: "", allowRoaming: true, autoconnect: true, autoconnectPriority: 0, metered: "unknown", networkId: "", mtu: "", passwordChanged: false })
                        }
                    }
                }
            }
        }
    }
}
