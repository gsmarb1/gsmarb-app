/// Small shared helpers: number parsing (the API encodes DECIMAL as
/// strings), money formatting with Western digits, and date basics.
double numD(dynamic v) {
  if (v is num) return v.toDouble();
  return double.tryParse('$v') ?? 0.0;
}

int numI(dynamic v) {
  if (v is num) return v.toInt();
  return int.tryParse('$v') ?? 0;
}

String money(num v) {
  final s = v.toStringAsFixed(2);
  return s.replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+\.)'), (m) => '${m[1]},');
}

/// Quantity without trailing zeros (quantities are DECIMAL(12,3)).
String qty(num v) {
  var s = v.toStringAsFixed(3);
  if (s.contains('.')) {
    s = s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  }
  return s.isEmpty ? '0' : s;
}

String todayIso() => DateTime.now().toString().substring(0, 10);

String greeting() {
  final h = DateTime.now().hour;
  if (h < 12) return 'صباح الخير';
  if (h < 18) return 'نهارك سعيد';
  return 'مساء الخير';
}
