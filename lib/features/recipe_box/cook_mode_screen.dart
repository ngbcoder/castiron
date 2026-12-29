// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../data/app_database.dart';
import '../../theme/app_motion.dart';
import 'cook_mode_steps.dart';
import 'cook_timers.dart';
import 'fuzzy_duplicates.dart';
import 'recipe_scaler.dart';
import 'timer_extraction.dart';
import 'tts_service.dart';
import 'voice_command_listener.dart';
import 'voice_commands.dart';
import 'whisper_pack_service.dart';

/// Full-screen, hands-free Cook Mode: one scaled action per screen,
/// large tap zones, tappable inline timers, TTS narration, and Whisper
/// voice macros. Pops with the current step index so the caller can
/// resume where the cook left off.
class CookModeScreen extends ConsumerStatefulWidget {
  const CookModeScreen({
    super.key,
    required this.recipe,
    required this.initialServings,
    required this.initialStep,
  });

  final Recipe recipe;
  final int initialServings;
  final int initialStep;

  @override
  ConsumerState<CookModeScreen> createState() => _CookModeScreenState();
}

class _CookModeScreenState extends ConsumerState<CookModeScreen> {
  late final List<String> _ingredientLines;
  late final List<CookStep> _steps;
  late final PageController _pageController;
  late int _servings;
  int _index = 0;

  final Set<String> _checkedKeys = {};
  final List<TapGestureRecognizer> _recognizers = [];
  Timer? _ticker;
  bool _autoSpeak = false;
  bool _voiceActive = false;
  bool _voiceBusy = false;
  String? _lastTranscript;

  int get _baseServings =>
      widget.recipe.servings > 0 ? widget.recipe.servings : 4;
  double get _ratio => _servings / _baseServings;

  @override
  void initState() {
    super.initState();
    _servings = widget.initialServings > 0
        ? widget.initialServings
        : _baseServings;
    _ingredientLines = RecipeDuplicateCandidate.parseIngredientLines(
      widget.recipe.ingredientsJson,
    );
    List<String> instructionLines = const [];
    try {
      final decoded = json.decode(widget.recipe.instructionsJson);
      if (decoded is List) {
        instructionLines = decoded.map((e) => e.toString()).toList();
      }
    } catch (_) {
      instructionLines = [widget.recipe.instructionsJson];
    }
    _steps = CookModeSteps.splitSteps(
      instructionLines,
      ingredients: _ingredientLines,
    );
    _index = _steps.isEmpty
        ? 0
        : widget.initialStep.clamp(0, _steps.length - 1);
    _pageController = PageController(initialPage: _index);

    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    WakelockPlus.enable();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _pageController.dispose();
    WakelockPlus.disable();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    unawaited(ref.read(ttsServiceProvider).stop());
    unawaited(ref.read(voiceCommandListenerProvider).stop());
    super.dispose();
  }

  void _exit() => Navigator.of(context).pop(_index);

  void _goTo(int index) {
    if (_steps.isEmpty) return;
    final target = index.clamp(0, _steps.length - 1);
    if (target == _index) return;
    _pageController.animateToPage(
      target,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
    );
  }

  String _scaledStepText(CookStep step) =>
      CookModeSteps.scaleStepText(step.text, _ratio);

  /// Speaks [text] with the mic muted while TTS plays, so voice
  /// control doesn't transcribe (and obey) the phone's own narration.
  Future<void> _speak(String text) async {
    final listener = ref.read(voiceCommandListenerProvider);
    final wasListening = listener.isListening;
    if (wasListening) await listener.pause();
    try {
      await ref.read(ttsServiceProvider).speak(text);
    } finally {
      if (wasListening) await listener.resume();
    }
  }

  Future<void> _speakCurrentStep() async {
    if (_steps.isEmpty) return;
    await _speak(_scaledStepText(_steps[_index]));
  }

  Future<void> _readIngredients() async {
    final lines = _ingredientLines
        .map((line) => RecipeScaler.parse(line).formatScaled(_ratio))
        .join(', ');
    if (lines.isEmpty) return;
    await _speak('Ingredients: $lines');
  }

  /// Speaks the remaining time of the earliest active cook timer, if any.
  Future<void> _speakTimeRemaining() async {
    final timers = ref.read(cookTimersProvider);
    if (timers.isEmpty) {
      await _speak('No active timers.');
      return;
    }
    final active = timers.where((t) => !t.isExpired).toList();
    if (active.isEmpty) {
      await _speak('No active timers.');
      return;
    }
    active.sort((a, b) => a.remaining.compareTo(b.remaining));
    final nearest = active.first;
    await _speak(
      '${nearest.label} has ${_formatDuration(nearest.remaining)} remaining.',
    );
  }

  /// Speaks a temperature (e.g. "375°F" / "180°C") mentioned in the current
  /// step, if one is present.
  Future<void> _speakTemperature() async {
    if (_steps.isEmpty) return;
    final match = RegExp(
      r'(\d+(?:\.\d+)?)\s*(°?\s*[cf])\b',
      caseSensitive: false,
    ).firstMatch(_scaledStepText(_steps[_index]));
    if (match == null) {
      await _speak('No temperature in this step.');
      return;
    }
    await _speak('${match.group(1)} degrees ${match.group(2)!.toUpperCase()}.');
  }

  Future<void> _startTimer({
    required String label,
    required Duration duration,
    required int stepIndex,
  }) async {
    await ref
        .read(cookTimersProvider.notifier)
        .startTimer(
          label: label,
          duration: duration,
          recipeId: widget.recipe.id,
          stepIndex: stepIndex,
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Timer set for ${_formatDuration(duration)}: $label'),
      ),
    );
  }

  void _onVoiceCommand(VoiceCommand command) {
    switch (command.type) {
      case VoiceCommandType.nextStep:
        _goTo(_index + 1);
      case VoiceCommandType.previousStep:
        _goTo(_index - 1);
      case VoiceCommandType.readIngredients:
        _readIngredients();
      case VoiceCommandType.setTimer:
        final duration = command.duration;
        if (duration != null) {
          unawaited(
            _startTimer(
              label: '${widget.recipe.title} · Step ${_index + 1}',
              duration: duration,
              stepIndex: _index,
            ),
          );
        }
      case VoiceCommandType.timeRemaining:
        unawaited(_speakTimeRemaining());
      case VoiceCommandType.temperature:
        unawaited(_speakTemperature());
      case VoiceCommandType.scaleServings:
        final target = command.servings;
        if (target != null && target > 0 && target != _servings) {
          setState(() => _servings = target);
          unawaited(_speak('Scaled to $target servings.'));
        }
      case VoiceCommandType.unknown:
        break;
    }
  }

  Future<void> _toggleVoice() async {
    final listener = ref.read(voiceCommandListenerProvider);
    if (_voiceActive) {
      await listener.stop();
      if (mounted) setState(() => _voiceActive = false);
      return;
    }
    if (_voiceBusy) return;
    setState(() => _voiceBusy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final pack = ref.read(whisperPackServiceProvider);
      if (!await pack.isDownloaded()) {
        if (!mounted) return;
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

        final progress = ValueNotifier<double>(0);
        final downloadDialog = showDialog<void>(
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
          await pack.download(onProgress: (value) => progress.value = value);
        } finally {
          progress.dispose();
          if (mounted) Navigator.of(context).pop();
          await downloadDialog;
        }
      }

      await listener.start(
        onCommand: _onVoiceCommand,
        onTranscript: (transcript) {
          if (mounted) setState(() => _lastTranscript = transcript);
        },
        onError: (message) {
          if (!mounted) return;
          setState(() {
            _voiceActive = false;
            _lastTranscript = null;
          });
          messenger.showSnackBar(
            SnackBar(
              content: Text(message),
              behavior: SnackBarBehavior.floating,
            ),
          );
        },
      );
      if (mounted) setState(() => _voiceActive = true);
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('Voice control unavailable: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _voiceBusy = false);
    }
  }

  String _formatDuration(Duration duration) {
    if (duration.isNegative || duration == Duration.zero) return 'done';
    final totalSeconds = duration.inSeconds;
    if (totalSeconds >= 3600) {
      final hours = totalSeconds ~/ 3600;
      final minutes = (totalSeconds % 3600) ~/ 60;
      return minutes > 0 ? '${hours}h ${minutes}m' : '${hours}h';
    }
    if (totalSeconds >= 60) {
      final minutes = totalSeconds ~/ 60;
      final seconds = totalSeconds % 60;
      return seconds > 0 ? '${minutes}m ${seconds}s' : '${minutes}m';
    }
    return '${totalSeconds}s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final timers = ref.watch(cookTimersProvider);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _exit();
      },
      child: Scaffold(
        backgroundColor: scheme.surface,
        body: SafeArea(
          child: Stack(
            children: [
              if (_steps.isEmpty)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'No instructions to cook from.',
                      style: theme.textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else
                PageView.builder(
                  controller: _pageController,
                  itemCount: _steps.length,
                  onPageChanged: (index) {
                    setState(() => _index = index);
                    CastironHaptics.checkboxToggle();
                    if (_autoSpeak) {
                      unawaited(_speakCurrentStep());
                    }
                  },
                  itemBuilder: (context, index) =>
                      _stepPage(_steps[index], index, theme, scheme),
                ),
              if (_steps.isNotEmpty) ...[
                Positioned(
                  left: 0,
                  top: 110,
                  bottom: 190,
                  width: 64,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _goTo(_index - 1),
                  ),
                ),
                Positioned(
                  right: 0,
                  top: 110,
                  bottom: 190,
                  width: 64,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _goTo(_index + 1),
                  ),
                ),
              ],
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _topBar(theme, scheme),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _bottomControls(theme, scheme, timers),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar(ThemeData theme, ColorScheme scheme) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _steps.isEmpty
                          ? 'Cook Mode'
                          : 'Step ${_index + 1} of ${_steps.length}',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                      ),
                    ),
                    Text(
                      widget.recipe.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: _steps.isEmpty ? null : _speakCurrentStep,
                icon: const Icon(Icons.volume_up_outlined),
                tooltip: 'Read step aloud',
              ),
              IconButton(
                onPressed: () => setState(() => _autoSpeak = !_autoSpeak),
                color: _autoSpeak ? scheme.primary : null,
                icon: const Icon(Icons.record_voice_over_outlined),
                tooltip: 'Auto-read steps',
              ),
              IconButton(
                onPressed: _voiceBusy ? null : _toggleVoice,
                color: _voiceActive ? scheme.primary : null,
                icon: _voiceBusy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(_voiceActive ? Icons.mic : Icons.mic_none_outlined),
                tooltip: _voiceActive
                    ? 'Stop voice control'
                    : 'Start voice control (Whisper pack)',
              ),
              IconButton(
                onPressed: _exit,
                icon: const Icon(Icons.close),
                tooltip: 'Exit Cook Mode',
              ),
            ],
          ),
        ),
        LinearProgressIndicator(
          value: _steps.isEmpty ? 0 : (_index + 1) / _steps.length,
        ),
      ],
    );
  }

  Widget _bottomControls(
    ThemeData theme,
    ColorScheme scheme,
    List<CookTimer> timers,
  ) {
    final isLast = _steps.isEmpty || _index >= _steps.length - 1;
    return Container(
      color: scheme.surfaceContainerLowest,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (timers.isNotEmpty)
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final timer in timers)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Chip(
                        label: Text(
                          '${timer.label} · ${_formatDuration(timer.remaining)}',
                        ),
                        deleteIcon: const Icon(Icons.close, size: 16),
                        onDeleted: () => ref
                            .read(cookTimersProvider.notifier)
                            .cancelTimer(timer.id),
                      ),
                    ),
                ],
              ),
            ),
          if (_voiceActive && _lastTranscript != null) ...[
            const SizedBox(height: 8),
            Text(
              'Heard: “$_lastTranscript”',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _index <= 0 ? null : () => _goTo(_index - 1),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Previous'),
                  style: OutlinedButton.styleFrom(
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton.filledTonal(
                    onPressed: _servings > 1
                        ? () => setState(() => _servings -= 1)
                        : null,
                    icon: const Icon(Icons.remove),
                    tooltip: 'Fewer servings',
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      '$_servings',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton.filledTonal(
                    onPressed: () => setState(() => _servings += 1),
                    icon: const Icon(Icons.add),
                    tooltip: 'More servings',
                  ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: isLast ? _exit : () => _goTo(_index + 1),
                  icon: Icon(isLast ? Icons.check : Icons.arrow_forward),
                  label: Text(isLast ? 'Finish' : 'Next'),
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stepPage(
    CookStep step,
    int index,
    ThemeData theme,
    ColorScheme scheme,
  ) {
    final scaledText = _scaledStepText(step);
    final baseStyle = theme.textTheme.bodyLarge?.copyWith(
      fontSize: 26,
      height: 1.35,
      color: scheme.onSurface,
      fontWeight: FontWeight.w600,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 104, 28, 200),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (step.section != null) ...[
            Text(
              step.section!.toUpperCase(),
              style: theme.textTheme.labelLarge?.copyWith(
                color: scheme.secondary,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.6,
              ),
            ),
            const SizedBox(height: 6),
          ],
          Text(
            'STEP ${index + 1}',
            style: theme.textTheme.labelLarge?.copyWith(
              color: scheme.primary,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.6,
            ),
          ),
          const SizedBox(height: 16),
          _richStepText(scaledText, index, baseStyle, scheme),
          if (step.ingredientLines.isNotEmpty) ...[
            const SizedBox(height: 28),
            Text(
              'INGREDIENTS IN THIS STEP',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                letterSpacing: 1.2,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < step.ingredientLines.length; i++)
                  _ingredientChip(step.ingredientLines[i], index, i, theme),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _ingredientChip(
    String line,
    int stepIndex,
    int ingredientIndex,
    ThemeData theme,
  ) {
    final key = '$stepIndex:$ingredientIndex';
    final checked = _checkedKeys.contains(key);
    final scaled = RecipeScaler.parse(line).formatScaled(_ratio);
    return FilterChip(
      selected: checked,
      label: Text(
        scaled,
        style: TextStyle(
          decoration: checked ? TextDecoration.lineThrough : null,
        ),
      ),
      onSelected: (selected) {
        setState(() {
          if (selected) {
            _checkedKeys.add(key);
          } else {
            _checkedKeys.remove(key);
          }
        });
        CastironHaptics.checkboxToggle();
      },
    );
  }

  Widget _richStepText(
    String text,
    int stepIndex,
    TextStyle? baseStyle,
    ColorScheme scheme,
  ) {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
    final matches = TimerTextParser.extract(text);
    if (matches.isEmpty) {
      return Text(text, style: baseStyle);
    }
    final spans = <TextSpan>[];
    var cursor = 0;
    for (final match in matches) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      final recognizer = TapGestureRecognizer()
        ..onTap = () => unawaited(
          _startTimer(
            label: '${widget.recipe.title} · Step ${stepIndex + 1}',
            duration: match.duration,
            stepIndex: stepIndex,
          ),
        );
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: match.matchedText,
          recognizer: recognizer,
          style: TextStyle(
            color: scheme.primary,
            fontWeight: FontWeight.w700,
            decoration: TextDecoration.underline,
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return Text.rich(TextSpan(children: spans), style: baseStyle);
  }
}
