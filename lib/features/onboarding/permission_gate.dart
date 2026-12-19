// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../shell/app_shell.dart';

/// Three kitchen-critical permissions, requested contextually with plain
/// explanations instead of a scary install-time wall.
class PermissionGate extends StatefulWidget {
  const PermissionGate({super.key});

  @override
  State<PermissionGate> createState() => _PermissionGateState();
}

class _PermissionGateState extends State<PermissionGate> {
  final Map<Permission, PermissionStatus> _status = {};
  bool _requesting = false;

  static const _kDoneKey = 'castiron_permission_gate_done';

  @override
  void initState() {
    super.initState();
    _maybeSkipToAppShell();
    _refresh();
  }

  Future<void> _maybeSkipToAppShell() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    if (prefs.getBool(_kDoneKey) == true) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const AppShell()),
          );
        }
      });
    }
  }

  Future<void> _markDoneAndContinue() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kDoneKey, true);
    if (!mounted) return;
    Navigator.of(context)
        .pushReplacement(MaterialPageRoute(builder: (_) => const AppShell()));
  }

  Future<void> _refresh() async {
    final perms = [
      Permission.notification,
      Permission.microphone,
      Permission.scheduleExactAlarm,
    ];
    final fetched = <Permission, PermissionStatus>{};
    for (final p in perms) {
      fetched[p] = await p.status;
    }
    if (!mounted) return;
    setState(() {
      _status.clear();
      _status.addAll(fetched);
    });
  }

  Future<void> _grant(Permission p) async {
    setState(() => _requesting = true);
    try {
      final status = await p.request();
      if (!mounted) return;
      setState(() {
        _status[p] = status;
        _requesting = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _requesting = false);
    }
  }

  Future<void> _openExactAlarmSettings() async {
    try {
      await launchUrl(
        Uri.parse('android.settings.REQUEST_SCHEDULE_EXACT_ALARM'),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      await openAppSettings();
    }
    await _refresh();
  }

  bool get _allGranted =>
      _status.isNotEmpty && _status.values.every((s) => s.isGranted);

  Widget _card({
    required IconData icon,
    required String title,
    required String explanation,
    required String grantLabel,
    required VoidCallback onGrant,
    required String deniedLabel,
    required VoidCallback onDenied,
    required bool granted,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: granted
                      ? scheme.secondaryContainer
                      : scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  icon,
                  color: granted
                      ? scheme.onSecondaryContainer
                      : scheme.onSurfaceVariant,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      explanation,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisSize: MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  granted ? 'Granted' : 'Not granted',
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: granted ? scheme.secondary : scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (_requesting)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else if (granted)
                OutlinedButton(
                  onPressed: null,
                  style: OutlinedButton.styleFrom(
                    side: BorderSide.none,
                    backgroundColor: Colors.transparent,
                    padding: EdgeInsets.zero,
                  ),
                  child: Text(
                    grantLabel,
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                )
              else
                FilledButton.tonal(
                  onPressed: onGrant,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: Text(grantLabel, style: const TextStyle(fontSize: 12)),
                ),
              if (!granted)
                TextButton(
                  onPressed: onDenied,
                  child: const Text('Open settings'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Permissions for cooking')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [scheme.primary, scheme.tertiary],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Center(
                      child: Text('🔔', style: TextStyle(fontSize: 32)),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Permissions Castiron needs',
                    style: theme.textTheme.headlineLarge?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Each is optional — Castiron still works offline without them — '
                    'but granting them unlocks timers that fire with the screen '
                    'off, voice step control, and Cook Mode alerts.',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 24),
                  _card(
                    icon: Icons.notifications_outlined,
                    title: 'Notifications',
                    explanation:
                        'Shows Cook Mode timer-due alerts ("Pasta · Step 2 is '
                        'ready") even when the app is in the background.',
                    grantLabel: 'Grant notifications',
                    onGrant: () => _grant(Permission.notification),
                    deniedLabel: 'Open settings',
                    onDenied: openAppSettings,
                    granted:
                        _status[Permission.notification]?.isGranted ?? false,
                  ),
                  const SizedBox(height: 12),
                  _card(
                    icon: Icons.access_alarm_outlined,
                    title: 'Exact alarms',
                    explanation:
                        'Lets timers go off precisely while the screen is off or '
                        'the phone is dozing — required for Cook Mode countdowns.',
                    grantLabel: 'Allow exact alarms',
                    onGrant: () => _grant(Permission.scheduleExactAlarm),
                    deniedLabel: 'Open settings',
                    onDenied: _openExactAlarmSettings,
                    granted:
                        _status[Permission.scheduleExactAlarm]?.isGranted ??
                        false,
                  ),
                  const SizedBox(height: 12),
                  _card(
                    icon: Icons.mic_none_outlined,
                    title: 'Microphone',
                    explanation:
                        'Powers hands-free voice macros ("next step", "read '
                        'ingredients") while you cook. Audio is processed '
                        'on-device.',
                    grantLabel: 'Allow microphone',
                    onGrant: () => _grant(Permission.microphone),
                    deniedLabel: 'Open settings',
                    onDenied: openAppSettings,
                    granted: _status[Permission.microphone]?.isGranted ?? false,
                  ),
                  const SizedBox(height: 28),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    alignment: WrapAlignment.start,
                    children: [
                      OutlinedButton(
                        onPressed: _requesting ? null : _markDoneAndContinue,
                        style: OutlinedButton.styleFrom(
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 14,
                          ),
                        ),
                        child: const Text('Continue to Kitchen'),
                      ),
                      const SizedBox(width: 12),
                      if (!_allGranted)
                        TextButton(
                          onPressed: _requesting ? null : _markDoneAndContinue,
                          child: const Text('Skip (local only)'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: TextButton(
                      onPressed: _requesting ? null : _refresh,
                      child: const Text('Re-check status'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
