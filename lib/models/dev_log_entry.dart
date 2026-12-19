/// Одна запись лога обмена (для меню разработчика).
class DevLogEntry {
  final DateTime timestamp;
  final String direction; // "TX ->", "RX <-", "ERR", "SYS"
  final String ecu;
  final String message;

  DevLogEntry({
    required this.timestamp,
    required this.direction,
    required this.ecu,
    required this.message,
  });

  String get formattedTime =>
      '${timestamp.hour.toString().padLeft(2, '0')}:'
      '${timestamp.minute.toString().padLeft(2, '0')}:'
      '${timestamp.second.toString().padLeft(2, '0')}.'
      '${(timestamp.millisecond ~/ 10).toString().padLeft(2, '0')}';

  @override
  String toString() => '[$formattedTime] [$ecu] $direction: $message';
}

/// Колбэк логирования, используемый сервисом и парсерами.
typedef LogCallback = void Function(String direction, String ecu, String message);
