# dms-modem-plugin

A DankMaterialShell Control Center plugin for ModemManager.

## Current features

- Discovers all modems through `mmcli --output-json`
- Shows modem model, registration state, operator, access technology, and signal quality
- Enables or disables the NetworkManager WWAN radio from the Control Center
- Refreshes status every five seconds
- Blocks activation with a useful message when `mmcli` is missing

## Install for development

```sh
ln -s "$PWD" ~/.config/DankMaterialShell/plugins/ModemManager
dms ipc call plugins reload modemManager
```

Enable the plugin under **Settings → Plugins**, then add **Mobile Network** to
the Control Center and choose the 50% tile size to expose its detail panel.

ModemManager and NetworkManager must be installed and their system services
must be running. NetworkManager owns the connection lifecycle, so the main
switch uses `nmcli radio wwan`; modem status and details come from `mmcli`.
APN/profile management is planned separately.
