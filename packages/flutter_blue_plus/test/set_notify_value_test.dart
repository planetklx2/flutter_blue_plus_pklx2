import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_blue_plus_platform_interface/flutter_blue_plus_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Platform extends FlutterBluePlusPlatform {
  final adapter =
      StreamController<BmBluetoothAdapterState>.broadcast(sync: true);
  final connection =
      StreamController<BmConnectionStateResponse>.broadcast(sync: true);
  final descriptors = StreamController<BmDescriptorData>.broadcast(sync: true);
  int descriptorListeners = 0;
  late Future<bool> Function(BmSetNotifyValueRequest) notify;

  @override
  Stream<BmBluetoothAdapterState> get onAdapterStateChanged => adapter.stream;

  @override
  Stream<BmConnectionStateResponse> get onConnectionStateChanged =>
      connection.stream;

  @override
  Stream<BmDescriptorData> get onDescriptorWritten =>
      Stream.multi((subscriber) {
        descriptorListeners++;
        final source = descriptors.stream
            .listen(subscriber.addSync, onDone: subscriber.closeSync);
        subscriber.onCancel = () {
          descriptorListeners--;
          return source.cancel();
        };
      }, isBroadcast: true);

  @override
  Future<bool> setNotifyValue(BmSetNotifyValueRequest request) =>
      notify(request);
}

Future<(_Platform, BluetoothCharacteristic)> _connect() async {
  final platform = _Platform();
  FlutterBluePlusPlatform.instance = platform;
  addTearDown(() async {
    await platform.adapter.close();
    await platform.connection.close();
    await platform.descriptors.close();
  });
  await FlutterBluePlus.setLogLevel(LogLevel.none);
  const remote = DeviceIdentifier('AA:BB:CC:DD:EE:FF');
  platform.adapter
      .add(BmBluetoothAdapterState(adapterState: BmAdapterStateEnum.on));
  platform.connection.add(BmConnectionStateResponse(
    remoteId: remote,
    connectionState: BmConnectionStateEnum.connected,
    disconnectReasonCode: null,
    disconnectReasonString: null,
  ));
  final characteristic = BluetoothCharacteristic(
    remoteId: remote,
    serviceUuid: Guid('180a'),
    characteristicUuid: Guid('2a29'),
  );
  return (platform, characteristic);
}

void main() {
  test(
      'descriptor listeners are released even when a notification change gets no reply',
      () async {
    final (platform, characteristic) = await _connect();
    final baseline = platform.descriptorListeners;

    platform.notify = (_) async => false;
    for (final notify in [true, false, true]) {
      expect(await characteristic.setNotifyValue(notify), isTrue);
      expect(platform.descriptorListeners, baseline);
    }

    final failure = StateError('Platform call failed');
    platform.notify = (_) async => throw failure;
    await expectLater(
        characteristic.setNotifyValue(true), throwsA(same(failure)));
    expect(platform.descriptorListeners, baseline);

    platform.notify = (_) async => true;
    await expectLater(characteristic.setNotifyValue(true, timeout: 0),
        throwsA(isA<FlutterBluePlusException>()));
    expect(platform.descriptorListeners, baseline);

    platform.notify = (request) async {
      platform.descriptors.add(BmDescriptorData(
        remoteId: request.remoteId,
        primaryServiceUuid: request.primaryServiceUuid,
        serviceUuid: request.serviceUuid,
        characteristicUuid: request.characteristicUuid,
        instanceId: request.instanceId,
        descriptorUuid: Guid('2902'),
        value: [1, 0],
        success: true,
        errorCode: 0,
        errorString: '',
      ));
      return true;
    };
    expect(await characteristic.setNotifyValue(true), isTrue);
    expect(platform.descriptorListeners, baseline);
  });

  test('queued notification change can reject a replacement connection',
      () async {
    final (platform, characteristic) = await _connect();
    final enteredPlatform = Completer<void>();
    final finishPlatform = Completer<bool>();
    var calls = 0;
    platform.notify = (_) {
      calls++;
      if (calls == 1) {
        enteredPlatform.complete();
        return finishPlatform.future;
      }
      return Future.value(false);
    };
    final pending = characteristic.setNotifyValue(true);
    await enteredPlatform.future;

    var sameConnection = true;
    final changed = StateError('Connection changed');
    final queued = characteristic.setNotifyValue(false, beforeNotify: () {
      if (!sameConnection) throw changed;
    });
    final rejected = expectLater(queued, throwsA(same(changed)));
    sameConnection = false;
    finishPlatform.complete(false);

    expect(await pending, isTrue);
    await rejected;
    expect(calls, 1);
    expect(platform.descriptorListeners, 0);
    expect(await characteristic.setNotifyValue(false), isTrue);
  });
}
