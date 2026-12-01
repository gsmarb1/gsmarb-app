import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme.dart';
import 'util.dart';

class ReceiptItem {
  final String name;
  final double qty;
  final double price;
  const ReceiptItem(
      {required this.name, required this.qty, required this.price});
  double get total => qty * price;
}

class ReceiptData {
  final String shop;
  final String title;
  final String invoiceNo;
  final String date;
  final String customer;
  final String method;
  final List<ReceiptItem> items;
  final double discount;
  final double paid;
  const ReceiptData({
    required this.shop,
    required this.title,
    required this.invoiceNo,
    required this.date,
    required this.customer,
    required this.items,
    this.discount = 0,
    this.paid = 0,
    this.method = 'نقدي',
  });

  double get subtotal => items.fold(0.0, (s, e) => s + e.total);
  double get grand =>
      (subtotal - discount) > 0 ? subtotal - discount : 0;

  /// Signed remainder: positive = still due, negative = change to return.
  double get changeOrDue => grand - paid;
  double get due => changeOrDue > 0 ? changeOrDue : 0;
  double get change => changeOrDue < 0 ? -changeOrDue : 0;
}

// ───────────────────────── preview ─────────────────────────

/// Full-page receipt preview: the paper is always white (like thermal
/// paper), whatever the app theme. Print + close actions at the bottom.
void showReceiptPreview(BuildContext context, ReceiptData data) {
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => _ReceiptPreviewPage(data: data)),
  );
}

class _ReceiptPreviewPage extends StatelessWidget {
  final ReceiptData data;
  const _ReceiptPreviewPage({required this.data});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('معاينة الإيصال')),
      body: Column(children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: Container(
                width: 340,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: const [
                    BoxShadow(
                        color: Color(0x22000000),
                        blurRadius: 14,
                        offset: Offset(0, 4)),
                  ],
                ),
                child: _ReceiptBody(data: data),
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 52)),
                  onPressed: () => printReceipt(context, data),
                  icon: const Icon(Icons.print_rounded),
                  label: const Text('طباعة بلوتوث'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 52)),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                  label: const Text('إغلاق'),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _ReceiptBody extends StatelessWidget {
  final ReceiptData data;
  const _ReceiptBody({required this.data});

  @override
  Widget build(BuildContext context) {
    const ink = Colors.black;
    TextStyle st(double s, {bool b = false, String? font}) => TextStyle(
          fontSize: s,
          color: ink,
          fontFamily: font,
          fontWeight: b ? FontWeight.w800 : FontWeight.w500,
          height: 1.5,
        );
    Widget row(String label, String value, {bool b = false, double size = 14}) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: st(size, b: b)),
            Text(value, style: st(size, b: b)),
          ],
        ),
      );
    }

    final d = data;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(d.shop,
              textAlign: TextAlign.center,
              style: st(21, b: true, font: 'Cairo')),
          Text(d.title,
              textAlign: TextAlign.center, style: st(15, b: true)),
          const SizedBox(height: 2),
          row('رقم الفاتورة', d.invoiceNo),
          row('التاريخ', d.date),
          if (d.customer.isNotEmpty) row('العميل', d.customer),
          const _Dash(),
          for (final it in d.items) ...[
            Text(it.name, style: st(14, b: true)),
            row('${qty(it.qty)} × ${money(it.price)}', money(it.total)),
          ],
          const _Dash(),
          row('الإجمالي الفرعي', money(d.subtotal)),
          if (d.discount > 0) row('الخصم', money(d.discount)),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('الإجمالي', style: st(19, b: true)),
                Text(money(d.grand), style: st(19, b: true)),
              ],
            ),
          ),
          row('المدفوع (${d.method})', money(d.paid)),
          if (d.due > 0.005)
            row('المتبقي', money(d.due), b: true)
          else if (d.change > 0.005)
            row('الباقي', money(d.change), b: true)
          else
            row('الحالة', 'مدفوعة بالكامل', b: true),
          const _Dash(),
          Text('شكرًا لتعاملكم',
              textAlign: TextAlign.center, style: st(13)),
        ],
      ),
    );
  }
}

class _Dash extends StatelessWidget {
  const _Dash();
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: CustomPaint(
        size: const Size(double.infinity, 1),
        painter: _DashPainter(),
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.black54
      ..strokeWidth = 1;
    const dash = 5.0, gap = 4.0;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(Offset(x, 0), Offset(x + dash, 0), p);
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ───────────────────────── bluetooth printing ─────────────────────────

const _kPrinterMac = 'printer_mac';

/// Prints [data] on a bonded Bluetooth thermal printer (ESC/POS text,
/// 80mm / 48 columns). Handles permissions, device choice, connect,
/// write and disconnect; reports the outcome via snackbars.
/// Returns true when the job was written successfully.
Future<bool> printReceipt(BuildContext context, ReceiptData data) async {
  final req = await [
    Permission.bluetoothConnect,
    Permission.bluetoothScan,
  ].request();
  if (!(req[Permission.bluetoothConnect]?.isGranted ?? false)) {
    if (context.mounted) {
      snack(context, 'صلاحية البلوتوث مرفوضة — فعّلها من إعدادات التطبيق');
    }
    return false;
  }

  var connected = false;
  try {
    connected = await PrintBluetoothThermal.connectionStatus;
  } catch (_) {}
  var connectedByUs = false;

  if (!connected) {
    List<BluetoothInfo> paired = [];
    try {
      paired = await PrintBluetoothThermal.pairedBluetooths;
    } catch (_) {}
    if (paired.isEmpty) {
      if (context.mounted) {
        snack(context,
            'لا توجد طابعات مقترنة — فعّل البلوتوث واقترن بالطابعة من إعدادات الهاتف أولًا');
      }
      return false;
    }
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_kPrinterMac);
    BluetoothInfo? chosen;
    for (final p in paired) {
      if (p.macAdress == saved) chosen = p;
    }
    chosen ??= paired.length == 1 ? paired.first : null;
    if (chosen == null) {
      if (!context.mounted) return false;
      chosen = await showAppSheet<BluetoothInfo>(
        context,
        title: 'اختر الطابعة',
        icon: Icons.print_rounded,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final p in paired)
              RowTile(
                icon: Icons.print_rounded,
                title: (p.name ?? '').isEmpty ? 'طابعة' : p.name!,
                subtitle: p.macAdress,
                onTap: () => Navigator.pop(context, p),
              ),
            const SizedBox(height: 8),
          ],
        ),
      );
      if (chosen == null) return false;
    }
    var ok = false;
    try {
      ok = await PrintBluetoothThermal.connect(
          macPrinterAddress: chosen.macAdress);
    } catch (_) {}
    if (!ok) {
      if (context.mounted) {
        snack(context, 'تعذر الاتصال بالطابعة — تأكد أنها مشغّلة وقريبة');
      }
      return false;
    }
    connectedByUs = true;
    await prefs.setString(_kPrinterMac, chosen.macAdress);
  }

  final pp = await SharedPreferences.getInstance();
  final paperMm = pp.getInt('paper_mm') ?? 80;
  final bytes = _escPos(data, paperMm == 58 ? 32 : 48);
  var written = false;
  try {
    // Chunked writes are kinder to flaky SPP links.
    for (var i = 0; i < bytes.length; i += 512) {
      final end = i + 512 > bytes.length ? bytes.length : i + 512;
      written = await PrintBluetoothThermal.writeBytes(
          Uint8List.sublistView(bytes, i, end));
      if (!written) break;
      await Future.delayed(const Duration(milliseconds: 60));
    }
  } catch (_) {
    written = false;
  }
  if (connectedByUs) {
    try {
      await PrintBluetoothThermal.disconnect;
    } catch (_) {}
  }
  if (!context.mounted) return written;
  snack(context, written ? 'تمت الطباعة' : 'فشل الإرسال للطابعة');
  return written;
}

/// ESC/POS text job: init, centered Arabic header (UTF-8 as-is — the
/// shop's printers render it), item lines, totals with the grand total
/// double-sized, feed + full cut. 48 columns (80mm).
Uint8List _escPos(ReceiptData d, int cols) {
  final b = BytesBuilder();
  void cmd(List<int> c) => b.add(c);
  void text(String s) => b.add(utf8.encode(s));
  void line([String s = '']) => text('$s\n');
  void center() => cmd([0x1B, 0x61, 0x01]);
  void left() => cmd([0x1B, 0x61, 0x00]);
  void bold(bool on) => cmd([0x1B, 0x45, on ? 1 : 0]);
  void big(bool on) => cmd([0x1D, 0x21, on ? 0x11 : 0x00]);
  String two(String l, String r) {
    final gap = cols - l.length - r.length;
    return l + ' ' * (gap > 1 ? gap : 1) + r;
  }

  final divider = '-' * cols;
  cmd([0x1B, 0x40]); // init
  center();
  big(true);
  bold(true);
  line(d.shop);
  big(false);
  line(d.title);
  bold(false);
  line('رقم الفاتورة: ${d.invoiceNo}');
  line('التاريخ: ${d.date}');
  if (d.customer.isNotEmpty) line('العميل: ${d.customer}');
  left();
  line(divider);
  for (final it in d.items) {
    bold(true);
    line(it.name);
    bold(false);
    line(two(money(it.total), '${qty(it.qty)} × ${money(it.price)}'));
  }
  line(divider);
  line(two(money(d.subtotal), 'الإجمالي الفرعي'));
  if (d.discount > 0) line(two(money(d.discount), 'الخصم'));
  big(true);
  bold(true);
  // Double-width glyphs halve the effective columns: pad against
  // cols ~/ 2 or the total line wraps and the amount misaligns.
  final gTxt = money(d.grand);
  const gLbl = 'الإجمالي';
  final gGap = (cols ~/ 2) - gTxt.length - gLbl.length;
  line(gTxt + ' ' * (gGap > 1 ? gGap : 1) + gLbl);
  big(false);
  bold(false);
  line(two(money(d.paid), 'المدفوع (${d.method})'));
  if (d.due > 0.005) {
    bold(true);
    line(two(money(d.due), 'المتبقي'));
    bold(false);
  } else if (d.change > 0.005) {
    bold(true);
    line(two(money(d.change), 'الباقي'));
    bold(false);
  }
  center();
  line('شكرًا لتعاملكم');
  cmd([0x0A, 0x0A, 0x0A]); // feed
  cmd([0x1D, 0x56, 0x00]); // full cut
  return b.toBytes();
}
