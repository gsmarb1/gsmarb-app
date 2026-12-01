import 'dart:async';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../api.dart';
import '../session.dart';
import '../theme.dart';
import '../util.dart';
import 'app_settings.dart';
import 'invoices.dart';
import 'login.dart';
import 'repairs.dart';

// ───────────────────────── shared helpers ─────────────────────────

String _join(List<dynamic> parts) => parts
    .map((e) => (e ?? '').toString())
    .where((s) => s.isNotEmpty)
    .join(' • ');

/// Pulls a list of row maps out of an API payload: `json[key]`, else a
/// list under `data`, else `data[key]` (settlements/debtors wrap theirs).
List<Map<String, dynamic>> _extractList(
    Map<String, dynamic> json, String key) {
  List<Map<String, dynamic>> conv(dynamic v) => (v as List)
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();
  if (json[key] is List) return conv(json[key]);
  final data = json['data'];
  if (data is List) return conv(data);
  if (data is Map && data[key] is List) return conv(data[key]);
  return const [];
}

Future<bool> _confirm(BuildContext context, String msg,
    {bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('تأكيد'),
      content: Text(msg),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء')),
        FilledButton(
          style: danger
              ? FilledButton.styleFrom(backgroundColor: Demo.bad(ctx))
              : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(danger ? 'حذف' : 'نعم'),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// POST wrapper: snack on success (when [okMsg]) and on API errors.
Future<bool> _post(BuildContext context, String action,
    Map<String, String> query, Map<String, dynamic> body,
    {String? okMsg}) async {
  try {
    await GsmApi.post(action, query, body);
    if (!context.mounted) return true;
    if (okMsg != null) snack(context, okMsg);
    return true;
  } on ApiException catch (e) {
    if (context.mounted) snack(context, e.message);
    return false;
  } catch (_) {
    if (context.mounted) snack(context, 'خطأ في الاتصال');
    return false;
  }
}

class _FieldSpec {
  final String key;
  final String label;
  final String initial;
  final bool numeric;
  final bool obscure;
  const _FieldSpec(this.key, this.label,
      {this.initial = '', this.numeric = false, this.obscure = false});
}

/// Small form sheet (labelled fields + حفظ/إلغاء) returning the values.
Future<Map<String, String>?> _formSheet(
    BuildContext context, String title, List<_FieldSpec> fields) {
  final ctrls = <String, TextEditingController>{
    for (final f in fields) f.key: TextEditingController(text: f.initial),
  };
  return showAppSheet<Map<String, String>>(
    context,
    title: title,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final f in fields) ...[
            TextField(
              controller: ctrls[f.key],
              obscureText: f.obscure,
              keyboardType: f.numeric
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : TextInputType.text,
              decoration: InputDecoration(labelText: f.label),
            ),
            const SizedBox(height: 10),
          ],
          Row(children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48)),
                onPressed: () => Navigator.pop(context),
                child: const Text('إلغاء'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 48)),
                onPressed: () => Navigator.pop(context, {
                  for (final f in fields)
                    f.key: ctrls[f.key]!.text.trim(),
                }),
                child: const Text('حفظ'),
              ),
            ),
          ]),
        ],
      ),
    ),
  );
}

// ───────────────────────── ModuleList ─────────────────────────

/// Generic paged list screen driven by one API list action. Handles
/// loading / error / empty / pull-to-refresh / load-more, and renders
/// each row with the shared RowTile anatomy.
class ModuleList extends StatefulWidget {
  final String title;
  final String action;
  final String arrayKey;
  final IconData icon;
  final String Function(Map<String, dynamic>) titleOf;
  final String Function(Map<String, dynamic>) subtitleOf;
  final Widget? Function(BuildContext, Map<String, dynamic>)? trailingOf;
  final void Function(BuildContext, Map<String, dynamic>)? onTapOf;
  final Widget? Function(BuildContext, VoidCallback)? fabBuilder;
  final Map<String, String> extraParams;
  final bool embedded;
  final ValueNotifier<int>? reloadSignal;
  final String emptyText;

  const ModuleList({
    super.key,
    required this.title,
    required this.action,
    required this.arrayKey,
    required this.icon,
    required this.titleOf,
    required this.subtitleOf,
    this.trailingOf,
    this.onTapOf,
    this.fabBuilder,
    this.extraParams = const {},
    this.embedded = false,
    this.reloadSignal,
    this.emptyText = 'لا توجد عناصر',
  });

  @override
  State<ModuleList> createState() => _ModuleListState();
}

class _ModuleListState extends State<ModuleList> {
  final _scroll = ScrollController();
  final List<Map<String, dynamic>> _items = [];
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
    widget.reloadSignal?.addListener(_reload);
    _load(1);
  }

  @override
  void dispose() {
    widget.reloadSignal?.removeListener(_reload);
    _scroll.dispose();
    super.dispose();
  }

  void _reload() => _load(1);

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
      final json = await GsmApi.get(widget.action, {
        'page': '$page',
        'per_page': '50',
        ...widget.extraParams,
      });
      if (!mounted) return;
      final rows = _extractList(json, widget.arrayKey);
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

  Widget _body() {
    if (_loading) return const LoadingView();
    if (_error != null) return ErrorView(_error!, onRetry: () => _load(1));
    return RefreshIndicator(
      onRefresh: () => _load(1),
      child: _items.isEmpty
          ? ListView(children: [
              const SizedBox(height: 80),
              EmptyView(widget.icon, widget.emptyText),
            ])
          : ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(12),
              itemCount: _items.length + (_more ? 1 : 0),
              itemBuilder: (ctx, i) {
                if (i >= _items.length) {
                  return const Padding(
                    padding: EdgeInsets.all(12),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final o = _items[i];
                return RowTile(
                  icon: widget.icon,
                  title: widget.titleOf(o),
                  subtitle: widget.subtitleOf(o),
                  trailing: widget.trailingOf?.call(ctx, o),
                  onTap: widget.onTapOf == null
                      ? null
                      : () => widget.onTapOf!(ctx, o),
                );
              },
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) return _body();
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: _body(),
      floatingActionButton: widget.fabBuilder?.call(context, () => _load(1)),
    );
  }
}

// ───────────────────────── returns ─────────────────────────

class ReturnsScreen extends StatelessWidget {
  const ReturnsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('المرتجعات'),
          bottom: const TabBar(tabs: [
            Tab(text: 'مرتجعات بيع'),
            Tab(text: 'مرتجعات شراء'),
          ]),
        ),
        body: TabBarView(children: [
          ModuleList(
            embedded: true,
            title: '',
            action: 'sale_return_list',
            arrayKey: 'returns',
            icon: Icons.keyboard_return_rounded,
            emptyText: 'لا توجد مرتجعات بيع',
            titleOf: (o) =>
                '${o['return_no'] ?? ''} — ${money(numD(o['total_amount']))}',
            subtitleOf: (o) =>
                _join([o['sale_invoice_no'], o['customer_name'], o['date']]),
            onTapOf: (ctx, o) {
              final sid = numI(o['sale_invoice_id']);
              if (sid > 0) {
                Navigator.push(
                  ctx,
                  MaterialPageRoute(
                      builder: (_) =>
                          InvoiceDetailPage(isSale: true, id: sid)),
                );
              }
            },
          ),
          ModuleList(
            embedded: true,
            title: '',
            action: 'purchase_return_list',
            arrayKey: 'returns',
            icon: Icons.keyboard_return_rounded,
            emptyText: 'لا توجد مرتجعات شراء',
            titleOf: (o) =>
                '${o['return_no'] ?? ''} — ${money(numD(o['total_amount']))}',
            subtitleOf: (o) => _join(
                [o['purchase_invoice_no'], o['supplier_name'], o['date']]),
            onTapOf: (ctx, o) {
              final sid = numI(o['purchase_invoice_id']);
              if (sid > 0) {
                Navigator.push(
                  ctx,
                  MaterialPageRoute(
                      builder: (_) =>
                          InvoiceDetailPage(isSale: false, id: sid)),
                );
              }
            },
          ),
        ]),
      ),
    );
  }
}

// ───────────────────────── expenses ─────────────────────────

class ExpensesScreen extends StatelessWidget {
  const ExpensesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ModuleList(
      title: 'المصروفات',
      action: 'expense_list',
      arrayKey: 'expenses',
      icon: Icons.money_off_rounded,
      emptyText: 'لا توجد مصروفات',
      titleOf: (o) {
        final c = (o['category'] ?? '').toString();
        final d = (o['description'] ?? '').toString();
        return c.isNotEmpty ? c : (d.isNotEmpty ? d : 'مصروف');
      },
      subtitleOf: (o) => _join([o['description'], o['date']]),
      trailingOf: (ctx, o) => Figure(money(numD(o['amount'])), size: 15),
      fabBuilder: (ctx, reload) => FloatingActionButton.extended(
        icon: const Icon(Icons.add_rounded),
        label: const Text('مصروف جديد'),
        onPressed: () async {
          final vals = await _formSheet(ctx, 'مصروف جديد', [
            const _FieldSpec('amount', 'المبلغ', numeric: true),
            const _FieldSpec('category', 'الفئة'),
            const _FieldSpec('description', 'البيان'),
            _FieldSpec('date', 'التاريخ', initial: todayIso()),
          ]);
          if (vals == null || !ctx.mounted) return;
          final ok = await _post(ctx, 'expense_create', {}, {
            'amount': double.tryParse(vals['amount'] ?? '') ?? 0,
            'category': vals['category'] ?? '',
            'description': vals['description'] ?? '',
            'date': (vals['date'] ?? '').trim().isEmpty
                ? todayIso()
                : vals['date'],
            'idempotency_key': '${DateTime.now().millisecondsSinceEpoch}',
          }, okMsg: 'تم الحفظ');
          if (ok) reload();
        },
      ),
    );
  }
}

// ───────────────────────── partners ─────────────────────────

class PartnersScreen extends StatelessWidget {
  const PartnersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ModuleList(
      title: 'الشركاء',
      action: 'partners_list',
      arrayKey: 'partners',
      icon: Icons.handshake_rounded,
      emptyText: 'لا يوجد شركاء',
      titleOf: (o) => (o['name'] ?? '').toString(),
      subtitleOf: (o) => _join([
        if ((o['effective_from'] ?? '').toString().isNotEmpty)
          'سارية من ${o['effective_from']}',
      ]),
      trailingOf: (ctx, o) =>
          Figure('${qty(numD(o['share_percent']))}%', size: 15),
      onTapOf: (ctx, o) => Navigator.push(
        ctx,
        MaterialPageRoute(
          builder: (_) => _PartnerSharesPage(
            id: numI(o['id']),
            name: (o['name'] ?? '').toString(),
          ),
        ),
      ),
    );
  }
}

class _PartnerSharesPage extends StatefulWidget {
  final int id;
  final String name;
  const _PartnerSharesPage({required this.id, required this.name});
  @override
  State<_PartnerSharesPage> createState() => _PartnerSharesPageState();
}

class _PartnerSharesPageState extends State<_PartnerSharesPage> {
  List<Map<String, dynamic>>? _shares;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _shares = null;
      _error = null;
    });
    try {
      final json = await GsmApi.get(
          'get_partner_shares', {'partner_id': '${widget.id}'});
      if (!mounted) return;
      setState(() {
        _shares = ((json['shares'] ?? []) as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'خطأ في الاتصال. تحقق من الإنترنت');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: _shares == null && _error == null
          ? const LoadingView()
          : _error != null
              ? ErrorView(_error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: _shares!.isEmpty
                      ? ListView(children: const [
                          SizedBox(height: 80),
                          EmptyView(
                              Icons.pie_chart_rounded, 'لا توجد حصص مسجلة'),
                        ])
                      : ListView(
                          padding: const EdgeInsets.all(12),
                          children: [
                            const SectionHead('حصص الشريك'),
                            for (final s in _shares!)
                              RowTile(
                                icon: Icons.pie_chart_rounded,
                                title:
                                    'حصة ${qty(numD(s['share_percent']))}%',
                                subtitle: _join([
                                  if ((s['effective_from'] ?? '')
                                      .toString()
                                      .isNotEmpty)
                                    'سارية من ${s['effective_from']}',
                                ]),
                              ),
                          ],
                        ),
                ),
    );
  }
}

// ───────────────────────── settlements / debtors / catalog / audit ─────────────────────────

class SettlementsScreen extends StatelessWidget {
  const SettlementsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ModuleList(
      title: 'التسويات الشهرية',
      action: 'settlement_list',
      arrayKey: 'months',
      icon: Icons.account_balance_wallet_rounded,
      emptyText: 'لا توجد تسويات',
      titleOf: (o) => '${o['year']}-${o['month']}',
      subtitleOf: (o) => _join([
        'الصافي: ${money(numD(o['total_net']))}',
        'مسواة: ${o['settled_count'] ?? 0}/${o['total_count'] ?? 0}',
      ]),
      trailingOf: (ctx, o) => Figure(money(numD(o['total_net'])), size: 15),
    );
  }
}

class DebtorsScreen extends StatelessWidget {
  const DebtorsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ModuleList(
      title: 'المدينون',
      action: 'debtor_creditor_list',
      arrayKey: 'people',
      icon: Icons.people_rounded,
      extraParams: const {'per_page': '100'},
      emptyText: 'لا توجد مديونية — كل الحسابات مسددة',
      titleOf: (o) => (o['name'] ?? '').toString(),
      subtitleOf: (o) => _join([
        (o['type'] ?? '').toString() == 'supplier' ? 'مورد' : 'عميل',
        '${o['count'] ?? 0} فواتير',
      ]),
      trailingOf: (ctx, o) => Figure(money(numD(o['total_due'])),
          size: 15, color: Demo.bad(ctx)),
    );
  }
}

class CatalogScreen extends StatelessWidget {
  const CatalogScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ModuleList(
      title: 'الكتالوج',
      action: 'catalog_list',
      arrayKey: 'catalog',
      icon: Icons.build_rounded,
      emptyText: 'الكتالوج فارغ',
      titleOf: (o) {
        final t =
            '${o['brand'] ?? ''} ${o['part_name'] ?? ''} ${o['model'] ?? ''}'
                .trim();
        return t.isEmpty ? 'بند' : t;
      },
      subtitleOf: (o) => _join([o['category']]),
      trailingOf: (ctx, o) => Figure(money(numD(o['price'])), size: 15),
    );
  }
}

class AuditScreen extends StatelessWidget {
  const AuditScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ModuleList(
      title: 'سجل التدقيق',
      action: 'audit_log_list',
      arrayKey: 'logs',
      icon: Icons.history_rounded,
      emptyText: 'السجل فارغ',
      titleOf: (o) => (o['action'] ?? '').toString(),
      subtitleOf: (o) => _join([
        '${o['entity_type'] ?? ''} #${o['entity_id'] ?? ''}',
        o['created_at'],
      ]),
    );
  }
}

// ───────────────────────── trash ─────────────────────────

class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key});
  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  // [entity, label, title column] — same entities the server exposes.
  static const _entities = [
    ['inventory', 'مخزون', 'product_name'],
    ['suppliers', 'موردون', 'name'],
    ['customers', 'عملاء', 'name'],
    ['purchase_invoices', 'فواتير مشتريات', 'invoice_no'],
    ['sale_invoices', 'فواتير مبيعات', 'invoice_no'],
    ['repairs', 'صيانات', 'invoice_no'],
    ['expenses', 'مصروفات', 'description'],
    ['advances', 'سلف', 'id'],
    ['catalog', 'كتالوج', 'part_name'],
    ['partners', 'شركاء', 'name'],
  ];
  String _entity = 'sale_invoices';
  final _signal = ValueNotifier<int>(0);

  String get _titleCol =>
      _entities.firstWhere((e) => e[0] == _entity)[2];

  Future<void> _actions(BuildContext ctx, Map<String, dynamic> o) async {
    final id = numI(o['id']);
    await showAppSheet(
      ctx,
      title: '${o[_titleCol] ?? '#$id'}',
      icon: Icons.delete_outline_rounded,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48)),
              icon: const Icon(Icons.restore_rounded),
              label: const Text('استعادة'),
              onPressed: () async {
                Navigator.pop(ctx);
                try {
                  await GsmApi.get('trash_restore',
                      {'entity': _entity, 'id': '$id'});
                  if (!mounted) return;
                  snack(context, 'تمت الاستعادة');
                  _signal.value++;
                } on ApiException catch (e) {
                  if (mounted) snack(context, e.message);
                } catch (_) {
                  if (mounted) snack(context, 'خطأ في الاتصال');
                }
              },
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  foregroundColor: Demo.bad(ctx)),
              icon: const Icon(Icons.delete_forever_rounded),
              label: const Text('حذف نهائي'),
              onPressed: () async {
                Navigator.pop(ctx);
                final yes = await _confirm(
                    context, 'حذف نهائي؟ لا يمكن التراجع!',
                    danger: true);
                if (!yes || !mounted) return;
                final ok = await _post(
                  context,
                  'trash_delete',
                  {'entity': _entity, 'id': '$id'},
                  {'entity': _entity, 'id': id, 'confirm': 'PERMANENT_DELETE'},
                  okMsg: 'تم الحذف النهائي',
                );
                if (ok) _signal.value++;
              },
            ),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('سلة المحذوفات')),
      body: Column(children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
          child: Row(children: [
            for (final e in _entities)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: ChoiceChip(
                  label: Text(e[1]),
                  selected: _entity == e[0],
                  onSelected: (_) => setState(() => _entity = e[0]),
                ),
              ),
          ]),
        ),
        Expanded(
          child: ModuleList(
            key: ValueKey(_entity),
            embedded: true,
            title: '',
            action: 'trashed_list',
            arrayKey: 'items',
            icon: Icons.delete_outline_rounded,
            extraParams: {'entity': _entity},
            reloadSignal: _signal,
            emptyText: 'السلة فارغة',
            titleOf: (o) => '${o[_titleCol] ?? '#${o['id']}'}',
            subtitleOf: (o) => 'حُذف: ${o['deleted_at'] ?? ''}',
            onTapOf: _actions,
          ),
        ),
      ]),
    );
  }
}

// ───────────────────────── sessions ─────────────────────────

class SessionsScreen extends StatelessWidget {
  SessionsScreen({super.key});

  final ValueNotifier<int> _signal = ValueNotifier<int>(0);

  @override
  Widget build(BuildContext context) {
    return ModuleList(
      title: 'الجلسات النشطة',
      action: 'session_list',
      arrayKey: 'sessions',
      icon: Icons.devices_rounded,
      reloadSignal: _signal,
      emptyText: 'لا توجد جلسات نشطة',
      titleOf: (o) =>
          '${(o['device'] ?? 'جهاز').toString()}${(o['is_current'] == true || o['is_current'] == 1 || o['is_current'] == '1') ? ' • الحالية' : ''}',
      subtitleOf: (o) => _join([o['ip'], o['last_activity']]),
      trailingOf: (ctx, o) {
        if (o['is_current'] == true ||
            o['is_current'] == 1 ||
            o['is_current'] == '1') return null;
        return IconButton(
          icon: Icon(Icons.logout_rounded, color: Demo.bad(ctx)),
          tooltip: 'طرد الجلسة',
          onPressed: () async {
            final sid = (o['session_id'] ?? '').toString();
            if (sid.isEmpty) return;
            final yes = await _confirm(
                ctx, 'طرد هذه الجلسة؟ سيُسجَّل خروجها فورًا.');
            if (!yes) return;
            final ok = await _post(ctx, 'session_kick', {},
                {'session_id': sid},
                okMsg: 'تم طرد الجلسة');
            if (ok) _signal.value++;
          },
        );
      },
    );
  }
}

// ───────────────────────── users ─────────────────────────

class UsersScreen extends StatelessWidget {
  const UsersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ModuleList(
      title: 'المستخدمون',
      action: 'list_users',
      arrayKey: 'users',
      icon: Icons.manage_accounts_rounded,
      emptyText: 'لا يوجد مستخدمون',
      titleOf: (o) => (o['username'] ?? '').toString(),
      subtitleOf: (o) => _join([o['email'], o['role']]),
      trailingOf: (ctx, o) => const Icon(Icons.chevron_left_rounded),
      onTapOf: (ctx, o) => Navigator.push(
        ctx,
        MaterialPageRoute(
          builder: (_) => _UserPermsPage(
            userId: numI(o['id']),
            username: (o['username'] ?? '').toString(),
            role: (o['role'] ?? '').toString(),
          ),
        ),
      ),
    );
  }
}

class _UserPermsPage extends StatefulWidget {
  final int userId;
  final String username;
  final String role;
  const _UserPermsPage(
      {required this.userId, required this.username, required this.role});
  @override
  State<_UserPermsPage> createState() => _UserPermsPageState();
}

class _UserPermsPageState extends State<_UserPermsPage> {
  Set<String>? _perms;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _perms = null;
      _error = null;
    });
    try {
      final json = await GsmApi.get(
          'get_user_permissions', {'user_id': '${widget.userId}'});
      if (!mounted) return;
      final raw = json['permissions'];
      final set = <String>{};
      if (raw is List) {
        for (final e in raw) {
          set.add(e.toString());
        }
      } else if (raw is Map) {
        raw.forEach((k, v) {
          if (v == true || v == 1 || v == '1') set.add(k.toString());
        });
      }
      setState(() => _perms = set);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'خطأ في الاتصال. تحقق من الإنترنت');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('صلاحيات ${widget.username}')),
      body: _perms == null && _error == null
          ? const LoadingView()
          : _error != null
              ? ErrorView(_error!, onRetry: _load)
              : ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    AppCard(
                      child: Row(children: [
                        IconTile(
                          widget.role == 'admin'
                              ? Icons.admin_panel_settings_rounded
                              : Icons.person_rounded,
                          size: 48,
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(widget.username,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium),
                            Text(
                              widget.role == 'admin'
                                  ? 'مسؤول — كل الصلاحيات'
                                  : 'الدور: ${widget.role}',
                              style: TextStyle(
                                  fontSize: 12.5,
                                  color: Demo.muted(context)),
                            ),
                          ],
                        ),
                      ]),
                    ),
                    const SectionHead('الصلاحيات الممنوحة'),
                    if (_perms!.isEmpty)
                      const EmptyView(
                          Icons.shield_rounded, 'لا توجد صلاحيات مسجلة')
                    else
                      AppCard(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final p in _perms!)
                              Chip(
                                avatar: Icon(Icons.check_rounded,
                                    size: 16,
                                    color: Demo.ok(context)),
                                label: Text(p),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
    );
  }
}

// ───────────────────────── backups ─────────────────────────

class BackupsScreen extends StatelessWidget {
  const BackupsScreen({super.key});

  Future<void> _download(BuildContext ctx, String filename) async {
    if (filename.isEmpty) return;
    snack(ctx, 'جارٍ التحميل...');
    try {
      final f = await GsmApi.download(
          'backup_download', {'file': filename}, filename);
      final r = await OpenFilex.open(f.path);
      if (ctx.mounted) snack(ctx, 'فتح: ${r.message}');
    } on ApiException catch (e) {
      if (ctx.mounted) snack(ctx, e.message);
    } catch (_) {
      if (ctx.mounted) snack(ctx, 'خطأ في الاتصال');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ModuleList(
      title: 'النسخ الاحتياطية',
      action: 'backup_list',
      arrayKey: 'backups',
      icon: Icons.backup_rounded,
      emptyText: 'لا توجد نسخ احتياطية',
      titleOf: (o) => (o['filename'] ?? '').toString(),
      subtitleOf: (o) => _join([
        '${(numI(o['size']) / 1048576).toStringAsFixed(1)} MB',
        o['created_at'],
      ]),
      trailingOf: (ctx, o) => IconButton(
        icon: const Icon(Icons.download_rounded),
        tooltip: 'تحميل',
        onPressed: () => _download(ctx, (o['filename'] ?? '').toString()),
      ),
      fabBuilder: (ctx, reload) => FloatingActionButton.extended(
        icon: const Icon(Icons.add_rounded),
        label: const Text('نسخة جديدة'),
        onPressed: () async {
          final yes = await _confirm(ctx, 'إنشاء نسخة احتياطية الآن؟');
          if (!yes) return;
          final ok = await _post(ctx, 'backup_create', {}, {},
              okMsg: 'تم إنشاء النسخة');
          if (ok) reload();
        },
      ),
    );
  }
}

// ───────────────────────── notifications ─────────────────────────

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  Map<String, dynamic>? _data;
  String? _error;

  // [title, key, icon, item title key, doc type]
  static const _secs = [
    ['صيانة جاهزة', 'done_repairs', Icons.check_circle_rounded, 'invoice_no', 'repair'],
    ['مخزون منخفض', 'low_stock', Icons.warning_amber_rounded, 'product_name', ''],
    ['فواتير متأخرة', 'overdue_invoices', Icons.schedule_rounded, 'invoice_no', 'sale'],
    ['فواتير مستحقة', 'due_invoices', Icons.receipt_rounded, 'invoice_no', 'sale'],
    ['صيانة متعثرة', 'stuck_repairs', Icons.build_rounded, 'invoice_no', 'repair'],
    ['سلفيات مفتوحة', 'open_advances', Icons.handshake_rounded, 'note', ''],
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _data = null;
      _error = null;
    });
    try {
      final json = await GsmApi.get('notifications', {});
      if (!mounted) return;
      setState(() => _data = (json['data'] is Map)
          ? Map<String, dynamic>.from(json['data'] as Map)
          : json);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'خطأ في الاتصال. تحقق من الإنترنت');
    }
  }

  List<Map<String, dynamic>> _rows(String key) {
    final v = _data![key];
    if (v is! List) return const [];
    return v
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  String _itemSub(Map<String, dynamic> r) {
    final amt = r['due_amount'] ?? r['total'];
    return _join([
      r['phone'],
      r['status'],
      if (amt != null)
        money(numD(amt))
      else if (r['quantity'] != null)
        'الكمية: ${qty(numD(r['quantity']))}',
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإشعارات')),
      body: _data == null && _error == null
          ? const LoadingView()
          : _error != null
              ? ErrorView(_error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      if (_data!['total_notifications'] != null)
                        AppCard(
                          child: Row(children: [
                            IconTile(Icons.notifications_rounded),
                            const SizedBox(width: 12),
                            const Text('إجمالي التنبيهات',
                                style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15)),
                            const Spacer(),
                            Figure('${_data!['total_notifications']}',
                                size: 20),
                          ]),
                        ),
                      for (final s in _secs)
                        if (_rows(s[1] as String).isNotEmpty) ...[
                          SectionHead(
                              '${s[0]} (${_rows(s[1] as String).length})'),
                          for (final r in _rows(s[1] as String))
                            RowTile(
                              icon: s[2] as IconData,
                              title:
                                  (r[s[3]] ?? r['name'] ?? '#${r['id']}')
                                      .toString(),
                              subtitle: _itemSub(r),
                              onTap: (s[4] as String).isEmpty
                                  ? null
                                  : () => Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => s[4] == 'sale'
                                              ? InvoiceDetailPage(
                                                  isSale: true,
                                                  id: numI(r['id']))
                                              : RepairDetailPage(
                                                  id: numI(r['id'])),
                                        ),
                                      ),
                            ),
                        ],
                      if (_secs.every((s) => _rows(s[1] as String).isEmpty))
                        const Padding(
                          padding: EdgeInsets.only(top: 60),
                          child: EmptyView(Icons.notifications_off_rounded,
                              'لا توجد تنبيهات'),
                        ),
                    ],
                  ),
                ),
    );
  }
}

// ───────────────────────── reports ─────────────────────────

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  Map<String, dynamic>? _pl;
  Map<String, dynamic>? _ds;
  List<Map<String, dynamic>> _months = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _pl = null;
      _error = null;
    });
    final now = DateTime.now();
    final from =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-01';
    final to = todayIso();
    try {
      final p = await GsmApi.get(
          'report_profit_loss', {'from': from, 'to': to});
      Map<String, dynamic>? ds;
      try {
        final r = await GsmApi.get(
            'report_daily_sales', {'from': from, 'to': to});
        ds = (r['data'] ?? {}) as Map<String, dynamic>;
      } catch (_) {}
      var months = <Map<String, dynamic>>[];
      try {
        final c = await GsmApi.get('charts_data', {'days': '60'});
        final mp = c['monthly_profit'];
        if (mp is List) {
          months = mp
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
        }
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _pl = (p['data'] is Map)
            ? Map<String, dynamic>.from(p['data'] as Map)
            : Map<String, dynamic>.from(p);
        _ds = ds;
        _months = months;
        _error = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'خطأ في الاتصال. تحقق من الإنترنت');
    }
  }

  double _sub(Map<String, dynamic> m, String k, String sub) {
    final inner = m[k];
    if (inner is Map) return numD(inner[sub]);
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('التقارير')),
      body: _pl == null && _error == null
          ? const LoadingView()
          : _error != null
              ? ErrorView(_error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      const SectionHead('أرباح وخسائر الشهر'),
                      AppCard(
                        child: Column(children: [
                          _kv(
                              'إيراد المبيعات',
                              money(_pl!['revenue'] is Map
                                  ? _sub(_pl!, 'revenue', 'sales')
                                  : numD(_pl!['revenue'] ??
                                      _pl!['sales']))),
                          _kv('مجمل الربح',
                              money(numD(_pl!['gross_profit']))),
                          _kv(
                              'المصروفات',
                              money(_pl!['expenses'] is Map
                                  ? _sub(_pl!, 'expenses', 'total')
                                  : numD(_pl!['expenses']))),
                          const Divider(height: 16),
                          Row(
                            mainAxisAlignment:
                                MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('صافي الربح',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15)),
                              Figure(money(numD(_pl!['net_profit'])),
                                  size: 19),
                            ],
                          ),
                        ]),
                      ),
                      if (_ds != null) ...[
                        const SectionHead('المبيعات اليومية (الشهر)'),
                        AppCard(
                          child: Column(children: [
                            _kv('إجمالي الفواتير',
                                '${numI(_ds!['total_invoices'])}'),
                            _kv('إجمالي المبيعات',
                                money(numD(_ds!['total_sales']))),
                          ]),
                        ),
                        for (final day in (((_ds!['days'] ?? []) as List)
                                .map((e) =>
                                    Map<String, dynamic>.from(e as Map)))
                            .take(10))
                          RowTile(
                            icon: Icons.today_rounded,
                            title: (day['date'] ?? '').toString(),
                            subtitle: _join([
                              'فواتير: ${numI(day['invoice_count'])}',
                              'مدفوع: ${money(numD(day['paid']))}',
                              'آجل: ${money(numD(day['due']))}',
                            ]),
                            trailing: Figure(money(numD(day['total'])),
                                size: 15),
                          ),
                      ],
                      if (_months.isNotEmpty) ...[
                        const SectionHead('الربح الشهري'),
                        for (final m in _months)
                          RowTile(
                            icon: Icons.calendar_month_rounded,
                            title: (m['month'] ??
                                    m['label'] ??
                                    m['date'] ??
                                    '')
                                .toString(),
                            trailing: Figure(
                                money(numD(m['profit'] ??
                                    m['net_profit'] ??
                                    m['total'])),
                                size: 15),
                          ),
                      ],
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
    );
  }

  Widget _kv(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label),
            Text(value,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      );
}

// ───────────────────────── daily close ─────────────────────────

class DailyCloseScreen extends StatefulWidget {
  const DailyCloseScreen({super.key});
  @override
  State<DailyCloseScreen> createState() => _DailyCloseScreenState();
}

class _DailyCloseScreenState extends State<DailyCloseScreen> {
  Map<String, dynamic>? _preview;
  String? _error;
  final _signal = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _preview = null;
      _error = null;
    });
    try {
      final json = await GsmApi.get('daily_close_preview', {});
      if (!mounted) return;
      final d = json['data'];
      setState(() {
        _preview = d is Map
            ? Map<String, dynamic>.from(d)
            : Map<String, dynamic>.from(json);
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'خطأ في الاتصال. تحقق من الإنترنت');
    }
  }

  double _amount(String mapKey, String scalarKey) {
    final p = _preview!;
    final inner = p[mapKey];
    if (inner is Map) return numD(inner['total']);
    return numD(p[scalarKey] ?? p[mapKey]);
  }

  Future<void> _close() async {
    final yes =
        await _confirm(context, 'إغلاق يوم ${todayIso()} نهائيًا؟');
    if (!yes || !mounted) return;
    final ok = await _post(
        context, 'daily_close', {'date': todayIso()}, {},
        okMsg: 'تم إغلاق اليوم');
    if (ok) {
      _signal.value++;
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإغلاق اليومي')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: _preview == null && _error == null
              ? const SizedBox(
                  height: 120, child: LoadingView())
              : _error != null
                  ? ErrorView(_error!, onRetry: _load)
                  : AppCard(
                      child: Column(children: [
                        _kv('مبيعات اليوم',
                            moneyFull(_amount('sales', 'sales_total'))),
                        if (_preview!.containsKey('purchases'))
                          _kv(
                              'مشتريات اليوم',
                              moneyFull(
                                  _amount('purchases', 'purchases_total'))),
                        _kv('مصروفات اليوم',
                            moneyFull(_amount('expenses', 'expenses_total'))),
                        const Divider(height: 16),
                        Row(
                          mainAxisAlignment:
                              MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('صافي الكاش',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15)),
                            Figure(
                                money(numD(_preview!['net_cash'])),
                                size: 19),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 48)),
                            onPressed: _close,
                            icon: const Icon(Icons.lock_clock_rounded),
                            label: const Text('إغلاق اليوم'),
                          ),
                        ),
                      ]),
                    ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: SectionHead('سجل الختام اليومي'),
        ),
        Expanded(
          child: ModuleList(
            embedded: true,
            title: '',
            action: 'daily_close_list',
            arrayKey: 'data',
            icon: Icons.calendar_month_rounded,
            reloadSignal: _signal,
            emptyText: 'لا توجد إغلاقات سابقة',
            titleOf: (o) => (o['close_date'] ?? '').toString(),
            subtitleOf: (o) => _join([
              'صافي الكاش: ${money(numD(o['net_cash']))}',
              'فواتير: ${numI(o['sales_count'])}',
              if (numD(o['drift']).abs() > 0.005)
                'انحراف ${money(numD(o['drift']))}',
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _kv(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label),
            Text(value,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      );
}

// ───────────────────────── global search ─────────────────────────

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctl = TextEditingController();
  Timer? _deb;
  List<Map<String, dynamic>> _results = [];
  bool _loading = false;
  String? _error;

  static const _meta = {
    'inventory': ['المخزون', Icons.inventory_2_rounded],
    'customer': ['عميل', Icons.person_rounded],
    'supplier': ['مورد', Icons.factory_rounded],
    'sale': ['فاتورة بيع', Icons.receipt_rounded],
    'purchase': ['فاتورة شراء', Icons.shopping_cart_rounded],
    'repair': ['صيانة', Icons.build_rounded],
    'expense': ['مصروف', Icons.money_off_rounded],
  };

  @override
  void dispose() {
    _deb?.cancel();
    _ctl.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _deb?.cancel();
    if (q.trim().length < 2) {
      setState(() {
        _results = [];
        _loading = false;
        _error = null;
      });
      return;
    }
    _deb = Timer(
        const Duration(milliseconds: 500), () => _search(q.trim()));
  }

  Future<void> _search(String q) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final json = await GsmApi.get('global_search', {'q': q});
      if (!mounted) return;
      setState(() {
        _results = ((json['data'] ?? []) as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'خطأ في الاتصال. تحقق من الإنترنت';
        _loading = false;
      });
    }
  }

  void _open(Map<String, dynamic> r) {
    final type = (r['type'] ?? '').toString();
    final id = numI(r['id']);
    if (id <= 0) return;
    if (type == 'sale' || type == 'purchase') {
      Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) =>
                InvoiceDetailPage(isSale: type == 'sale', id: id)),
      );
    } else if (type == 'repair') {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => RepairDetailPage(id: id)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('البحث الشامل')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: _ctl,
            onChanged: _onChanged,
            decoration: InputDecoration(
              hintText: 'ابحث (حرفان على الأقل)...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                          width: 16,
                          height: 16,
                          child:
                              CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : null,
            ),
          ),
        ),
        Expanded(
          child: _error != null
              ? ErrorView(_error!, onRetry: () => _onChanged(_ctl.text))
              : _results.isEmpty
                  ? const EmptyView(Icons.search_rounded,
                      'ابحث في المخزون والعملاء والفواتير والصيانة والمصروفات')
                  : ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: [
                        for (final entry in _meta.entries)
                          if (_results.any((r) =>
                              (r['type'] ?? '').toString() ==
                              entry.key)) ...[
                            SectionHead(entry.value[0] as String),
                            for (final r in _results.where((r) =>
                                (r['type'] ?? '').toString() == entry.key))
                              RowTile(
                                icon: entry.value[1] as IconData,
                                title: (r['title'] ?? '').toString(),
                                subtitle: _join(
                                    [entry.value[0], r['subtitle']]),
                                onTap: (entry.key == 'sale' ||
                                        entry.key == 'purchase' ||
                                        entry.key == 'repair')
                                    ? () => _open(r)
                                    : null,
                              ),
                          ],
                      ],
                    ),
        ),
      ]),
    );
  }
}

// ───────────────────────── gift draw ─────────────────────────

class GiftScreen extends StatefulWidget {
  const GiftScreen({super.key});
  @override
  State<GiftScreen> createState() => _GiftScreenState();
}

class _GiftScreenState extends State<GiftScreen> {
  final _min = TextEditingController(text: '100');
  Map<String, dynamic>? _winner;
  bool _busy = false;
  bool _searched = false;

  @override
  void dispose() {
    _min.dispose();
    super.dispose();
  }

  Future<void> _draw() async {
    setState(() {
      _busy = true;
      _winner = null;
    });
    try {
      final json = await GsmApi.get(
          'gift_pick_random', {'min': _min.text.trim()});
      if (!mounted) return;
      final w = ((json['data'] ?? {}) as Map)['repair'];
      setState(() {
        _winner = w is Map ? Map<String, dynamic>.from(w) : null;
        _busy = false;
        _searched = true;
      });
      if (_winner == null || _winner!.isEmpty) {
        snack(context, 'لا توجد فواتير مطابقة للسحب');
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      snack(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      snack(context, 'خطأ في الاتصال');
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = _winner;
    return Scaffold(
      appBar: AppBar(title: const Text('سحب الهدايا')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          AppCard(
            child: Column(children: [
              TextField(
                controller: _min,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'أقل مبلغ للفاتورة (جنيه)'),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50)),
                  onPressed: _busy ? null : _draw,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.card_giftcard_rounded),
                  label: const Text('ابدأ السحب'),
                ),
              ),
            ]),
          ),
          if (_searched && w != null && w.isNotEmpty) ...[
            const SizedBox(height: 8),
            const SectionHead('الفائز'),
            AppCard(
              fill: Demo.raised(context),
              child: Column(children: [
                IconTile(Icons.emoji_events_rounded,
                    size: 56, color: Demo.warn(context)),
                const SizedBox(height: 10),
                Text(
                  (w['customer_name'] ?? '').toString(),
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  _join([
                    w['invoice_no'],
                    '${(w['device_brand'] ?? '').toString()} ${(w['device_model'] ?? '').toString()}'
                        .trim(),
                  ]),
                  style: TextStyle(color: Demo.muted(context)),
                  textAlign: TextAlign.center,
                ),
                if (numI(w['id']) > 0) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) =>
                              RepairDetailPage(id: numI(w['id']))),
                    ),
                    icon: const Icon(Icons.build_rounded),
                    label: const Text('عرض الإصلاح'),
                  ),
                ],
              ]),
            ),
          ],
        ],
      ),
    );
  }
}

// ───────────────────────── WhatsApp center ─────────────────────────

class WaCenterScreen extends StatefulWidget {
  const WaCenterScreen({super.key});
  @override
  State<WaCenterScreen> createState() => _WaCenterScreenState();
}

class _WaCenterScreenState extends State<WaCenterScreen> {
  Map<String, dynamic>? _st;
  String? _error;
  final _testPhone = TextEditingController();
  final _pairPhone = TextEditingController();

  static String _waLabel(String s) => switch (s) {
        'connected' || 'open' || 'ready' => 'متصل',
        'qr_ready' || 'qr' => 'بانتظار مسح رمز QR',
        'connecting' || 'loading' => 'جارٍ الاتصال...',
        'disconnected' => 'غير متصل',
        _ => s.isEmpty ? 'غير معروف' : s,
      };

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _testPhone.dispose();
    _pairPhone.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _st = null;
      _error = null;
    });
    try {
      final json = await GsmApi.get('wa_status', {});
      if (!mounted) return;
      final d = (json['data'] is Map) ? json['data'] as Map : json;
      final session = (d['session'] is Map) ? d['session'] as Map : d;
      setState(() => _st = Map<String, dynamic>.from(session));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'خطأ في الاتصال. تحقق من الإنترنت');
    }
  }

  Future<void> _act(String action, String okMsg) async {
    final ok = await _post(context, action, {}, {}, okMsg: okMsg);
    if (ok && mounted) _load();
  }

  Future<void> _pairing() async {
    final phone = _pairPhone.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (phone.isEmpty) {
      snack(context, 'أدخل رقم الهاتف أولًا');
      return;
    }
    try {
      final json =
          await GsmApi.post('wa_pairing_code', {}, {'phone': phone});
      if (!mounted) return;
      final d = (json['data'] is Map) ? json['data'] as Map : json;
      final code = (d['pairing_code'] ?? d['code'] ?? '').toString();
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('كود الاقتران'),
          content: SelectableText(
            code.isEmpty ? '—' : code,
            textAlign: TextAlign.center,
            style:
                const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إغلاق')),
          ],
        ),
      );
    } on ApiException catch (e) {
      if (mounted) snack(context, e.message);
    } catch (_) {
      if (mounted) snack(context, 'خطأ في الاتصال');
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = PermsStore.current.value;
    if (!perms.isAdmin && perms.known) {
      return Scaffold(
        appBar: AppBar(title: const Text('مركز واتساب')),
        body: const EmptyView(
            Icons.lock_rounded, 'مركز واتساب للمسؤولين فقط'),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('مركز واتساب')),
      body: _st == null && _error == null
          ? const LoadingView()
          : _error != null
              ? ErrorView(_error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      AppCard(
                        child: Column(children: [
                          _kv('الحالة',
                              _waLabel((_st!['status'] ?? '').toString())),
                          if ((_st!['phone'] ?? '').toString().isNotEmpty)
                            _kv('الرقم', '${_st!['phone']}'),
                          if ((_st!['pushName'] ?? '')
                              .toString()
                              .isNotEmpty)
                            _kv('الاسم', '${_st!['pushName']}'),
                        ]),
                      ),
                      const SectionHead('رسالة تجريبية'),
                      AppCard(
                        child: Row(children: [
                          Expanded(
                            child: TextField(
                              controller: _testPhone,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(
                                  labelText: 'رقم الهاتف'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          FilledButton(
                            onPressed: () {
                              final p = _testPhone.text.trim();
                              if (p.isEmpty) {
                                snack(context, 'أدخل رقم الهاتف أولًا');
                                return;
                              }
                              _post(context, 'test_whatsapp', {},
                                  {'test_phone': p},
                                  okMsg: 'تم إرسال الرسالة التجريبية');
                            },
                            child: const Text('إرسال'),
                          ),
                        ]),
                      ),
                      const SectionHead('اقتران برقم الهاتف'),
                      AppCard(
                        child: Row(children: [
                          Expanded(
                            child: TextField(
                              controller: _pairPhone,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(
                                  labelText: 'رقم الهاتف (أرقام فقط)'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          FilledButton(
                            onPressed: _pairing,
                            child: const Text('الكود'),
                          ),
                        ]),
                      ),
                      const SectionHead('الجلسة'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _actBtn(Icons.play_arrow_rounded, 'بدء الاتصال',
                              () => _act('wa_connect', 'تم بدء الاتصال')),
                          _actBtn(Icons.link_off_rounded, 'قطع الاتصال',
                              () => _act('wa_disconnect', 'تم قطع الاتصال')),
                          _actBtn(Icons.stop_rounded, 'إيقاف',
                              () => _act('wa_stop', 'تم الإيقاف')),
                          _actBtn(Icons.power_settings_new_rounded,
                              'إنهاء قسري',
                              () => _act('wa_force_kill', 'تم الإنهاء القسري')),
                          _actBtn(Icons.logout_rounded, 'تسجيل الخروج',
                              () => _act('wa_logout', 'تم تسجيل الخروج')),
                        ],
                      ),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
    );
  }

  Widget _actBtn(IconData icon, String label, VoidCallback onTap) =>
      OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 18),
        label: Text(label),
      );

  Widget _kv(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: TextStyle(color: Demo.muted(context))),
            Text(value,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      );
}

// ───────────────────────── shop settings ─────────────────────────

class ShopSettingsScreen extends StatefulWidget {
  const ShopSettingsScreen({super.key});
  @override
  State<ShopSettingsScreen> createState() => _ShopSettingsScreenState();
}

class _ShopSettingsScreenState extends State<ShopSettingsScreen> {
  // [key, label, obscure]
  static const _fields = [
    ['app_name', 'اسم المتجر', false],
    ['shop_phone', 'هاتف المتجر', false],
    ['working_hours', 'مواعيد العمل', false],
    ['wa_openwa_url', 'رابط بوابة واتساب', false],
    ['wa_openwa_session_id', 'معرّف جلسة واتساب', false],
    ['wa_openwa_api_key', 'مفتاح واتساب API', true],
  ];
  final Map<String, TextEditingController> _ctrs = {};
  final Map<String, String> _initial = {};
  bool _loadedOk = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final f in _fields) {
      _ctrs[f[0] as String] = TextEditingController();
    }
    _load();
  }

  @override
  void dispose() {
    for (final c in _ctrs.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final json = await GsmApi.get('settings_get', {});
      if (!mounted) return;
      final d = (json['data'] is Map) ? json['data'] as Map : json;
      final rawSettings = d['settings'] ?? json['settings'];
      final settings = (rawSettings is Map) ? rawSettings : const {};
      for (final f in _fields) {
        final k = f[0] as String;
        _ctrs[k]!.text = (settings[k] ?? '').toString();
        _initial[k] = _ctrs[k]!.text;
      }
      _loadedOk = settings.isNotEmpty;
      setState(() => _loading = false);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'خطأ في الاتصال. تحقق من الإنترنت';
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    if (!_loadedOk) {
      snack(context, 'لم يتم تحميل الإعدادات — أعد فتح الصفحة');
      return;
    }
    // Send only what actually changed: posting the full form would let
    // blank or stale fields overwrite good settings (incl. WhatsApp).
    final body = <String, dynamic>{
      for (final f in _fields)
        if (_ctrs[f[0] as String]!.text.trim() !=
            (_initial[f[0] as String] ?? ''))
          (f[0] as String): _ctrs[f[0] as String]!.text.trim(),
    };
    if (body.isEmpty) {
      snack(context, 'لا توجد تغييرات');
      return;
    }
    // A masked secret ('********' from settings_get) means "keep the
    // stored value" — never send the mask back as a new secret.
    if (body['wa_openwa_api_key'] == '********') {
      body.remove('wa_openwa_api_key');
    }
    final ok = await _post(context, 'save_settings', {}, body,
        okMsg: 'تم الحفظ');
    if (ok && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إعدادات المتجر')),
      body: _loading
          ? const LoadingView()
          : _error != null
              ? ErrorView(_error!, onRetry: _load)
              : ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    AppCard(
                      child: Column(children: [
                        for (final f in _fields) ...[
                          TextField(
                            controller: _ctrs[f[0] as String],
                            obscureText: f[2] as bool,
                            decoration:
                                InputDecoration(labelText: f[1] as String),
                          ),
                          const SizedBox(height: 12),
                        ],
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 50)),
                            onPressed: _save,
                            icon: const Icon(Icons.save_rounded),
                            label: const Text('حفظ الإعدادات'),
                          ),
                        ),
                      ]),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'مفتاح واتساب يظهر مقنّعًا (********) عندما يكون محفوظًا؛ اتركه كما هو للإبقاء عليه.',
                      style: TextStyle(
                          fontSize: 12.5, color: Demo.muted(context)),
                    ),
                  ],
                ),
    );
  }
}

// ───────────────────────── app update ─────────────────────────

class UpdateScreen extends StatefulWidget {
  const UpdateScreen({super.key});
  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<UpdateScreen> {
  PackageInfo? _pkg;
  Map<String, dynamic>? _remote;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final pkg = await PackageInfo.fromPlatform();
      final json = await GsmApi.get('app_version');
      if (!mounted) return;
      setState(() {
        _pkg = pkg;
        _remote = json;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'خطأ في الاتصال. تحقق من الإنترنت';
        _loading = false;
      });
    }
  }

  Future<void> _install(String url) async {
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

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('تحديث التطبيق')),
        body: const LoadingView(),
      );
    }
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('تحديث التطبيق')),
        body: ErrorView(_error!, onRetry: _load),
      );
    }
    final local = int.tryParse(_pkg!.buildNumber) ?? 0;
    final remoteCode = numI(_remote!['version_code']);
    final url = (_remote!['url'] ?? '').toString();
    final hasUpdate = remoteCode > local && url.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('تحديث التطبيق')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          AppCard(
            child: Row(children: [
              IconTile(Icons.info_rounded, size: 48),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('الإصدار الحالي',
                      style: TextStyle(
                          fontSize: 12.5, color: Demo.muted(context))),
                  Text('${_pkg!.version} ($local)',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 16)),
                ],
              ),
            ]),
          ),
          const SizedBox(height: 8),
          if (hasUpdate)
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    IconTile(Icons.system_update_rounded,
                        color: Demo.ok(context)),
                    const SizedBox(width: 12),
                    Text(
                      'يوجد تحديث جديد: ${(_remote!['version_name'] ?? '').toString()}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ]),
                  if ((_remote!['notes'] ?? '').toString().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text((_remote!['notes']).toString()),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 50)),
                      onPressed: () => _install(url),
                      icon: const Icon(Icons.download_rounded),
                      label: const Text('تحديث الآن'),
                    ),
                  ),
                ],
              ),
            )
          else
            const EmptyView(
                Icons.verified_rounded, 'أنت على أحدث إصدار'),
        ],
      ),
    );
  }
}

// ───────────────────────── more hub ─────────────────────────

class _HubTile {
  final IconData icon;
  final String label;
  final Widget Function() page;
  final String? module;
  final bool adminOnly;
  const _HubTile(this.icon, this.label, this.page,
      {this.module, this.adminOnly = false});
}

class MoreHubScreen extends StatelessWidget {
  final void Function(Widget) pushPage;
  final void Function(int) goTab;
  const MoreHubScreen(
      {super.key, required this.pushPage, required this.goTab});

  List<(String, List<_HubTile>)> get _groups => [
        ('المبيعات والمشتريات', [
          _HubTile(Icons.receipt_long_rounded, 'الفواتير',
              () => const SalesScreen(),
              module: 'purchases_sales'),
          _HubTile(Icons.shopping_cart_rounded, 'المشتريات',
              () => const PurchasesScreen(),
              module: 'purchases_sales'),
          _HubTile(Icons.keyboard_return_rounded, 'المرتجعات',
              () => const ReturnsScreen(),
              module: 'purchases_sales'),
          _HubTile(Icons.build_rounded, 'الصيانة',
              () => const RepairsScreen(),
              module: 'repairs'),
        ]),
        ('العمليات', [
          _HubTile(Icons.money_off_rounded, 'المصروفات',
              () => const ExpensesScreen(),
              module: 'expenses'),
          _HubTile(Icons.handshake_rounded, 'الشركاء',
              () => const PartnersScreen(),
              module: 'partners'),
          _HubTile(Icons.account_balance_wallet_rounded,
              'السلفيات والتسويات', () => const SettlementsScreen(),
              module: 'partners'),
          _HubTile(Icons.people_rounded, 'المدينون',
              () => const DebtorsScreen(),
              module: 'purchases_sales'),
          _HubTile(Icons.menu_book_rounded, 'الكتالوج',
              () => const CatalogScreen(),
              module: 'catalog'),
        ]),
        ('التقارير', [
          _HubTile(Icons.bar_chart_rounded, 'التقارير',
              () => const ReportsScreen(),
              module: 'reports'),
          _HubTile(Icons.lock_clock_rounded, 'الإغلاق اليومي',
              () => const DailyCloseScreen(),
              module: 'reports'),
          _HubTile(Icons.notifications_rounded, 'الإشعارات',
              () => const NotificationsScreen()),
          _HubTile(Icons.search_rounded, 'البحث الشامل',
              () => const SearchScreen()),
          _HubTile(Icons.card_giftcard_rounded, 'سحب الهدايا',
              () => const GiftScreen(),
              module: 'purchases_sales'),
        ]),
        ('الإدارة', [
          _HubTile(Icons.manage_accounts_rounded, 'المستخدمون',
              () => const UsersScreen(),
              adminOnly: true),
          _HubTile(Icons.backup_rounded, 'النسخ الاحتياطي',
              () => const BackupsScreen(),
              adminOnly: true),
          _HubTile(Icons.devices_rounded, 'الجلسات',
              () => SessionsScreen()),
          _HubTile(Icons.chat_rounded, 'مركز واتساب',
              () => const WaCenterScreen(),
              adminOnly: true),
          _HubTile(Icons.storefront_rounded, 'إعدادات المتجر',
              () => const ShopSettingsScreen(),
              adminOnly: true),
          _HubTile(Icons.history_rounded, 'سجل التدقيق',
              () => const AuditScreen(),
              adminOnly: true),
          _HubTile(Icons.delete_outline_rounded, 'سلة المحذوفات',
              () => const TrashScreen(),
              module: 'purchases_sales'),
        ]),
      ];

  bool _visible(Perms p, _HubTile t) {
    if (t.adminOnly) return p.isAdmin || !p.known;
    if (t.module != null) return p.can(t.module!);
    return true;
  }

  Future<void> _logout(BuildContext context) async {
    final yes = await _confirm(context, 'تسجيل الخروج من التطبيق؟');
    if (!yes || !context.mounted) return;
    await SessionManager.clear();
    await SavedCredentials.clear();
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (r) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Perms>(
      valueListenable: PermsStore.current,
      builder: (ctx, perms, _) {
        return Scaffold(
          appBar: AppBar(title: const Text('المزيد')),
          body: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              FutureBuilder<SessionData>(
                future: SessionManager.load(),
                builder: (ctx, snap) {
                  final s = snap.data;
                  return AppCard(
                    child: Row(children: [
                      IconTile(Icons.storefront_rounded, size: 52),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (s?.shop ?? '').isEmpty
                                  ? 'GSMARB'
                                  : s!.shop,
                              style:
                                  Theme.of(ctx).textTheme.titleMedium,
                            ),
                            Text(
                              _join([s?.username, s?.role]),
                              style: TextStyle(
                                  fontSize: 12.5,
                                  color: Demo.muted(ctx)),
                            ),
                          ],
                        ),
                      ),
                    ]),
                  );
                },
              ),
              for (final g in _groups)
                if (g.$2.any((t) => _visible(perms, t))) ...[
                  SectionHead(g.$1),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                      childAspectRatio: 2.5,
                    ),
                    itemCount:
                        g.$2.where((t) => _visible(perms, t)).length,
                    itemBuilder: (ctx, i) {
                      final t = g.$2
                          .where((x) => _visible(perms, x))
                          .toList()[i];
                      return AppCard(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        onTap: () => pushPage(t.page()),
                        child: Row(children: [
                          IconTile(t.icon, size: 36),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(t.label,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14)),
                          ),
                        ]),
                      );
                    },
                  ),
                ],
              const SizedBox(height: 8),
              const SectionHead('النظام'),
              RowTile(
                icon: Icons.tune_rounded,
                title: 'إعدادات التطبيق',
                subtitle: 'المظهر والجلسة والإصدار',
                onTap: () => pushPage(const AppSettingsScreen()),
              ),
              RowTile(
                icon: Icons.print_rounded,
                title: 'إعدادات الطابعة',
                subtitle: 'اختيار الطابعة وعرض الورق وطباعة اختبار',
                onTap: () => pushPage(const PrinterSettingsScreen()),
              ),
              RowTile(
                icon: Icons.system_update_rounded,
                title: 'تحديث التطبيق',
                subtitle: 'التحقق من وجود إصدار جديد',
                onTap: () => pushPage(const UpdateScreen()),
              ),
              RowTile(
                icon: Icons.logout_rounded,
                iconColor: Demo.bad(context),
                title: 'تسجيل الخروج',
                onTap: () => _logout(context),
              ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }
}
