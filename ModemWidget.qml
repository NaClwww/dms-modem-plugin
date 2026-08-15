import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Modules.Plugins
import qs.Services
import qs.Widgets

PluginComponent {
    id: root

    property var modems: []
    property bool refreshing: false
    property bool commandRunning: false
    property string errorMessage: ""
    property bool wwanRadioEnabled: false
    property bool wwanRadioKnown: false
    readonly property var primaryModem: modems.length > 0 ? modems[0] : null
    readonly property bool modemEnabled: wwanRadioKnown ? wwanRadioEnabled : primaryModem !== null && !["disabled", "failed", "unknown"].includes(primaryModem.state)

    function value(object, key, fallback) {
        if (!object || object[key] === undefined || object[key] === null || object[key] === "")
            return fallback;

        return object[key];
    }

    function modemId(path) {
        const parts = path.split("/");
        return parts[parts.length - 1];
    }

    function normalizeModem(path, response) {
        const modem = response.modem || {
        };
        const generic = modem.generic || {
        };
        const cellular = modem["3gpp"] || {
        };
        const quality = value(generic, "signal-quality", {
        });
        const access = value(generic, "access-technologies", []);
        return {
            "id": modemId(path),
            "path": path,
            "manufacturer": value(generic, "manufacturer", ""),
            "model": value(generic, "model", "Mobile modem"),
            "state": value(generic, "state", "unknown"),
            "operator": value(cellular, "operator-name", "No network"),
            "signal": Number(value(quality, "value", 0)),
            "access": Array.isArray(access) ? access.join(", ") : String(access || ""),
            "numbers": value(generic, "own-numbers", [])
        };
    }

    function refresh() {
        if (refreshing || commandRunning)
            return ;

        refreshing = true;
        errorMessage = "";
        refreshWwanRadio();
        Proc.runCommand("modemManager.list", ["mmcli", "--list-modems", "--output-json"], (stdout, exitCode) => {
            if (exitCode !== 0) {
                root.modems = [];
                root.refreshing = false;
                root.errorMessage = "Unable to contact ModemManager";
                return ;
            }
            let paths = [];
            try {
                paths = JSON.parse(stdout)["modem-list"] || [];
            } catch (error) {
                root.refreshing = false;
                root.errorMessage = "Invalid response from mmcli";
                return ;
            }
            if (paths.length === 0) {
                root.modems = [];
                root.refreshing = false;
                return ;
            }
            const results = [];
            let pending = paths.length;
            paths.forEach((path) => {
                const id = root.modemId(path);
                Proc.runCommand("modemManager.info." + id, ["mmcli", "--modem", id, "--output-json"], (infoOutput, infoExitCode) => {
                    if (infoExitCode === 0) {
                        try {
                            results.push(root.normalizeModem(path, JSON.parse(infoOutput)));
                        } catch (error) {
                            console.warn("ModemManager plugin: could not parse modem", id, error);
                        }
                    }
                    pending--;
                    if (pending === 0) {
                        results.sort((a, b) => {
                            return Number(a.id) - Number(b.id);
                        });
                        root.modems = results;
                        root.refreshing = false;
                        if (results.length === 0)
                            root.errorMessage = "No readable modem found";

                    }
                });
            });
        });
    }

    function refreshWwanRadio() {
        Proc.runCommand("modemManager.wwanRadio", ["nmcli", "--terse", "--fields", "WWAN", "radio"], (stdout, exitCode) => {
            if (exitCode !== 0)
                return ;

            const state = stdout.trim().toLowerCase();
            root.wwanRadioEnabled = state === "enabled";
            root.wwanRadioKnown = true;
        });
    }

    function setModemEnabled(modem, enabled) {
        if (commandRunning)
            return ;

        commandRunning = true;
        errorMessage = "";
        const state = enabled ? "on" : "off";
        Proc.runCommand("modemManager.wwanRadio." + state, ["nmcli", "radio", "wwan", state], (stdout, exitCode) => {
            root.commandRunning = false;
            if (exitCode !== 0) {
                root.errorMessage = enabled ? "Could not enable WWAN" : "Could not disable WWAN";
                ToastService.showError("Mobile Network", root.errorMessage);
            } else {
                root.wwanRadioEnabled = enabled;
                root.wwanRadioKnown = true;
            }
            refreshDelay.restart();
        });
    }

    function stateLabel(state) {
        const labels = {
            "connected": "Connected",
            "registered": "Registered",
            "searching": "Searching",
            "enabled": "Enabled",
            "enabling": "Enabling",
            "disabling": "Disabling",
            "disabled": "Disabled",
            "locked": "SIM locked",
            "failed": "Failed",
            "initializing": "Initializing"
        };
        return labels[state] || "Unknown";
    }

    ccWidgetIcon: modemEnabled ? "signal_cellular_alt" : "signal_cellular_off"
    ccWidgetPrimaryText: "Mobile Network"
    ccWidgetSecondaryText: {
        if (refreshing && modems.length === 0)
            return "Scanning…";

        if (errorMessage.length > 0)
            return errorMessage;

        if (!primaryModem)
            return "No modem found";

        if (primaryModem.operator !== "No network")
            return primaryModem.operator + " · " + primaryModem.signal + "%";

        return stateLabel(primaryModem.state);
    }
    ccWidgetIsActive: modemEnabled
    onCcWidgetToggled: {
        setModemEnabled(primaryModem, !modemEnabled);
    }

    Timer {
        interval: 5000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Timer {
        id: refreshDelay

        interval: 1200
        onTriggered: root.refresh()
    }

    ccDetailContent: Component {
        Rectangle {
            id: detailRoot

            implicitHeight: detailColumn.implicitHeight + Theme.spacingM * 2
            radius: Theme.cornerRadius
            color: Theme.surfaceContainerHigh

            Column {
                id: detailColumn

                anchors.fill: parent
                anchors.margins: Theme.spacingM
                spacing: Theme.spacingS

                RowLayout {
                    width: parent.width

                    StyledText {
                        Layout.fillWidth: true
                        text: "Mobile Network"
                        color: Theme.surfaceText
                        font.pixelSize: Theme.fontSizeLarge
                        font.weight: Font.Medium
                    }

                    DankIcon {
                        name: root.refreshing ? "sync" : "refresh"
                        color: Theme.primary
                        size: Theme.iconSize

                        MouseArea {
                            anchors.fill: parent
                            enabled: !root.refreshing && !root.commandRunning
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.refresh()
                        }

                    }

                }

                StyledText {
                    visible: root.errorMessage.length > 0
                    width: parent.width
                    text: root.errorMessage
                    color: Theme.error
                    font.pixelSize: Theme.fontSizeSmall
                    wrapMode: Text.WordWrap
                }

                StyledText {
                    visible: !root.refreshing && root.modems.length === 0 && root.errorMessage.length === 0
                    width: parent.width
                    text: "No ModemManager device was detected."
                    color: Theme.surfaceVariantText
                    font.pixelSize: Theme.fontSizeMedium
                    wrapMode: Text.WordWrap
                }

                Repeater {
                    model: root.modems

                    Rectangle {
                        required property var modelData

                        width: parent.width
                        height: modemColumn.implicitHeight + Theme.spacingM * 2
                        radius: Theme.cornerRadius
                        color: Theme.surfaceContainerHighest

                        Column {
                            id: modemColumn

                            anchors.fill: parent
                            anchors.margins: Theme.spacingM
                            spacing: Theme.spacingXS

                            RowLayout {
                                width: parent.width

                                Column {
                                    Layout.fillWidth: true
                                    spacing: 1

                                    StyledText {
                                        width: parent.width
                                        text: modelData.model
                                        color: Theme.surfaceText
                                        font.pixelSize: Theme.fontSizeMedium
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }

                                    StyledText {
                                        width: parent.width
                                        text: modelData.manufacturer || ("Modem " + modelData.id)
                                        color: Theme.surfaceVariantText
                                        font.pixelSize: Theme.fontSizeSmall
                                        elide: Text.ElideRight
                                    }

                                }

                                DankToggle {
                                    checked: root.modemEnabled
                                    enabled: !root.commandRunning
                                    onToggled: (checked) => {
                                        return root.setModemEnabled(modelData, checked);
                                    }
                                }

                            }

                            StyledText {
                                width: parent.width
                                text: root.stateLabel(modelData.state) + " · " + modelData.operator
                                color: Theme.surfaceText
                                font.pixelSize: Theme.fontSizeSmall
                                elide: Text.ElideRight
                            }

                            StyledText {
                                visible: modelData.access.length > 0 || modelData.signal > 0
                                width: parent.width
                                text: (modelData.access.length > 0 ? modelData.access.toUpperCase() + " · " : "") + modelData.signal + "% signal"
                                color: Theme.surfaceVariantText
                                font.pixelSize: Theme.fontSizeSmall
                                elide: Text.ElideRight
                            }

                        }

                    }

                }

            }

        }

    }

}
