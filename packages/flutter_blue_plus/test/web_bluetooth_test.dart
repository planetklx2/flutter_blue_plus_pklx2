@TestOn('browser')
library;

import 'dart:js_interop';

import 'package:flutter_blue_plus/flutter_blue_plus.dart' show BluetoothDevice;
import 'package:flutter_blue_plus_platform_interface/flutter_blue_plus_platform_interface.dart';
import 'package:flutter_blue_plus_web/flutter_blue_plus_web.dart';
import 'package:flutter_test/flutter_test.dart';

@JS('eval')
external JSAny? evaluate(JSString js);

void main() {
  final service = Guid('180a');
  final characteristic = Guid('2a29');
  const remoteId = DeviceIdentifier('fake');
  late FlutterBluePlusWeb backend;

  Future<void> discover() async {
    expect(
        await backend
            .discoverServices(BmDiscoverServicesRequest(remoteId: remoteId)),
        isTrue);
  }

  Future<bool> setNotify(bool enable) =>
      backend.setNotifyValue(BmSetNotifyValueRequest(
        remoteId: remoteId,
        primaryServiceUuid: null,
        serviceUuid: service,
        characteristicUuid: characteristic,
        instanceId: 0,
        forceIndications: false,
        enable: enable,
      ));

  setUp(() async {
    evaluate('''
      globalThis.notifyCalls = [];
      const characteristic = Object.assign(new EventTarget(), {
        uuid: '${characteristic.str128}',
        properties: Object.fromEntries(['broadcast', 'read', 'writeWithoutResponse',
          'write', 'notify', 'indicate', 'authenticatedSignedWrites'].map(k => [k, k === 'notify'])),
        getDescriptors: async () => [],
        startNotifications: async function () { notifyCalls.push(true); return this; },
        stopNotifications: async function () { notifyCalls.push(false); return this; },
      });
      class FakeDevice extends EventTarget {
        disconnectListeners = new Set();
        addEventListener(type, callback) {
          if (type === 'gattserverdisconnected') this.disconnectListeners.add(callback);
          super.addEventListener(type, callback);
        }
        removeEventListener(type, callback) {
          if (type === 'gattserverdisconnected') this.disconnectListeners.delete(callback);
          super.removeEventListener(type, callback);
        }
      }
      globalThis.fakeDevice = Object.assign(new FakeDevice(), {
        id: 'fake', name: 'fake',
        gatt: {
          connected: false,
          connect: async function () { this.connected = true; return this; },
          disconnect: function () {
            this.connected = false;
            if (fakeDevice.emitOnDisconnect) {
              fakeDevice.dispatchEvent(new Event('gattserverdisconnected'));
            }
          },
          getPrimaryServices: async () => [{uuid: '${service.str128}',
            getCharacteristics: async () => [characteristic]}],
        },
      });
      Object.defineProperty(navigator, 'bluetooth', {configurable: true, value: {
        requestDevice: async () => fakeDevice,
      }});
    '''
        .toJS);
    addTearDown(() => evaluate(
        'delete navigator.bluetooth; delete globalThis.fakeDevice; delete globalThis.notifyCalls'
            .toJS));
    backend = FlutterBluePlusWeb();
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
  });

  test('Web notifications do not promise a descriptor-written event', () async {
    await discover();
    expect(await setNotify(true), isFalse);
    expect(await setNotify(false), isFalse);
    expect((evaluate('JSON.stringify(notifyCalls)'.toJS) as JSString).toDart,
        '[true,false]');
  });

  test('disconnect reports once per connection and clears the cache', () async {
    const connected = BmConnectionStateEnum.connected;
    const disconnected = BmConnectionStateEnum.disconnected;
    final states = <BmConnectionStateEnum>[];
    final subscription = backend.onConnectionStateChanged
        .listen((event) => states.add(event.connectionState));
    addTearDown(subscription.cancel);
    final connect = BmConnectRequest(remoteId: remoteId, autoConnect: false);
    final disconnect = BmDisconnectRequest(remoteId: remoteId);
    int listenerCount() =>
        (evaluate('fakeDevice.disconnectListeners.size'.toJS) as JSNumber)
            .toDartInt;
    final missingCache = throwsA(predicate<Object>((error) =>
        error.toString().contains('Characteristic not found in cache')));

    expect(await backend.connect(connect), isTrue);
    await discover();
    evaluate('fakeDevice.emitOnDisconnect = true'.toJS);
    expect(await backend.disconnect(disconnect), isTrue);
    expect(await backend.disconnect(disconnect), isFalse);
    expect(listenerCount(), 0);
    await expectLater(setNotify(true), missingCache);
    expect(states, [connected, disconnected]);

    expect(await backend.connect(connect), isTrue);
    expect(listenerCount(), 1);
    await discover();
    evaluate(
        "fakeDevice.dispatchEvent(new Event('gattserverdisconnected'))".toJS);
    expect(await setNotify(true), isFalse,
        reason: 'A late event must not clear the new connection cache');
    expect(states, [connected, disconnected, connected]);

    evaluate(
        "fakeDevice.gatt.connected = false; fakeDevice.dispatchEvent(new Event('gattserverdisconnected'))"
            .toJS);
    expect(listenerCount(), 0);
    await expectLater(setNotify(true), missingCache);
    expect(states, [connected, disconnected, connected, disconnected]);

    states.clear();
    FlutterBluePlusPlatform.instance = backend;
    final device = BluetoothDevice(remoteId: remoteId);
    await device.connect();
    await discover();
    evaluate('fakeDevice.gatt.connected = false'.toJS);
    await device.connect();
    expect(device.isConnected, isTrue);
    await expectLater(setNotify(true), missingCache);
    expect(states, [connected, disconnected, connected]);

    await discover();
    evaluate('fakeDevice.emitOnDisconnect = false'.toJS);
    expect(await backend.disconnect(disconnect), isTrue);
    await expectLater(setNotify(true), missingCache);
    expect(states, [connected, disconnected, connected, disconnected]);
  });
}
