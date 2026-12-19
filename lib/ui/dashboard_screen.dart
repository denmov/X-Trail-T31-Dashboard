import 'package:flutter/material.dart';

import '../controllers/telemetry_controller.dart';
import '../models/car_telemetry.dart';
import 'developer_menu_screen.dart';
import 'widgets/data_card.dart';

/// Главный экран дашборда.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final TelemetryController _controller = TelemetryController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('X-Trail T31 CAN Monitor'),
        actions: [
          IconButton(
            icon: const Icon(Icons.developer_mode),
            tooltip: 'Меню разработчика',
            onPressed: () => _openDevMenu(),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          final t = _controller.telemetry;
          return SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                _StatusBar(controller: _controller),
                const SizedBox(height: 12),
                _speedAndRpm(t),
                const SizedBox(height: 12),
                _wheelGrid(t),
                const SizedBox(height: 12),
                _drivetrainGrid(t),
                const SizedBox(height: 12),
                _safetyGrid(t),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openDevMenu() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DeveloperMenuScreen(controller: _controller),
      ),
    );
  }

  // ---------------------------------------------------------------------

  Widget _speedAndRpm(CarTelemetry t) {
    return Row(
      children: [
        Expanded(
          child: DataCard(
            title: 'Скорость',
            value: t.vehicleSpeed.toStringAsFixed(1),
            unit: 'км/ч',
            icon: Icons.speed,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: DataCard(
            title: 'Обороты',
            value: t.engineRpm.round().toString(),
            unit: 'об/мин',
            icon: Icons.settings_input_component,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: DataCard(
            title: 'Одометр',
            value: t.odometerKm.toStringAsFixed(0),
            unit: 'км',
            icon: Icons.route,
          ),
        ),
      ],
    );
  }

  Widget _wheelGrid(CarTelemetry t) {
    Widget wheel(String label, String key, double v) => DataCard(
          title: label,
          value: v.toStringAsFixed(1),
          unit: 'км/ч',
          icon: Icons.trip_origin,
          valueColor: _slipColor(t, key),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: wheel('Переднее левое', 'FL', t.speedFL)),
            const SizedBox(width: 12),
            Expanded(child: wheel('Переднее правое', 'FR', t.speedFR)),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: wheel('Заднее левое', 'RL', t.speedRL)),
            const SizedBox(width: 12),
            Expanded(child: wheel('Заднее правое', 'RR', t.speedRR)),
          ],
        ),
      ],
    );
  }

  Widget _drivetrainGrid(CarTelemetry t) {
    return Row(
      children: [
        Expanded(
          child: DataCard(
            title: 'Селектор',
            value: t.gearPosition,
            icon: Icons.swap_calls,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: DataCard(
            title: 'Режим 4WD',
            value: t.awdMode,
            icon: Icons.drive_eta,
            valueColor: t.awdMode == 'LOCK'
                ? Colors.orange
                : t.awdMode == 'AUTO'
                    ? Colors.lightGreen
                    : null,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: DataCard(
            title: 'Момент зад. оси',
            value: t.awdTorqueSplitRear.toString(),
            unit: '%',
            subtitle: '${t.awdSolenoidCurrent.toStringAsFixed(2)} А',
            icon: Icons.all_out,
          ),
        ),
      ],
    );
  }

  Widget _safetyGrid(CarTelemetry t) {
    return Row(
      children: [
        Expanded(
          child: DataCard(
            title: 'Темп. CVT',
            value: t.cvtTemp.toStringAsFixed(0),
            unit: '°C',
            icon: Icons.thermostat,
            valueColor: t.cvtTemp > 110 ? Colors.red : null,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: DataCard(
            title: 'Пробуксовка',
            value: t.anyWheelSlip ? 'ДА' : 'НЕТ',
            subtitle: 'Δ ${t.maxSlipRatio.toStringAsFixed(1)}%',
            icon: Icons.warning_amber,
            valueColor: t.anyWheelSlip ? Colors.red : Colors.lightGreen,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: DataCard(
            title: 'TPMS',
            value: t.worstTpmsStatus,
            icon: Icons.speed,
            valueColor: _tpmsColor(t.worstTpmsStatus),
          ),
        ),
      ],
    );
  }

  Color? _slipColor(CarTelemetry t, String key) {
    return t.wheelSlip[key] == true ? Colors.orange : null;
  }

  Color? _tpmsColor(String status) {
    switch (status) {
      case 'LOW':
        return Colors.red;
      case 'CHECK':
        return Colors.orange;
      case 'OK':
        return Colors.lightGreen;
      default:
        return null;
    }
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({required this.controller});

  final TelemetryController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(
          controller.demoMode ? Icons.videogame_asset : Icons.bluetooth,
          size: 16,
          color: theme.hintColor,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            controller.statusMessage,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
          ),
        ),
        Text(
          'TX ${controller.telemetry.txCount} | RX ${controller.telemetry.rxCount}',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
        ),
      ],
    );
  }
}
