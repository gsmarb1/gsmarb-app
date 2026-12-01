import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../session.dart';
import '../theme.dart';
import '../util.dart';

/// Repair statuses in flow order (server keys + Arabic labels).
const kRepairStatuses = [
  'received',
  'inprogress',
  'waitingparts',
  'done',
  'delivered',
  'canceled',
];

String repairStatusLabel(String s) => switch (s) {
      'received' => 'تم الاستلام',
      'inprogress' => 'جاري العمل',
      'waitingparts' => 'انتظار قطع',
      'done' => 'تم الإصلاح',
      'delivered' => 'تم التسليم',
      'canceled' || 'cancelled' => 'ملغي',
      _ => s,
    };

class RepairsScreen extends StatefulWidget {
  const RepairsScreen({super.key});
  @override
  State<RepairsScreen> createState() => _RepairsScreenState();
}

class _RepairsScreenState extends State<RepairsScreen> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final List<Map<String, dynamic>> _items = [];
  Timer? _deb;
  int _page = 1;
  bool _loading = true;
  bool _more = false;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 300) _next();
    });
    _load(1);
  }

  @override
  void dispose() {
    _deb?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load(int page) async {
    setState(() {
      if (page == 1) {
        _loading = true;
        _error = null;
      } else {
        _more = true;
      }
    });
    try {
      final q = _search.text.trim();
      final json = await GsmApi.get('repairs_list', {
        'page': '$page',
        'per_page': '50',
        if (q.isNotEmpty) 'q': q,
      });
      if (!mounted) return;
      final rows = ((json['repairs'] ?? []) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      setState(() {
        if (page == 1) {
          _items
            ..clear()
            ..addAll(rows);
        } else {
          _items.addAll(rows);
        }
        _page = page;
        _hasMore = rows.length >= 50;
        _loading = false;
        _more = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        if (page == 1) _error = e.message;
        _loading = false;
        _more = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (page == 1) _error = 'خطأ في الاتصال. تحقق من الإنترنت';
        _loading = false;
        _more = false;
      });
    }
  }

  void _next() {
    if (_loading || _more || !_hasMore) return;
    _load(_page + 1);
  }

  void _onSearch(String _) {
    _deb?.cancel();
    _deb = Timer(const Duration(milliseconds: 450), () => _load(1));
  }

  Future<void> _create() async {
    final cName = TextEditingController();
    final cPhone = TextEditingController();
    final cBrand = TextEditingController();
    final cModel = TextEditingController();
    final cImei = TextEditingController();
    final cIssue = TextEditingController();
    final cDeposit = TextEditingController();
    final cTotal = TextEditingController();
    await showAppSheet<void>(
      context,
      title: 'استلام جهاز صيانة',
      icon: Icons.build_rounded,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
                controller: cName,
                decoration: const InputDecoration(
                    labelText: 'اسم العميل *',
                    prefixIcon: Icon(Icons.person_rounded))),
            const SizedBox(height: 10),
            TextField(
                controller: cPhone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                    labelText: 'رقم الهاتف',
                    prefixIcon: Icon(Icons.phone_rounded))),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                  child: TextField(
                      controller: cBrand,
                      decoration: const InputDecoration(
                          labelText: 'الشركة',
                          prefixIcon: Icon(Icons.smartphone_rounded)))),
              const SizedBox(width: 10),
              Expanded(
                  child: TextField(
                      controller: cModel,
                      decoration:
                          const InputDecoration(labelText: 'الموديل'))),
            ]),
            const SizedBox(height: 10),
            TextField(
                controller: cImei,
                decoration: const InputDecoration(
                    labelText: 'IMEI / السيريال',
                    prefixIcon: Icon(Icons.qr_code_rounded))),
            const SizedBox(height: 10),
            TextField(
                controller: cIssue,
                maxLines: 2,
                decoration: const InputDecoration(
                    labelText: 'العطل / المشكلة',
                    prefixIcon: Icon(Icons.report_problem_rounded))),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                  child: TextField(
                      controller: cDeposit,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration:
                          const InputDecoration(labelText: 'عربون'))),
              const SizedBox(width: 10),
              Expanded(
                  child: TextField(
                      controller: cTotal,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'التكلفة التقديرية'))),
            ]),
            const SizedBox(height: 16),
            Builder(builder: (sheetCtx) {
              return FilledButton.icon(
                style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 50)),
                onPressed: () async {
                  final name = cName.text.trim();
                  if (name.isEmpty) {
                    snack(sheetCtx, 'اسم العميل مطلوب');
                    return;
                  }
                  try {
                    final res = await GsmApi.post('repair_create', {}, {
                      'customer_name': name,
                      'customer_phone': cPhone.text.trim(),
                      'device_brand': cBrand.text.trim(),
                      'device_model': cModel.text.trim(),
                      'imei': cImei.text.trim(),
                      'issue_desc': cIssue.text.trim(),
                      'deposit': numD(cDeposit.text),
                      'total': numD(cTotal.text),
                      'idempotency_key':
                          DateTime.now().millisecondsSinceEpoch.toString(),
                    });
                    if (!mounted) return;
                    Navigator.of(sheetCtx).pop();
                    final no = (res['invoice_no'] ?? '').toString();
                    snack(context,
                        no.isNotEmpty ? 'تم الاستلام — أمر رقم $no' : 'تم الاستلام');
                    _load(1);
                  } on ApiException catch (e) {
                    snack(sheetCtx, e.message);
                  }
                },
                icon: const Icon(Icons.check_rounded),
                label: const Text('استلام'),
              );
            }),
          ],
        ),
      ),
    );
    cName.dispose();
    cPhone.dispose();
    cBrand.dispose();
    cModel.dispose();
    cImei.dispose();
    cIssue.dispose();
    cDeposit.dispose();
    cTotal.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الصيانة'),
        actions: [
          ValueListenableBuilder<Perms>(
            valueListenable: PermsStore.current,
            builder: (ctx, perms, _) => perms.canAdd('repairs')
                ? IconButton(
                    icon: const Icon(Icons.add_circle_rounded),
                    tooltip: 'استلام جهاز',
                    onPressed: _create,
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
      floatingActionButton: ValueListenableBuilder<Perms>(
        valueListenable: PermsStore.current,
        builder: (ctx, perms, _) => perms.canAdd('repairs')
            ? FloatingActionButton.extended(
                onPressed: _create,
                icon: const Icon(Icons.add_rounded),
                label: const Text('استلام جهاز'),
              )
            : const SizedBox.shrink(),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: TextField(
            controller: _search,
            onChanged: _onSearch,
            decoration: const InputDecoration(
              hintText: 'بحث برقم الأمر أو العميل أو الجهاز...',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
        ),
        Expanded(
          child: _loading
              ? const LoadingView()
              : _error != null
                  ? ErrorView(_error!, onRetry: () => _load(1))
                  : RefreshIndicator(
                      onRefresh: () => _load(1),
                      child: _items.isEmpty
                          ? ListView(children: const [
                              SizedBox(height: 80),
                              EmptyView(Icons.build_rounded,
                                  'لا توجد أوامر صيانة'),
                            ])
                          : ListView.builder(
                              controller: _scroll,
                              padding: const EdgeInsets.all(12),
                              itemCount: _items.length + (_more ? 1 : 0),
                              itemBuilder: (ctx, i) {
                                if (i >= _items.length) {
                                  return const Padding(
                                    padding: EdgeInsets.all(12),
                                    child: Center(
                                        child: CircularProgressIndicator()),
                                  );
                                }
                                final o = _items[i];
                                final brand =
                                    (o['device_brand'] ?? '').toString();
                                final model =
                                    (o['device_model'] ?? '').toString();
                                final device = '$brand $model'.trim();
                                final cust =
                                    (o['customer_name'] ?? '').toString();
                                final issue =
                                    (o['issue_desc'] ?? '').toString();
                                final invNo =
                                    (o['invoice_no'] ?? '').toString();
                                final title = device.isNotEmpty
                                    ? device
                                    : (invNo.isNotEmpty
                                        ? 'أمر $invNo'
                                        : 'أمر صيانة');
                                return RowTile(
                                  icon: Icons.smartphone_rounded,
                                  title: invNo.isEmpty
                                      ? title
                                      : '$invNo — $title',
                                  subtitle: [
                                    if (cust.isNotEmpty) cust,
                                    if (issue.isNotEmpty) issue,
                                  ].join(' • '),
                                  trailing: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.end,
                                    children: [
                                      StatusChip(
                                          (o['status'] ?? '').toString()),
                                      const SizedBox(height: 4),
                                      Figure(money(numD(o['total'])),
                                          size: 14),
                                    ],
                                  ),
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => RepairDetailPage(
                                        id: numI(o['id']),
                                        onChanged: () => _load(1),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
        ),
      ]),
    );
  }
}

/// Repair detail: header + issue + money + items/logs, with status
/// advance actions (repair_update {repair_id, status}).
/// Stateless shell like InvoiceDetailPage: a tick notifier re-runs the
/// FutureBuilder after each status change.
class RepairDetailPage extends StatelessWidget {
  final int id;
  final VoidCallback? onChanged;
  RepairDetailPage({super.key, required this.id, this.onChanged});

  final ValueNotifier<int> _tick = ValueNotifier<int>(0);
  final ValueNotifier<bool> _busy = ValueNotifier<bool>(false);

  Future<void> _setStatus(BuildContext context, String status) async {
    if (_busy.value) return;
    _busy.value = true;
    try {
      await GsmApi.post('repair_update', {}, {
        'repair_id': id,
        'status': status,
      });
      if (!context.mounted) return;
      snack(context, 'تم تحديث الحالة');
      onChanged?.call();
      _tick.value++;
    } on ApiException catch (e) {
      if (context.mounted) snack(context, e.message);
    } catch (_) {
      if (context.mounted) snack(context, 'خطأ في الاتصال');
    } finally {
      _busy.value = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('تفاصيل الصيانة')),
      body: ValueListenableBuilder<int>(
        valueListenable: _tick,
        builder: (ctx, tick, _) => FutureBuilder<Map<String, dynamic>>(
          key: ValueKey(tick),
          future: GsmApi.get('repair_get', {'repair_id': '$id'}),
          builder: (ctx, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const LoadingView();
            }
            if (snap.hasError) {
              final e = snap.error;
              return ErrorView(
                e is ApiException ? e.message : 'خطأ في الاتصال',
                onRetry: () => _tick.value++,
              );
            }
            final json = snap.data!;
            final r = (json['repair'] ?? {}) as Map<String, dynamic>;
            final items = ((json['items'] ?? []) as List)
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList();
            final logs = ((json['logs'] ?? []) as List)
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList();
            return _body(ctx, r, items, logs);
          },
        ),
      ),
    );
  }

  Widget _body(BuildContext context, Map<String, dynamic> r,
      List<Map<String, dynamic>> items, List<Map<String, dynamic>> logs) {
    final status = (r['status'] ?? '').toString();
    final total = numD(r['total']);
    final deposit = numD(r['deposit']);
    final device =
        '${(r['device_brand'] ?? '').toString()} ${(r['device_model'] ?? '').toString()}'
            .trim();
    final cust = (r['customer_name'] ?? '').toString();
    final phone = (r['customer_phone'] ?? '').toString();
    final issue = (r['issue_desc'] ?? '').toString();
    final received = (r['received_at'] ?? r['created_at'] ?? '').toString();

    Widget kv(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: TextStyle(color: Demo.muted(context))),
              Flexible(
                child: Text(value,
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        );

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                IconTile(Icons.smartphone_rounded, size: 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        device.isEmpty ? 'جهاز' : device,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        [
                          if ((r['invoice_no'] ?? '').toString().isNotEmpty)
                            'أمر ${(r['invoice_no']).toString()}',
                          if (received.isNotEmpty) received,
                        ].join(' • '),
                        style: TextStyle(
                            fontSize: 12.5, color: Demo.muted(context)),
                      ),
                    ],
                  ),
                ),
                StatusChip(status),
              ]),
              const SizedBox(height: 10),
              kv('العميل', cust.isEmpty ? '—' : cust),
              if (phone.isNotEmpty) kv('الهاتف', phone),
            ],
          ),
        ),
        if (issue.isNotEmpty) ...[
          const SizedBox(height: 4),
          const SectionHead('العطل'),
          AppCard(child: Text(issue)),
        ],
        const SizedBox(height: 4),
        const SectionHead('الحساب'),
        AppCard(
          child: Column(children: [
            kv('الإجمالي', moneyFull(total)),
            kv('المقدم', moneyFull(deposit)),
            const Divider(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('المتبقي',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                Figure(money(total - deposit), size: 18),
              ],
            ),
          ]),
        ),
        if (items.isNotEmpty) ...[
          const SizedBox(height: 4),
          const SectionHead('البنود وقطع الغيار'),
          for (final it in items)
            RowTile(
              icon: Icons.settings_rounded,
              title: (it['title'] ?? '').toString(),
              subtitle: [
                if ((it['note'] ?? '').toString().isNotEmpty)
                  (it['note']).toString(),
                'كمية: ${qty(numD(it['qty']))}',
              ].join(' • '),
              trailing: Figure(
                  money(numD(it['total'] ??
                      (numD(it['unit_price']) * numD(it['qty'])))),
                  size: 14),
            ),
        ],
        const SizedBox(height: 4),
        const SectionHead('تغيير الحالة'),
        ValueListenableBuilder<bool>(
          valueListenable: _busy,
          builder: (ctx, busy, _) => Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in kRepairStatuses)
                ChoiceChip(
                  label: Text(repairStatusLabel(s)),
                  selected: status == s,
                  onSelected: (status == s || busy)
                      ? null
                      : (_) => _setStatus(context, s),
                ),
            ],
          ),
        ),
        if (logs.isNotEmpty) ...[
          const SizedBox(height: 8),
          const SectionHead('سجل المتابعة'),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final l in logs)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text(
                      [
                        repairStatusLabel(
                            (l['status'] ?? l['action'] ?? '').toString()),
                        if ((l['note'] ?? '').toString().isNotEmpty)
                          (l['note']).toString(),
                        if ((l['created_at'] ?? '').toString().isNotEmpty)
                          (l['created_at']).toString(),
                      ].where((x) => x.isNotEmpty).join(' • '),
                      style: TextStyle(
                          fontSize: 13, color: Demo.muted(context)),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
      ],
    );
  }
}
