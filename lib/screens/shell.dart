import 'package:flutter/material.dart';
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../api.dart';
import '../theme.dart';
import '../util.dart';
import 'dashboard.dart';
import 'pos.dart';
import 'stock.dart';
import 'customers.dart';
import 'modules.dart';

/// App shell: the proposal's five-destination bottom navigation —
/// الرئيسية / نقطة البيع / المخزون / العملاء / المزيد — with an
/// IndexedStack so each tab keeps its state.
class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key});
  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _checkUpdate();
  }

  /// Quietly checks the server's app_version; if a newer build exists,
  /// offers the update screen once per launch.
  Future<void> _checkUpdate() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final current = int.tryParse(info.buildNumber) ?? 0;
      final res = await GsmApi.get('app_version');
      final latest = numI(res['version_code']);
      if (latest <= current || !mounted) return;
      final name = (res['version_name'] ?? '').toString();
      final notes = (res['notes'] ?? '').toString();
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('يوجد تحديث جديد'),
          content: Text('الإصدار $name متاح الآن.${notes.isNotEmpty ? '\n$notes' : ''}'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('لاحقًا')),
            FilledButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  final url = (res['url'] ?? '').toString();
                  if (url.isNotEmpty) _installUpdate(url);
                },
                child: const Text('تحديث الآن')),
          ],
        ),
      );
    } catch (_) {}
  }

  void _goTab(int i) => setState(() => _tab = i);

  /// One-tap update: downloads the APK from the URL the server returns
  /// (GitHub Releases) with a progress dialog, then hands over to the
  /// system installer — no detour through the update screen.
  Future<void> _installUpdate(String url) async {
    final progress = ValueNotifier<double>(0);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('جارٍ تنزيل التحديث'),
        content: ValueListenableBuilder<double>(
          valueListenable: progress,
          builder: (_, v, __) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LinearProgressIndicator(value: v <= 0 ? null : v / 100),
              const SizedBox(height: 8),
              Text(v <= 0 ? '...' : '${v.toStringAsFixed(0)}%'),
            ],
          ),
        ),
      ),
    );
    var error = '';
    try {
      await for (final e in OtaUpdate().execute(
        url,
        destinationFilename: 'gsmarb-update.apk',
        androidProviderAuthority: 'com.gsmarb.erp.ota_update_provider',
      )) {
        if (e.status == OtaStatus.DOWNLOADING) {
          progress.value = double.tryParse(e.value ?? '') ?? 0;
        } else if (e.status == OtaStatus.INSTALLING) {
          progress.value = 100;
        } else if (e.status == OtaStatus.ALREADY_RUNNING_ERROR ||
            e.status == OtaStatus.PERMISSION_NOT_GRANTED_ERROR ||
            e.status == OtaStatus.DOWNLOAD_ERROR ||
            e.status == OtaStatus.INSTALLATION_ERROR ||
            e.status == OtaStatus.INTERNAL_ERROR) {
          error = e.value ?? e.status.toString();
          break;
        }
      }
    } catch (e) {
      error = e.toString();
    }
    if (!mounted) return;
    Navigator.pop(context);
    if (error.isNotEmpty) snack(context, 'فشل التحديث: $error');
  }

  void _push(Widget page) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          DashboardScreen(goTab: _goTab, pushPage: _push),
          const PosScreen(),
          const StockScreen(),
          const CustomersScreen(),
          MoreHubScreen(pushPage: _push, goTab: _goTab),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _goTab,
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'الرئيسية'),
          NavigationDestination(
              icon: Icon(Icons.point_of_sale_outlined),
              selectedIcon: Icon(Icons.point_of_sale_rounded),
              label: 'نقطة البيع'),
          NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined),
              selectedIcon: Icon(Icons.inventory_2_rounded),
              label: 'المخزون'),
          NavigationDestination(
              icon: Icon(Icons.people_outline_rounded),
              selectedIcon: Icon(Icons.people_rounded),
              label: 'العملاء'),
          NavigationDestination(
              icon: Icon(Icons.grid_view_outlined),
              selectedIcon: Icon(Icons.grid_view_rounded),
              label: 'المزيد'),
        ],
      ),
    );
  }
}
