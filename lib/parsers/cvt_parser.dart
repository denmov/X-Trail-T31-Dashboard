import '../models/car_telemetry.dart';
import '../models/dev_log_entry.dart';
import '../services/can_database.dart';
import 'uds_parser.dart';

/// Парсер ответа `21 01` вариатора CVT (Jatco JF011E) 0x7E1.
class CvtParser {
  static void parse(String raw, CarTelemetry t, LogCallback log) {
    if (UdsParser.isNegativeResponse(raw)) {
      log('ERR', 'CVT', raw);
      return;
    }
    final data = UdsParser.extractPayload(raw);
    t.lastRawCvt1 = raw;
    if (data == null) return;
    t.lastBytesCvt1 = data;

    // Сырое АЦП NTC-термистора: байт 9 (T31-эмпирика).
    if (data.length >= CanDatabase.cvtAdcByte) {
      final adc = data[CanDatabase.cvtAdcByte - 1];
      t.cvtRawAdc = adc;
      if (adc > 0) {
        t.cvtTemp = _adcToCelsius(adc);
      }
    }
  }

  /// Линейная аппроксимация температуры по АЦП.
  ///
  /// TODO(калибровка): точная характеристика NTC нелинейна; при наличии
  /// логов с эталонной температурой заменить на таблицу/кривую.
  static double _adcToCelsius(int adc) => (adc + CanDatabase.cvtAdcOffsetC).toDouble();
}
