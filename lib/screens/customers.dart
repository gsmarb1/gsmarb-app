import 'package:flutter/material.dart';
import '../api.dart';
import '../session.dart';
import '../theme.dart';
import '../util.dart';

/// Customers / suppliers hub: two tabs, one list anatomy, statement pages.
/// Contracts (from the live API): customers_list / suppliers_list
/// {q, page, per_page} → {customers|suppliers}; party_statement
/// {type: 'customer'|'supplier', id} → {totals: {invoiced, paid, due,
/// returned, credit_limit}, invoices: [...]}; customer_create /
/// supplier_create for new parties.
class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});
  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 2, vsync: this);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('العملاء والموردون'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'العملاء'),
            Tab(text: 'الموردون'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: const [
          _PartyList(isSupplier: false),
          _PartyList(isSupplier: true),
        ],
      ),
    );
  }
}

class _PartyList extends StatefulWidget {
  final bool isSupplier;
  const _PartyList({required this.isSupplier});
  @override
  State<_PartyList> createState() => _PartyListState();
}

class _PartyListState extends State<_PartyList> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  List<Map<String, dynamic>> _items = [];
  String _q = '';
  int _page = 1;
  int _pages = 1;
  bool _loading = true;
  bool _more = false;
  String? _error;

  bool get isSupplier => widget.isSupplier;
  String get _action => isSupplier ? 'suppliers_list' : 'customers_list';
  String get _arrKey => isSupplier ? 'suppliers' : 'customers';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels >=
              _scroll.position.maxScrollExtent - 240 &&
          _page < _pages &&
          !_more &&
          !_loading) {
        _loadMore();
      }
    });
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final json = await GsmApi.get(_action, {
        'page': '1',
        'per_page': '50',
        if (_q.isNotEmpty) 'q': _q,
      });
      if (!mounted) return;
      setState(() {
        _items = ((json[_arrKey] ?? []) as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _page = numI(json['page'] ?? 1);
        _pages = numI(json['pages'] ?? 1);
        if (_pages < 1) _pages = 1;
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

  Future<void> _loadMore() async {
    if (_more || _page >= _pages) return;
    setState(() => _more = true);
    try {
      final json = await GsmApi.get(_action, {
        'page': '${_page + 1}',
        'per_page': '50',
        if (_q.isNotEmpty) 'q': _q,
      });
      if (!mounted) return;
      setState(() {
        _items.addAll(((json[_arrKey] ?? []) as List)
            .map((e) => Map<String, dynamic>.from(e as Map)));
        _page = numI(json['page'] ?? (_page + 1));
        _pages = numI(json['pages'] ?? _pages);
        _more = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _more = false);
    }
  }

  void _openCreate() {
    showAppSheet<void>(
      context,
      title: isSupplier ? 'مورد جديد' : 'عميل جديد',
      icon: isSupplier ? Icons.factory_rounded : Icons.person_rounded,
      child: _PartyForm(
        isSupplier: isSupplier,
        onSaved: () {
          snack(context, 'تم الحفظ');
          _load();
        },
      ),
    );
  }

  /// The list payload carries no balance column today; probe the known
  /// due/balance key names and show the figure only when one is present.
  double? _dueOf(Map<String, dynamic> o) {
    for (final k in ['due', 'balance', 'total_due', 'due_amount']) {
      final raw = o[k];
      if (raw != null && raw.toString().isNotEmpty) return numD(raw);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: ValueListenableBuilder<Perms>(
        valueListenable: PermsStore.current,
        builder: (_, p, __) => p.canAdd('purchases_sales')
            ? FloatingActionButton(
                onPressed: _openCreate,
                child: const Icon(Icons.add_rounded),
              )
            : const SizedBox.shrink(),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            controller: _search,
            decoration: InputDecoration(
              hintText: 'بحث بالاسم أو الهاتف',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _q.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: () {
                        _search.clear();
                        setState(() => _q = '');
                        _load();
                      },
                    ),
            ),
            onSubmitted: (v) {
              setState(() => _q = v.trim());
              _load();
            },
          ),
        ),
        Expanded(child: _body()),
      ]),
    );
  }

  Widget _body() {
    if (_loading) return const LoadingView();
    if (_error != null) return ErrorView(_error!, onRetry: _load);
    if (_items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(children: [
          const SizedBox(height: 120),
          EmptyView(
              isSupplier ? Icons.factory_rounded : Icons.people_rounded,
              isSupplier ? 'لا يوجد موردون بعد' : 'لا يوجد عملاء بعد'),
        ]),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
        itemCount: _items.length + (_page < _pages ? 1 : 0),
        itemBuilder: (ctx, i) {
          if (i >= _items.length) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: OutlinedButton(
                onPressed: _more ? null : _loadMore,
                child: _more
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('تحميل المزيد'),
              ),
            );
          }
          final o = _items[i];
          final due = _dueOf(o);
          return RowTile(
            icon: isSupplier
                ? Icons.factory_rounded
                : Icons.person_rounded,
            title: (o['name'] ?? '').toString(),
            subtitle: (o['phone'] ?? '').toString(),
            trailing: due == null
                ? null
                : Figure(money(due),
                    size: 15,
                    color: due > 0.005 ? Demo.bad(ctx) : Demo.ink(ctx)),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) =>
                  PartyDetailPage(party: o, isSupplier: isSupplier),
            )),
          );
        },
      ),
    );
  }
}

/// Create form: customer_create / supplier_create with
/// {name, phone, email, address, credit_limit, notes, idempotency_key}.
class _PartyForm extends StatefulWidget {
  final bool isSupplier;
  final VoidCallback onSaved;
  const _PartyForm({required this.isSupplier, required this.onSaved});
  @override
  State<_PartyForm> createState() => _PartyFormState();
}

class _PartyFormState extends State<_PartyForm> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _address = TextEditingController();
  final _credit = TextEditingController();
  final _notes = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _address, _credit, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      snack(context, 'الاسم مطلوب');
      return;
    }
    setState(() => _saving = true);
    try {
      await GsmApi.post(
          widget.isSupplier ? 'supplier_create' : 'customer_create', {}, {
        'name': _name.text.trim(),
        'phone': _phone.text.trim(),
        'email': _email.text.trim(),
        'address': _address.text.trim(),
        'credit_limit': double.tryParse(_credit.text) ?? 0,
        'notes': _notes.text.trim(),
        'idempotency_key': DateTime.now().millisecondsSinceEpoch.toString(),
      });
      if (!mounted) return;
      Navigator.pop(context);
      widget.onSaved();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      snack(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      snack(context, 'خطأ في الاتصال');
    }
  }

  Widget _field(TextEditingController c, String label,
      {TextInputType? kb}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: c,
        keyboardType: kb,
        decoration: InputDecoration(labelText: label),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _field(_name, 'الاسم'),
          _field(_phone, 'الهاتف', kb: TextInputType.phone),
          _field(_email, 'البريد (اختياري)',
              kb: TextInputType.emailAddress),
          _field(_address, 'العنوان (اختياري)'),
          _field(_credit, 'حد الائتمان (اختياري)',
              kb: const TextInputType.numberWithOptions(decimal: true)),
          _field(_notes, 'ملاحظات (اختياري)'),
          const SizedBox(height: 6),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('حفظ'),
          ),
        ],
      ),
    );
  }
}

/// Statement page: header + totals card + entry list from
/// party_statement {type, id}.
class PartyDetailPage extends StatelessWidget {
  final Map<String, dynamic> party;
  final bool isSupplier;
  const PartyDetailPage(
      {super.key, required this.party, required this.isSupplier});

  int get _id => numI(party['id']);

  @override
  Widget build(BuildContext context) {
    final name = (party['name'] ?? '').toString();
    final phone = (party['phone'] ?? '').toString();
    final address = (party['address'] ?? '').toString();
    return Scaffold(
      appBar: AppBar(title: Text(name.isEmpty ? 'كشف حساب' : name)),
      body: FutureBuilder<Map<String, dynamic>>(
        future: GsmApi.get('party_statement', {
          'type': isSupplier ? 'supplier' : 'customer',
          'id': '$_id',
        }),
        builder: (ctx, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const LoadingView();
          }
          final header = AppCard(
            child: Row(children: [
              IconTile(
                  isSupplier
                      ? Icons.factory_rounded
                      : Icons.person_rounded,
                  size: 52),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        style: Theme.of(ctx).textTheme.titleMedium),
                    if (phone.isNotEmpty)
                      Text(phone,
                          style: TextStyle(color: Demo.muted(ctx))),
                    if (address.isNotEmpty)
                      Text(address,
                          style: TextStyle(color: Demo.muted(ctx))),
                  ],
                ),
              ),
            ]),
          );
          if (snap.hasError) {
            final e = snap.error;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              children: [
                header,
                const SizedBox(height: 24),
                Text(
                    e is ApiException
                        ? e.message
                        : 'تعذر تحميل كشف الحساب',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Demo.muted(ctx))),
              ],
            );
          }
          final json = snap.data!;
          final totals = (json['totals'] is Map)
              ? (json['totals'] as Map).map((k, v) => MapEntry('$k', v))
              : <String, dynamic>{};
          final entries = _entries(json);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            children: [
              header,
              const SizedBox(height: 14),
              const SectionHead('ملخص الحساب'),
              AppCard(
                child: Column(children: [
                  _totalRow(ctx, 'إجمالي الفواتير',
                      money(numD(totals['invoiced']))),
                  _totalRow(ctx, 'المدفوع', money(numD(totals['paid']))),
                  _totalRow(ctx, 'المرتجعات',
                      money(numD(totals['returned']))),
                  const Divider(height: 16),
                  _totalRow(ctx, 'المستحق', money(numD(totals['due'])),
                      strong: true,
                      color: numD(totals['due']) > 0.005
                          ? Demo.bad(ctx)
                          : Demo.ok(ctx)),
                  if (numD(totals['credit_limit']) > 0)
                    _totalRow(ctx, 'حد الائتمان',
                        money(numD(totals['credit_limit']))),
                ]),
              ),
              const SizedBox(height: 14),
              const SectionHead('الحركات'),
              if (entries.isEmpty)
                const EmptyView(
                    Icons.receipt_long_rounded, 'لا توجد حركات بعد'),
              for (final e in entries) e,
            ],
          );
        },
      ),
    );
  }

  Widget _totalRow(BuildContext ctx, String label, String value,
      {bool strong = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Text(label,
            style: TextStyle(
                fontSize: strong ? 14.5 : 13.5,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
                color: color ?? Demo.muted(ctx))),
        const Spacer(),
        Figure(value, size: strong ? 17 : 14.5, color: color),
      ]),
    );
  }

  /// Entries: prefer a generic entries/statement array when the payload
  /// carries one (date, description, debit/credit or amount, balance);
  /// otherwise render the confirmed invoices array.
  List<Widget> _entries(Map<String, dynamic> json) {
    for (final key in ['entries', 'statement', 'ledger']) {
      final raw = json[key];
      if (raw is List && raw.isNotEmpty) {
        return [
          for (final e in raw)
            Builder(builder: (ctx) {
              final m = Map<String, dynamic>.from(e as Map);
              final desc = (m['description'] ??
                      m['title'] ??
                      m['notes'] ??
                      m['type'] ??
                      '')
                  .toString();
              final debit = numD(m['debit']);
              final credit = numD(m['credit']);
              var amount = numD(m['amount']);
              if (amount == 0 && (debit != 0 || credit != 0)) {
                amount = debit - credit;
              }
              final bal = m['balance'];
              return RowTile(
                icon: Icons.swap_horiz_rounded,
                title: desc.isEmpty ? 'حركة' : desc,
                subtitle: (m['date'] ?? '').toString() +
                    (bal != null && bal.toString().isNotEmpty
                        ? ' • الرصيد: ${money(numD(bal))}'
                        : ''),
                trailing: Figure(
                  '${amount > 0 ? '+' : ''}${money(amount)}',
                  size: 14.5,
                  color: amount < 0 ? Demo.ok(ctx) : null,
                ),
              );
            }),
        ];
      }
    }
    final invoices = ((json['invoices'] ?? []) as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    return [
      for (final inv in invoices)
        Builder(builder: (ctx) {
          final due = numD(inv['due_amount']);
          return RowTile(
            icon: Icons.receipt_long_rounded,
            title: 'فاتورة ${(inv['invoice_no'] ?? '').toString()}',
            subtitle: '${(inv['date'] ?? '').toString()} • '
                'المدفوع: ${money(numD(inv['paid_amount']))}',
            trailing: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Figure(money(numD(inv['grand_total'])), size: 15),
                const SizedBox(height: 4),
                StatusChip(due > 0.005 ? 'partial' : 'paid'),
              ],
            ),
          );
        }),
    ];
  }
}
