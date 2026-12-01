import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Pushes the camera barcode scanner and pops with the first detected
/// barcode value. Returns null when the user cancels/backs out.
Future<String?> scanBarcode(BuildContext context) {
  return Navigator.push<String>(
    context,
    MaterialPageRoute(builder: (_) => const _ScannerPage()),
  );
}

class _ScannerPage extends StatefulWidget {
  const _ScannerPage();
  @override
  State<_ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<_ScannerPage> {
  final _ctl = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.all],
  );
  bool _done = false;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture cap) {
    if (_done) return;
    for (final b in cap.barcodes) {
      final v = (b.rawValue ?? '').trim();
      if (v.isEmpty) continue;
      _done = true;
      Navigator.pop(context, v);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مسح الباركود'),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: 'إلغاء',
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Stack(children: [
        MobileScanner(
          controller: _ctl,
          onDetect: _onDetect,
          errorBuilder: (ctx, err) => const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('تعذر فتح الكاميرا — تأكد من منح إذن الكاميرا',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white)),
            ),
          ),
        ),
        Center(
          child: Container(
            width: 260,
            height: 180,
            decoration: BoxDecoration(
              border: Border.all(
                  color: Colors.white.withValues(alpha: 0.85), width: 2),
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton.filled(
                  onPressed: () => _ctl.toggleTorch(),
                  icon: const Icon(Icons.flashlight_on_rounded),
                  tooltip: 'فلاش',
                ),
                const SizedBox(width: 12),
                IconButton.filled(
                  onPressed: () => _ctl.switchCamera(),
                  icon: const Icon(Icons.cameraswitch_rounded),
                  tooltip: 'تبديل الكاميرا',
                ),
                const SizedBox(width: 12),
                IconButton.filled(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                  tooltip: 'إلغاء',
                ),
              ],
            ),
          ),
        ),
      ]),
    );
  }
}
