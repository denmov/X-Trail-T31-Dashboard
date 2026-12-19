import '../models/car_telemetry.dart';
import '../models/dev_log_entry.dart';
import '../services/can_database.dart';
import 'uds_parser.dart';

/// Парсер ответа `21 01` кластера (приборной панели) 0x743.
class ClusterParser {
  static void parse(String raw, CarTelemetry t, LogCallback log) {
    if (UdsParser.isNegativeResponse(raw)) {
      log('ERR', 'CLUSTER', raw);
      return;
    }
    final data = UdsParser.extractPayload(raw);
    t.lastRawCluster = raw;
    if (data == null) return;
    t.lastBytesCluster = data;

    // --- По референсу (байты с 1 по данным) ---

    // Одометр: байты 8-10 (24-бит, км/LSB).
    if (data.length >= CanDatabase.odometerByte + CanDatabase.odometerLength - 1) {
      t.odometerKm = UdsParser.readU24(data, CanDatabase.odometerByte - 1);
    }

    // Обороты ДВС: байты 11-12 (16-бит, 0.125 RPM/LSB).
    if (data.length >= CanDatabase.engineRpmByte + 1) {
      t.engineRpm = UdsParser.readU16(data, CanDatabase.engineRpmByte - 1) * CanDatabase.engineRpmPerLsb;
    }

    // --- T31-эмпирика (нет в референсе Qashqai) ---

    // Селектор КПП: байт 27.
    if (data.length >= CanDatabase.gearByte) {
      t.gearPosition = _gearFromByte(data[CanDatabase.gearByte - 1]);
    }

    // Индикатор 4WD LOCK: байт 20 = 0x20.
    if (data.length >= CanDatabase.awdLockByte) {
      if (data[CanDatabase.awdLockByte - 1] == CanDatabase.awdLockValue) {
        t.awdMode = 'LOCK';
      } else if (t.awdMode == 'LOCK') {
        t.awdMode = 'AUTO';
      }
    }
  }

  /// Маппинг селектора КПП (T31-эмпирика).
  static String _gearFromByte(int v) {
    switch (v) {
      case 0x04:
        return 'P';
      case 0x08:
        return 'R';
      case 0x0C:
        return 'N';
      case 0x10:
        return 'D';
      case 0x14: // предполагаемый ручной режим — требует сверки
        return 'M';
      default:
        return '?';
    }
  }
}
