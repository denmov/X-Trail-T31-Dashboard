import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../logic/slip_detector.dart';
import '../logic/virtual_tpms.dart';
import '../models/car_telemetry.dart';
import '../models/dev_log_entry.dart';
import '../parsers/awd_parser.dart';
import '../parsers/cluster_parser.dart';
import '../parsers/cvt_parser.dart';
import '../parsers/frame_parser.dart';
import '../services/can_database.dart';
import '../services/elm327_service.dart';

/// Центральный контроллер: владеет телеметрией, ELM327 и циклом опроса.
///
/// Цикл опроса ЭБУ (реализован как конечный автомат):
///  1. Пассивные фреймы 0x284/0x285 (скорости колёс и авто);
///  2. Кластер 0x743 (одометр, RPM, селектор, 4WD LOCK);
///  3. Муфта 4WD 0x747 (сессия 10 C0 + запрос 21 01);
///  4. CVT 0x7E1 (сессия 10 C0 + запрос 21 01);
///  → пересчёт slip/tpms → notifyListeners().
class TelemetryController extends ChangeNotifier {
  final CarTelemetry telemetry = CarTelemetry();
  final Elm327Service elm = Elm327Service();
  final VirtualTpms tpms = VirtualTpms();

  final List<DevLogEntry> devLog = [];

  Timer? _pollTimer;
  bool _isPolling = false;
  bool _pollInProgress = false;
  bool get isPolling => _isPolling;

  String _statusMessage = 'Не подключено';
  String get statusMessage => _statusMessage;

  bool _demoMode = false;
  bool get demoMode => _demoMode;

  TelemetryController() {
    elm.onLog = _addLog;
    elm.onDisconnected = _onDisconnected;
  }

  // ---------------------------------------------------------------------
  // Логирование
  // ---------------------------------------------------------------------

  void _addLog(String direction, String ecu, String message) {
    devLog.add(DevLogEntry(
      timestamp: DateTime.now(),
      direction: direction,
      ecu: ecu,
      message: message,
    ));
    if (devLog.length > 500) devLog.removeAt(0);
  }

  void clearLogs() {
    devLog.clear();
    notifyListeners();
  }

  // ---------------------------------------------------------------------
  // Подключение / демо
  // ---------------------------------------------------------------------

  Future<void> connect(String address, {required String deviceName}) async {
    _statusMessage = 'Подключение…';
    notifyListeners();
    try {
      await elm.connect(address, deviceName: deviceName);
      _statusMessage = 'Подключено';
      _startPolling();
    } catch (e) {
      _statusMessage = 'Ошибка подключения: $e';
      _addLog('ERR', 'SYS', e.toString());
    }
    notifyListeners();
  }

  void disconnect() {
    _stopPolling();
    elm.dispose();
    _statusMessage = 'Не подключено';
    notifyListeners();
  }

  void setDemoMode(bool on) {
    _demoMode = on;
    if (on) {
      _stopPolling();
      _statusMessage = 'Демо-режим';
      _startDemoTimer();
    } else {
      _stopDemoTimer();
      _statusMessage = elm.isConnected ? 'Подключено' : 'Не подключено';
      if (elm.isConnected) _startPolling();
    }
    notifyListeners();
  }

  void _onDisconnected() {
    _stopPolling();
    _statusMessage = 'Соединение разорвано';
    notifyListeners();
  }

  // ---------------------------------------------------------------------
  // Цикл опроса
  // ---------------------------------------------------------------------

  void _startPolling() {
    if (_isPolling) return;
    _isPolling = true;
    _pollTimer = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if (!elm.isConnected) return;
      if (_pollInProgress) return; // предыдущий цикл ещё выполняется
      _pollOnce();
    });
  }

  void _stopPolling() {
    _isPolling = false;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> _pollOnce() async {
    _pollInProgress = true;
    try {
      // Пассивные фреймы скоростей.
      await elm.enterPassiveMode();
      final frames = await elm.monitorFrames(180);
      FrameParser.parseWheelFrames(frames, telemetry);
      await elm.restoreActiveMode();

      // Кластер (приборная панель).
      await elm.selectEcu(
        CanDatabase.header(CanDatabase.clusterTx),
        CanDatabase.header(CanDatabase.clusterRx),
        'CLUSTER',
      );
      final clusterResp = await elm.sendAndWait('21 01', ecuTag: 'CLUSTER');
      ClusterParser.parse(clusterResp, telemetry, _addLog);

      // Муфта полного привода.
      await elm.selectEcu(
        CanDatabase.header(CanDatabase.awdTx),
        CanDatabase.header(CanDatabase.awdRx),
        'AWD',
      );
      await elm.sendAndWait('10 C0', ecuTag: 'AWD');
      final awdResp = await elm.sendAndWait('21 01', ecuTag: 'AWD');
      AwdParser.parse(awdResp, telemetry, _addLog);

      // Вариатор CVT.
      await elm.selectEcu(
        CanDatabase.header(CanDatabase.cvtTx),
        CanDatabase.header(CanDatabase.cvtRx),
        'CVT',
      );
      await elm.sendAndWait('10 C0', ecuTag: 'CVT');
      final cvtResp = await elm.sendAndWait('21 01', ecuTag: 'CVT');
      CvtParser.parse(cvtResp, telemetry, _addLog);

      // Пересчёт производных величин.
      SlipDetector.evaluate(telemetry);
      tpms.evaluate(telemetry);

      notifyListeners();
    } finally {
      _pollInProgress = false;
    }
  }

  /// Ручная отправка команды (меню разработчика).
  Future<String> sendManualCommand(String cmd, {String ecuTag = 'MANUAL'}) async {
    final resp = await elm.sendAndWait(cmd, ecuTag: ecuTag);
    return resp;
  }

  void resetTpmsBaseline() {
    tpms.reset();
    _addLog('SYS', 'TPMS', 'Сброс базовой линии TPMS');
    notifyListeners();
  }

  // ---------------------------------------------------------------------
  // Демо-режим
  // ---------------------------------------------------------------------

  Timer? _demoTimer;
  double _demoAngle = 0;

  void _startDemoTimer() {
    _stopDemoTimer();
    _demoTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      _demoAngle += 0.02;
      final base = 40 + 15 * math.sin(_demoAngle);
      telemetry.speedFL = base;
      telemetry.speedFR = base + 0.3;
      telemetry.speedRL = base - 0.1;
      telemetry.speedRR = base + 0.2;
      telemetry.vehicleSpeed = base;
      telemetry.engineRpm = 800 + 600 * (1 + math.sin(_demoAngle * 3)) / 2;
      telemetry.odometerKm += 1;
      telemetry.gearPosition = 'D';
      telemetry.awdMode = 'AUTO';
      telemetry.awdTorqueSplitRear = (10 + 5 * math.sin(_demoAngle * 2)).round();
      telemetry.awdSolenoidCurrent = telemetry.awdTorqueSplitRear / 50 * 2.8;
      telemetry.cvtTemp = 78 + 4 * math.sin(_demoAngle);
      telemetry.cvtRawAdc = telemetry.cvtTemp.toInt() + 95;
      SlipDetector.evaluate(telemetry);
      tpms.evaluate(telemetry);
      notifyListeners();
    });
  }

  void _stopDemoTimer() {
    _demoTimer?.cancel();
    _demoTimer = null;
  }

  @override
  void dispose() {
    _stopPolling();
    _stopDemoTimer();
    elm.dispose();
    super.dispose();
  }
}
