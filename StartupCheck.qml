import QtQuick
import qs.Common

QtObject {
    function check(done) {
        Proc.runCommand("modemManager.startupCheck", ["sh", "-c", "command -v mmcli && command -v nmcli"], (stdout, exitCode) => {
            if (exitCode === 0) {
                done(null);
                return ;
            }
            done({
                "title": "mmcli and nmcli are required",
                "details": "Install ModemManager and NetworkManager, start both system services, then re-enable this plugin."
            });
        });
    }

}
