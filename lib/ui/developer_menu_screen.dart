import 'package:flutter/material.dart';
import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';
import 'package:permission_handler/permission_handler.dart';

import '../controllers/telemetry_controller.dart';

/// Меню разработчика: подключение по Bluetooth, ручные команды,
/// просмотр сырых байтов и лога обмена с ELM327.
class DeveloperMenuScreen extends StatefulWidget {
  const DeveloperMenuScreen({super.key, required this.controller});

  final TelemetryController controller;

  @override
  State<DeveloperMenuScreen> createState() => _DeveloperMenuScreenState();
}

class _DeveloperMenuScreenState extends State<DeveloperMenuScreen> {
  final _cmdController = TextEditingController();
  final _cmdEcuController = TextEditingController(text: 'MANUAL');
  BluetoothState _btState = BluetoothState.UNKNOWN;
  List<BluetoothDevice> _devices = [];
  bool _discovering = false;

  TelemetryController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _initBt();
  }

  @override
  void dispose() {
    _cmdController.dispose();
    _cmdEcuController.dispose();
    super.dispose();
  }

  Future<void> _initBt() async {
    BluetoothState state;
    try {
      state = await FlutterBluetoothSerial.instance.state;
    } catch (_) {
      state = BluetoothState.UNKNOWN;
    }
    if (!mounted) return;
    setState(() => _btState = state);
  }

  /// Запрашивает разрешения, нужные для Bluetooth:
  /// BLUETOOTH_SCAN/CONNECT (Android 12+) + геолокацию (её плагин
  /// ELM327 проверяет в ensurePermissions). Возвращает true, если всё выдано.
  Future<bool> _ensureBluetoothPermissions() async {
    final results = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();
    return results.values.every((s) => s.isGranted);
  }

  void _showSnack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _discover() async {
    final ok = await _ensureBluetoothPermissions();
    if (!ok) {
      _showSnack('Нет разрешений Bluetooth (SCAN/CONNECT). '
          'Выдайте их в настройках приложения.');
      return;
    }
    setState(() {
      _discovering = true;
      _devices = [];
    });
    try {
      final devices = await FlutterBluetoothSerial.instance
          .getBondedDevices();
      if (mounted) setState(() => _devices = devices);
      FlutterBluetoothSerial.instance.startDiscovery().listen((result) {
        if (!mounted) return;
        final device = result.device;
        if (!_devices.any((d) => d.address == device.address)) {
          setState(() => _devices.add(device));
        }
      }, onError: (Object e) {
        if (!mounted) return;
        _showSnack('Ошибка поиска: $e');
      });
    } catch (e) {
      _showSnack('Ошибка поиска устройств: $e');
    } finally {
      if (mounted) setState(() => _discovering = false);
    }
  }

  Future<void> _connect(BluetoothDevice device) async {
    final ok = await _ensureBluetoothPermissions();
    if (!ok) {
      _showSnack('Нет разрешений Bluetooth (SCAN/CONNECT).');
      return;
    }
    try {
      final bond = await FlutterBluetoothSerial.instance
          .getBondStateForAddress(device.address);
      if (!bond.isBonded) {
        await FlutterBluetoothSerial.instance
            .bondDeviceAtAddress(device.address);
      }
    } catch (e) {
      // Спаривание — необязательный шаг; пробуем подключиться напрямую.
      _showSnack('Спаривание: $e');
    }
    await widget.controller.connect(
      device.address,
      deviceName: device.name ?? device.address,
    );
    if (mounted) {
      _showSnack(widget.controller.statusMessage);
      setState(() {});
    }
  }

  Future<void> _sendManual() async {
    final cmd = _cmdController.text.trim();
    if (cmd.isEmpty) return;
    final ecu = _cmdEcuController.text.trim();
    final resp = await c.sendManualCommand(cmd, ecuTag: ecu);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$ecu → $resp')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Меню разработчика')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _section('Соединение'),
          Row(
            children: [
              Expanded(
                child: Text(
                  'BT: ${_btState.stringValue}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              Switch(
                value: c.demoMode,
                onChanged: (v) => setState(() => c.setDemoMode(v)),
              ),
              const SizedBox(width: 4),
              const Text('Демо'),
            ],
          ),
          const SizedBox(height: 6),
          FilledButton.icon(
            onPressed: _discovering ? null : _discover,
            icon: const Icon(Icons.search),
            label: Text(_discovering ? 'Поиск…' : 'Найти устройства'),
          ),
          const SizedBox(height: 6),
          ..._devices.map((d) => ListTile(
                dense: true,
                leading: const Icon(Icons.bluetooth),
                title: Text(d.name ?? d.address),
                subtitle: Text(d.address),
                trailing: FilledButton(
                  onPressed: () => _connect(d),
                  child: const Text('Подкл.'),
                ),
              )),

          const Divider(height: 32),
          _section('Ручная команда'),
          Row(
            children: [
              SizedBox(
                width: 110,
                child: TextField(
                  controller: _cmdEcuController,
                  decoration: const InputDecoration(labelText: 'ЭБУ (тег)'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _cmdController,
                  decoration: const InputDecoration(
                    labelText: 'Команда (напр. 21 01)',
                  ),
                  onSubmitted: (_) => _sendManual(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                icon: const Icon(Icons.send),
                onPressed: _sendManual,
              ),
            ],
          ),

          const Divider(height: 32),
          _section('Сырые байты'),
          _rawBytesTile('Кластер 743', c.telemetry.lastBytesCluster),
          _rawBytesTile('Муфта 747', c.telemetry.lastBytesAwd),
          _rawBytesTile('CVT 7E1', c.telemetry.lastBytesCvt1),

          const Divider(height: 32),
          _section('Журнал обмена'),
          SizedBox(
            height: 320,
            child: ListView.builder(
              itemCount: c.devLog.length,
              itemBuilder: (context, i) {
                final e = c.devLog[c.devLog.length - 1 - i];
                return Text(
                  '${e.direction} ${e.ecu}  ${e.message}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                      ),
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          FilledButton(
            onPressed: () => setState(c.clearLogs),
            child: const Text('Очистить журнал'),
          ),
          const SizedBox(height: 6),
          FilledButton(
            onPressed: () => setState(c.resetTpmsBaseline),
            child: const Text('Сбросить базовую линию TPMS'),
          ),
        ],
      ),
    );
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          title,
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
      );

  Widget _rawBytesTile(String label, List<int>? bytes) {
    final hex = bytes == null
        ? '—'
        : bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ');
    return ListTile(
      dense: true,
      title: Text(label),
      subtitle: Text(
        hex,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
      ),
    );
  }
}
