import 'package:flutter/material.dart';
import 'util.dart';

/// Design tokens taken 1:1 from the approved design proposal:
/// teal seed #00696D, near-white blue-grey surfaces in light mode,
/// calm green-grey surfaces in dark mode, one filled-card language,
/// radius 12–16, Cairo for headings, IBM Plex Sans Arabic for body.
class Demo {
  // Light
  static const lGround = Color(0xFFF7FAFA);
  static const lPanel = Color(0xFFFFFFFF);
  static const lRaised = Color(0xFFEEF4F4);
  static const lHairline = Color(0xFFE3ECEC);
  static const lInk = Color(0xFF14201E);
  static const lMuted = Color(0xFF5A6B68);
  // Dark
  static const dGround = Color(0xFF0D1514);
  static const dPanel = Color(0xFF16201E);
  static const dRaised = Color(0xFF22312F);
  static const dHairline = Color(0xFF2C3F3B);
  static const dInk = Color(0xFFE6F2F0);
  static const dMuted = Color(0xFF93A8A3);
  // Brand + status (both modes get mode-tuned variants below)
  static const seed = Color(0xFF00696D);
  static const seedContainer = Color(0xFFA8E6E2);
  static const seedDarkInk = Color(0xFF004F52);

  static bool isDark(BuildContext c) =>
      Theme.of(c).brightness == Brightness.dark;
  static Color ground(BuildContext c) => isDark(c) ? dGround : lGround;
  static Color panel(BuildContext c) => isDark(c) ? dPanel : lPanel;
  static Color raised(BuildContext c) => isDark(c) ? dRaised : lRaised;
  static Color hairline(BuildContext c) => isDark(c) ? dHairline : lHairline;
  static Color ink(BuildContext c) => isDark(c) ? dInk : lInk;
  static Color muted(BuildContext c) => isDark(c) ? dMuted : lMuted;
  static Color primary(BuildContext c) =>
      isDark(c) ? const Color(0xFF63D2CB) : seed;
  static Color ok(BuildContext c) =>
      isDark(c) ? const Color(0xFF34D399) : const Color(0xFF0E9F6E);
  static Color bad(BuildContext c) =>
      isDark(c) ? const Color(0xFFF87171) : const Color(0xFFE5484D);
  static Color warn(BuildContext c) =>
      isDark(c) ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
}

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: Demo.seed,
    brightness: brightness,
  );
  final ground = dark ? Demo.dGround : Demo.lGround;
  final panel = dark ? Demo.dPanel : Demo.lPanel;
  final raised = dark ? Demo.dRaised : Demo.lRaised;
  final ink = dark ? Demo.dInk : Demo.lInk;
  final muted = dark ? Demo.dMuted : Demo.lMuted;

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: ground,
    fontFamily: 'IBMPlexSansArabic',
    fontFamilyFallback: const ['Cairo'],
  );

  TextStyle cairo(TextStyle? s, {double? size, FontWeight? w, Color? color}) =>
      (s ?? const TextStyle()).copyWith(
        fontFamily: 'Cairo',
        fontFamilyFallback: const ['IBMPlexSansArabic'],
        fontSize: size,
        fontWeight: w,
        color: color,
        letterSpacing: 0,
      );

  return base.copyWith(
    textTheme: base.textTheme.copyWith(
      headlineMedium: cairo(base.textTheme.headlineMedium,
          size: 26, w: FontWeight.w800, color: ink),
      titleLarge:
          cairo(base.textTheme.titleLarge, size: 20, w: FontWeight.w800, color: ink),
      titleMedium: cairo(base.textTheme.titleMedium,
          size: 16, w: FontWeight.w700, color: ink),
      titleSmall: cairo(base.textTheme.titleSmall,
          size: 14, w: FontWeight.w700, color: ink),
      bodyLarge: base.textTheme.bodyLarge?.copyWith(color: ink, height: 1.6),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(color: ink, height: 1.6),
      bodySmall: base.textTheme.bodySmall?.copyWith(color: muted, height: 1.5),
      labelLarge: base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: ground,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: cairo(null, size: 18, w: FontWeight.w800, color: ink),
    ),
    cardTheme: CardThemeData(
      color: panel,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: raised,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.primary, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide(color: dark ? Demo.dHairline : Demo.lHairline),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide.none,
      backgroundColor: raised,
      selectedColor: scheme.primaryContainer,
      labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: panel,
      indicatorColor: dark ? Demo.dRaised : Demo.seedContainer,
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(
            fontSize: 12, fontWeight: FontWeight.w700, color: ink),
      ),
      iconTheme: WidgetStatePropertyAll(IconThemeData(color: ink)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titleTextStyle: cairo(null, size: 17, w: FontWeight.w800, color: ink),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    dividerColor: dark ? Demo.dHairline : Demo.lHairline,
  );
}

// ───────────────────────── shared widgets ─────────────────────────

/// The one filled card of the design language.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? fill;
  const AppCard(
      {super.key,
      required this.child,
      this.padding = const EdgeInsets.all(14),
      this.onTap,
      this.fill});

  @override
  Widget build(BuildContext context) {
    final dark = Demo.isDark(context);
    final box = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: fill ?? Demo.panel(context),
        borderRadius: BorderRadius.circular(14),
        boxShadow: dark
            ? null
            : const [
                BoxShadow(
                    color: Color(0x0D14201E),
                    blurRadius: 12,
                    offset: Offset(0, 3)),
              ],
      ),
      child: child,
    );
    if (onTap == null) return box;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: box,
    );
  }
}

/// Tonal rounded-square icon used by rows and tiles.
class IconTile extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final double size;
  const IconTile(this.icon, {super.key, this.color, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final c = color ?? Demo.primary(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: c, size: size * 0.52),
    );
  }
}

/// Unified list-row anatomy: icon tile, title, subtitle, trailing.
class RowTile extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  const RowTile(
      {super.key,
      required this.icon,
      this.iconColor,
      required this.title,
      this.subtitle,
      this.trailing,
      this.onTap,
      this.onLongPress});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        onTap: onTap,
        child: InkWell(
          onLongPress: onLongPress,
          child: Row(children: [
            IconTile(icon, color: iconColor),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 15)),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12.5, color: Demo.muted(context))),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 8),
              trailing!,
            ],
          ]),
        ),
      ),
    );
  }
}

/// Status language of the proposal: paid = green, partial/due = amber,
/// in-progress = teal, cancelled/overdue = red. Tonal pill with a dot.
class StatusChip extends StatelessWidget {
  final String status;
  final String? label;
  const StatusChip(this.status, {super.key, this.label});

  static const Map<String, String> _labels = {
    'received': 'تم الاستلام',
    'inprogress': 'جاري العمل',
    'waitingparts': 'انتظار قطع',
    'done': 'تم الإصلاح',
    'delivered': 'تم التسليم',
    'canceled': 'ملغي',
    'cancelled': 'ملغي',
    'paid': 'مدفوعة',
    'partial': 'متبقي',
    'unpaid': 'غير مدفوعة',
  };
  static const Set<String> _positive = {
    'paid', 'done', 'delivered', 'completed', 'complete',
    'مدفوعة', 'تم الإصلاح', 'تم التسليم', 'متوفر',
  };
  static const Set<String> _progress = {'inprogress', 'processing', 'جاري العمل'};
  static const Set<String> _warning = {
    'received', 'waitingparts', 'partial', 'pending', 'unpaid',
    'تم الاستلام', 'انتظار قطع', 'متبقي', 'غير مدفوعة', 'منخفض',
  };
  static const Set<String> _danger = {'canceled', 'cancelled', 'ملغي', 'متأخر'};

  @override
  Widget build(BuildContext context) {
    final key = status.trim().toLowerCase();
    final Color c;
    if (_positive.contains(key)) {
      c = Demo.ok(context);
    } else if (_progress.contains(key)) {
      c = Demo.primary(context);
    } else if (_warning.contains(key)) {
      c = Demo.warn(context);
    } else if (_danger.contains(key)) {
      c = Demo.bad(context);
    } else {
      c = Demo.muted(context);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label ?? _labels[key] ?? status,
            style:
                TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c)),
      ]),
    );
  }
}

/// Big tabular figure (money/numbers always Western digits).
class Figure extends StatelessWidget {
  final String text;
  final double size;
  final Color? color;
  const Figure(this.text, {super.key, this.size = 22, this.color});

  @override
  Widget build(BuildContext context) {
    return Text(text,
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w800,
          color: color ?? Demo.ink(context),
          fontFeatures: const [FontFeature.tabularFigures()],
        ));
  }
}

class SectionHead extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  const SectionHead(this.title, {super.key, this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, top: 4),
      child: Row(children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const Spacer(),
        if (actionLabel != null)
          TextButton(onPressed: onAction, child: Text(actionLabel!)),
      ]),
    );
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key});
  @override
  Widget build(BuildContext context) =>
      const Center(child: CircularProgressIndicator());
}

class EmptyView extends StatelessWidget {
  final IconData icon;
  final String text;
  const EmptyView(this.icon, this.text, {super.key});
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          IconTile(icon, size: 64, color: Demo.muted(context)),
          const SizedBox(height: 12),
          Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(color: Demo.muted(context), fontSize: 15)),
        ]),
      ),
    );
  }
}

class ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const ErrorView(this.message, {super.key, required this.onRetry});
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          IconTile(Icons.cloud_off_rounded,
              size: 64, color: Demo.bad(context)),
          const SizedBox(height: 12),
          Text(message,
              textAlign: TextAlign.center,
              style: TextStyle(color: Demo.muted(context), fontSize: 15)),
          const SizedBox(height: 12),
          FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('إعادة المحاولة')),
        ]),
      ),
    );
  }
}

/// Modal sheet with the design's frame: handle, Cairo title, scrollable body.
Future<T?> showAppSheet<T>(BuildContext context,
    {required String title, required Widget child, IconData? icon}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.92),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 10),
          Container(
            width: 42,
            height: 5,
            decoration: BoxDecoration(
              color: Demo.muted(ctx).withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(children: [
              if (icon != null) ...[
                IconTile(icon, size: 36),
                const SizedBox(width: 10),
              ],
              Expanded(
                  child: Text(title,
                      style: Theme.of(ctx).textTheme.titleLarge)),
            ]),
          ),
          Flexible(child: SingleChildScrollView(child: child)),
        ]),
      ),
    ),
  );
}

void snack(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(msg)));
}

/// Money with the currency word, e.g. `1,250.00 جنيه`.
String moneyFull(num v) => '${money(v)} جنيه';
