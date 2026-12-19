// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../shell/app_shell.dart';
import '../../theme/app_motion.dart';
import '../onboarding/permission_gate.dart';
import 'auth_screen.dart';
import 'auth_service.dart';
import 'sync_config.dart';

class SyncOnboardingScreen extends ConsumerStatefulWidget {
  const SyncOnboardingScreen({super.key});

  @override
  ConsumerState<SyncOnboardingScreen> createState() =>
      _SyncOnboardingScreenState();
}

class _SyncOnboardingScreenState extends ConsumerState<SyncOnboardingScreen> {
  final TextEditingController _urlController = TextEditingController();
  bool _isTesting = false;
  String? _testResult;

  @override
  void initState() {
    super.initState();
    final current = ref.read(syncConfigProvider);
    _urlController.text = current.replaceAll('/api/sync', '');
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    final input = _urlController.text.trim();
    if (input.isEmpty) return;

    final targetUrl = input.endsWith('/api/sync') ? input : '$input/api/sync';

    setState(() {
      _isTesting = true;
      _testResult = null;
    });
    CastironHaptics.checkboxToggle();

    try {
      final response = await http
          .post(
            Uri.parse(targetUrl),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer dev-secret-token',
            },
            body: '{"householdId":"onboarding-test","lastSyncAt":0,"mutations":[]}',
          )
          .timeout(const Duration(seconds: 5));

      if (response.statusCode == 200 || response.statusCode == 400) {
        setState(() {
          _testResult = 'Connection successful! Server reached.';
        });
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        // Our edge API rejects the placeholder test token (401/403) —
        // that still proves the server was reached.
        setState(() {
          _testResult =
              'Connection successful! Server reached (test token rejected).';
        });
      } else {
        setState(() {
          _testResult = 'Server responded with status ${response.statusCode}';
        });
      }
    } catch (e) {
      final host = Uri.tryParse(targetUrl)?.host ?? targetUrl;
      final detail = e.toString();
      final String message;
      if (detail.contains('Failed host lookup') ||
          detail.contains('SocketException')) {
        message =
            'Could not reach $host (DNS lookup failed). Check this '
            'device\'s internet connection, then try again.';
      } else if (detail.contains('TimeoutException')) {
        message =
            'Could not reach $host — request timed out. Check the '
            'domain and your connection.';
      } else {
        message = 'Could not reach server: $e';
      }
      setState(() {
        _testResult = message;
      });
    } finally {
      setState(() {
        _isTesting = false;
      });
    }
  }

  Future<void> _markOnboardingComplete() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('castiron_onboarding_complete', true);
  }

  /// Continues past onboarding: straight to the kitchen when the permission
  /// gate was already actioned, otherwise through the permission gate first.
  Future<void> _goToKitchen() async {
    final prefs = await SharedPreferences.getInstance();
    final gateDone = prefs.getBool('castiron_permission_gate_done') == true;
    if (mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => gateDone ? const AppShell() : const PermissionGate(),
        ),
      );
    }
  }

  Future<void> _saveAndContinue() async {
    final input = _urlController.text.trim();
    if (input.isNotEmpty) {
      await ref.read(syncConfigProvider.notifier).setUrl(input);
    }
    await _markOnboardingComplete();
    CastironHaptics.checkboxToggle();
    await _goToKitchen();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final authUser = ref.watch(authUserProvider);

    return Scaffold(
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
                      child: Text(
                        'C',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Connect Your Vercel Backend',
                    style: theme.textTheme.headlineLarge?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Castiron syncs your family recipes in real-time across devices using your Vercel & Neon Postgres serverless backend.',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 24),
                  // Account sign-in / sign-up (Neon Auth)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: scheme.primaryContainer,
                          child: Icon(
                            Icons.person_outline,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                authUser?.email ?? 'Not signed in',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                authUser == null
                                    ? 'Sign in or create an account to sync across devices'
                                    : 'Signed in · tap Continue to enter your kitchen',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (authUser == null)
                          FilledButton.tonal(
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (context) => const AuthScreen(),
                                ),
                              );
                            },
                            child: const Text('Sign in'),
                          )
                        else
                          TextButton(
                            onPressed: () =>
                                ref.read(authUserProvider.notifier).signOut(),
                            child: const Text('Sign out'),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _urlController,
                    decoration: InputDecoration(
                      labelText: 'Vercel Deployment Domain',
                      hintText: 'https://your-project.vercel.app',
                      prefixIcon: const Icon(Icons.cloud_outlined),
                      filled: true,
                      fillColor: scheme.surfaceContainerLowest,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                  if (_testResult != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _testResult!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: _testResult!.contains('successful')
                            ? scheme.secondary
                            : scheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      OutlinedButton(
                        onPressed: _isTesting ? null : _testConnection,
                        style: OutlinedButton.styleFrom(
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 14,
                          ),
                        ),
                        child: _isTesting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Test Connection'),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: _saveAndContinue,
                          style: FilledButton.styleFrom(
                            shape: const StadiumBorder(),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          child: const Text('Continue to Kitchen'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: TextButton(
                      onPressed: () async {
                        await _markOnboardingComplete();
                        await _goToKitchen();
                      },
                      child: const Text('Skip for now (Local Only)'),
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
