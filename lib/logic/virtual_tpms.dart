import 'dart:math' as math;

import '../models/car_telemetry.dart';

/// Виртуальный TPMS: по косвенным признакам (разница скоростей колёс)
/// оценивает вероятность спущенного колеса (спущенное колесо вращается
/// чуть быстрее из-за меньшего радиуса качения).
///
/// Алгоритм (канон из README v5):
///  - автомобиль едет прямо: разница лево/право < 0.7 км/ч;
///  - скорость в диапазоне 35–120 км/ч;
///  - EMA-сглаживание отклонения каждого колеса (alpha = 0.95)
///    по окну из 25 выборок;
///  - отклонение > 0.45 % от скорости → статус LOW.
///
/// Сохраняет состояние сглаживания между вызовами.
class VirtualTpms {
  static const double straightThresholdKmh = 0.7;
  static const double minSpeedKmh = 35.0;
  static const double maxSpeedKmh = 120.0;
  static const double emaAlpha = 0.95;
  static const double emaBeta = 0.05;
  static const int windowSamples = 25;
  static const double deviationPercent = 0.45;

  final Map<String, double> _ema = {};
  final Map<String, int> _samples = {};

  /// Пересчитывает статусы TPMS для всех колёс.
  void evaluate(CarTelemetry t) {
    final speeds = t.wheelSpeeds;
    final speed = t.vehicleSpeed;

    // Вне рабочего диапазона скоростей — ждём.
    if (speed < minSpeedKmh || speed > maxSpeedKmh) {
      _setAll(t, 'WAIT');
      return;
    }

    // Должны ехать прямо (лево/право почти равны), иначе данные негодны.
    final lrDiff =
        ((speeds['FL']! + speeds['FR']!) - (speeds['RL']! + speeds['RR']!)).abs();
    if (lrDiff > straightThresholdKmh) {
      _setAll(t, 'CHECK');
      return;
    }

    final avg = speeds.values.reduce((a, b) => a + b) / speeds.length;

    for (final k in speeds.keys) {
      final v = speeds[k]!;
      final dev = (v - avg).abs();

      _ema[k] = _ema.containsKey(k)
          ? emaAlpha * _ema[k]! + emaBeta * dev
          : dev;
      _samples[k] = math.min((_samples[k] ?? 0) + 1, windowSamples);

      if ((_samples[k] ?? 0) < windowSamples) {
        t.tpmsStatus[k] = 'WAIT';
        t.tpmsDeviation[k] = 0.0;
        continue;
      }

      final devPercent = speed > 0 ? (_ema[k]! / speed) * 100.0 : 0.0;
      t.tpmsDeviation[k] = devPercent;
      t.tpmsStatus[k] = devPercent > deviationPercent ? 'LOW' : 'OK';
    }
  }

  void _setAll(CarTelemetry t, String status) {
    for (final k in t.wheelSpeeds.keys) {
      t.tpmsStatus[k] = status;
    }
  }

  /// Сброс накопленного сглаживания (например, после калибровки шин).
  void reset() {
    _ema.clear();
    _samples.clear();
  }
}
