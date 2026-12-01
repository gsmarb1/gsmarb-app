import 'package:flutter/material.dart';
import '../api.dart';
import '../print.dart';
import '../scan.dart';
import '../session.dart';
import '../theme.dart';
import '../util.dart';

/// Point of sale in the proposal's hybrid layout: sticky barcode/search
/// and customer picker on top, a browsable product catalogue (category
/// chips + grid/list) in the middle, the cart and payment panel below,
/// and a checkout bar pinned to the bottom.
///
/// Contracts (verified against the previous app): `customers_list` and
/// `inventory_list` return their arrays at the root, barcode lookup
/// returns `item`, and `sale_invoice_create` answers
/// `{id, invoice_no, credit_warning}`. A connection failure at checkout
/// (ApiException code -1) means the sale did NOT happen — nothing is
/// queued or faked locally.
class PosScreen extends StatefulWidget {
  const PosScreen({super.key});
  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _Line {
  String name;
  String barcode;
  double price;
  double qty;
  _Line(this.name, this.barcode, this.price, this.qty);
  double get total => price * qty;
}

class _PosScreenState extends State<PosScreen> {
  final List<_Line> _cart = [];
  List<Map<String, dynamic>> _customers = [];
  List<Map<String, dynamic>> _browse = [];
  int _customerId = 0;
  String _method = 'cash';
  String _cat = '';
  bool _grid = true;
  bool _busy = false;
  String? _cartKey;
  String _shop = '';
  final _bc = TextEditingController();
  final _paid = TextEditingController();
  final _disc = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadCustomers();
    _loadBrowse();
    SessionManager.load().then((s) {
      if (mounted) setState(() => _shop = s.shop);
    });
  }

  @override
  void dispose() {
    _bc.dispose();
    _paid.dispose();
    _disc.dispose();
    super.dispose();
  }

  double get _discount => double.tryParse(_disc.text) ?? 0;
  double get _paidVal => double.tryParse(_paid.text) ?? 0;
  double get _subtotal => _cart.fold(0.0, (t, l) => t + l.total);
  double get _grand {
    final g = _subtotal - _discount;
    return g < 0 ? 0 : g;
  }

  String get _customerName {
    for (final c in _customers) {
      if (numI(c['id']) == _customerId) return (c['name'] ?? '').toString();
    }
    return '';
  }

  Future<void> _loadCustomers() async {
    try {
      final json =
          await GsmApi.get('customers_list', {'page': '1', 'per_page': '200'});
      if (!mounted) return;
      setState(() {
        _customers = ((json['customers'] ?? []) as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      });
    } catch (_) {
      // Cash-only POS when the customer list cannot load.
    }
  }

  Future<void> _loadBrowse() async {
    try {
      final json =
          await GsmApi.get('inventory_list', {'page': '1', 'per_page': '100'});
      if (!mounted) return;
      setState(() {
        _browse = ((json['inventory'] ?? []) as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      });
    } catch (_) {
      // Browse stays empty; barcode/search still work.
    }
  }

  void _addToCart(String name, String barcode, double price) {
    setState(() {
      for (final l in _cart) {
        final same = barcode.isNotEmpty
            ? l.barcode == barcode
            : (l.barcode.isEmpty && l.name == name);
        if (same) {
          l.qty += 1;
          return;
        }
      }
      _cart.add(_Line(name, barcode, price, 1));
    });
  }

  Future<void> _addBarcode(String bc) async {
    try {
      final json =
          await GsmApi.get('inventory_barcode_lookup', {'barcode': bc});
      if (!mounted) return;
      final item = (json['item'] ?? {}) as Map<String, dynamic>;
      if (numI(item['id']) == 0) {
        snack(context, 'الصنف غير موجود بالمخزون');
        return;
      }
      _addToCart((item['product_name'] ?? bc).toString(), bc,
          numD(item['selling_price']));
      _bc.clear();
    } on ApiException catch (e) {
      if (mounted) snack(context, e.message);
    } catch (_) {
      if (mounted) snack(context, 'خطأ في الاتصال');
    }
  }

  Future<void> _scan() async {
    final bc = await scanBarcode(context);
    if (bc == null || bc.isEmpty || !mounted) return;
    _addBarcode(bc);
  }

  void _openSearch() {
    showAppSheet(
      context,
      title: 'بحث عن صنف',
      icon: Icons.search_rounded,
      child: _ItemSearch(onPick: (it) {
        _addToCart((it['product_name'] ?? '').toString(),
            (it['barcode'] ?? '').toString(), numD(it['selling_price']));
      }),
    );
  }

  String _methodLabel() {
    switch (_method) {
      case 'card':
        return 'بطاقة';
      case 'bank':
        return 'تحويل';
      case 'credit':
        return 'آجل';
      default:
        return 'نقدي';
    }
  }

  Future<void> _checkout() async {
    if (_cart.isEmpty) {
      snack(context, 'السلة فارغة');
      return;
    }
    final grand = _grand;
    if (_method != 'credit' && grand > 0 && _paidVal <= 0) {
      snack(context, 'أدخل المبلغ المدفوع');
      return;
    }
    if (_method == 'credit' && _customerId == 0) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('تأكيد'),
          content: const Text('بيع آجل لزبون نقدي بدون اسم؟'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('متابعة')),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final body = <String, dynamic>{
        'items': [
          for (final l in _cart)
            {
              'product_name': l.name,
              'barcode': l.barcode,
              'quantity': l.qty,
              'unit_price': l.price,
            }
        ],
        'date': todayIso(),
        'payment_method': _method,
        'paid_amount': _paidVal,
        'discount_value': _discount,
        // One key per cart: if the response is lost (timeout) and the
        // cashier retries, the server returns the SAME invoice instead
        // of creating a duplicate sale.
        'idempotency_key':
            _cartKey ??= DateTime.now().millisecondsSinceEpoch.toString(),
      };
      if (_customerId > 0) body['customer_id'] = _customerId;
      final json = await GsmApi.post('sale_invoice_create', {}, body);
      if (!mounted) return;
      final receipt = ReceiptData(
        shop: _shop.isEmpty ? 'GSMARB' : _shop,
        title: 'فاتورة بيع',
        invoiceNo: '${(json['invoice_no'] ?? '').toString()}',
        date: DateTime.now().toString().substring(0, 16),
        customer: _customerName,
        items: [
          for (final l in _cart)
            ReceiptItem(name: l.name, qty: l.qty, price: l.price),
        ],
        discount: _discount,
        paid: _paidVal,
        method: _methodLabel(),
      );
      final page = SaleSuccessPage(
        total: grand,
        invoiceNo: (json['invoice_no'] ?? '').toString(),
        invoiceId: numI(json['id']),
        creditWarning: (json['credit_warning'] ?? '').toString(),
        receipt: receipt,
      );
      setState(() {
        _busy = false;
        _cart.clear();
        _cartKey = null;
        _paid.clear();
        _disc.clear();
        _customerId = 0;
      });
      if (!mounted) return;
      await Navigator.push(
          context, MaterialPageRoute(builder: (_) => page));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      snack(context,
          e.code == -1
              ? 'انقطع الاتصال — راجع قائمة الفواتير قبل إعادة البيع'
              : e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      snack(context, 'حدث خطأ — لم يتم البيع');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('نقطة البيع')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: Column(children: [
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _bc,
                  decoration: const InputDecoration(
                    labelText: 'باركود / بحث سريع',
                    prefixIcon: Icon(Icons.qr_code_rounded),
                  ),
                  onSubmitted: (v) {
                    final bc = v.trim();
                    if (bc.isNotEmpty) _addBarcode(bc);
                  },
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _scan,
                icon: const Icon(Icons.qr_code_scanner_rounded),
                tooltip: 'مسح بالكاميرا',
              ),
              const SizedBox(width: 6),
              IconButton.filledTonal(
                onPressed: _openSearch,
                icon: const Icon(Icons.search_rounded),
                tooltip: 'بحث بالاسم',
              ),
            ]),
            const SizedBox(height: 10),
            DropdownButtonFormField<int>(
              value: _customerId,
              decoration: const InputDecoration(
                labelText: 'العميل',
                prefixIcon: Icon(Icons.person_rounded),
              ),
              items: [
                const DropdownMenuItem(
                    value: 0, child: Text('— زبون نقدي —')),
                for (final c in _customers)
                  DropdownMenuItem(
                      value: numI(c['id']),
                      child: Text((c['name'] ?? '').toString())),
              ],
              onChanged: (v) => setState(() => _customerId = v ?? 0),
            ),
          ]),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            children: [
              _browseSection(context),
              const SizedBox(height: 6),
              _cartSection(context),
              const SizedBox(height: 12),
              _payCard(context),
            ],
          ),
        ),
        _checkoutBar(context),
      ]),
    );
  }

  // ───────────────────────── browse ─────────────────────────

  List<String> get _cats {
    final seen = <String>[];
    for (final it in _browse) {
      final c = (it['category'] ?? '').toString().trim();
      if (c.isNotEmpty && !seen.contains(c)) seen.add(c);
    }
    return seen;
  }

  List<Map<String, dynamic>> get _filtered => _cat.isEmpty
      ? _browse
      : _browse
          .where((e) => (e['category'] ?? '').toString() == _cat)
          .toList();

  Widget _browseSection(BuildContext context) {
    if (_browse.isEmpty) return const SizedBox.shrink();
    final cats = _cats;
    final items = _filtered;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Expanded(child: SectionHead('المنتجات')),
          IconButton(
            onPressed: () => setState(() => _grid = !_grid),
            icon: Icon(_grid
                ? Icons.view_list_rounded
                : Icons.grid_view_rounded),
            tooltip: _grid ? 'عرض قائمة' : 'عرض شبكة',
          ),
        ]),
        if (cats.length > 1)
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    label: const Text('الكل'),
                    selected: _cat.isEmpty,
                    onSelected: (_) => setState(() => _cat = ''),
                  ),
                ),
                for (final c in cats)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: ChoiceChip(
                      label: Text(c),
                      selected: _cat == c,
                      onSelected: (_) => setState(() => _cat = c),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text('لا توجد منتجات في هذا القسم',
                style: TextStyle(color: Demo.muted(context))),
          )
        else if (_grid)
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount:
                  MediaQuery.sizeOf(context).width >= 600 ? 3 : 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.98,
            ),
            itemCount: items.length,
            itemBuilder: (ctx, i) => _productCard(ctx, items[i]),
          )
        else
          Column(children: [
            for (final it in items) _productRow(context, it),
          ]),
      ],
    );
  }

  Widget _stockPill(BuildContext context, double q) {
    final inStock = q > 0;
    final c = inStock ? Demo.ok(context) : Demo.bad(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(inStock ? 'متوفر: ${qty(q)}' : 'نفد',
          style: TextStyle(
              fontSize: 10.5, fontWeight: FontWeight.w800, color: c)),
    );
  }

  Widget _productCard(BuildContext context, Map<String, dynamic> it) {
    final name = (it['product_name'] ?? '').toString();
    final price = numD(it['selling_price']);
    final q = numD(it['quantity']);
    final cs = Theme.of(context).colorScheme;
    final palette = <Color>[
      Demo.primary(context),
      cs.tertiary,
      Demo.warn(context),
      Demo.ok(context),
      cs.secondary,
    ];
    final c = palette[name.hashCode.abs() % palette.length];
    return AppCard(
      padding: const EdgeInsets.all(10),
      onTap: () =>
          _addToCart(name, (it['barcode'] ?? '').toString(), price),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: c.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(
              child: Text(
                name.isEmpty ? '؟' : String.fromCharCode(name.runes.first),
                style: TextStyle(
                    fontSize: 19, fontWeight: FontWeight.w800, color: c),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Text(name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontWeight: FontWeight.w700, fontSize: 13.5)),
          ),
          Row(children: [
            Expanded(child: Figure(money(price), size: 14)),
            _stockPill(context, q),
          ]),
        ],
      ),
    );
  }

  Widget _productRow(BuildContext context, Map<String, dynamic> it) {
    final name = (it['product_name'] ?? '').toString();
    final price = numD(it['selling_price']);
    final q = numD(it['quantity']);
    return RowTile(
      icon: Icons.inventory_2_rounded,
      title: name,
      subtitle:
          '${money(price)} • ${q > 0 ? 'متوفر: ${qty(q)}' : 'نفد'}',
      trailing: Icon(Icons.add_circle_rounded,
          color: Demo.primary(context)),
      onTap: () =>
          _addToCart(name, (it['barcode'] ?? '').toString(), price),
    );
  }

  // ───────────────────────── cart + payment ─────────────────────────

  Widget _cartSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHead('السلة'),
        if (_cart.isEmpty)
          AppCard(
            child: Row(children: [
              Icon(Icons.shopping_cart_outlined,
                  color: Demo.muted(context)),
              const SizedBox(width: 10),
              Expanded(
                child: Text('السلة فارغة — امسح أو اضغط منتجًا لإضافته',
                    style: TextStyle(color: Demo.muted(context))),
              ),
            ]),
          )
        else
          for (var i = 0; i < _cart.length; i++) _cartRow(context, i),
      ],
    );
  }

  Widget _miniBtn(IconData icon, VoidCallback onTap) {
    return IconButton(
      icon: Icon(icon, size: 18),
      constraints: const BoxConstraints.tightFor(width: 30, height: 30),
      padding: EdgeInsets.zero,
      onPressed: onTap,
    );
  }

  Widget _cartRow(BuildContext context, int i) {
    final l = _cart[i];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(l.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 14)),
                Text('${money(l.price)} × ${qty(l.qty)}',
                    style: TextStyle(
                        fontSize: 12, color: Demo.muted(context))),
              ],
            ),
          ),
          _miniBtn(
              Icons.remove_rounded,
              () => setState(() {
                    l.qty -= 1;
                    if (l.qty <= 0) _cart.removeAt(i);
                  })),
          SizedBox(
            width: 30,
            child: Text(qty(l.qty),
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
          _miniBtn(Icons.add_rounded, () => setState(() => l.qty += 1)),
          IconButton(
            icon: Icon(Icons.delete_outline_rounded,
                color: Demo.bad(context), size: 20),
            onPressed: () => setState(() => _cart.removeAt(i)),
          ),
          SizedBox(
            width: 74,
            child: Text(money(l.total),
                textAlign: TextAlign.end,
                style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ]),
      ),
    );
  }

  Widget _payCard(BuildContext context) {
    final change = _paidVal - _grand;
    final due = _grand - _paidVal;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Text('المجموع', style: TextStyle(color: Demo.muted(context))),
            const Spacer(),
            Figure(money(_subtotal), size: 16),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _disc,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'خصم'),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _paid,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'المدفوع'),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final m in const [
                ['cash', 'نقدي'],
                ['card', 'بطاقة'],
                ['bank', 'تحويل'],
                ['credit', 'آجل'],
              ])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    label: Text(m[1]),
                    selected: _method == m[0],
                    onSelected: (_) => setState(() => _method = m[0]),
                  ),
                ),
            ]),
          ),
          const Divider(height: 20),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            const Text('الإجمالي',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const Spacer(),
            Figure(money(_grand), size: 26),
          ]),
          if (_cart.isNotEmpty && change > 0.005)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text('الباقي: ${money(change)}',
                  style: TextStyle(
                      color: Demo.ok(context),
                      fontWeight: FontWeight.w700,
                      fontSize: 13)),
            ),
          if (_cart.isNotEmpty && due > 0.005)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text('المستحق: ${money(due)}',
                  style: TextStyle(
                      color: Demo.warn(context),
                      fontWeight: FontWeight.w700,
                      fontSize: 13)),
            ),
        ],
      ),
    );
  }

  Widget _checkoutBar(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Demo.panel(context),
        border:
            Border(top: BorderSide(color: Demo.hairline(context))),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: ValueListenableBuilder<Perms>(
            valueListenable: PermsStore.current,
            builder: (_, perms, __) {
              final allowed = perms.canAdd('purchases_sales');
              return SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 52)),
                  onPressed:
                      (_busy || !allowed) ? null : _checkout,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.check_rounded),
                  label: Text(allowed
                      ? 'إتمام البيع'
                      : 'إتمام البيع (غير مسموح)'),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Post-sale success screen: confirmation, total, invoice number, and
/// the follow-up actions (print / WhatsApp / new sale). The cart was
/// already reset before this page is pushed, so popping lands on a
/// fresh POS either way.
class SaleSuccessPage extends StatelessWidget {
  final double total;
  final String invoiceNo;
  final int invoiceId;
  final String creditWarning;
  final ReceiptData receipt;
  const SaleSuccessPage({
    super.key,
    required this.total,
    required this.invoiceNo,
    required this.invoiceId,
    required this.creditWarning,
    required this.receipt,
  });

  Future<void> _sendWhatsapp(BuildContext context) async {
    try {
      await GsmApi.post('invoice_whatsapp_send',
          {'id': '$invoiceId'}, {'id': '$invoiceId'});
      if (context.mounted) snack(context, 'تم الإرسال عبر واتساب');
    } on ApiException catch (e) {
      if (context.mounted) snack(context, e.message);
    } catch (_) {
      if (context.mounted) snack(context, 'خطأ في الاتصال');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('تم البيع')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(children: [
            const Spacer(),
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: Demo.ok(context).withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.check_rounded,
                  size: 56, color: Demo.ok(context)),
            ),
            const SizedBox(height: 16),
            Text('تم البيع بنجاح',
                style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 8),
            Figure(money(total), size: 40),
            if (invoiceNo.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('فاتورة رقم $invoiceNo',
                  style: TextStyle(
                      fontSize: 15, color: Demo.muted(context))),
            ],
            if (creditWarning.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cs.errorContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(children: [
                  Icon(Icons.warning_amber_rounded,
                      size: 20, color: cs.onErrorContainer),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Text(creditWarning,
                          style:
                              TextStyle(color: cs.onErrorContainer))),
                ]),
              ),
            ],
            const Spacer(),
            if (invoiceId > 0) ...[
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 52)),
                  onPressed: () => _sendWhatsapp(context),
                  icon: const Icon(Icons.chat_rounded),
                  label: const Text('إرسال الفاتورة واتساب'),
                ),
              ),
              const SizedBox(height: 10),
            ],
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 52)),
                  onPressed: () => showReceiptPreview(context, receipt),
                  icon: const Icon(Icons.print_rounded),
                  label: const Text('طباعة'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 52)),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('بيع جديد'),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Search-by-name sheet content: queries `inventory_list` with `q` and
/// adds the picked item to the cart.
class _ItemSearch extends StatefulWidget {
  final void Function(Map<String, dynamic>) onPick;
  const _ItemSearch({required this.onPick});
  @override
  State<_ItemSearch> createState() => _ItemSearchState();
}

class _ItemSearchState extends State<_ItemSearch> {
  final _q = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  bool _loading = false;
  bool _searched = false;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final q = _q.text.trim();
    if (q.isEmpty) return;
    setState(() => _loading = true);
    try {
      final json = await GsmApi.get(
          'inventory_list', {'q': q, 'page': '1', 'per_page': '20'});
      if (!mounted) return;
      setState(() {
        _results = ((json['inventory'] ?? []) as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _loading = false;
        _searched = true;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      snack(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      snack(context, 'خطأ في الاتصال');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: TextField(
                controller: _q,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'اسم الصنف أو الباركود',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
                onSubmitted: (_) => _run(),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              onPressed: _loading ? null : _run,
              icon: const Icon(Icons.search_rounded),
            ),
          ]),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_searched && _results.isEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text('لا توجد نتائج',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Demo.muted(context))),
            )
          else
            for (final it in _results)
              RowTile(
                icon: Icons.inventory_2_rounded,
                title: (it['product_name'] ?? '').toString(),
                subtitle: money(numD(it['selling_price'])),
                onTap: () {
                  widget.onPick(it);
                  Navigator.of(context).pop();
                },
              ),
        ],
      ),
    );
  }
}
