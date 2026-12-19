import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';

import '../models/dev_log_entry.dart';

/// Сервис низкоуровневого обмена с адаптером ELM327 (Bluetooth SPP).
///
/// Отвечает за: подключение, отправку AT-команд с ожиданием ответа,
/// переключение ЭБУ, пассивный мониторинг CAN-фреймов.
class Elm327Service {
  BluetoothConnection? _connection;
  bool _isConnected = false;
  String _rxBuffer = '';
  Completer<String>? _cmdCompleter;
  String _currentTargetEcu = 'ELM';

  /// Колбэк логирования (заполняется контроллером).
  LogCallback? onLog;

  /// Колбэк разрыва соединения (заполняется контроллером).
  void Function()? onDisconnected;

  bool get isConnected => _isConnected;

  void _log(String direction, String ecu, String message) {
    onLog?.call(direction, ecu, message);
  }

  // ---------------------------------------------------------------------
  // Подключение
  // ---------------------------------------------------------------------

  Future<void> connect(String address, {required String deviceName}) async {
    _log('SYS', 'BT', 'Подключение к $deviceName ($address)…');
    _connection = await BluetoothConnection.toAddress(address);
    _isConnected = true;
    _connection!.input!.listen(_onData).onDone(_onDone);
    _log('SYS', 'BT', 'Подключено! Настройка протокола Nissan CAN…');
    await _init();
  }

  void _onData(Uint8List data) {
    _rxBuffer += ascii.decode(data, allowInvalid: true);
    if (_rxBuffer.contains('>')) {
      final raw = _rxBuffer
          .replaceAll('\r', ' ')
          .replaceAll('\n', ' ')
          .replaceAll('>', '')
          .trim();
      _rxBuffer = '';
      _log('RX <-', _currentTargetEcu, raw.isEmpty ? 'EMPTY' : raw);
      if (_cmdCompleter != null && !_cmdCompleter!.isCompleted) {
        _cmdCompleter!.complete(raw);
      }
    }
  }

  void _onDone() {
    _isConnected = false;
    if (_cmdCompleter != null && !_cmdCompleter!.isCompleted) {
      _cmdCompleter!.complete('DISCONNECTED');
    }
    onDisconnected?.call();
  }

  // ---------------------------------------------------------------------
  // Отправка команды с ожиданием ответа
  // ---------------------------------------------------------------------

  Future<String> sendAndWait(
    String cmd, {
    String ecuTag = 'ELM',
    int timeoutMs = 1500,
  }) async {
    if (!_isConnected || _connection == null) return 'NOT_CONNECTED';

    // Ждём завершения предыдущей команды (её таймаут завершает completer,
    // поэтому цикл не зависает даже после таймаута).
    while (_cmdCompleter != null && !_cmdCompleter!.isCompleted) {
      await Future.delayed(const Duration(milliseconds: 20));
    }

    _currentTargetEcu = ecuTag;
    _rxBuffer = '';
    final completer = Completer<String>();
    _cmdCompleter = completer;

    _log('TX ->', ecuTag, cmd);
    _connection!.output.add(Uint8List.fromList(utf8.encode('$cmd\r')));
    await _connection!.output.allSent;

    // Собственный таймаут, который завершает именно этот completer
    // (иначе после таймаута следующая команда застряла бы в цикле ожидания).
    final timer = Timer(Duration(milliseconds: timeoutMs), () {
      if (!completer.isCompleted) {
        completer.complete('TIMEOUT');
        _log('ERR', ecuTag, 'TIMEOUT ($cmd)');
      }
    });

    final resp = await completer.future;
    timer.cancel();
    await Future.delayed(const Duration(milliseconds: 15));
    return resp;
  }

  // ---------------------------------------------------------------------
  // Инициализация ELM327
  // ---------------------------------------------------------------------

  Future<void> _init() async {
    await sendAndWait('AT Z', ecuTag: 'INIT', timeoutMs: 2500);
    await Future.delayed(const Duration(milliseconds: 300));
    await sendAndWait('AT E0', ecuTag: 'INIT'); // эхо выкл
    await sendAndWait('AT L0', ecuTag: 'INIT'); // перевод строки выкл
    await sendAndWait('AT S0', ecuTag: 'INIT'); // пробелы выкл
    await sendAndWait('AT H0', ecuTag: 'INIT'); // заголовки выкл
    await sendAndWait('AT CAF1', ecuTag: 'INIT'); // автоформат ISO-TP вкл
    await sendAndWait('AT SP 6', ecuTag: 'INIT'); // ISO 15765-4, 11-bit, 500k
    await sendAndWait('AT ST 32', ecuTag: 'INIT'); // таймаут
  }

  /// Выбор ЭБУ для активных диагностических запросов.
  Future<void> selectEcu(String txHeader, String rxFilter, String ecuTag) async {
    await sendAndWait('AT SH $txHeader', ecuTag: ecuTag);
    await sendAndWait('AT CRA $rxFilter', ecuTag: ecuTag);
    await sendAndWait('AT FCSH $txHeader', ecuTag: ecuTag);
    await sendAndWait('AT FCSD 300000', ecuTag: ecuTag);
    await sendAndWait('AT FCSM 1', ecuTag: ecuTag);
  }

  // ---------------------------------------------------------------------
  // Пассивный мониторинг CAN-фреймов (0x284 / 0x285)
  // ---------------------------------------------------------------------

  /// Переход в режим пассивного мониторинга: сырые фреймы + заголовки.
  Future<void> enterPassiveMode() async {
    await sendAndWait('AT CAF0', ecuTag: 'MONITOR'); // выкл ISO-TP автоформат
    await sendAndWait('AT H1', ecuTag: 'MONITOR'); // показывать CAN ID
    await sendAndWait('AT S1', ecuTag: 'MONITOR'); // пробелы ВКЛ — разделяют байты
  }

  /// Собрать пассивные фреймы за [durationMs] и выйти из мониторинга.
  ///
  /// Команда `AT MA` не возвращает приглашение `>`, пока её не прервать,
  /// поэтому используем ручной сбор буфера с задержкой.
  Future<String> monitorFrames(int durationMs) async {
    _rxBuffer = '';
    _currentTargetEcu = 'MONITOR';
    _connection!.output.add(Uint8List.fromList(utf8.encode('AT MA\r')));
    await _connection!.output.allSent;

    await Future.delayed(Duration(milliseconds: durationMs));
    final frames = _rxBuffer;
    _rxBuffer = '';

    // Прерываем мониторинг отправкой любого символа.
    _connection!.output.add(Uint8List.fromList(utf8.encode('\r')));
    await _connection!.output.allSent;
    await Future.delayed(const Duration(milliseconds: 150));

    _log('RX <-', 'MONITOR', 'собрано ${frames.length} симв.');
    return frames;
  }

  /// Возврат в режим активных запросов после мониторинга.
  Future<void> restoreActiveMode() async {
    await sendAndWait('AT CAF1', ecuTag: 'MONITOR');
    await sendAndWait('AT H0', ecuTag: 'MONITOR');
    await sendAndWait('AT S0', ecuTag: 'MONITOR'); // пробелы ВЫКЛ — плотный HEX
  }

  // ---------------------------------------------------------------------

  void dispose() {
    _isConnected = false;
    _connection?.dispose();
    _connection = null;
  }
}
