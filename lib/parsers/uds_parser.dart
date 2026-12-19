/// Общие утилиты разбора ответов UDS/KWP2000 (запросы `21 XX`).
class UdsParser {
  /// Извлекает все 2-байтовые HEX-токены из сырого текста ответа ELM327.
  ///
  /// Игнорирует:
  ///  - 3-значные HEX-токены (11-битные CAN ID, напр. `763`);
  ///  - 1-значные фрагменты (от префиксов вида `0:` при многострочных ответах).
  /// Поддерживает как `61 01 00`, так и слитный `610100` форматы.
  static List<int> extractHexTokens(String raw) {
    final bytes = <int>[];
    final tokens = raw.toUpperCase().split(RegExp(r'[^0-9A-F]+'));
    for (final t in tokens) {
      if (t.isEmpty) continue;
      if (t.length == 1) continue; // фрагмент "0" из "0:"
      if (t.length == 3) continue; // 11-битный CAN ID
      if (t.length.isOdd) continue; // защита от мусора
      for (int i = 0; i < t.length; i += 2) {
        bytes.add(int.parse(t.substring(i, i + 2), radix: 16));
      }
    }
    return bytes;
  }

  /// Возвращает список данных ПОСЛЕ заголовка `61 XX` (UDS-ответ).
  ///
  /// Результат: data[0] = «байт 1» по нумерации референса.
  /// Возвращает `null`, если ответ не содержит `61 XX`.
  static List<int>? extractPayload(String raw) {
    final bytes = extractHexTokens(raw);
    final idx = bytes.indexOf(0x61);
    if (idx < 0 || idx + 2 > bytes.length) return null;
    return bytes.sublist(idx + 2);
  }

  /// Является ли ответ отказом / отсутствием данных.
  static bool isNegativeResponse(String raw) {
    final up = raw.trim().toUpperCase();
    if (up.isEmpty ||
        up.contains('NO DATA') ||
        up.contains('ERROR') ||
        up.contains('TIMEOUT') ||
        up.contains('NOT_CONNECTED') ||
        up.contains('CAN ERR')) {
      return true;
    }
    final bytes = extractHexTokens(raw);
    // Отрицательный UDS-ответ: первый значащий байт = 0x7F (SID отказа).
    return bytes.isNotEmpty && bytes.first == 0x7F;
  }

  /// Читает 16-битное значение big-endian из данных.
  static int readU16(List<int> d, int start0) {
    if (start0 < 0 || start0 + 1 >= d.length) return 0;
    return (d[start0] << 8) | d[start0 + 1];
  }

  /// Читает 24-битное значение big-endian из данных.
  static int readU24(List<int> d, int start0) {
    if (start0 < 0 || start0 + 2 >= d.length) return 0;
    return (d[start0] << 16) | (d[start0 + 1] << 8) | d[start0 + 2];
  }
}
