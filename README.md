# dms-modem-plugin

A DankMaterialShell Control Center plugin for mobile broadband managed by
NetworkManager, with modem details supplied by ModemManager.

## Current features

- Discovers modem details through read-only `mmcli --output-json` queries
- Shows modem model, registration state, operator, access technology, and signal quality
- Enables or disables the NetworkManager WWAN radio from the Control Center
- Creates, edits, deletes, activates, and disconnects persistent NetworkManager
  `type=gsm` profiles
- Supports structured APN fields, autoconnect policy, roaming, metered mode,
  network ID, MTU, and password update/clear
- Selects a concrete modem for manual activation when multiple devices exist
- Refreshes status every five seconds
- Blocks activation with a useful message when `nmcli` or `mmcli` is missing

## Install for development

```sh
ln -s "$PWD" ~/.config/DankMaterialShell/plugins/dms-modem-plugin
dms ipc call plugins reload modemManager
```

Enable the plugin under **Settings → Plugins**, then add **Mobile Network** to
the Control Center and choose the 50% tile size to expose its detail panel.

ModemManager and NetworkManager must be installed and their system services
must be running. NetworkManager owns connection profiles and their lifecycle;
modem status and details come from ModemManager. The target backend design and
field mapping are documented in
[docs/NETWORKMANAGER_BACKEND.md](docs/NETWORKMANAGER_BACKEND.md). Legacy
plugin-owned profiles are intentionally unsupported.
