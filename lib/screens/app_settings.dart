import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../prefs.dart';
import '../print.dart';
import '../session.dart';
import '../theme.dart';
import '../util.dart';

/// إعدادات التطبيق: المظهر، الجلسة الحالية، والإصدار.
class AppSettingsScreen extends StatelessWidget {
  const AppSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إعدادات التطبيق')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const SectionHead('المظهر'),
          AppCard(
            child: ValueListenableBuilder<ThemeMode>(
              valueListenable: AppPrefs.themeNotifier,
              builder: (ctx, mode, _) => Column(
                children: [
                  for (final (m, label, icon) in [
                    (ThemeMode.system, 'تلقائي (حسب الهاتف)',
                        Icons.brightness_auto_rounded),
                    (ThemeMode.light, 'فاتح', Icons.light_mode_rounded),
                    (ThemeMode.dark, 'داكن', Icons.dark_mode_rounded),
                  ])
                    RadioListTile<ThemeMode>(
                      value: m,
                      groupValue: mode,
                      onChanged: (v) {
                        if (v != null) AppPrefs.setThemeMode(v);
                      },
                      title: Text(label),
                      secondary: Icon(icon),
                      contentPadding: EdgeInsets.zero,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          const SectionHead('الجلسة'),
          AppCard(
            child: FutureBuilder<SessionData>(
              future: SessionManager.load(),
              builder: (ctx, snap) {
                final s = snap.data;
                if (s == null) return const LoadingView();
                return Column(
                  children: [
                    _row(context, Icons.storefront_rounded, 'المحل',
                        s.shop.isEmpty ? '—' : s.shop),
                    _row(context, Icons.person_rounded, 'المستخدم',
                        s.username.isEmpty ? '—' : s.username),
                    _row(context, Icons.badge_rounded, 'الدور',
                        s.role.isEmpty ? '—' : s.role),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          const SectionHead('حول التطبيق'),
          AppCard(
            child: FutureBuilder<PackageInfo>(
              future: PackageInfo.fromPlatform(),
              builder: (ctx, snap) {
                final v = snap.data?.version ?? '…';
                return _row(context, Icons.info_rounded, 'الإصدار', v);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        IconTile(icon, size: 36),
        const SizedBox(width: 10),
        Text(label, style: TextStyle(color: Demo.muted(context))),
        const Spacer(),
        Text(value,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
      ]),
    );
  }
}

/// إعدادات الطابعة: اختيار الطابعة المقترنة، عرض الورق، وطباعة اختبار.
class PrinterSettingsScreen extends StatefulWidget {
  const PrinterSettingsScreen({super.key});
  @override
  State<PrinterSettingsScreen> createState() => _PrinterSettingsScreenState();
}

class _PrinterSettingsScreenState extends State<PrinterSettingsScreen> {
  List<BluetoothInfo> _devices = [];
  String _mac = '';
  String _name = '';
  int _paper = 80;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // Android 12+ returns an empty paired list unless the Bluetooth
    // runtime permissions were granted first.
    try {
      await Permission.bluetoothConnect.request();
      await Permission.bluetoothScan.request();
    } catch (_) {}
    List<BluetoothInfo> paired = [];
    try {
      paired = await PrintBluetoothThermal.pairedBluetooths;
    } catch (_) {}
    final (mac, name) = await AppPrefs.printer();
    final paper = await AppPrefs.paperMm();
    if (!mounted) return;
    setState(() {
      _devices = paired;
      _mac = mac;
      _name = name;
      _paper = paper;
      _loading = false;
    });
  }

  Future<void> _pick(BluetoothInfo d) async {
    await AppPrefs.setPrinter(d.macAdress, d.name ?? '');
    // print.dart keys the choice by the same 'printer_mac' preference.
    final p = await SharedPreferences.getInstance();
    await p.setString('printer_mac', d.macAdress);
    if (!mounted) return;
    setState(() {
      _mac = d.macAdress;
      _name = d.name ?? '';
    });
    snack(context, 'تم اختيار الطابعة');
  }

  Future<void> _testPrint() async {
    final s = await SessionManager.load();
    final data = ReceiptData(
      shop: s.shop.isEmpty ? 'GSMARB' : s.shop,
      title: 'فاتورة اختبار',
      invoiceNo: 'TEST',
      date: todayIso(),
      customer: '',
      items: const [ReceiptItem(name: 'منتج اختبار', qty: 1, price: 10)],
      discount: 0,
      paid: 10,
      method: 'نقدي',
    );
    if (!mounted) return;
    await printReceipt(context, data);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إعدادات الطابعة')),
      body: _loading
          ? const LoadingView()
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                const SectionHead('الطابعة الحالية'),
                AppCard(
                  child: Row(children: [
                    const IconTile(Icons.print_rounded),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_name.isEmpty ? 'لم يتم الاختيار' : _name,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 15)),
                          if (_mac.isNotEmpty)
                            Text(_mac,
                                style: TextStyle(
                                    fontSize: 12.5,
                                    color: Demo.muted(context))),
                        ],
                      ),
                    ),
                    FilledButton.tonal(
                        onPressed: _testPrint,
                        child: const Text('طباعة اختبار')),
                  ]),
                ),
                const SizedBox(height: 8),
                const SectionHead('الطابعات المقترنة'),
                if (_devices.isEmpty)
                  const EmptyView(Icons.bluetooth_disabled_rounded,
                      'لا توجد طابعات مقترنة — اقترن بالطابعة من إعدادات بلوتوث الهاتف أولًا')
                else
                  for (final d in _devices)
                    RowTile(
                      icon: Icons.print_rounded,
                      title: (d.name ?? '').isEmpty ? 'طابعة' : d.name!,
                      subtitle: d.macAdress,
                      trailing: d.macAdress == _mac
                          ? Icon(Icons.check_circle_rounded,
                              color: Demo.ok(context))
                          : null,
                      onTap: () => _pick(d),
                    ),
                const SizedBox(height: 8),
                const SectionHead('عرض الورق'),
                AppCard(
                  child: Row(children: [
                    for (final mm in [80, 58])
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(left: mm == 80 ? 8 : 0),
                          child: ChoiceChip(
                            label: SizedBox(
                              width: double.infinity,
                              child: Text('$mm مم', textAlign: TextAlign.center),
                            ),
                            selected: _paper == mm,
                            onSelected: (_) async {
                              await AppPrefs.setPaperMm(mm);
                              if (mounted) setState(() => _paper = mm);
                            },
                          ),
                        ),
                      ),
                  ]),
                ),
                const SizedBox(height: 8),
                Text(
                  '80 مم = 48 عمودًا (القياسي)، 58 مم = 32 عمودًا للطابعات الصغيرة.',
                  style: TextStyle(fontSize: 12.5, color: Demo.muted(context)),
                ),
              ],
            ),
    );
  }
}
