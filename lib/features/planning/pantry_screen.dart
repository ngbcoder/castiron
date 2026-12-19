// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/app_database.dart';
import '../../data/database_provider.dart';
import '../../data/tables.dart';
import '../../theme/app_motion.dart';
import '../../theme/palette.dart';
import 'barcode_scanner_screen.dart';
import 'pantry_service.dart';

/// Multi-zone pantry inventory with expiration freshness rings,
/// barcode scanning, and Open Food Facts name lookup.
class PantryScreen extends ConsumerStatefulWidget {
  const PantryScreen({super.key});

  @override
  ConsumerState<PantryScreen> createState() => _PantryScreenState();
}

class _PantryScreenState extends ConsumerState<PantryScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _quantityController = TextEditingController(
    text: '1',
  );
  final TextEditingController _unitController = TextEditingController();
  final TextEditingController _barcodeController = TextEditingController();
  final DateFormat _dateFormat = DateFormat('yyyy-MM-dd');
  final DateFormat _displayFormat = DateFormat('MMM d, yyyy');

  StorageZone _zone = StorageZone.fridge;
  DateTime? _expiry;
  OffProduct? _offProduct;
  bool _lookingUp = false;
  bool _saving = false;

  @override
  void dispose() {
    _nameController.dispose();
    _quantityController.dispose();
    _unitController.dispose();
    _barcodeController.dispose();
    super.dispose();
  }

  Future<void> _scanBarcode() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (context) => const BarcodeScannerScreen()),
    );
    if (code == null || !mounted) return;
    setState(() => _barcodeController.text = code);
    CastironHaptics.checkboxToggle();
    await _lookupBarcode();
  }

  Future<void> _lookupBarcode() async {
    final barcode = _barcodeController.text.trim();
    if (barcode.isEmpty || _lookingUp) return;
    setState(() => _lookingUp = true);
    final messenger = ScaffoldMessenger.of(context);
    final product = await ref
        .read(pantryServiceProvider)
        .lookupBarcode(barcode);
    if (!mounted) return;
    setState(() {
      _lookingUp = false;
      _offProduct = product;
    });
    if (product != null) {
      if (_nameController.text.trim().isEmpty) {
        _nameController.text = product.name;
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Found: ${product.name}'
            '${product.brand != null ? ' · ${product.brand}' : ''}'
            '${product.quantityText != null ? ' · ${product.quantityText}' : ''}',
          ),
        ),
      );
    } else {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('No Open Food Facts match for that barcode.'),
        ),
      );
    }
  }

  Future<void> _pickExpiry() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _expiry ?? DateTime.now().add(const Duration(days: 7)),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _expiry = picked);
    }
  }

  Future<void> _addItem(String householdId) async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Give the item a name first.')),
      );
      return;
    }
    final quantity = double.tryParse(_quantityController.text.trim()) ?? 1;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(pantryServiceProvider)
          .addItem(
            householdId: householdId,
            name: name,
            quantity: quantity,
            unit: _unitController.text.trim(),
            zone: _zone,
            expirationDate: _expiry == null
                ? null
                : _dateFormat.format(_expiry!),
            barcode: _barcodeController.text.trim().isEmpty
                ? null
                : _barcodeController.text.trim(),
          );
      if (!mounted) return;
      setState(() {
        _nameController.clear();
        _unitController.clear();
        _barcodeController.clear();
        _expiry = null;
        _offProduct = null;
      });
      CastironHaptics.checkboxToggle();
      messenger.showSnackBar(
        SnackBar(content: Text('Added $name to the pantry.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final householdId = ref.watch(currentHouseholdIdProvider);
    final db = ref.watch(databaseProvider);
    final service = ref.read(pantryServiceProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Pantry')),
      body: StreamBuilder<List<PantryItem>>(
        stream: db.pantryDao.watchPantryItems(householdId),
        builder: (context, snapshot) {
          final items = snapshot.data ?? [];
          final byZone = <StorageZone, List<PantryItem>>{
            for (final zone in StorageZone.values) zone: [],
          };
          for (final item in items) {
            final zone = StorageZone.values.firstWhere(
              (z) => z == item.storageZone,
              orElse: () => StorageZone.cupboard,
            );
            byZone[zone]!.add(item);
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              _addForm(context, theme, scheme, householdId),
              const SizedBox(height: 8),
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 40),
                  child: Column(
                    children: [
                      Icon(
                        Icons.inventory_2_outlined,
                        size: 48,
                        color: scheme.primary,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Your pantry is empty.',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Add items by zone above — scan a barcode to '
                        'auto-fill the name from Open Food Facts.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              for (final zone in StorageZone.values)
                if (byZone[zone]!.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 20, bottom: 8),
                    child: Text(
                      _zoneLabel(zone).toUpperCase(),
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: scheme.onSurfaceVariant,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  for (final item in byZone[zone]!) _itemTile(item, service),
                ],
            ],
          );
        },
      ),
    );
  }

  String _zoneLabel(StorageZone zone) => switch (zone) {
    StorageZone.fridge => 'Fridge',
    StorageZone.freezer => 'Freezer',
    StorageZone.cupboard => 'Cupboard',
    StorageZone.spice => 'Spice Rack',
  };

  Widget _addForm(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
    String householdId,
  ) {
    InputDecoration decoration(String label, {IconData? icon}) {
      return InputDecoration(
        labelText: label,
        prefixIcon: icon == null ? null : Icon(icon),
        filled: true,
        fillColor: scheme.surfaceContainerLowest,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _nameController,
          decoration: decoration('Item name', icon: Icons.inventory_2_outlined),
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _quantityController,
                decoration: decoration('Qty'),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _unitController,
                decoration: decoration('Unit (g, ml,…)'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<StorageZone>(
          initialValue: _zone,
          decoration: decoration('Zone'),
          items: [
            for (final zone in StorageZone.values)
              DropdownMenuItem(value: zone, child: Text(_zoneLabel(zone))),
          ],
          onChanged: (zone) {
            if (zone != null) setState(() => _zone = zone);
          },
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pickExpiry,
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(
                  _expiry == null
                      ? 'Expiry: none'
                      : 'Expires ${_displayFormat.format(_expiry!)}',
                ),
              ),
            ),
            const SizedBox(width: 12),
            IconButton.filledTonal(
              onPressed: _scanBarcode,
              icon: const Icon(Icons.barcode_reader),
              tooltip: 'Scan barcode',
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _barcodeController,
                decoration: decoration('Barcode (optional)'),
                keyboardType: TextInputType.number,
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: _lookingUp ? null : _lookupBarcode,
              child: _lookingUp
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Look up'),
            ),
          ],
        ),
        if (_offProduct != null) ...[
          const SizedBox(height: 8),
          Text(
            'Open Food Facts: ${_offProduct!.name}'
            '${_offProduct!.brand != null ? ' · ${_offProduct!.brand}' : ''}'
            '${_offProduct!.quantityText != null ? ' · ${_offProduct!.quantityText}' : ''}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _saving ? null : () => _addItem(householdId),
          icon: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.add),
          label: const Text('Add to pantry'),
          style: FilledButton.styleFrom(
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),
      ],
    );
  }

  Widget _itemTile(PantryItem item, PantryService service) {
    final theme = Theme.of(context);
    final freshness = freshnessFor(item.expirationDate);
    final days = daysUntilExpiry(item.expirationDate);
    final (ringColor, ringValue) = switch (freshness) {
      Freshness.fresh => (
        CastironColors.sage,
        ((days ?? 14) / 14).clamp(0.08, 1.0),
      ),
      Freshness.soon => (
        CastironColors.saffron,
        ((days ?? 0) / 14).clamp(0.08, 1.0),
      ),
      Freshness.expired => (Theme.of(context).colorScheme.error, 1.0),
      Freshness.none => (Theme.of(context).colorScheme.outline, 0.0),
    };
    final qtyText = item.quantity == item.quantity.roundToDouble()
        ? item.quantity.toInt().toString()
        : item.quantity.toStringAsFixed(1);
    final subtitleParts = [
      item.unit.isEmpty ? qtyText : '$qtyText ${item.unit}',
      item.expirationDate == null
          ? 'No expiry'
          : 'Expires ${item.expirationDate}',
      if (item.barcode != null && item.barcode!.isNotEmpty) item.barcode!,
    ];

    return ListTile(
      leading: SizedBox(
        width: 44,
        height: 44,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CircularProgressIndicator(
              value: ringValue,
              strokeWidth: 4,
              backgroundColor: ringColor.withValues(alpha: 0.15),
              valueColor: AlwaysStoppedAnimation(ringColor),
            ),
            Text(
              days == null
                  ? '–'
                  : days < 0
                  ? '!'
                  : '$days',
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: ringColor,
              ),
            ),
          ],
        ),
      ),
      title: Text(item.name),
      subtitle: Text(subtitleParts.join(' • ')),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.remove_circle_outline),
            tooltip: 'Use one',
            onPressed: () => service.adjustQuantity(item, -1),
          ),
          IconButton(
            icon: const Icon(Icons.add_circle_outline),
            tooltip: 'Add one',
            onPressed: () => service.adjustQuantity(item, 1),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Discard',
            onPressed: () => service.deleteItem(item),
          ),
        ],
      ),
    );
  }
}
