// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'data/database_provider.dart';
import 'data/update_checker.dart';
import 'features/importer/import_dialog.dart';
import 'features/importer/ocr_service.dart';
import 'features/importer/paprika_importer.dart';
import 'features/importer/recipe_text_parser.dart';
import 'features/sync/auth_service.dart';
import 'features/sync/invite_link.dart';
import 'features/sync/sync_onboarding_screen.dart';
import 'shell/app_shell.dart';
import 'theme/app_motion.dart';
import 'theme/theme_provider.dart';

void main() => runApp(const ProviderScope(child: App()));

/// Root widget: resolves light/dark M3 Expressive themes (system dynamic
/// color with culinary fallback) and hosts the onboarding/app shell.
class App extends ConsumerWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themes = ref.watch(appThemesProvider);
    return MaterialApp(
      title: 'Castiron',
      theme: themes.light,
      darkTheme: themes.dark,
      themeMode: ref.watch(themeModeProvider),
      home: const InviteLinkGate(child: SyncOnboardingScreen()),
    );
  }
}

/// Watches for household invite links (App Link / `castiron://join`),
/// OAuth callbacks, and incoming shares (system share sheet targeting
/// Castiron): stores invite codes in [pendingInviteCodeProvider], copies
/// them to the clipboard, completes browser sign-in, and offers shared
/// recipe links to the import sheet.
class InviteLinkGate extends ConsumerStatefulWidget {
  const InviteLinkGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<InviteLinkGate> createState() => _InviteLinkGateState();
}

class _InviteLinkGateState extends ConsumerState<InviteLinkGate> {
  final AppLinks _appLinks = AppLinks();
  StreamSubscription<Uri>? _subscription;
  StreamSubscription<List<SharedMediaFile>>? _shareSubscription;
  bool _onboardingDone = false;
  bool _updateDialogShown = false;

  @override
  void initState() {
    super.initState();
    _loadOnboardingDone();
    _maybeCheckForUpdate();
    _appLinks.getInitialLink().then(_handleLink).catchError((_) {});
    _subscription = _appLinks.uriLinkStream.listen(
      _handleLink,
      onError: (_) {},
    );
    _initShareIntents();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _shareSubscription?.cancel();
    super.dispose();
  }

  Future<void> _initShareIntents() async {
    try {
      final initial = await ReceiveSharingIntent.instance.getInitialMedia();
      if (initial.isNotEmpty) {
        await _handleSharedFiles(initial);
        await ReceiveSharingIntent.instance.reset();
      }
    } catch (_) {
      // No share intent (normal launch) or plugin unavailable.
    }
    _shareSubscription = ReceiveSharingIntent.instance.getMediaStream().listen((
      files,
    ) {
      _handleSharedFiles(files);
      ReceiveSharingIntent.instance.reset();
    }, onError: (_) {});
  }

  Future<void> _handleSharedFiles(List<SharedMediaFile> files) async {
    if (!mounted || files.isEmpty) return;
    for (final file in files) {
      if (file.type == SharedMediaType.text ||
          file.type == SharedMediaType.url) {
        final url = extractFirstUrl(file.path);
        if (url != null) {
          await _showSharedUrlDialog(url);
          return;
        }
        await _showDialog(
          'Shared text',
          file.path.length > 300
              ? '${file.path.substring(0, 300)}…'
              : file.path,
        );
        return;
      }
      if (file.type == SharedMediaType.image ||
          file.type == SharedMediaType.file) {
        await _handleSharedImage(file.path);
        return;
      }
    }
  }

  /// Shared photo: OCR it on-device, parse it like clipboard text, and
  /// offer import. Unparsable output is offered as copyable text instead of
  /// being discarded.
  Future<void> _handleSharedImage(String path) async {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 16),
            Text('Reading text from photo…'),
          ],
        ),
      ),
    );

    String recognized = '';
    Object? error;
    try {
      recognized = await const OcrService().recognizeText(path);
    } catch (e) {
      error = e;
    }
    if (!mounted) return;
    Navigator.of(context).pop(); // Progress dialog.

    final draft = recognized.isEmpty
        ? null
        : RecipeTextParser.parseText(
            recognized,
            description: 'Imported via on-device OCR',
          );

    if (draft == null) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('No recipe read from that photo'),
          content: Text(
            error != null
                ? 'OCR failed: $error'
                : recognized.isEmpty
                ? 'No readable text was found in that photo.'
                : 'Text was read, but it did not parse as a recipe:\n\n'
                      '${recognized.length > 300 ? '${recognized.substring(0, 300)}…' : recognized}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Not now'),
            ),
            if (recognized.isNotEmpty)
              TextButton(
                onPressed: () async {
                  Navigator.of(dialogContext).pop();
                  await Clipboard.setData(ClipboardData(text: recognized));
                  if (mounted) showRecipeImportSheet(context);
                },
                child: const Text('Copy text'),
              ),
          ],
        ),
      );
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Import recipe from photo?'),
        content: Text(
          '"${draft.name}"\n\n'
          '${draft.ingredients.length} ingredients · '
          '${draft.instructions.length} steps\n\n'
          'Text was read on-device with OCR — review the details after '
          'importing.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              try {
                await PaprikaImporter().importToDatabase(
                  db: ref.read(databaseProvider),
                  householdId: ref.read(currentHouseholdIdProvider),
                  paprikaRecipes: [draft.toPaprikaRecipe(sourceUrl: 'ocr')],
                );
                CastironHaptics.checkboxToggle();
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      'Successfully imported "${draft.name}" from photo!',
                    ),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              } catch (e) {
                messenger.showSnackBar(
                  SnackBar(
                    content: Text('Import failed: $e'),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            child: const Text('Import'),
          ),
        ],
      ),
    );
  }

  Future<void> _showSharedUrlDialog(String url) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Import recipe from shared link?'),
        content: Text(url, style: Theme.of(dialogContext).textTheme.bodySmall),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Not now'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              await Clipboard.setData(ClipboardData(text: url));
              if (mounted) showRecipeImportSheet(context);
            },
            child: const Text('Open import'),
          ),
        ],
      ),
    );
  }

  /// Skips onboarding on later launches once it has been completed
  /// (or a sync URL was saved by an earlier version of the app).
  Future<void> _loadOnboardingDone() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final done = prefs.getBool('castiron_onboarding_complete') ?? false;
      final savedUrl = prefs.getString('castiron_vercel_sync_url');
      if ((done || (savedUrl != null && savedUrl.isNotEmpty)) && mounted) {
        setState(() => _onboardingDone = true);
      }
    } catch (_) {
      // Storage unavailable: fall back to showing onboarding.
    }
  }

  /// Throttled (24h) GitHub Releases check; prompts when a newer
  /// signed build exists. Best-effort: failures are silent.
  Future<void> _maybeCheckForUpdate() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now().millisecondsSinceEpoch;
      final lastCheck = prefs.getInt('castiron_last_update_check_ms') ?? 0;
      if (now - lastCheck < const Duration(hours: 24).inMilliseconds) {
        return;
      }
      await prefs.setInt('castiron_last_update_check_ms', now);

      final info = await PackageInfo.fromPlatform();
      final update = await ref
          .read(updateCheckerProvider)
          .checkLatest(currentVersion: info.version);
      if (update == null || !mounted || _updateDialogShown) return;
      _updateDialogShown = true;

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Update available'),
          content: Text(
            'Castiron ${update.versionLabel} is available.\n\n'
            'You have version ${info.version}.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Later'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.of(dialogContext).pop();
                final url = update.downloadUrl ?? update.releaseUrl;
                if (url.isNotEmpty) {
                  await launchUrl(
                    Uri.parse(url),
                    mode: LaunchMode.externalApplication,
                  );
                }
              },
              child: const Text('Update'),
            ),
          ],
        ),
      );
    } catch (_) {
      // Update checks must never break launch.
    }
  }

  Future<void> _showDialog(String title, String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleLink(Uri? uri) async {
    if (uri == null || !mounted) return;

    // OAuth browser-flow callback (Discord/Google): complete sign-in
    // from the session cookie carried by the redirect.
    if (isOAuthCallback(uri)) {
      final cookie = extractOAuthSessionCookie(uri);
      if (cookie == null) {
        await _showDialog(
          'Sign-in incomplete',
          'The browser sign-in returned without a session. '
              'Please try email sign-in.',
        );
        return;
      }
      try {
        final user = await ref
            .read(authUserProvider.notifier)
            .completeOAuthWithCookie(cookie);
        await _showDialog(
          'Signed in',
          'Welcome${user.name != null ? ', ${user.name}' : ''}! '
              'You are signed in as ${user.email}.',
        );
      } on AuthException catch (e) {
        await _showDialog('Sign-in failed', e.message);
      } catch (e) {
        await _showDialog('Sign-in failed', 'Could not complete sign-in. $e');
      }
      return;
    }

    // Google Assistant App Actions entry point.
    if (uri.scheme == 'castiron' && uri.host == 'assistant') {
      final feature = uri.queryParameters['feature'];
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              feature == null || feature.isEmpty
                  ? 'Opened from Google Assistant'
                  : 'Opened from Google Assistant: $feature',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    final code = extractInviteCode(uri);
    if (code == null) return;

    ref.read(pendingInviteCodeProvider.notifier).setCode(code);
    await Clipboard.setData(ClipboardData(text: code));
    await _showDialog(
      'Household invite',
      'Invite code $code copied to clipboard. Keep it safe — '
          'you\'ll use it to join the household.',
    );
  }

  @override
  Widget build(BuildContext context) =>
      _onboardingDone ? const AppShell() : widget.child;
}
