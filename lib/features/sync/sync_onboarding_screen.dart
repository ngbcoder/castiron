// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/database_provider.dart';
import '../../data/sample_recipes.dart';
import '../../shell/app_shell.dart';
import '../../theme/app_motion.dart';
import '../recipe_box/cook_timers.dart';
import 'auth_screen.dart';
import 'auth_service.dart';
import 'sync_config.dart';

/// Multi-step first-run onboarding screen.
///
/// Features 4 interactive steps:
/// 1. Welcome to Castiron & Sample Recipe Pre-population
/// 2. Recipe Box, Clipper & On-Device OCR Photo Import
/// 3. Family Sync & Guided Vercel Backend Connection Helper
/// 4. Contextual Permission Requests (Mic, Alarms, Notifications)
class SyncOnboardingScreen extends ConsumerStatefulWidget {
  const SyncOnboardingScreen({super.key});

  @override
  ConsumerState<SyncOnboardingScreen> createState() =>
      _SyncOnboardingScreenState();
}

class _SyncOnboardingScreenState extends ConsumerState<SyncOnboardingScreen> {
  final PageController _pageController = PageController();
  final TextEditingController _urlController = TextEditingController();
  int _currentPage = 0;
  bool _isTesting = false;
  String? _testResult;

  bool _micGranted = false;
  bool _notificationsRequested = false;

  @override
  void initState() {
    super.initState();
    final current = ref.read(syncConfigProvider);
    _urlController.text = current.replaceAll('/api/sync', '');
    _seedSamples();
  }

  Future<void> _seedSamples() async {
    try {
      final db = ref.read(databaseProvider);
      final householdId = ref.read(currentHouseholdIdProvider);
      await SampleRecipes.seedIfEmpty(db, householdId);
    } catch (_) {
      // Best effort sample seeding.
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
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
          _testResult = '🟢 Connection successful! Vercel backend reached.';
        });
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        setState(() {
          _testResult =
              '🟢 Connection successful! Server reached (test token rejected as expected).';
        });
      } else {
        setState(() {
          _testResult = '🟡 Server responded with status ${response.statusCode}';
        });
      }
    } catch (e) {
      final host = Uri.tryParse(targetUrl)?.host ?? targetUrl;
      final detail = e.toString();
      final String message;
      if (detail.contains('Failed host lookup') ||
          detail.contains('SocketException')) {
        message =
            '🔴 Could not reach $host (DNS lookup failed). Check this device\'s connection.';
      } else if (detail.contains('TimeoutException')) {
        message =
            '🔴 Could not reach $host (Request timed out). Check the domain.';
      } else {
        message = '🔴 Could not reach server: $e';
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

  Future<void> _requestPermissions() async {
    CastironHaptics.checkboxToggle();
    try {
      final recorder = AudioRecorder();
      final micPermission = await recorder.hasPermission();
      setState(() {
        _micGranted = micPermission;
      });
    } catch (_) {}

    try {
      final scheduler = ref.read(timerSchedulerProvider);
      if (scheduler is MethodChannelTimerScheduler) {
        await scheduler.requestNotificationPermission();
      }
      setState(() {
        _notificationsRequested = true;
      });
    } catch (_) {}
  }

  Future<void> _markOnboardingComplete() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('castiron_onboarding_complete', true);
  }

  Future<void> _finishOnboarding() async {
    final input = _urlController.text.trim();
    if (input.isNotEmpty) {
      await ref.read(syncConfigProvider.notifier).setUrl(input);
    }
    await _markOnboardingComplete();
    CastironHaptics.checkboxToggle();

    if (mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (context) => const AppShell()),
      );
    }
  }

  void _nextPage() {
    CastironHaptics.checkboxToggle();
    if (_currentPage < 3) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    } else {
      _finishOnboarding();
    }
  }

  void _previousPage() {
    CastironHaptics.checkboxToggle();
    if (_currentPage > 0) {
      _pageController.previousPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Top navigation header & progress bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                children: [
                  if (_currentPage > 0)
                    IconButton(
                      icon: const Icon(Icons.arrow_back),
                      onPressed: _previousPage,
                      tooltip: 'Previous step',
                    )
                  else
                    const SizedBox(width: 48),
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          'Step ${_currentPage + 1} of 4',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: (_currentPage + 1) / 4,
                            minHeight: 6,
                            backgroundColor: scheme.surfaceContainerHighest,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              scheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: _finishOnboarding,
                    child: const Text('Skip'),
                  ),
                ],
              ),
            ),

            // Main PageView content
            Expanded(
              child: PageView(
                controller: _pageController,
                onPageChanged: (index) {
                  setState(() => _currentPage = index);
                },
                children: [
                  _buildWelcomeStep(theme, scheme),
                  _buildFeaturesStep(theme, scheme),
                  _buildSyncStep(theme, scheme),
                  _buildPermissionsStep(theme, scheme),
                ],
              ),
            ),

            // Bottom action bar
            Padding(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    onPressed: _nextPage,
                    style: FilledButton.styleFrom(
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      _currentPage == 3
                          ? 'Enter Kitchen'
                          : _currentPage == 2
                          ? 'Continue to Permissions'
                          : 'Next',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --------------------------------------------------------------------------
  // STEP 1: Welcome to Castiron
  // --------------------------------------------------------------------------
  Widget _buildWelcomeStep(ThemeData theme, ColorScheme scheme) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [scheme.primary, scheme.tertiary],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: const Center(
                  child: Text(
                    'C',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 40,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Welcome to Castiron',
                style: theme.textTheme.headlineLarge?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Fraunces',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Your family\'s living cookbook. Designed for real kitchens, local speed, and hands-free cooking.',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 32),
              _buildFeatureTile(
                theme,
                scheme,
                icon: Icons.offline_bolt_outlined,
                title: 'Local-First Performance',
                description:
                    'All your recipes, meal plans, and pantry lists live right on your device for instant offline access.',
              ),
              const SizedBox(height: 16),
              _buildFeatureTile(
                theme,
                scheme,
                icon: Icons.microwave_outlined,
                title: 'Hands-Free Cook Mode',
                description:
                    'Immersive step view with inline timers, TTS step narration, and on-device voice commands.',
              ),
              const SizedBox(height: 16),
              _buildFeatureTile(
                theme,
                scheme,
                icon: Icons.sync_outlined,
                title: 'Real-Time Household Sync',
                description:
                    'Optionally connect your Vercel serverless backend to sync family recipes across all devices.',
              ),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: scheme.primary.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.restaurant_menu, color: scheme.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Sample starter recipes (Tuscan Pasta, Ribeye Steak, Cookies) have been pre-populated into your Recipe Box!',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --------------------------------------------------------------------------
  // STEP 2: Recipe Box & Ingestion Highlights
  // --------------------------------------------------------------------------
  Widget _buildFeaturesStep(ThemeData theme, ColorScheme scheme) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Organize & Ingest Recipes',
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Fraunces',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Powerful tools to search, clean, and import recipes from anywhere.',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 28),
              _buildFeatureTile(
                theme,
                scheme,
                icon: Icons.search_outlined,
                title: 'Multi-Rule Search & Scaling',
                description:
                    'Filter by ingredients, cook time, ratings, or tags. Scale servings dynamically with automatic unit conversion.',
              ),
              const SizedBox(height: 16),
              _buildFeatureTile(
                theme,
                scheme,
                icon: Icons.merge_type_outlined,
                title: 'Fuzzy Duplicate Resolution',
                description:
                    'Levenshtein title & Jaccard ingredient matching flags duplicate recipes so you can merge them cleanly.',
              ),
              const SizedBox(height: 16),
              _buildFeatureTile(
                theme,
                scheme,
                icon: Icons.center_focus_strong_outlined,
                title: 'On-Device OCR & Web Clipper',
                description:
                    'Import from web URLs, Paprika exports, or snap a photo of a recipe card for instant on-device text recognition.',
              ),
              const SizedBox(height: 16),
              _buildFeatureTile(
                theme,
                scheme,
                icon: Icons.share_outlined,
                title: 'System Share & Export Options',
                description:
                    'Share recipes directly from any app, or export your library as Markdown, JSON, CSV, or encrypted backup.',
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --------------------------------------------------------------------------
  // STEP 3: Family Sync & Guided Vercel Backend Connection
  // --------------------------------------------------------------------------
  Widget _buildSyncStep(ThemeData theme, ColorScheme scheme) {
    final authUser = ref.watch(authUserProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Connect Cloud Sync',
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Fraunces',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Connect your Vercel serverless backend to sync family recipes across devices.',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),

              // Neon Auth Sign-in card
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
                            authUser?.email ?? 'Account Sign-In',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            authUser == null
                                ? 'Sign in to access your shared family household'
                                : 'Signed in as ${authUser.email}',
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
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _testResult!.startsWith('🟢')
                        ? Colors.green.withValues(alpha: 0.1)
                        : scheme.errorContainer.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _testResult!.startsWith('🟢')
                          ? Colors.green.withValues(alpha: 0.4)
                          : scheme.error.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    _testResult!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _isTesting ? null : _testConnection,
                  icon: _isTesting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.network_check),
                  label: Text(_isTesting ? 'Testing…' : 'Test Connection'),
                  style: OutlinedButton.styleFrom(
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --------------------------------------------------------------------------
  // STEP 4: Voice & Kitchen Permissions
  // --------------------------------------------------------------------------
  Widget _buildPermissionsStep(ThemeData theme, ColorScheme scheme) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Kitchen Permissions',
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Fraunces',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Castiron uses device permissions to provide hands-free voice controls and reliable timer alerts.',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              _buildPermissionCard(
                theme,
                scheme,
                icon: Icons.mic_outlined,
                title: 'Microphone for Voice Control',
                description:
                    'Enables hands-free voice macros like "Next step", "Read ingredients", or "Set timer for 10 minutes" while cooking.',
                status: _micGranted ? 'Granted' : 'Optional',
                isGranted: _micGranted,
              ),
              const SizedBox(height: 16),
              _buildPermissionCard(
                theme,
                scheme,
                icon: Icons.alarm_outlined,
                title: 'Exact Alarms & Cooking Timers',
                description:
                    'Rings cooking timer alerts at the exact second even when your device is locked or in do-not-disturb mode.',
                status: _notificationsRequested ? 'Requested' : 'Optional',
                isGranted: _notificationsRequested,
              ),
              const SizedBox(height: 16),
              _buildPermissionCard(
                theme,
                scheme,
                icon: Icons.notifications_active_outlined,
                title: 'Notifications',
                description:
                    'Notifies you when cooking timers complete or family members update the grocery list.',
                status: _notificationsRequested ? 'Requested' : 'Optional',
                isGranted: _notificationsRequested,
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: _requestPermissions,
                  icon: const Icon(Icons.security),
                  label: const Text('Grant Permissions'),
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --------------------------------------------------------------------------
  // UI HELPERS
  // --------------------------------------------------------------------------
  Widget _buildFeatureTile(
    ThemeData theme,
    ColorScheme scheme, {
    required IconData icon,
    required String title,
    required String description,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Icon(icon, color: scheme.onPrimaryContainer, size: 24),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                description,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPermissionCard(
    ThemeData theme,
    ColorScheme scheme, {
    required IconData icon,
    required String title,
    required String description,
    required String status,
    required bool isGranted,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isGranted ? Colors.green : scheme.outlineVariant,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon,
            color: isGranted ? Colors.green : scheme.primary,
            size: 28,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: isGranted
                            ? Colors.green.withValues(alpha: 0.15)
                            : scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        status,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: isGranted
                              ? Colors.green.shade800
                              : scheme.onSurfaceVariant,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
