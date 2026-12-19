// ignore_for_file: deprecated_member_use
import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/app_database.dart';
import '../../data/database_provider.dart';
import '../../data/sync_service.dart';
import '../../theme/app_motion.dart';
import 'auth_screen.dart';
import 'auth_service.dart';
import '../../theme/theme_provider.dart';
import 'household_manager.dart';
import 'household_service.dart';
import 'invite_link.dart';
import 'sync_config.dart';
import 'sync_onboarding_screen.dart';
import '../recipe_box/recipe_export_service.dart';
import '../recipe_box/whisper_pack_service.dart';

class HouseholdScreen extends ConsumerStatefulWidget {
  const HouseholdScreen({super.key});

  @override
  ConsumerState<HouseholdScreen> createState() => _HouseholdScreenState();
}

class _HouseholdScreenState extends ConsumerState<HouseholdScreen> {
  String? _inviteCode;
  String? _inviteLink;
  bool _isSyncing = false;
  bool _isGeneratingCode = false;
  bool _isJoining = false;
  bool? _voicePackDownloaded;
  bool _voicePackBusy = false;
  String? _joinError;
  final TextEditingController _joinController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadVoicePackStatus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(authUserProvider) != null) {
        _generateCode();
      }
    });
  }

  @override
  void dispose() {
    _joinController.dispose();
    super.dispose();
  }

  String _syncBaseUrl() {
    final url = ref.read(syncConfigProvider);
    return url.endsWith('/api/sync')
        ? url.substring(0, url.length - '/api/sync'.length)
        : url;
  }

  /// Asks the server for a fresh invite code for the current household.
  /// Falls back to the sign-in screen when signed out.
  Future<void> _generateCode() async {
    if (_isGeneratingCode) return;
    if (ref.read(authUserProvider) == null) {
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (context) => const AuthScreen()));
      return;
    }
    setState(() => _isGeneratingCode = true);
    CastironHaptics.checkboxToggle();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final token = await ref.read(authUserProvider.notifier).accessToken();
      final invite = await ref
          .read(householdServiceProvider)
          .createInvite(
            accessToken: token,
            householdId: ref.read(currentHouseholdIdProvider),
            syncBaseUrl: _syncBaseUrl(),
          );
      if (!mounted) return;
      setState(() {
        _inviteCode = invite.code;
        _inviteLink = invite.joinUrl.isNotEmpty
            ? invite.joinUrl
            : HouseholdManager.formatInviteLink(invite.code);
      });
    } on AuthException catch (e) {
      await ref.read(authUserProvider.notifier).signOut();
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } on HouseholdException catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              e.message.contains('Not a member')
                  ? 'You are not a member of this household yet. '
                        'Enter an invite code in the Join section below '
                        'to join.'
                  : 'Could not create an invite code: ${e.message}',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('Could not create an invite code: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isGeneratingCode = false);
    }
  }

  /// Redeems the typed invite code, switches to the joined household,
  /// and runs a full sync (lastSyncAt reset to 0).
  Future<void> _joinHousehold() async {
    if (_isJoining) return;
    final code = _joinController.text.trim().toUpperCase();
    if (!RegExp(r'^[A-Z0-9]{6}$').hasMatch(code)) {
      setState(() => _joinError = 'Enter the 6-character invite code.');
      return;
    }
    if (ref.read(authUserProvider) == null) {
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (context) => const AuthScreen()));
      return;
    }
    setState(() {
      _isJoining = true;
      _joinError = null;
    });
    CastironHaptics.checkboxToggle();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final token = await ref.read(authUserProvider.notifier).accessToken();
      final householdId = await ref
          .read(householdServiceProvider)
          .joinHousehold(
            accessToken: token,
            code: code,
            syncBaseUrl: _syncBaseUrl(),
          );
      await ref
          .read(currentHouseholdIdProvider.notifier)
          .setHouseholdId(householdId);
      ref.read(pendingInviteCodeProvider.notifier).clear();
      _joinController.clear();
      messenger.showSnackBar(
        const SnackBar(content: Text('Joined household. Syncing recipes…')),
      );
      try {
        final syncService = ref.read(syncServiceProvider);
        syncService.setLastSyncAt(0);
        await syncService.performSync(
          householdId: householdId,
          authToken: token,
          customApiUrl: ref.read(syncConfigProvider),
        );
        if (mounted) {
          messenger.showSnackBar(
            const SnackBar(content: Text('Household joined and synced!')),
          );
        }
      } catch (e) {
        if (mounted) {
          messenger.showSnackBar(
            SnackBar(
              content: Text('Joined household, but initial sync failed: $e'),
            ),
          );
        }
      }
    } on AuthException catch (e) {
      await ref.read(authUserProvider.notifier).signOut();
      if (mounted) setState(() => _joinError = e.message);
    } on HouseholdException catch (e) {
      if (mounted) setState(() => _joinError = e.message);
    } catch (e) {
      if (mounted) {
        setState(() => _joinError = 'Could not join household: $e');
      }
    } finally {
      if (mounted) setState(() => _isJoining = false);
    }
  }

  Future<void> _loadVoicePackStatus() async {
    final downloaded = await ref
        .read(whisperPackServiceProvider)
        .isDownloaded();
    if (mounted) setState(() => _voicePackDownloaded = downloaded);
  }

  Future<void> _downloadVoicePack() async {
    if (_voicePackBusy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Download voice pack?'),
        content: const Text(
          'Hands-free voice control uses an on-device Whisper model '
          '(about 153 MB, one-time download; Wi-Fi recommended). '
          'Audio never leaves your phone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Download'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _voicePackBusy = true);
    final progress = ValueNotifier<double>(0);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final dialogFuture = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Downloading voice pack…'),
        content: ValueListenableBuilder<double>(
          valueListenable: progress,
          builder: (context, value, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LinearProgressIndicator(value: value),
              const SizedBox(height: 12),
              Text('${(value * 100).round()}% of 153 MB'),
            ],
          ),
        ),
      ),
    );
    try {
      await ref
          .read(whisperPackServiceProvider)
          .download(onProgress: (value) => progress.value = value);
      if (mounted) navigator.pop();
      await dialogFuture;
      if (mounted) setState(() => _voicePackDownloaded = true);
      messenger.showSnackBar(
        const SnackBar(content: Text('Voice pack downloaded.')),
      );
    } catch (e) {
      if (mounted) navigator.pop();
      await dialogFuture;
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('Voice pack download failed: $e')),
        );
      }
    } finally {
      progress.dispose();
      if (mounted) setState(() => _voicePackBusy = false);
    }
  }

  Future<void> _deleteVoicePack() async {
    await ref.read(whisperPackServiceProvider).deletePack();
    if (!mounted) return;
    setState(() => _voicePackDownloaded = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Voice pack deleted.')));
  }

  Future<void> _syncNow() async {
    if (ref.read(authUserProvider) == null) {
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (context) => const AuthScreen()));
      return;
    }
    setState(() => _isSyncing = true);
    CastironHaptics.checkboxToggle();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final token = await ref.read(authUserProvider.notifier).accessToken();
      await ref
          .read(syncServiceProvider)
          .performSync(
            householdId: ref.read(currentHouseholdIdProvider),
            authToken: token,
            customApiUrl: ref.read(syncConfigProvider),
          );
      messenger.showSnackBar(const SnackBar(content: Text('Sync complete!')));
    } on AuthException catch (e) {
      await ref.read(authUserProvider.notifier).signOut();
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Sync failed: $e')));
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  Future<void> _shareInviteLink() async {
    final code = _inviteCode;
    final link =
        _inviteLink ??
        (code == null ? null : HouseholdManager.formatInviteLink(code));
    if (link == null) {
      _generateCode();
      return;
    }
    CastironHaptics.checkboxToggle();
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: 'Join my Castiron household: $link',
          subject: 'Join my Castiron household',
        ),
      );
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: link));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Invite link copied to clipboard!'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _exportBackupJson() async {
    final householdId = ref.read(currentHouseholdIdProvider);
    final service = ref.read(recipeExportServiceProvider);
    final jsonStr = await service.exportFullBackupJson(householdId);
    await service.shareFile(
      jsonStr,
      'castiron_backup_$householdId.json',
      'Castiron Backup & Export',
    );
  }

  Future<void> _exportPantryCsv() async {
    final householdId = ref.read(currentHouseholdIdProvider);
    final service = ref.read(recipeExportServiceProvider);
    final csvStr = await service.exportPantryCsv(householdId);
    await service.shareFile(
      csvStr,
      'castiron_pantry.csv',
      'Pantry Inventory CSV',
    );
  }

  Future<void> _exportGroceryText() async {
    final householdId = ref.read(currentHouseholdIdProvider);
    final service = ref.read(recipeExportServiceProvider);
    final text = await service.exportGroceryText(householdId);
    await service.shareFile(text, 'castiron_grocery_list.txt', 'Grocery List');
  }

  @override
  Widget build(BuildContext context) {
    // Once sign-in completes (e.g. returning from AuthScreen), mint a code.
    ref.listen<AuthUser?>(authUserProvider, (previous, next) {
      if (next != null) {
        if (_inviteCode == null && !_isGeneratingCode) {
          _generateCode();
        }
        final householdId = ref.read(currentHouseholdIdProvider);
        final db = ref.read(databaseProvider);
        final defaultName =
            next.name ?? '${next.email.split('@').first}’s Kitchen';
        db.householdDao.householdById(householdId).then((h) {
          if (h == null || h.name == 'My Kitchen' || h.name.isEmpty) {
            db.householdDao.updateHousehold(
              HouseholdsCompanion(
                id: Value(householdId),
                name: Value(defaultName),
                updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
              ),
            );
          }
        });
      }
    });

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final householdId = ref.watch(currentHouseholdIdProvider);
    final db = ref.watch(databaseProvider);
    final householdRecord = ref
        .watch(householdStreamProvider(householdId))
        .value;
    final pendingOutboxStream = db.syncOutboxDao.watchPendingCount();
    final syncUrl = ref.watch(syncConfigProvider);
    final authUser = ref.watch(authUserProvider);
    final pendingInviteCode = ref.watch(pendingInviteCodeProvider);
    final themeMode = ref.watch(themeModeProvider);
    final dynamicColorEnabled = ref.watch(dynamicColorProvider);

    final householdName =
        householdRecord?.name ??
        (authUser?.name ??
            (authUser?.email != null
                ? '${authUser!.email.split('@').first}’s Kitchen'
                : 'My Kitchen'));

    return Scaffold(
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          const SliverAppBar(title: Text('Settings'), pinned: true),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Household & Sync Section Card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'HOUSEHOLD & SYNC',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                            letterSpacing: 1.2,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 24,
                              backgroundColor: scheme.primaryContainer,
                              child: Icon(
                                Icons.home_outlined,
                                color: scheme.onPrimaryContainer,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    householdName,
                                    style: theme.textTheme.headlineSmall,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Household ID: ${householdId.substring(0, 8)}…',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        const Divider(),
                        const SizedBox(height: 16),
                        Text(
                          'INVITE FAMILY MEMBERS',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.secondary,
                            letterSpacing: 1.4,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  _inviteCode ??
                                      (authUser == null
                                          ? 'Sign in needed'
                                          : 'Tap refresh to create a code'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.headlineMedium
                                      ?.copyWith(
                                        letterSpacing: _inviteCode == null
                                            ? 0
                                            : 4,
                                        fontSize: _inviteCode == null
                                            ? 18
                                            : null,
                                        fontWeight: FontWeight.bold,
                                        color: scheme.primary,
                                      ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              IconButton.filledTonal(
                                onPressed: _isGeneratingCode
                                    ? null
                                    : _generateCode,
                                icon: _isGeneratingCode
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.refresh),
                                tooltip: 'Generate new code',
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _shareInviteLink,
                            icon: const Icon(Icons.share_outlined),
                            label: const Text('Share Invite Link'),
                            style: FilledButton.styleFrom(
                              shape: const StadiumBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          'JOIN A HOUSEHOLD',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.secondary,
                            letterSpacing: 1.4,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _joinController,
                          decoration: InputDecoration(
                            labelText: 'Invite code',
                            hintText: 'ABC123',
                            prefixIcon: const Icon(Icons.vpn_key_outlined),
                            filled: true,
                            fillColor: scheme.surfaceContainerHigh,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          textCapitalization: TextCapitalization.characters,
                          onSubmitted: (_) => _joinHousehold(),
                        ),
                        if (_joinError != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _joinError!,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _isJoining ? null : _joinHousehold,
                            icon: _isJoining
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.group_add_outlined),
                            label: const Text('Join Household'),
                            style: OutlinedButton.styleFrom(
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        ListTile(
                          leading: Icon(
                            Icons.home_outlined,
                            color: scheme.primary,
                          ),
                          title: const Text('Current household'),
                          subtitle: Text(householdId),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(color: scheme.outlineVariant),
                          ),
                          tileColor: Colors.transparent,
                          trailing:
                              householdId ==
                                  CurrentHouseholdIdNotifier.defaultHouseholdId
                              ? null
                              : TextButton(
                                  onPressed: () async {
                                    await ref
                                        .read(
                                          currentHouseholdIdProvider.notifier,
                                        )
                                        .setHouseholdId(
                                          CurrentHouseholdIdNotifier
                                              .defaultHouseholdId,
                                        );
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Switched to default household.',
                                          ),
                                        ),
                                      );
                                    }
                                  },
                                  child: const Text('Leave'),
                                ),
                        ),
                        const SizedBox(height: 12),
                        ListTile(
                          leading: CircleAvatar(
                            backgroundColor: scheme.tertiaryContainer,
                            child: Icon(
                              Icons.cloud_sync,
                              color: scheme.onTertiaryContainer,
                            ),
                          ),
                          title: const Text('Vercel Sync Endpoint'),
                          subtitle: Text(syncUrl),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(color: scheme.outlineVariant),
                          ),
                          tileColor: Colors.transparent,
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) =>
                                    const SyncOnboardingScreen(),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // 2. Account Section Card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ACCOUNT',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                            letterSpacing: 1.2,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 16),
                        ListTile(
                          leading: const Icon(Icons.person_outline),
                          title: Text(authUser?.email ?? 'Not signed in'),
                          subtitle: Text(
                            authUser == null
                                ? 'Sign in to sync across devices'
                                : 'Castiron account',
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(color: scheme.outlineVariant),
                          ),
                          tileColor: Colors.transparent,
                          trailing: authUser == null
                              ? const Icon(Icons.chevron_right)
                              : IconButton(
                                  icon: const Icon(Icons.logout),
                                  tooltip: 'Sign out',
                                  onPressed: () async {
                                    await ref
                                        .read(authUserProvider.notifier)
                                        .signOut();
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                            const SnackBar(
                                              content: Text('Signed out.'),
                                            ),
                                          );
                                    }
                                  },
                                ),
                          onTap: authUser == null
                              ? () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (context) => const AuthScreen(),
                                    ),
                                  );
                                }
                              : null,
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // 3. Appearance & Sync Status Section Card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'APPEARANCE',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                            letterSpacing: 1.2,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 16),
                        for (final (mode, label, icon) in [
                          (
                            ThemeMode.system,
                            'System',
                            Icons.brightness_auto_outlined,
                          ),
                          (ThemeMode.light, 'Light', Icons.light_mode_outlined),
                          (ThemeMode.dark, 'Dark', Icons.dark_mode_outlined),
                        ]) ...[
                          ListTile(
                            leading: Icon(icon, color: scheme.primary),
                            title: Text(label),
                            subtitle: Text(
                              mode == ThemeMode.system
                                  ? 'Follow the device setting'
                                  : mode == ThemeMode.light
                                  ? 'Always use the light theme'
                                  : 'Always use the dark theme',
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: BorderSide(color: scheme.outlineVariant),
                            ),
                            tileColor: Colors.transparent,
                            trailing: themeMode == mode
                                ? Icon(Icons.check, color: scheme.primary)
                                : null,
                            onTap: () {
                              ref
                                  .read(themeModeProvider.notifier)
                                  .setThemeMode(mode);
                              CastironHaptics.checkboxToggle();
                            },
                          ),
                          const SizedBox(height: 8),
                        ],
                        SwitchListTile(
                          title: const Text('Dynamic color'),
                          subtitle: const Text(
                            'Use your device wallpaper colors (Android Monet). '
                            'Off keeps the Castiron culinary palette.',
                          ),
                          value: dynamicColorEnabled,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(color: scheme.outlineVariant),
                          ),
                          tileColor: Colors.transparent,
                          onChanged: (enabled) => ref
                              .read(dynamicColorProvider.notifier)
                              .setEnabled(enabled),
                        ),
                        if (pendingInviteCode != null) ...[
                          const SizedBox(height: 12),
                          ListTile(
                            leading: const Icon(Icons.vpn_key_outlined),
                            title: Text(
                              'Invite code ready: $pendingInviteCode',
                            ),
                            subtitle: const Text(
                              'Received from an invite link and copied to your clipboard',
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: BorderSide(color: scheme.outlineVariant),
                            ),
                            tileColor: Colors.transparent,
                            trailing: IconButton(
                              icon: const Icon(Icons.close),
                              tooltip: 'Dismiss',
                              onPressed: () => ref
                                  .read(pendingInviteCodeProvider.notifier)
                                  .clear(),
                            ),
                            onTap: () =>
                                _joinController.text = pendingInviteCode,
                          ),
                        ],
                        const SizedBox(height: 20),
                        const Divider(),
                        const SizedBox(height: 16),
                        Text(
                          'CLOUD SYNC STATUS',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.secondary,
                            letterSpacing: 1.4,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: StreamBuilder<int>(
                            stream: pendingOutboxStream,
                            builder: (context, snapshot) {
                              final pendingCount = snapshot.data ?? 0;
                              return Row(
                                children: [
                                  Icon(
                                    pendingCount > 0
                                        ? Icons.sync
                                        : Icons.cloud_done_outlined,
                                    color: pendingCount > 0
                                        ? scheme.tertiary
                                        : scheme.secondary,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          pendingCount > 0
                                              ? '$pendingCount pending mutation${pendingCount == 1 ? '' : 's'} in outbox'
                                              : 'All changes synced to cloud',
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Last synced: Just now',
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: scheme.onSurfaceVariant,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  FilledButton.tonal(
                                    onPressed: _isSyncing ? null : _syncNow,
                                    child: _isSyncing
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Text('Sync Now'),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // 4. Voice Section Card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'VOICE',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                            letterSpacing: 1.2,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 16),
                        ListTile(
                          leading: Icon(
                            Icons.mic_outlined,
                            color: scheme.primary,
                          ),
                          title: const Text('Voice control pack (Whisper)'),
                          subtitle: Text(
                            _voicePackDownloaded == null
                                ? 'Checking…'
                                : _voicePackDownloaded!
                                ? 'Downloaded · on-device speech recognition'
                                : 'Not downloaded · about 153 MB',
                          ),
                          trailing: _voicePackBusy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : (_voicePackDownloaded ?? false)
                              ? TextButton(
                                  onPressed: _deleteVoicePack,
                                  child: const Text('Delete'),
                                )
                              : FilledButton.tonal(
                                  onPressed: _downloadVoicePack,
                                  child: const Text('Download'),
                                ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(color: scheme.outlineVariant),
                          ),
                          tileColor: Colors.transparent,
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // 5. Export & Backup Section Card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'EXPORT & BACKUP',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                            letterSpacing: 1.2,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 16),
                        ListTile(
                          leading: Icon(
                            Icons.backup_outlined,
                            color: scheme.primary,
                          ),
                          title: const Text('Export Full Backup (JSON)'),
                          subtitle: const Text(
                            'All recipes, cookbooks, pantry, and grocery items',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(color: scheme.outlineVariant),
                          ),
                          tileColor: Colors.transparent,
                          onTap: _exportBackupJson,
                        ),
                        const SizedBox(height: 12),
                        ListTile(
                          leading: Icon(
                            Icons.inventory_2_outlined,
                            color: scheme.primary,
                          ),
                          title: const Text('Export Pantry Inventory (CSV)'),
                          subtitle: const Text(
                            'Pantry items, quantities, and expiration dates',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(color: scheme.outlineVariant),
                          ),
                          tileColor: Colors.transparent,
                          onTap: _exportPantryCsv,
                        ),
                        const SizedBox(height: 12),
                        ListTile(
                          leading: Icon(
                            Icons.shopping_cart_outlined,
                            color: scheme.primary,
                          ),
                          title: const Text('Export Grocery List'),
                          subtitle: const Text(
                            'Grocery items grouped by supermarket aisle',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(color: scheme.outlineVariant),
                          ),
                          tileColor: Colors.transparent,
                          onTap: _exportGroceryText,
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // 6. About Section Card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ABOUT',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                            letterSpacing: 1.2,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 16),
                        ListTile(
                          leading: Icon(
                            Icons.info_outline,
                            color: scheme.primary,
                          ),
                          title: const Text('Castiron'),
                          subtitle: const Text(
                            'Offline-first family recipe box\n'
                            'Sync backend: castironapp.vercel.app',
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(color: scheme.outlineVariant),
                          ),
                          tileColor: Colors.transparent,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
