import '../models/car_telemetry.dart';
import '../services/can_database.dart';

/// Парсер пассивных CAN-фреймов 0x284 / 0x285 (скорости колёс и авто).
///
/// Формат строки мониторинга (`AT CAF0` + `AT H1`):
/// `ID D0 D1 D2 D3 D4 D5 D6 D7`, где ID — 3 HEX-цифры (11-бит).
class FrameParser {
  /// Разбирает собранный мониторингом текст и обновляет скорости в [t].
  static void parseWheelFrames(String raw, CarTelemetry t) {
    if (raw.isEmpty) return;
    t.lastRawWheels = raw;

    final lines = raw.split(RegExp(r'[\r\n]+'));
    for (final line in lines) {
      final tokens = line.trim().split(RegExp(r'\s+'));
      if (tokens.isEmpty) continue;
      final id = int.tryParse(tokens[0], radix: 16);
      if (id == null) continue;

      final data = <int>[];
      for (int i = 1; i < tokens.length && i < 9; i++) {
        data.add(int.tryParse(tokens[i], radix: 16) ?? 0);
      }
      if (data.isEmpty) continue;

      switch (id) {
        case CanDatabase.canIdFrontWheels: // 0x284
          _parseFront(data, t);
          break;
        case CanDatabase.canIdRearWheels: // 0x285
          _parseRear(data, t);
          break;
      }
    }
  }

  static void _parseFront(List<int> d, CarTelemetry t) {
    t.speedFR = _u16(d, CanDatabase.wheelRightStart) * CanDatabase.wheelSpeedKmhPerLsb;
    t.speedFL = _u16(d, CanDatabase.wheelLeftStart) * CanDatabase.wheelSpeedKmhPerLsb;
    // Скорость авто: байты E-F, 0.01 км/ч/LSB.
    t.vehicleSpeed = _u16(d, CanDatabase.vehicleSpeedStart) * CanDatabase.vehicleSpeedKmhPerLsb;
  }

  static void _parseRear(List<int> d, CarTelemetry t) {
    t.speedRR = _u16(d, CanDatabase.wheelRightStart) * CanDatabase.wheelSpeedKmhPerLsb;
    t.speedRL = _u16(d, CanDatabase.wheelLeftStart) * CanDatabase.wheelSpeedKmhPerLsb;
    // Примечание: в 0x285 байт E — скорость авто (8-бит, км/ч).
    // Используем как резерв, только если 0x284 не дал значения в этом цикле.
    if (t.vehicleSpeed <= 0 && d.length >= 5 && d[4] > 0) {
      t.vehicleSpeed = d[4].toDouble();
    }
  }

  static int _u16(List<int> d, int start0) {
    if (start0 < 0 || start0 + 1 >= d.length) return 0;
    return (d[start0] << 8) | d[start0 + 1];
  }
}
