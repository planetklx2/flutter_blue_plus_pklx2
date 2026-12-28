# PKLX2 changelog

This log records changes from the BSD-licensed FlutterBluePlus 1.36.8 baseline. See [`upstream-1.36.8`](https://github.com/planetklx2/flutter_blue_plus_pklx2/tree/upstream-1.36.8) for the original package changelogs.

## Unreleased

- Add an optional `beforeNotify` callback to `BluetoothCharacteristic.setNotifyValue()`. It can reject a queued notification change before the platform call.

## pklx2-v1.1.0

- Darwin: report an RSSI read error instead of crashing when Core Bluetooth returns no measurement.
- Android: keep scan and device events working if Android denies access to a remote device name.
- Android: ignore connection callbacks from old sessions and duplicate connected callbacks from the current session.
- Darwin: stop polling for MTU changes when no devices are connected.
- Web: stop waiting for a descriptor-written event after toggling notifications.
- Web: report device-initiated disconnects, clear cached characteristics, and avoid duplicate disconnect events.
- Release the descriptor listener when a notification change finishes, including when the platform does not send a reply.

## pklx2-v1.0.0

- Add an optional `beforeWrite` callback to `BluetoothCharacteristic.write()`. It can reject a queued write before the platform call.
