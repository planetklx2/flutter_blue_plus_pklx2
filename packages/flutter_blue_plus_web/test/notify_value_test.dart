@TestOn('browser')
library;

import 'dart:js_interop';

import 'package:flutter_blue_plus_platform_interface/flutter_blue_plus_platform_interface.dart';
import 'package:flutter_blue_plus_web/flutter_blue_plus_web.dart';
import 'package:flutter_test/flutter_test.dart';

@JS('eval')
external JSAny? evaluate(JSString js);

void main() {
  test('Web notifications do not promise a descriptor-written event', () async {
    final service = Guid('180a');
    final characteristic = Guid('2a29');
    evaluate('''
      globalThis.patchedNotify = [];
      const characteristic = Object.assign(new EventTarget(), {
        uuid: '${characteristic.str128}',
        properties: Object.fromEntries(['broadcast', 'read', 'writeWithoutResponse',
          'write', 'notify', 'indicate', 'authenticatedSignedWrites'].map(k => [k, k === 'notify'])),
        getDescriptors: async () => [],
        startNotifications: async function () { patchedNotify.push(true); return this; },
        stopNotifications: async function () { patchedNotify.push(false); return this; },
      });
      Object.defineProperty(navigator, 'bluetooth', {configurable: true, value: {
        requestDevice: async () => ({id: 'fake', name: 'fake', gatt: {
          getPrimaryServices: async () => [{uuid: '${service.str128}',
            getCharacteristics: async () => [characteristic]}],
        }}),
      }});
    '''
        .toJS);
    addTearDown(() => evaluate(
        'delete navigator.bluetooth; delete globalThis.patchedNotify'.toJS));
    final backend = FlutterBluePlusWeb();
    const remoteId = DeviceIdentifier('fake');
    expect(
        await backend.startScan(BmScanSettings(
          withServices: [],
          withRemoteIds: [],
          withNames: [],
          withKeywords: [],
          withMsd: [],
          withServiceData: [],
          continuousUpdates: false,
          continuousDivisor: 1,
          androidLegacy: false,
          androidScanMode: 0,
          androidUsesFineLocation: false,
          webOptionalServices: [],
        )),
        isTrue);
    expect(
        await backend
            .discoverServices(BmDiscoverServicesRequest(remoteId: remoteId)),
        isTrue);
    for (final enable in [true, false]) {
      final waitsForDescriptor =
          await backend.setNotifyValue(BmSetNotifyValueRequest(
        remoteId: remoteId,
        primaryServiceUuid: null,
        serviceUuid: service,
        characteristicUuid: characteristic,
        instanceId: 0,
        forceIndications: false,
        enable: enable,
      ));
      expect(waitsForDescriptor, isFalse);
    }
    expect((evaluate('JSON.stringify(patchedNotify)'.toJS) as JSString).toDart,
        '[true,false]');
  });
}
