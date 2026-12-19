// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Camera barcode scanner (ML Kit via mobile_scanner). Pops with the
/// first scanned EAN-8/EAN-13/UPC-A code.
class BarcodeScannerScreen extends StatefulWidget {
  const BarcodeScannerScreen({super.key});

  @override
  State<BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<BarcodeScannerScreen> {
  bool _found = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Scan barcode')),
      body: Stack(
        children: [
          MobileScanner(
            onDetect: (capture) {
              if (_found) return;
              final code = capture.barcodes.firstOrNull?.rawValue;
              if (code != null && code.isNotEmpty) {
                _found = true;
                Navigator.of(context).pop(code);
              }
            },
          ),
          Positioned(
            left: 0,
            right: 0,
            // Clear the system navigation bar (gesture pill or 3-button)
            // instead of a fixed offset that slides underneath it.
            bottom: 16 + MediaQuery.of(context).viewPadding.bottom,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: scheme.inverseSurface,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Point at a barcode (EAN-8 / EAN-13 / UPC-A)',
                  style: TextStyle(color: scheme.onInverseSurface),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
