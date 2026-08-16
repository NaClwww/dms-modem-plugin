import QtQuick
import qs.Common
import qs.Modules.Plugins

PluginComponent {
    id: backendStore

    property string commandPrefix: "modemManager"
    property var modems: []
    property var profiles: []
    property var activeByDevice: ({})
    property bool wwanEnabled: false
    property bool wwanKnown: false
    property bool refreshing: false
    property bool busy: false
    property string pendingAction: ""
    property string pendingUuid: ""
    property string errorMessage: ""
    property string statusMessage: ""

    signal refreshed
    signal operationCompleted(bool success, string operation, string uuid)

    function splitEscaped(text, separator) {
        const values = [];
        let value = "";
        let escaped = false;
        for (let i = 0; i < text.length; ++i) {
            const ch = text[i];
            if (escaped) {
                value += ch;
                escaped = false;
            } else if (ch === "\\") {
                escaped = true;
            } else if (ch === separator) {
                values.push(value);
                value = "";
            } else {
                value += ch;
            }
        }
        values.push(value);
        return values;
    }

    function clean(value) {
        const text = String(value === undefined || value === null ? "" : value);
        return text === "--" ? "" : text;
    }

    function asBool(value, fallback) {
        const text = clean(value).toLowerCase();
        if (["yes", "true", "on", "1"].includes(text)) return true;
        if (["no", "false", "off", "0"].includes(text)) return false;
        return fallback;
    }

    function modemId(path) {
        const parts = String(path).split("/");
        return parts[parts.length - 1];
    }

    function modemLabel(modem) {
        if (!modem) return "";
        return (modem.manufacturer ? modem.manufacturer + " " : "") + modem.model;
    }

    function activeUuidFor(interfaceName) {
        return activeByDevice[interfaceName] || "";
    }

    function isActive(uuid, interfaceName) {
        return !!uuid && activeUuidFor(interfaceName) === uuid;
    }

    function refresh() {
        if (refreshing || busy) return;
        refreshing = true;
        errorMessage = "";
        loadRadio();
        loadModems();
        loadProfiles();
    }

    function loadRadio() {
        Proc.runCommand(commandPrefix + ".radio", ["env", "LC_ALL=C", "nmcli", "--terse", "--fields", "WWAN", "radio"], (output, code) => {
            if (code === 0) {
                backendStore.wwanEnabled = output.trim().toLowerCase() === "enabled";
                backendStore.wwanKnown = true;
                backendStore.refreshed();
            }
        });
    }

    function setRadio(enabled) {
        if (busy) return;
        busy = true; pendingAction = "radio"; pendingUuid = ""; errorMessage = "";
        Proc.runCommand(commandPrefix + ".radio.set", ["env", "LC_ALL=C", "nmcli", "radio", "wwan", enabled ? "on" : "off"], (output, code) => {
            if (code === 0) { backendStore.wwanEnabled = enabled; backendStore.wwanKnown = true; backendStore.refreshed(); }
            backendStore.finish(code === 0, "radio", "", code === 0 ? (enabled ? "WWAN enabled" : "WWAN disabled") : output);
        });
    }

    property bool modemLoadDone: false
    property bool profileLoadDone: false

    function finishPart(part) {
        if (part === "modems") modemLoadDone = true;
        if (part === "profiles") profileLoadDone = true;
        if (modemLoadDone && profileLoadDone) {
            refreshing = false;
            modemLoadDone = false;
            profileLoadDone = false;
            refreshed();
        }
    }

    function loadModems() {
        Proc.runCommand(commandPrefix + ".modems", ["mmcli", "--list-modems", "--output-json"], (output, code) => {
            if (code !== 0) {
                backendStore.errorMessage = "Unable to read ModemManager devices: " + output.trim();
                backendStore.finishPart("modems");
                return;
            }
            let paths = [];
            try { paths = JSON.parse(output)["modem-list"] || []; }
            catch (error) { backendStore.errorMessage = "Invalid response from ModemManager"; }
            if (!paths.length) {
                backendStore.modems = [];
                backendStore.refreshed();
                backendStore.finishPart("modems");
                return;
            }
            const found = [];
            let pending = paths.length;
            paths.forEach((path) => {
                const id = backendStore.modemId(path);
                Proc.runCommand(backendStore.commandPrefix + ".modem." + id, ["mmcli", "--modem", id, "--output-json"], (info, infoCode) => {
                    if (infoCode === 0) {
                        try {
                            const response = JSON.parse(info).modem || {};
                            const generic = response.generic || {};
                            const cellular = response["3gpp"] || {};
                            const quality = generic["signal-quality"] || {};
                            const access = generic["access-technologies"] || [];
                            found.push({
                                id: String(id),
                                stableId: clean(generic["device-identifier"] || generic["equipment-identifier"] || generic.device || id),
                                manufacturer: clean(generic.manufacturer),
                                model: clean(generic.model) || ("Modem " + id),
                                interfaceName: clean(generic["primary-port"]),
                                state: clean(generic.state) || "unknown",
                                operatorName: clean(cellular["operator-name"]),
                                signal: Number(quality.value || 0),
                                access: Array.isArray(access) ? access.join(", ") : clean(access)
                            });
                        } catch (error) { console.warn("[MobileNetwork] invalid modem JSON", id); }
                    }
                    if (--pending === 0) {
                        found.sort((a, b) => Number(a.id) - Number(b.id));
                        backendStore.modems = found;
                        backendStore.refreshed();
                        backendStore.finishPart("modems");
                    }
                });
            });
        });
    }

    function loadProfiles() {
        Proc.runCommand(commandPrefix + ".profiles", ["env", "LC_ALL=C", "nmcli", "--terse", "--escape", "yes", "--get-values", "UUID,TYPE", "connection", "show"], (output, code) => {
            if (code !== 0) {
                backendStore.errorMessage = "Unable to read NetworkManager profiles: " + output.trim();
                backendStore.loadActive();
                return;
            }
            const uuids = [];
            output.split("\n").forEach((line) => {
                const values = backendStore.splitEscaped(line, ":");
                if (values.length >= 2 && values[1] === "gsm") uuids.push(values[0]);
            });
            if (!uuids.length) {
                backendStore.profiles = [];
                backendStore.refreshed();
                backendStore.loadActive();
                return;
            }
            const found = [];
            let pending = uuids.length;
            uuids.forEach((uuid) => backendStore.readProfile(uuid, (profile) => {
                if (profile) found.push(profile);
                if (--pending === 0) {
                    found.sort((a, b) => a.name.localeCompare(b.name));
                    backendStore.profiles = found;
                    backendStore.refreshed();
                    backendStore.loadActive();
                }
            }));
        });
    }

    function readProfile(uuid, done) {
        const fields = ["connection.id", "connection.uuid", "connection.autoconnect", "connection.autoconnect-priority", "connection.metered", "gsm.auto-config", "gsm.apn", "gsm.username", "gsm.home-only", "gsm.network-id", "gsm.mtu"];
        Proc.runCommand(commandPrefix + ".profile." + uuid, ["env", "LC_ALL=C", "nmcli", "--terse", "--escape", "yes", "--get-values", fields.join(","), "connection", "show", "uuid", uuid], (output, code) => {
            if (code !== 0) { done(null); return; }
            const values = output.replace(/\r/g, "").split("\n");
            if (values.length && values[values.length - 1] === "") values.pop();
            while (values.length < fields.length) values.push("");
            const mtu = clean(values[10]);
            done({
                name: clean(values[0]), uuid: clean(values[1]) || uuid,
                autoconnect: asBool(values[2], true), autoconnectPriority: Number(values[3] || 0),
                metered: clean(values[4]) || "unknown", autoConfig: asBool(values[5], false),
                apn: clean(values[6]), username: clean(values[7]),
                allowRoaming: !asBool(values[8], false), networkId: clean(values[9]), mtu: mtu === "auto" ? "" : mtu
            });
        });
    }

    function loadActive() {
        Proc.runCommand(commandPrefix + ".active", ["env", "LC_ALL=C", "nmcli", "--terse", "--escape", "yes", "--get-values", "UUID,TYPE,DEVICE", "connection", "show", "--active"], (output, code) => {
            const active = {};
            if (code === 0) output.split("\n").forEach((line) => {
                const values = backendStore.splitEscaped(line, ":");
                if (values.length >= 3 && values[1] === "gsm" && values[2]) active[values[2]] = values[0];
            });
            backendStore.activeByDevice = active;
            backendStore.refreshed();
            backendStore.finishPart("profiles");
        });
    }

    function validationError(profile) {
        if (!String(profile.name || "").trim()) return "Profile name is required";
        if (!profile.autoConfig && !String(profile.apn || "").trim()) return "APN is required";
        if (profile.networkId && !/^\d{5,6}$/.test(profile.networkId)) return "Network ID must contain 5 or 6 digits";
        if (profile.mtu && (!/^\d+$/.test(profile.mtu) || Number(profile.mtu) <= 0)) return "MTU must be a positive integer";
        return "";
    }

    function addArg(args, key, value) { args.push(key); args.push(String(value)); }

    function modifyArgs(uuid, profile) {
        const args = ["env", "LC_ALL=C", "nmcli", "connection", "modify", "uuid", uuid];
        addArg(args, "connection.id", profile.name.trim());
        addArg(args, "connection.autoconnect", profile.autoconnect ? "yes" : "no");
        addArg(args, "connection.autoconnect-priority", Number(profile.autoconnectPriority || 0));
        addArg(args, "connection.metered", profile.metered || "unknown");
        addArg(args, "gsm.auto-config", profile.autoConfig ? "yes" : "no");
        addArg(args, "gsm.apn", profile.autoConfig ? "" : String(profile.apn || "").trim());
        addArg(args, "gsm.username", profile.username || "");
        addArg(args, "gsm.home-only", profile.allowRoaming ? "no" : "yes");
        addArg(args, "gsm.network-id", profile.networkId || "");
        addArg(args, "gsm.mtu", profile.mtu || "0");
        if (profile.passwordChanged) addArg(args, "gsm.password", profile.password || "");
        return args;
    }

    function saveProfile(profile) {
        const error = validationError(profile);
        if (busy || error) { if (error) errorMessage = error; return; }
        busy = true; pendingAction = "save"; pendingUuid = profile.uuid || ""; errorMessage = "";
        checkNameAvailable(profile.name.trim(), profile.uuid || "", (available, details) => {
            if (!available) { backendStore.finish(false, "save", profile.uuid || "", details); return; }
            if (profile.uuid) { backendStore.runModify(profile.uuid, profile, false); return; }
            backendStore.createProfile(profile);
        });
    }

    function checkNameAvailable(name, ownUuid, done) {
        Proc.runCommand(commandPrefix + ".checkName", ["env", "LC_ALL=C", "nmcli", "--terse", "--escape", "yes", "--get-values", "NAME,UUID,TYPE", "connection", "show"], (output, code) => {
            if (code !== 0) { done(false, "Unable to check existing profile names: " + output.trim()); return; }
            let duplicate = false;
            output.split("\n").forEach((line) => {
                const values = backendStore.splitEscaped(line, ":");
                if (values.length >= 3 && values[0] === name && values[1] !== ownUuid && values[2] === "gsm") duplicate = true;
            });
            done(!duplicate, duplicate ? "A mobile profile named ‘" + name + "’ already exists" : "");
        });
    }

    function createProfile(profile) {
        const args = ["env", "LC_ALL=C", "nmcli", "connection", "add", "type", "gsm", "ifname", "*", "con-name", profile.name.trim()];
        if (!profile.autoConfig) { args.push("apn"); args.push(String(profile.apn || "").trim()); }
        Proc.runCommand(commandPrefix + ".create", args, (output, code) => {
            if (code !== 0) { backendStore.finish(false, "save", "", output); return; }
            backendStore.lookupCreatedUuid(profile);
        });
    }

    function lookupCreatedUuid(profile) {
        Proc.runCommand(commandPrefix + ".createdUuid", ["env", "LC_ALL=C", "nmcli", "--get-values", "connection.uuid", "connection", "show", "id", profile.name.trim()], (output, code) => {
            const uuid = output.trim();
            if (code !== 0 || !uuid) {
                backendStore.finish(false, "save", "", "Profile was created, but NetworkManager did not return its UUID: " + output.trim());
                return;
            }
            backendStore.pendingUuid = uuid;
            backendStore.runModify(uuid, profile, true);
        });
    }

    function runModify(uuid, profile, created) {
        Proc.runCommand(commandPrefix + ".modify." + uuid, modifyArgs(uuid, profile), (output, code) => {
            backendStore.finish(code === 0, "save", uuid, code === 0 ? "Profile saved" : (created ? "Profile created, but update failed: " : "") + output);
        });
    }

    function activate(uuid, interfaceName) {
        if (busy || !interfaceName) return;
        busy = true; pendingAction = "connect"; pendingUuid = uuid; errorMessage = "";
        Proc.runCommand(commandPrefix + ".connect." + uuid, ["env", "LC_ALL=C", "nmcli", "connection", "up", "uuid", uuid, "ifname", interfaceName], (output, code) => backendStore.finish(code === 0, "connect", uuid, code === 0 ? "Connected" : output));
    }

    function disconnect(interfaceName, uuid) {
        if (busy || !interfaceName) return;
        busy = true; pendingAction = "disconnect"; pendingUuid = uuid || ""; errorMessage = "";
        Proc.runCommand(commandPrefix + ".disconnect." + interfaceName, ["env", "LC_ALL=C", "nmcli", "device", "disconnect", interfaceName], (output, code) => backendStore.finish(code === 0, "disconnect", uuid || "", code === 0 ? "Disconnected" : output));
    }

    function deleteProfile(uuid) {
        if (busy) return;
        busy = true; pendingAction = "delete"; pendingUuid = uuid; errorMessage = "";
        Proc.runCommand(commandPrefix + ".delete." + uuid, ["env", "LC_ALL=C", "nmcli", "connection", "delete", "uuid", uuid], (output, code) => backendStore.finish(code === 0, "delete", uuid, code === 0 ? "Profile deleted" : output));
    }

    function finish(success, action, uuid, details) {
        busy = false;
        pendingAction = "";
        pendingUuid = "";
        errorMessage = success ? "" : String(details || "NetworkManager operation failed").trim();
        statusMessage = success ? String(details || "Done").trim() : "";
        operationCompleted(success, action, uuid);
        refreshDelay.restart();
    }

    property Timer refreshDelay: Timer { interval: 600; onTriggered: backendStore.refresh() }

    Component.onCompleted: {
        console.info("[MobileNetwork] daemon store started");
        backendStore.refresh();
    }

    Timer {
        interval: 5000
        repeat: true
        running: true
        onTriggered: backendStore.refresh()
    }
}
