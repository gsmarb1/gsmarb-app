import 'package:flutter/material.dart';
import '../api.dart';
import '../session.dart';
import '../theme.dart';
import '../util.dart';

/// Stock status from the payload's own threshold: `min_stock` when set,
/// otherwise a small-quantity heuristic (<= 2). Out of stock wins first.
String _stockStatus(Map<String, dynamic> o) {
  final q = numD(o['quantity']);
  if (q <= 0) return 'out';
  final min = numD(o['min_stock']);
  if (min > 0 ? q <= min : q <= 2) return 'low';
  return 'ok';
}

Widget _statusChip(BuildContext context, Map<String, dynamic> o) {
  switch (_stockStatus(o)) {
    case 'out':
      return const StatusChip('cancelled', label: 'نفد');
    case 'low':
      return const StatusChip('منخفض');
    default:
      return const StatusChip('متوفر');
  }
}

class StockScreen extends StatefulWidget {
  const StockScreen({super.key});
  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  List<Map<String, dynamic>> _items = [];
  String _q = '';
  String _cat = '';
  int _page = 1;
  int _pages = 1;
  bool _loading = true;
  bool _more = false;
  String? _error;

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
      final json = await GsmApi.get('inventory_list', {
        'page': '1',
        'per_page': '50',
        if (_q.isNotEmpty) 'q': _q,
      });
      if (!mounted) return;
      setState(() {
        _items = ((json['inventory'] ?? []) as List)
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
      final json = await GsmApi.get('inventory_list', {
        'page': '${_page + 1}',
        'per_page': '50',
        if (_q.isNotEmpty) 'q': _q,
      });
      if (!mounted) return;
      setState(() {
        _items.addAll(((json['inventory'] ?? []) as List)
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

  List<String> get _categories {
    final s = <String>{};
    for (final o in _items) {
      final c = (o['category'] ?? '').toString().trim();
      if (c.isNotEmpty) s.add(c);
    }
    return s.toList()..sort();
  }

  List<Map<String, dynamic>> get _visible => _cat.isEmpty
      ? _items
      : _items
          .where((o) => (o['category'] ?? '').toString().trim() == _cat)
          .toList();

  void _openCreate() {
    showAppSheet<void>(
      context,
      title: 'صنف جديد',
      icon: Icons.inventory_2_rounded,
      child: _StockForm(
        onSaved: () {
          snack(context, 'تم الحفظ');
          _load();
        },
      ),
    );
  }

  void _openDetail(Map<String, dynamic> o) {
    showAppSheet<void>(
      context,
      title: (o['product_name'] ?? '').toString(),
      icon: Icons.inventory_2_rounded,
      child: _StockDetail(
        item: o,
        onEdit: () => showAppSheet<void>(
          context,
          title: 'تعديل الصنف',
          icon: Icons.edit_rounded,
          child: _StockForm(
            initial: o,
            onSaved: () {
              snack(context, 'تم الحفظ');
              _load();
            },
          ),
        ),
        onAdjust: () => showAppSheet<void>(
          context,
          title: 'ضبط مخزون',
          icon: Icons.tune_rounded,
          child: _AdjustForm(
            productId: numI(o['id']),
            onSaved: () {
              snack(context, 'تمت التسوية');
              _load();
            },
          ),
        ),
        onMovements: () => showAppSheet<void>(
          context,
          title: 'سجل الحركات',
          icon: Icons.swap_horiz_rounded,
          child: _MovementsList(productId: numI(o['id'])),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cats = _categories;
    return Scaffold(
      appBar: AppBar(title: const Text('المخزون')),
      floatingActionButton: ValueListenableBuilder<Perms>(
        valueListenable: PermsStore.current,
        builder: (_, p, __) => p.canAdd('inventory')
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
              hintText: 'بحث بالاسم أو الباركود',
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
        if (cats.length > 1)
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              children: [
                ChoiceChip(
                  label: const Text('الكل'),
                  selected: _cat.isEmpty,
                  onSelected: (_) => setState(() => _cat = ''),
                ),
                for (final c in cats) ...[
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text(c),
                    selected: _cat == c,
                    onSelected: (_) => setState(() => _cat = c),
                  ),
                ],
              ],
            ),
          ),
        Expanded(child: _body()),
      ]),
    );
  }

  Widget _body() {
    if (_loading) return const LoadingView();
    if (_error != null) return ErrorView(_error!, onRetry: _load);
    final vis = _visible;
    if (vis.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(children: const [
          SizedBox(height: 120),
          EmptyView(Icons.inventory_2_rounded, 'لا توجد أصناف'),
        ]),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
        itemCount: vis.length + (_page < _pages && _cat.isEmpty ? 1 : 0),
        itemBuilder: (ctx, i) {
          if (i >= vis.length) {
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
          final o = vis[i];
          final bc = (o['barcode'] ?? '').toString().trim();
          return RowTile(
            icon: Icons.inventory_2_rounded,
            title: (o['product_name'] ?? '').toString(),
            subtitle:
                '${bc.isNotEmpty ? 'الباركود: $bc • ' : ''}الكمية: ${qty(numD(o['quantity']))}',
            trailing: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Figure(money(numD(o['selling_price'])), size: 15),
                const SizedBox(height: 4),
                _statusChip(ctx, o),
              ],
            ),
            onTap: () => _openDetail(o),
          );
        },
      ),
    );
  }
}

/// Detail sheet for one item: every field + edit / adjust / movements.
/// The sub-sheets open through callbacks so they use the (mounted) stock
/// screen context, not this sheet's context after it pops.
class _StockDetail extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback onEdit;
  final VoidCallback onAdjust;
  final VoidCallback onMovements;
  const _StockDetail(
      {required this.item,
      required this.onEdit,
      required this.onAdjust,
      required this.onMovements});

  Widget _row(BuildContext ctx, String label, String value) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Text(label, style: TextStyle(color: Demo.muted(ctx), fontSize: 13.5)),
        const Spacer(),
        Text(value,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final o = item;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Text((o['product_name'] ?? '').toString(),
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            _statusChip(context, o),
          ]),
          const SizedBox(height: 8),
          _row(context, 'الباركود', (o['barcode'] ?? '').toString()),
          _row(context, 'التصنيف', (o['category'] ?? '').toString()),
          _row(context, 'الكمية', qty(numD(o['quantity']))),
          _row(context, 'سعر الشراء', money(numD(o['unit_price']))),
          _row(context, 'سعر البيع', money(numD(o['selling_price']))),
          _row(context, 'الحد الأدنى', qty(numD(o['min_stock']))),
          _row(context, 'ملاحظات', (o['notes'] ?? '').toString()),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonalIcon(
              onPressed: () {
                Navigator.pop(context);
                onEdit();
              },
              icon: const Icon(Icons.edit_rounded, size: 18),
              label: const Text('تعديل'),
            ),
            FilledButton.tonalIcon(
              onPressed: () {
                Navigator.pop(context);
                onAdjust();
              },
              icon: const Icon(Icons.tune_rounded, size: 18),
              label: const Text('ضبط مخزون'),
            ),
            FilledButton.tonalIcon(
              onPressed: () {
                Navigator.pop(context);
                onMovements();
              },
              icon: const Icon(Icons.swap_horiz_rounded, size: 18),
              label: const Text('سجل الحركات'),
            ),
          ]),
        ],
      ),
    );
  }
}

/// Create/edit form. Contract: inventory_create / inventory_update with
/// {product_name, barcode, quantity, unit_price (cost), selling_price,
/// min_stock, category, notes, idempotency_key} (+ id for updates).
class _StockForm extends StatefulWidget {
  final Map<String, dynamic>? initial;
  final VoidCallback onSaved;
  const _StockForm({this.initial, required this.onSaved});
  @override
  State<_StockForm> createState() => _StockFormState();
}

class _StockFormState extends State<_StockForm> {
  late final _name = TextEditingController(
      text: (widget.initial?['product_name'] ?? '').toString());
  late final _barcode = TextEditingController(
      text: (widget.initial?['barcode'] ?? '').toString());
  late final _category = TextEditingController(
      text: (widget.initial?['category'] ?? '').toString());
  late final _quantity = TextEditingController(
      text: widget.initial == null
          ? '1'
          : qty(numD(widget.initial?['quantity'])));
  late final _cost = TextEditingController(
      text: widget.initial == null
          ? ''
          : '${widget.initial?['unit_price'] ?? ''}');
  late final _price = TextEditingController(
      text: widget.initial == null
          ? ''
          : '${widget.initial?['selling_price'] ?? ''}');
  late final _min = TextEditingController(
      text: widget.initial == null
          ? ''
          : '${widget.initial?['min_stock'] ?? ''}');
  late final _notes = TextEditingController(
      text: (widget.initial?['notes'] ?? '').toString());
  bool _saving = false;

  int get _id => numI(widget.initial?['id']);

  @override
  void dispose() {
    for (final c in [_name, _barcode, _category, _quantity, _cost, _price, _min, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      snack(context, 'اسم المنتج مطلوب');
      return;
    }
    setState(() => _saving = true);
    try {
      final body = <String, dynamic>{
        'product_name': _name.text.trim(),
        'barcode': _barcode.text.trim(),
        'quantity': double.tryParse(_quantity.text) ?? 0,
        'unit_price': double.tryParse(_cost.text) ?? 0,
        'selling_price': double.tryParse(_price.text) ?? 0,
        'min_stock': double.tryParse(_min.text) ?? 0,
        'category': _category.text.trim(),
        'notes': _notes.text.trim(),
        'idempotency_key': DateTime.now().millisecondsSinceEpoch.toString(),
      };
      // Don't rewind the stock count with a stale form value: when the
      // quantity field is untouched, leave quantity out of the update.
      if (_id > 0 &&
          (double.tryParse(_quantity.text) ?? 0) ==
              numD(widget.initial?['quantity'])) {
        body.remove('quantity');
      }
      if (_id > 0) {
        body['id'] = _id;
        await GsmApi.post('inventory_update', {'id': '$_id'}, body);
      } else {
        await GsmApi.post('inventory_create', {}, body);
      }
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
      {bool numeric = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: c,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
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
          _field(_name, 'اسم المنتج'),
          _field(_barcode, 'الباركود'),
          _field(_category, 'التصنيف'),
          Row(children: [
            Expanded(child: _field(_quantity, 'الكمية', numeric: true)),
            const SizedBox(width: 10),
            Expanded(child: _field(_min, 'الحد الأدنى', numeric: true)),
          ]),
          Row(children: [
            Expanded(child: _field(_cost, 'سعر الشراء', numeric: true)),
            const SizedBox(width: 10),
            Expanded(child: _field(_price, 'سعر البيع', numeric: true)),
          ]),
          _field(_notes, 'ملاحظات'),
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

/// Stock adjustment: signed delta + reason → stock_adjustment_create
/// {product_id, adjustment_type: addition|deduction, quantity (abs),
/// reason_id: 'correction', reason_text, notes, idempotency_key}.
class _AdjustForm extends StatefulWidget {
  final int productId;
  final VoidCallback onSaved;
  const _AdjustForm({required this.productId, required this.onSaved});
  @override
  State<_AdjustForm> createState() => _AdjustFormState();
}

class _AdjustFormState extends State<_AdjustForm> {
  final _delta = TextEditingController();
  final _reason = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _delta.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final d = double.tryParse(_delta.text) ?? 0;
    if (d == 0) {
      snack(context, 'أدخل كمية الضبط (موجبة للإضافة أو سالبة للخصم)');
      return;
    }
    setState(() => _saving = true);
    try {
      final reason = _reason.text.trim();
      await GsmApi.post('stock_adjustment_create', {}, {
        'product_id': widget.productId,
        'adjustment_type': d > 0 ? 'addition' : 'deduction',
        'quantity': d.abs(),
        'reason_id': 'correction',
        'reason_text': reason,
        'notes': reason,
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

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _delta,
            keyboardType: const TextInputType.numberWithOptions(
                decimal: true, signed: true),
            decoration: const InputDecoration(
                labelText: 'الكمية (+ إضافة / − خصم)'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _reason,
            decoration: const InputDecoration(labelText: 'السبب'),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('حفظ الضبط'),
          ),
        ],
      ),
    );
  }
}

/// Movements sheet: inventory_movements {product_id} →
/// {movements: [{kind, ref, date, qty}], total_in, total_out}.
class _MovementsList extends StatelessWidget {
  final int productId;
  const _MovementsList({required this.productId});

  static const _kinds = {
    'sale': 'بيع',
    'purchase': 'شراء',
    'sale_return': 'مرتجع بيع',
    'purchase_return': 'مرتجع شراء',
    'adjustment': 'تسوية',
  };

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: GsmApi.get('inventory_movements', {'product_id': '$productId'}),
      builder: (ctx, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Padding(
              padding: EdgeInsets.all(32), child: LoadingView());
        }
        if (snap.hasError) {
          final e = snap.error;
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Text(e is ApiException ? e.message : 'خطأ في الاتصال',
                textAlign: TextAlign.center),
          );
        }
        final json = snap.data!;
        final movs = ((json['movements'] ?? []) as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  'وارد: ${qty(numD(json['total_in']))} • صادر: ${qty(numD(json['total_out']))}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              if (movs.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('لا توجد حركات مسجلة',
                      textAlign: TextAlign.center),
                ),
              for (final m in movs.take(40))
                RowTile(
                  icon: Icons.swap_horiz_rounded,
                  title:
                      '${_kinds[(m['kind'] ?? '').toString()] ?? (m['kind'] ?? '').toString()}'
                      '${(m['ref'] ?? '').toString().isNotEmpty ? ' — ${(m['ref']).toString()}' : ''}',
                  subtitle: (m['date'] ?? '').toString(),
                  trailing: Figure(
                    '${numD(m['qty']) > 0 ? '+' : ''}${qty(numD(m['qty']))}',
                    size: 15,
                    color: numD(m['qty']) < 0
                        ? Demo.bad(ctx)
                        : Demo.ok(ctx),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
