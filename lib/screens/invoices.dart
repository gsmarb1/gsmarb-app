import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import '../api.dart';
import '../print.dart';
import '../session.dart';
import '../theme.dart';
import '../util.dart';

const _payMethods = ['cash', 'card', 'bank', 'credit'];
const _payLabels = ['نقدي', 'بطاقة', 'تحويل', 'آجل'];

String _methodLabel(String m) {
  final i = _payMethods.indexOf(m);
  return i >= 0 ? _payLabels[i] : m;
}

String _partyName(Map<String, dynamic> o, bool isSale) {
  final n =
      (o[isSale ? 'customer_name' : 'supplier_name'] ?? '').toString().trim();
  if (n.isNotEmpty) return n;
  return isSale ? 'عميل نقدي' : 'مورد نقدي';
}

double _dueOf(Map<String, dynamic> v) {
  final raw = v['due_amount'];
  if (raw != null && raw.toString().isNotEmpty) return numD(raw);
  return (numD(v['grand_total']) - numD(v['paid_amount']))
      .clamp(0, double.infinity)
      .toDouble();
}

double? _probe(Map<String, dynamic> v, List<String> keys) {
  for (final k in keys) {
    final raw = v[k];
    if (raw != null && raw.toString().isNotEmpty) return numD(raw);
  }
  return null;
}

/// One invoice row: party, number/date, total + paid/partial chip.
class InvoiceTile extends StatelessWidget {
  final Map<String, dynamic> o;
  final bool isSale;
  final VoidCallback? onTap;
  const InvoiceTile(
      {super.key, required this.o, required this.isSale, this.onTap});

  @override
  Widget build(BuildContext context) {
    final due = _dueOf(o);
    return RowTile(
      icon: Icons.receipt_long_rounded,
      title: _partyName(o, isSale),
      subtitle: '${(o['invoice_no'] ?? '').toString()} • '
          '${(o['date'] ?? '').toString()}',
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Figure(money(numD(o['grand_total'])), size: 15),
          const SizedBox(height: 4),
          StatusChip(due > 0.005 ? 'partial' : 'paid'),
        ],
      ),
      onTap: onTap,
    );
  }
}

class SalesScreen extends StatelessWidget {
  const SalesScreen({super.key});
  @override
  Widget build(BuildContext context) => const _InvoiceListPage(isSale: true);
}

class PurchasesScreen extends StatelessWidget {
  const PurchasesScreen({super.key});
  @override
  Widget build(BuildContext context) =>
      const _InvoiceListPage(isSale: false);
}

class _InvoiceListPage extends StatefulWidget {
  final bool isSale;
  const _InvoiceListPage({required this.isSale});
  @override
  State<_InvoiceListPage> createState() => _InvoiceListPageState();
}

class _InvoiceListPageState extends State<_InvoiceListPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  List<Map<String, dynamic>> _items = [];
  String _q = '';
  int _page = 1;
  int _pages = 1;
  bool _loading = true;
  bool _more = false;
  String? _error;

  bool get isSale => widget.isSale;
  String get _action => isSale ? 'sale_invoice_list' : 'purchase_invoice_list';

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
        _items = ((json['invoices'] ?? []) as List)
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
        _items.addAll(((json['invoices'] ?? []) as List)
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
      title: isSale ? 'فاتورة بيع جديدة' : 'فاتورة شراء جديدة',
      icon: Icons.receipt_long_rounded,
      child: _InvoiceCreateForm(
        isSale: isSale,
        onSaved: () {
          snack(context, 'تم الحفظ');
          _load();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text(isSale ? 'فواتير البيع' : 'فواتير الشراء')),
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
              hintText: 'بحث برقم الفاتورة أو الاسم',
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
        child: ListView(children: const [
          SizedBox(height: 120),
          EmptyView(Icons.receipt_long_rounded, 'لا توجد فواتير بعد'),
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
          return InvoiceTile(
            o: o,
            isSale: isSale,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => InvoiceDetailPage(
                isSale: isSale,
                id: numI(o['id']),
                onChanged: _load,
              ),
            )),
          );
        },
      ),
    );
  }
}

/// Compact create form: party dropdown, dynamic item rows, method + paid.
class _InvoiceCreateForm extends StatefulWidget {
  final bool isSale;
  final VoidCallback onSaved;
  const _InvoiceCreateForm({required this.isSale, required this.onSaved});
  @override
  State<_InvoiceCreateForm> createState() => _InvoiceCreateFormState();
}

class _ItemRow {
  final name = TextEditingController();
  final qtyC = TextEditingController(text: '1');
  final price = TextEditingController();
  void dispose() {
    name.dispose();
    qtyC.dispose();
    price.dispose();
  }
}

class _InvoiceCreateFormState extends State<_InvoiceCreateForm> {
  List<Map<String, dynamic>> _parties = [];
  int _partyId = 0;
  String _method = 'cash';
  final _paid = TextEditingController();
  final List<_ItemRow> _rows = [_ItemRow()];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    GsmApi.get(widget.isSale ? 'customers_list' : 'suppliers_list',
        {'page': '1', 'per_page': '200'}).then((json) {
      if (!mounted) return;
      setState(() {
        _parties = ((json[widget.isSale ? 'customers' : 'suppliers'] ?? [])
                as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      });
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _paid.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  double get _total {
    var t = 0.0;
    for (final r in _rows) {
      t += (double.tryParse(r.qtyC.text) ?? 0) *
          (double.tryParse(r.price.text) ?? 0);
    }
    return t;
  }

  Future<void> _save() async {
    final items = <Map<String, dynamic>>[];
    for (final r in _rows) {
      final nm = r.name.text.trim();
      final q = double.tryParse(r.qtyC.text) ?? 0;
      final p = double.tryParse(r.price.text) ?? 0;
      if (nm.isEmpty || q <= 0 || p < 0) continue;
      items.add({
        'product_name': nm,
        'barcode': '',
        'quantity': q,
        'unit_price': p,
      });
    }
    if (items.isEmpty) {
      snack(context, 'أضف بندًا واحدًا على الأقل');
      return;
    }
    var paid = double.tryParse(_paid.text);
    paid ??= _method == 'credit' ? 0 : _total;
    setState(() => _saving = true);
    try {
      final body = <String, dynamic>{
        'items': items,
        'date': todayIso(),
        'payment_method': _method,
        'paid_amount': paid,
        'discount_value': 0,
        'idempotency_key': DateTime.now().millisecondsSinceEpoch.toString(),
      };
      if (_partyId > 0) {
        body[widget.isSale ? 'customer_id' : 'supplier_id'] = _partyId;
      }
      await GsmApi.post(
          widget.isSale ? 'sale_invoice_create' : 'purchase_invoice_create',
          {},
          body);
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

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<int>(
            value: _partyId,
            decoration: InputDecoration(
                labelText: widget.isSale ? 'العميل' : 'المورد'),
            items: [
              DropdownMenuItem(
                  value: 0,
                  child:
                      Text(widget.isSale ? '— عميل نقدي —' : '— مورد نقدي —')),
              for (final p in _parties)
                DropdownMenuItem(
                    value: numI(p['id']),
                    child: Text((p['name'] ?? '').toString())),
            ],
            onChanged: (v) => setState(() => _partyId = v ?? 0),
          ),
          const SizedBox(height: 14),
          const SectionHead('البنود'),
          for (var i = 0; i < _rows.length; i++) ...[
            Row(children: [
              Expanded(
                flex: 5,
                child: TextField(
                  controller: _rows[i].name,
                  decoration: const InputDecoration(hintText: 'اسم الصنف'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _rows[i].qtyC,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(hintText: 'الكمية'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _rows[i].price,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(hintText: 'السعر'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.remove_circle_outline_rounded),
                onPressed: _rows.length <= 1
                    ? null
                    : () => setState(() {
                          _rows[i].dispose();
                          _rows.removeAt(i);
                        }),
              ),
            ]),
            const SizedBox(height: 8),
          ],
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => setState(() => _rows.add(_ItemRow())),
              icon: const Icon(Icons.add_rounded),
              label: const Text('إضافة بند'),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            for (var i = 0; i < _payMethods.length; i++)
              ChoiceChip(
                label: Text(_payLabels[i]),
                selected: _method == _payMethods[i],
                onSelected: (_) =>
                    setState(() => _method = _payMethods[i]),
              ),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _paid,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
                labelText: 'المدفوع (اتركه فارغًا = الكل)'),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Text('الإجمالي',
                style: TextStyle(color: Demo.muted(context), fontSize: 14)),
            const Spacer(),
            Figure(moneyFull(_total), size: 20),
          ]),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('حفظ الفاتورة'),
          ),
        ],
      ),
    );
  }
}

/// Full invoice page: header, items (with IMEI when the payload carries
/// it), money card, payments, and the action bar (pay / WhatsApp / PDF /
/// print / delete).
class InvoiceDetailPage extends StatelessWidget {
  final bool isSale;
  final int id;
  final VoidCallback? onChanged;
  InvoiceDetailPage(
      {super.key, required this.isSale, required this.id, this.onChanged});

  final ValueNotifier<int> _tick = ValueNotifier<int>(0);

  String get _get => isSale ? 'sale_invoice_get' : 'purchase_invoice_get';
  String get _del => isSale ? 'delete_sale' : 'delete_purchase';

  void _refresh() => _tick.value++;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text(isSale ? 'تفاصيل فاتورة البيع' : 'تفاصيل فاتورة الشراء')),
      body: ValueListenableBuilder<int>(
        valueListenable: _tick,
        builder: (_, __, ___) => FutureBuilder<Map<String, dynamic>>(
          future: GsmApi.get(_get, {'id': '$id'}),
          builder: (ctx, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const LoadingView();
            }
            if (snap.hasError) {
              final e = snap.error;
              return ErrorView(
                  e is ApiException ? e.message : 'خطأ في الاتصال',
                  onRetry: _refresh);
            }
            final json = snap.data!;
            final v = (json['invoice'] is Map)
                ? Map<String, dynamic>.from(json['invoice'] as Map)
                : <String, dynamic>{};
            List<Map<String, dynamic>> rowsOf(String k) =>
                (json[k] is List)
                    ? (json[k] as List)
                        .whereType<Map>()
                        .map((e) => Map<String, dynamic>.from(e))
                        .toList()
                    : <Map<String, dynamic>>[];
            final items = rowsOf('items');
            final payments = rowsOf('payments');
            return Column(children: [
              Expanded(child: _content(ctx, v, items, payments)),
              _actionBar(ctx, v, items),
            ]);
          },
        ),
      ),
    );
  }

  Widget _content(
      BuildContext ctx,
      Map<String, dynamic> v,
      List<Map<String, dynamic>> items,
      List<Map<String, dynamic>> payments) {
    final due = _dueOf(v);
    final party = _partyName(v, isSale);
    final status = (v['status'] ?? '').toString();
    final discount =
        _probe(v, ['discount_value', 'discount', 'discount_amount']);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                  child: Text((v['invoice_no'] ?? '#$id').toString(),
                      style: Theme.of(ctx).textTheme.titleLarge),
                ),
                StatusChip(due > 0.005 ? 'partial' : 'paid'),
                if (status.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  StatusChip(status),
                ],
              ]),
              const SizedBox(height: 6),
              Row(children: [
                IconTile(isSale
                    ? Icons.person_rounded
                    : Icons.factory_rounded, size: 36),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(party,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 15)),
                      Text((v['date'] ?? '').toString(),
                          style: TextStyle(
                              fontSize: 12.5, color: Demo.muted(ctx))),
                    ],
                  ),
                ),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const SectionHead('البنود'),
        for (final it in items) _itemTile(ctx, it),
        const SizedBox(height: 6),
        const SectionHead('المبالغ'),
        AppCard(
          child: Column(children: [
            _moneyRow(ctx, 'الإجمالي', money(numD(v['grand_total'])),
                strong: true),
            if (discount != null && discount > 0.005)
              _moneyRow(ctx, 'الخصم', '- ${money(discount)}'),
            _moneyRow(ctx, 'المدفوع', money(numD(v['paid_amount']))),
            const Divider(height: 16),
            _moneyRow(ctx, 'المتبقي', money(due),
                strong: true,
                color: due > 0.005 ? Demo.bad(ctx) : Demo.ok(ctx)),
          ]),
        ),
        if (payments.isNotEmpty) ...[
          const SizedBox(height: 14),
          const SectionHead('المدفوعات'),
          for (final p in payments)
            RowTile(
              icon: numD(p['amount']) < 0
                  ? Icons.undo_rounded
                  : Icons.payments_rounded,
              iconColor:
                  numD(p['amount']) < 0 ? Demo.bad(ctx) : Demo.ok(ctx),
              title: money(numD(p['amount'])),
              subtitle: '${(p['date'] ?? '').toString()} • '
                  '${_methodLabel((p['payment_method'] ?? '').toString())}'
                  '${(p['notes'] ?? '').toString().isNotEmpty ? ' • ${(p['notes']).toString()}' : ''}',
            ),
        ],
      ],
    );
  }

  Widget _itemTile(BuildContext ctx, Map<String, dynamic> it) {
    var imei = '';
    for (final k in ['imei', 'serial_number', 'serial']) {
      final raw = (it[k] ?? '').toString().trim();
      if (raw.isNotEmpty) {
        imei = raw;
        break;
      }
    }
    return RowTile(
      icon: Icons.inventory_2_rounded,
      title: (it['product_name'] ?? '').toString(),
      subtitle: 'الكمية: ${qty(numD(it['quantity']))} • '
          'السعر: ${money(numD(it['unit_price']))}',
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Figure(money(numD(it['total'])), size: 15),
          if (imei.isNotEmpty)
            Text('IMEI: $imei',
                maxLines: 1,
                style: TextStyle(fontSize: 10.5, color: Demo.muted(ctx))),
        ],
      ),
    );
  }

  Widget _moneyRow(BuildContext ctx, String label, String value,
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

  Widget _actionBar(BuildContext ctx, Map<String, dynamic> v,
      List<Map<String, dynamic>> items) {
    final perms = PermsStore.current.value;
    final due = _dueOf(v);
    final party = _partyName(v, isSale);
    final hasParty =
        (v[isSale ? 'customer_name' : 'supplier_name'] ?? '')
            .toString()
            .trim()
            .isNotEmpty;
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: Demo.panel(ctx),
          border: Border(top: BorderSide(color: Demo.hairline(ctx))),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(children: [
            if (due > 0.005 && perms.canAdd('purchases_sales')) ...[
              FilledButton.icon(
                onPressed: () => _pay(ctx, due),
                icon: const Icon(Icons.payments_rounded, size: 19),
                label: const Text('تسديد'),
              ),
              const SizedBox(width: 8),
            ],
            if (isSale && hasParty && perms.can('purchases_sales')) ...[
              OutlinedButton.icon(
                onPressed: () => _whatsapp(ctx),
                icon: const Icon(Icons.chat_rounded, size: 19),
                label: const Text('واتساب'),
              ),
              const SizedBox(width: 8),
            ],
            OutlinedButton.icon(
              onPressed: () => _pdf(ctx),
              icon: const Icon(Icons.picture_as_pdf_rounded, size: 19),
              label: const Text('PDF'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () => _print(ctx, v, items, party),
              icon: const Icon(Icons.print_rounded, size: 19),
              label: const Text('طباعة'),
            ),
            if (perms.can('purchases_sales')) ...[
              const SizedBox(width: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                    foregroundColor: Demo.bad(ctx)),
                onPressed: () => _delete(ctx, v),
                icon: const Icon(Icons.delete_outline_rounded, size: 19),
                label: const Text('حذف'),
              ),
            ],
          ]),
        ),
      ),
    );
  }

  Future<void> _pay(BuildContext ctx, double due) async {
    final done = await showAppSheet<bool>(
      ctx,
      title: 'تسديد دفعة',
      icon: Icons.payments_rounded,
      child: _PayForm(isSale: isSale, id: id, due: due),
    );
    if (done == true) {
      _refresh();
      onChanged?.call();
    }
  }

  Future<void> _whatsapp(BuildContext ctx) async {
    try {
      await GsmApi.post(
          'invoice_whatsapp_send', {'id': '$id'}, {'id': id});
      if (!ctx.mounted) return;
      snack(ctx, 'تم الإرسال عبر واتساب');
    } on ApiException catch (e) {
      if (!ctx.mounted) return;
      snack(ctx, e.message);
    } catch (_) {
      if (!ctx.mounted) return;
      snack(ctx, 'خطأ في الاتصال');
    }
  }

  Future<void> _pdf(BuildContext ctx) async {
    try {
      snack(ctx, 'جارٍ تجهيز PDF...');
      final f = await GsmApi.download('invoice_pdf',
          {'id': '$id', 'type': isSale ? 'sale' : 'purchase'},
          'invoice-$id.pdf');
      await OpenFilex.open(f.path);
    } on ApiException catch (e) {
      if (!ctx.mounted) return;
      snack(ctx, e.message);
    } catch (_) {
      if (!ctx.mounted) return;
      snack(ctx, 'خطأ في الاتصال');
    }
  }

  Future<void> _print(BuildContext ctx, Map<String, dynamic> v,
      List<Map<String, dynamic>> items, String party) async {
    final s = await SessionManager.load();
    if (!ctx.mounted) return;
    final discount =
        _probe(v, ['discount_value', 'discount', 'discount_amount']) ?? 0;
    final rc = ReceiptData(
      shop: s.shop.isEmpty ? 'GSMARB' : s.shop,
      title: isSale ? 'فاتورة بيع' : 'فاتورة شراء',
      invoiceNo: (v['invoice_no'] ?? '#$id').toString(),
      date: (v['date'] ?? '').toString(),
      customer: party,
      items: [
        for (final it in items)
          ReceiptItem(
            name: (it['product_name'] ?? '').toString(),
            qty: numD(it['quantity']),
            price: numD(it['unit_price']),
          ),
      ],
      discount: discount,
      paid: numD(v['paid_amount']),
      method: _methodLabel((v['payment_method'] ?? 'cash').toString()),
    );
    showReceiptPreview(ctx, rc);
  }

  Future<void> _delete(BuildContext ctx, Map<String, dynamic> v) async {
    final yes = await showDialog<bool>(
      context: ctx,
      builder: (dctx) => AlertDialog(
        title: const Text('حذف الفاتورة'),
        content: Text(
            'حذف فاتورة ${(v['invoice_no'] ?? '#$id').toString()}؟ لا يمكن التراجع من التطبيق.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dctx, false),
              child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Demo.bad(dctx)),
            onPressed: () => Navigator.pop(dctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await GsmApi.post(_del, {'id': '$id'}, {'id': id});
      if (!ctx.mounted) return;
      snack(ctx, 'تم الحذف');
      onChanged?.call();
      Navigator.of(ctx).pop();
    } on ApiException catch (e) {
      if (!ctx.mounted) return;
      snack(ctx, e.message);
    } catch (_) {
      if (!ctx.mounted) return;
      snack(ctx, 'خطأ في الاتصال');
    }
  }
}

/// Payment sheet: amount (prefilled with the due) + method chips.
class _PayForm extends StatefulWidget {
  final bool isSale;
  final int id;
  final double due;
  const _PayForm({required this.isSale, required this.id, required this.due});
  @override
  State<_PayForm> createState() => _PayFormState();
}

class _PayFormState extends State<_PayForm> {
  late final _amount =
      TextEditingController(text: widget.due.toStringAsFixed(2));
  String _method = 'cash';
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amount.text) ?? 0;
    if (amount <= 0) {
      snack(context, 'مبلغ غير صالح');
      return;
    }
    setState(() => _saving = true);
    try {
      await GsmApi.post('payment_create', {}, {
        'payable_type': widget.isSale ? 'sale' : 'purchase',
        'payable_id': widget.id,
        'amount': amount,
        'payment_method': _method,
        'date': todayIso(),
        'idempotency_key':
            '${DateTime.now().millisecondsSinceEpoch}-${widget.id}',
      });
      if (!mounted) return;
      snack(context, 'تم التسديد');
      Navigator.pop(context, true);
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

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _amount,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'المبلغ المسدد'),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            for (var i = 0; i < _payMethods.length; i++)
              ChoiceChip(
                label: Text(_payLabels[i]),
                selected: _method == _payMethods[i],
                onSelected: (_) =>
                    setState(() => _method = _payMethods[i]),
              ),
          ]),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('تسديد'),
          ),
        ],
      ),
    );
  }
}
