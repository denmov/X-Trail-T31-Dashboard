import '../models/car_telemetry.dart';

/// Детектор пробуксовки по разнице скоростей колёс.
///
/// Подход: пробуксовывающее колесо крутится заметно БЫСТРЕЕ средней скорости
/// четырёх колёс. Для каждого колеса считаем отклонение от среднего и флаг.
///
/// Пороги (канон из README v5 референса):
///  - refThreshold = 2.0 км/ч — превышение над средним → пробуксовка;
///  - stationaryThreshold = 3.5 км/ч — ниже этой средней скорости
///    пробуксовку не определяем (шум на малой скорости).
///
/// Вся логика — чистая функция без состояния (для тестируемости).
class SlipDetector {
  static const double refThresholdKmh = 2.0;
  static const double stationaryThresholdKmh = 3.5;

  /// Пересчитывает [CarTelemetry.wheelSlip] и [CarTelemetry.slipRatio].
  ///
  /// Возвращает true, если пробуксовка обнаружена хотя бы на одном колесе.
  static bool evaluate(CarTelemetry t) {
    final speeds = t.wheelSpeeds;
    final keys = speeds.keys.toList();

    // Сбрасываем предыдущее состояние.
    for (final k in keys) {
      t.wheelSlip[k] = false;
      t.slipRatio[k] = 0.0;
    }

    final values = speeds.values.toList();
    final avg = values.reduce((a, b) => a + b) / values.length;

    // Неподвижно / малая скорость — пробуксовки нет.
    if (avg < stationaryThresholdKmh) return false;

    var anySlip = false;
    for (final k in keys) {
      final v = speeds[k]!;
      final dev = v - avg;
      final ratio = avg > 0 ? (dev / avg) * 100.0 : 0.0;
      t.slipRatio[k] = ratio;
      if (dev > refThresholdKmh) {
        t.wheelSlip[k] = true;
        anySlip = true;
      }
    }
    return anySlip;
  }
}
