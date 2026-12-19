/// Модель телеметрии автомобиля.
///
/// Все физические величины хранятся в целевых единицах:
/// скорости — км/ч, температура — °C, момент — %, ток — А.
class CarTelemetry {
  // Скорости колёс (км/ч) — из пассивных фреймов 0x284 / 0x285.
  double speedFL = 0.0;
  double speedFR = 0.0;
  double speedRL = 0.0;
  double speedRR = 0.0;

  // Скорость автомобиля (км/ч) — из 0x284 байты E-F (0.01 км/ч/LSB).
  double vehicleSpeed = 0.0;

  // Обороты двигателя (об/мин) — из кластера 0x743 байты 11-12 (0.125 RPM/LSB).
  double engineRpm = 0.0;

  // Одометр (км) — из кластера 0x743 байты 8-10 (км/LSB).
  int odometerKm = 0;

  // Температура CVT (°C) — из блока 7E1 (Jatco JF011E).
  double cvtTemp = 0.0;
  int cvtRawAdc = 0;

  // Селектор КПП (P / R / N / D / M / ?).
  String gearPosition = '—';

  // Полный привод.
  String awdMode = '2WD';
  int awdTorqueSplitRear = 0;
  double awdSolenoidCurrent = 0.0;

  // Пробуксовка.
  Map<String, bool> wheelSlip = {'FL': false, 'FR': false, 'RL': false, 'RR': false};
  Map<String, double> slipRatio = {'FL': 0.0, 'FR': 0.0, 'RL': 0.0, 'RR': 0.0};

  // Виртуальный TPMS.
  Map<String, String> tpmsStatus = {'FL': 'OK', 'FR': 'OK', 'RL': 'OK', 'RR': 'OK'};
  Map<String, double> tpmsDeviation = {'FL': 0.0, 'FR': 0.0, 'RL': 0.0, 'RR': 0.0};

  // Сырые снимки для отладки (меню разработчика).
  String lastRawWheels = 'Нет данных';
  String lastRawCluster = 'Нет данных';
  String lastRawAwd = 'Нет данных';
  String lastRawCvt1 = 'Нет данных';
  String lastRawCvt2 = 'Нет данных';

  List<int>? lastBytesCluster;
  List<int>? lastBytesAwd;
  List<int>? lastBytesCvt1;

  String statusHint = 'Ожидание подключения…';

  // Счётчики обмена.
  int txCount = 0;
  int rxCount = 0;
  int errCount = 0;

  /// Скорости колёс в виде карты (удобно для алгоритмов).
  Map<String, double> get wheelSpeeds => {
        'FL': speedFL,
        'FR': speedFR,
        'RL': speedRL,
        'RR': speedRR,
      };

  /// Есть ли пробуксовка хотя бы на одном колесе.
  bool get anyWheelSlip => wheelSlip.values.any((v) => v);

  /// Максимальное отклонение скорости колеса (%, положит. = быстрее).
  double get maxSlipRatio =>
      slipRatio.values.fold(0.0, (a, b) => a > b ? a : b);

  /// Худший статус TPMS (приоритет: LOW > CHECK > WAIT > OK).
  String get worstTpmsStatus {
    if (tpmsStatus.values.contains('LOW')) return 'LOW';
    if (tpmsStatus.values.contains('CHECK')) return 'CHECK';
    if (tpmsStatus.values.contains('WAIT')) return 'WAIT';
    return 'OK';
  }
}
