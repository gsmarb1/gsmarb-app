import 'package:flutter/material.dart';
import '../api.dart';
import '../session.dart';
import '../theme.dart';
import '../util.dart';
import 'invoices.dart';
import 'modules.dart';
import 'repairs.dart';

/// Home dashboard in the proposal's layout: one hero card for today's
/// sales, a compact KPI grid, an action-required strip fed by the
/// `notifications` action, a smart grid of quick actions, one 7-day
/// revenue chart, top products, and the latest invoices.
///
/// Data contracts (verified against the previous app): `get_all`,
/// `charts_data` and `notifications` wrap their payload in a `data` key;
/// `sale_invoice_list` returns `invoices` at the root. Charts and
/// notifications failures never fail the whole screen.
class DashboardScreen extends StatelessWidget {
  final void Function(int) goTab;
  final void Function(Widget) pushPage;
  const DashboardScreen(
      {super.key, required this.goTab, required this.pushPage});

  @override
  Widget build(BuildContext context) =>
      _DashboardBody(goTab: goTab, pushPage: pushPage);
}

class _DashData {
  final Map<String, dynamic> all;
  final Map<String, dynamic>? charts;
  final Map<String, dynamic>? notif;
  final List<Map<String, dynamic>> recent;
  const _DashData(
      {required this.all, this.charts, this.notif, required this.recent});
}

class _DashboardBody extends StatefulWidget {
  final void Function(int) goTab;
  final void Function(Widget) pushPage;
  const _DashboardBody({required this.goTab, required this.pushPage});
  @override
  State<_DashboardBody> createState() => _DashboardBodyState();
}

class _DashboardBodyState extends State<_DashboardBody> {
  late Future<_DashData> _future;
  String _shop = '';

  @override
  void initState() {
    super.initState();
    _future = _load();
    SessionManager.load().then((s) {
      if (mounted) setState(() => _shop = s.shop);
    });
  }

  /// get_all / charts_data / notifications nest their payload under
  /// `data`; fall back to the root map when it is absent.
  static Map<String, dynamic> _unwrap(Map<String, dynamic> json) {
    final d = json['data'];
    return d is Map ? Map<String, dynamic>.from(d) : json;
  }

  Future<_DashData> _load() async {
    final results = await Future.wait([
      GsmApi.get('get_all'),
      GsmApi.get('sale_invoice_list', {'page': '1', 'per_page': '5'}),
    ]);
    Map<String, dynamic>? charts;
    try {
      charts = _unwrap(await GsmApi.get('charts_data', {'days': '60'}));
    } catch (_) {
      // Chart + trend simply disappear when this fetch fails.
    }
    Map<String, dynamic>? notif;
    try {
      notif = _unwrap(await GsmApi.get('notifications'));
    } catch (_) {
      // No alert strip when this fetch fails.
    }
    final inv = results[1];
    final recent = ((inv['invoices'] ?? []) as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    return _DashData(
        all: _unwrap(results[0]),
        charts: charts,
        notif: notif,
        recent: recent);
  }

  Future<void> _refresh() async {
    final f = _load();
    setState(() => _future = f);
    try {
      await f;
    } catch (_) {
      // The FutureBuilder surfaces the error state.
    }
  }

  List<Map<String, dynamic>> _dailyOf(Map<String, dynamic>? charts) {
    if (charts == null) return const [];
    final raw = charts['daily_sales'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  /// % change of the last 30 days of sales vs the previous 30 days
  /// (null when the series is too short or has no baseline).
  double? _salesTrend(Map<String, dynamic>? charts) {
    final daily = _dailyOf(charts);
    if (daily.length < 14) return null;
    final len = daily.length;
    // Equal windows: comparing 30 days against a shorter tail would
    // inflate the percentage wildly on a 31-59 day series.
    final n = (len ~/ 2) > 30 ? 30 : (len ~/ 2);
    final last = daily.sublist(len - n);
    final prev = daily.sublist(len - 2 * n, len - n);
    double sum(List<Map<String, dynamic>> l) =>
        l.fold(0.0, (t, e) => t + numD(e['total']));
    final a = sum(last), b = sum(prev);
    if (b <= 0) return a > 0 ? 100.0 : null;
    return (a - b) / b * 100;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_shop.isEmpty ? 'الرئيسية' : _shop)),
      body: FutureBuilder<_DashData>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting &&
              !snap.hasData) {
            return const LoadingView();
          }
          if (snap.hasError && !snap.hasData) {
            final err = snap.error;
            return ErrorView(
              err is ApiException
                  ? err.message
                  : 'خطأ في الاتصال. تحقق من الإنترنت',
              onRetry: _refresh,
            );
          }
          final d = snap.data!;
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
              children: [
                _hero(context, d),
                const SizedBox(height: 14),
                _kpiGrid(context, d),
                const SizedBox(height: 14),
                _alertStrip(context, d),
                const SectionHead('إجراءات سريعة'),
                _smartGrid(context),
                const SizedBox(height: 16),
                _chartCard(context, d),
                _topProducts(context, d),
                _recentInvoices(context, d),
              ],
            ),
          );
        },
      ),
    );
  }

  // ───────────────────────── sections ─────────────────────────

  Widget _hero(BuildContext context, _DashData d) {
    final dark = Demo.isDark(context);
    final figColor = dark ? Demo.ink(context) : Demo.seedDarkInk;
    final subColor =
        dark ? Demo.muted(context) : Demo.seedDarkInk.withValues(alpha: 0.75);
    final trend = _salesTrend(d.charts);
    return AppCard(
      fill: dark ? Demo.raised(context) : Demo.seedContainer,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(
                '${greeting()}${_shop.isNotEmpty ? ' • $_shop' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: subColor),
              ),
            ),
            if (trend != null) _trendPill(context, trend),
          ]),
          const SizedBox(height: 10),
          Figure(money(numD(d.all['cash_sales_today'])),
              size: 38, color: figColor),
          const SizedBox(height: 2),
          Text('مبيعات اليوم',
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: subColor)),
        ],
      ),
    );
  }

  Widget _trendPill(BuildContext context, double trend) {
    final up = trend >= 0;
    final c = up ? Demo.ok(context) : Demo.bad(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(up ? Icons.trending_up_rounded : Icons.trending_down_rounded,
            size: 15, color: c),
        const SizedBox(width: 4),
        Text('${trend.abs().toStringAsFixed(0)}%',
            style:
                TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c)),
      ]),
    );
  }

  Widget _kpi(BuildContext context, IconData icon, String label, double v,
      {Color? color}) {
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          IconTile(icon, size: 34, color: color),
          const SizedBox(height: 8),
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Demo.muted(context))),
          const SizedBox(height: 2),
          Figure(money(v), size: 19),
        ],
      ),
    );
  }

  Widget _kpiGrid(BuildContext context, _DashData d) {
    final cards = <Widget>[
      _kpi(context, Icons.trending_up_rounded, 'صافي ربح الشهر',
          numD(d.all['monthly_gross']),
          color: Demo.ok(context)),
      _kpi(context, Icons.point_of_sale_rounded, 'المبيعات',
          numD(d.all['cash_sales_month'])),
      _kpi(context, Icons.shopping_cart_rounded, 'المشتريات',
          numD(d.all['cash_purchases_month'])),
      _kpi(context, Icons.money_off_rounded, 'المصروفات',
          numD(d.all['expenses_month']),
          color: Demo.warn(context)),
      // The only due-type figure get_all exposes (the previous app's
      // «المستحق» card read the same key).
      if (d.all.containsKey('settled_net'))
        _kpi(context, Icons.account_balance_wallet_rounded, 'المستحق',
            numD(d.all['settled_net'])),
    ];
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.45,
      ),
      itemCount: cards.length,
      itemBuilder: (_, i) => cards[i],
    );
  }

  Widget _alertStrip(BuildContext context, _DashData d) {
    final n = d.notif;
    if (n == null) return const SizedBox.shrink();
    int count(String key) {
      final v = n[key];
      return v is List ? v.length : 0;
    }

    final items = <(IconData, String, int, Color, VoidCallback)>[
      (
        Icons.check_circle_rounded,
        'صيانة جاهزة',
        count('done_repairs'),
        Demo.ok(context),
        () => widget.pushPage(const RepairsScreen()),
      ),
      (
        Icons.build_rounded,
        'صيانة متعثرة',
        count('stuck_repairs'),
        Demo.bad(context),
        () => widget.pushPage(const RepairsScreen()),
      ),
      (
        Icons.warning_amber_rounded,
        'مخزون منخفض',
        count('low_stock'),
        Demo.warn(context),
        () => widget.goTab(2),
      ),
      (
        Icons.schedule_rounded,
        'فواتير متأخرة',
        count('overdue_invoices'),
        Demo.bad(context),
        () => widget.pushPage(const NotificationsScreen()),
      ),
      (
        Icons.receipt_rounded,
        'فواتير مستحقة',
        count('due_invoices'),
        Demo.warn(context),
        () => widget.pushPage(const NotificationsScreen()),
      ),
      (
        Icons.handshake_rounded,
        'سلفيات مفتوحة',
        count('open_advances'),
        Demo.primary(context),
        () => widget.pushPage(const NotificationsScreen()),
      ),
    ].where((e) => e.$3 > 0).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SizedBox(
        height: 40,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (ctx, i) {
            final (icon, label, c, color, tap) = items[i];
            return Material(
              color: color.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(999),
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: tap,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(icon, size: 17, color: color),
                    const SizedBox(width: 6),
                    Text('$c $label',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            color: color)),
                  ]),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _smartGrid(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final palette = <Color>[
      Demo.primary(context),
      cs.tertiary,
      Demo.warn(context),
      Demo.ok(context),
      cs.secondary,
      Demo.primary(context),
      Demo.bad(context),
      cs.tertiary,
    ];
    final tiles = <(IconData, String, VoidCallback)>[
      (Icons.point_of_sale_rounded, 'نقطة بيع', () => widget.goTab(1)),
      (
        Icons.receipt_long_rounded,
        'فاتورة بيع',
        () => widget.pushPage(const SalesScreen())
      ),
      (
        Icons.build_rounded,
        'صيانة',
        () => widget.pushPage(RepairsScreen())
      ),
      (Icons.inventory_2_rounded, 'مخزون', () => widget.goTab(2)),
      (Icons.people_rounded, 'عملاء', () => widget.goTab(3)),
      (
        Icons.bar_chart_rounded,
        'تقارير',
        () => widget.pushPage(const ReportsScreen())
      ),
      (
        Icons.money_off_rounded,
        'مصروفات',
        () => widget.pushPage(const ExpensesScreen())
      ),
      (
        Icons.lock_clock_rounded,
        'إغلاق يومي',
        () => widget.pushPage(const DailyCloseScreen())
      ),
    ];
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 0.84,
      ),
      itemCount: tiles.length,
      itemBuilder: (ctx, i) {
        final (icon, label, tap) = tiles[i];
        return AppCard(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          onTap: tap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconTile(icon, size: 44, color: palette[i % palette.length]),
              const SizedBox(height: 6),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w700)),
            ],
          ),
        );
      },
    );
  }

  String _compact(num v) {
    if (v >= 1000) {
      final k = v / 1000;
      return '${k.toStringAsFixed(k >= 100 ? 0 : 1)}K';
    }
    return v.toStringAsFixed(0);
  }

  String _dayLabel(String date) =>
      date.length >= 10 ? date.substring(5, 10) : date;

  Widget _chartCard(BuildContext context, _DashData d) {
    final daily = _dailyOf(d.charts);
    final last7 =
        daily.length <= 7 ? daily : daily.sublist(daily.length - 7);
    double mx = 0;
    for (final e in last7) {
      final v = numD(e['total']);
      if (v > mx) mx = v;
    }
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHead('إيراد المبيعات'),
          if (last7.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text('لا توجد مبيعات بعد',
                    style: TextStyle(color: Demo.muted(context))),
              ),
            )
          else
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final e in last7)
                Expanded(
                  child: Column(children: [
                    Text(_compact(numD(e['total'])),
                        style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: Demo.muted(context))),
                    const SizedBox(height: 4),
                    SizedBox(
                      height: 84,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          width: 22,
                          height:
                              mx > 0 ? 6 + 74 * (numD(e['total']) / mx) : 6,
                          decoration: BoxDecoration(
                            color: Demo.primary(context),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(_dayLabel((e['date'] ?? '').toString()),
                        style: TextStyle(
                            fontSize: 9.5, color: Demo.muted(context))),
                  ]),
                ),
            ]),
        ],
      ),
    );
  }

  Widget _topProducts(BuildContext context, _DashData d) {
    final charts = d.charts;
    if (charts == null) return const SizedBox.shrink();
    final tops = ((charts['top_products'] ?? []) as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .take(5)
        .toList();
    if (tops.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHead('الأكثر مبيعاً'),
          for (final t in tops)
            RowTile(
              icon: Icons.inventory_2_rounded,
              title: (t['product_name'] ?? '').toString(),
              subtitle: _qtySold(t),
              trailing: Figure(money(numD(t['total'])), size: 15),
            ),
        ],
      ),
    );
  }

  /// top_products rows carry revenue in `total`; a sold-quantity key is
  /// shown when the payload provides one.
  String? _qtySold(Map<String, dynamic> t) {
    final q =
        t['quantity'] ?? t['qty_sold'] ?? t['total_quantity'] ?? t['qty'];
    if (q == null) return null;
    return 'المبيعات: ${qty(numD(q))}';
  }

  Widget _recentInvoices(BuildContext context, _DashData d) {
    if (d.recent.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHead('أحدث الفواتير'),
          for (final o in d.recent)
            Builder(builder: (_) {
              final cust = (o['customer_name'] ?? '').toString();
              final date = (o['date'] ?? '').toString();
              final sub =
                  [if (cust.isNotEmpty) cust, if (date.isNotEmpty) date]
                      .join(' • ');
              final due = o['due_amount'] != null
                  ? numD(o['due_amount'])
                  : (numD(o['grand_total']) - numD(o['paid_amount']))
                      .clamp(0, double.infinity)
                      .toDouble();
              return RowTile(
                icon: Icons.receipt_long_rounded,
                title: 'فاتورة ${(o['invoice_no'] ?? '').toString()}',
                subtitle: sub,
                trailing: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Figure(money(numD(o['grand_total'])), size: 15),
                    const SizedBox(height: 4),
                    StatusChip(due > 0.005 ? 'partial' : 'paid'),
                  ],
                ),
                onTap: () => widget.pushPage(
                    InvoiceDetailPage(isSale: true, id: numI(o['id']))),
              );
            }),
        ],
      ),
    );
  }
}
