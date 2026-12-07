import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_blue_plus_platform_interface/flutter_blue_plus_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Platform extends FlutterBluePlusPlatform {
  final adapter = StreamController<BmBluetoothAdapterState>.broadcast(
    sync: true,
  );
  final connection = StreamController<BmConnectionStateResponse>.broadcast(
    sync: true,
  );
  final written = StreamController<BmCharacteristicData>.broadcast(sync: true);
  final entered = Completer<void>();
  final release = Completer<void>();
  final logEntered = Completer<void>();
  final logRelease = Completer<void>();
  final writes = <List<int>>[];
  bool holdLogCall = false;

  @override
  Stream<BmBluetoothAdapterState> get onAdapterStateChanged => adapter.stream;
  @override
  Stream<BmConnectionStateResponse> get onConnectionStateChanged =>
      connection.stream;
  @override
  Stream<BmCharacteristicData> get onCharacteristicWritten => written.stream;
  @override
  Stream<BmCharacteristicData> get onCharacteristicReceived =>
      const Stream.empty();
  @override
  Stream<BmNameChanged> get onNameChanged => const Stream.empty();
  @override
  Stream<BmBluetoothDevice> get onServicesReset => const Stream.empty();
  @override
  Stream<BmBondStateResponse> get onBondStateChanged => const Stream.empty();
  @override
  Stream<BmDiscoverServicesResult> get onDiscoveredServices =>
      const Stream.empty();
  @override
  Stream<BmMtuChangedResponse> get onMtuChanged => const Stream.empty();
  @override
  Stream<BmDescriptorData> get onDescriptorRead => const Stream.empty();
  @override
  Stream<BmDescriptorData> get onDescriptorWritten => const Stream.empty();
  @override
  Future<bool> setLogLevel(BmSetLogLevelRequest request) async {
    if (holdLogCall) {
      logEntered.complete();
      await logRelease.future;
    }
    return true;
  }

  @override
  Future<bool> writeCharacteristic(BmWriteCharacteristicRequest request) async {
    writes.add(request.value);
    if (writes.length == 1) {
      entered.complete();
      await release.future;
    }
    written.add(
      BmCharacteristicData(
        remoteId: request.remoteId,
        primaryServiceUuid: request.primaryServiceUuid,
        serviceUuid: request.serviceUuid,
        characteristicUuid: request.characteristicUuid,
        instanceId: request.instanceId,
        value: request.value,
        success: true,
        errorCode: 0,
        errorString: '',
      ),
    );
    return true;
  }
}

void main() {
  test(
    'a queued write checks authorization before reaching the platform',
    () async {
      final platform = _Platform();
      FlutterBluePlusPlatform.instance = platform;
      addTearDown(() async {
        await platform.adapter.close();
        await platform.connection.close();
        await platform.written.close();
      });
      await FlutterBluePlus.setLogLevel(LogLevel.none);
      const remote = DeviceIdentifier('AA:BB:CC:DD:EE:FF');
      platform.adapter.add(
        BmBluetoothAdapterState(adapterState: BmAdapterStateEnum.on),
      );
      platform.connection.add(
        BmConnectionStateResponse(
          remoteId: remote,
          connectionState: BmConnectionStateEnum.connected,
          disconnectReasonCode: null,
          disconnectReasonString: null,
        ),
      );
      final characteristic = BluetoothCharacteristic(
        remoteId: remote,
        serviceUuid: Guid('180a'),
        characteristicUuid: Guid('2a29'),
      );
      final first = characteristic.write([1]);
      await platform.entered.future;
      final cancelled = StateError('Foreground authorization expired');
      var foreground = true;
      final queued = characteristic.write(
        [2],
        beforeWrite: () {
          if (!foreground) throw cancelled;
        },
      );
      final check = expectLater(queued, throwsA(same(cancelled)));
      foreground = false;
      platform.release.complete();
      await first;
      await check;

      platform.holdLogCall = true;
      final logCall = FlutterBluePlus.setLogLevel(LogLevel.none);
      await platform.logEntered.future;
      foreground = true;
      final waitingForPlatform = characteristic.write(
        [3],
        beforeWrite: () {
          if (!foreground) throw cancelled;
        },
      );
      final platformCheck = expectLater(
        waitingForPlatform,
        throwsA(same(cancelled)),
      );
      await Future<void>.delayed(Duration.zero);
      foreground = false;
      platform.logRelease.complete();
      await logCall;
      await platformCheck;

      await characteristic.write([4], beforeWrite: () {});
      expect(platform.writes, [
        [1],
        [4],
      ]);
    },
  );
}
