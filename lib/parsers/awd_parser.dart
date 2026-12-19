import '../models/car_telemetry.dart';
import '../models/dev_log_entry.dart';
import '../services/can_database.dart';
import 'uds_parser.dart';

/// Парсер ответа `21 01` блока муфты полного привода 0x747.
class AwdParser {
  static void parse(String raw, CarTelemetry t, LogCallback log) {
    if (UdsParser.isNegativeResponse(raw)) {
      log('ERR', 'AWD', raw);
      return;
    }
    final data = UdsParser.extractPayload(raw);
    t.lastRawAwd = raw;
    if (data == null) return;
    t.lastBytesAwd = data;

    // Скважность/момент на задней оси: байт 3 (T31-эмпирика, требует сверки).
    if (data.length >= CanDatabase.awdTorqueByte) {
      final rawDuty = data[CanDatabase.awdTorqueByte - 1];
      t.awdTorqueSplitRear =
          rawDuty.clamp(0, CanDatabase.awdTorqueMaxPercent).toInt();
      t.awdSolenoidCurrent =
          (t.awdTorqueSplitRear / CanDatabase.awdTorqueMaxPercent) *
              CanDatabase.awdCurrentMaxAmps;
    }
  }
}
