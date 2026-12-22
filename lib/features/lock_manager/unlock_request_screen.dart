import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import '../../core/policy/friction_ladder.dart';
import '../../core/policy/intent_validator.dart';
import '../../core/policy/policy_constants.dart';
import '../../core/services/api_service.dart';
import '../../core/services/streak_service.dart';
import '../../core/services/unlock_attempts_db.dart';
import '../trusted/request_status_screen.dart';
import '../../core/theme/jeda_colors.dart';
import '../../core/theme/jeda_radii.dart';
import '../../core/theme/jeda_typography.dart';
import '../../core/widgets/jeda_button.dart';
import '../../core/widgets/jeda_card.dart';

/// Isolated screen hosted ONLY inside [UnlockRequestActivity] (initialRoute `/unlock-request`).
/// Has ZERO navigation to Dashboard or rule-edit screens. Back always returns to Home.
class UnlockRequestScreen extends StatefulWidget {
  const UnlockRequestScreen({super.key});

  @override
  State<UnlockRequestScreen> createState() => _UnlockRequestScreenState();
}

class _UnlockRequestScreenState extends State<UnlockRequestScreen> {
  static const _channel = MethodChannel('com.mindfullock/unlock_request');

  final TextEditingController _intentController = TextEditingController();
  Timer? _breathTimer;

  bool _loading = true;
  bool _isUninstallRequest = false;
  String _packageName = '';
  String _appLabel = 'Aplikasi';
  String _lockId = '';
  int _trustedNowUtcMs = 0;
  LadderStep? _step;
  List<String> _previousIntents = const [];
  bool _streakBreakAcknowledged = false;
  int _remainingPauseSeconds = 0;
  String? _validationError;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _loadContext();
  }

  @override
  void dispose() {
    _breathTimer?.cancel();
    _intentController.dispose();
    super.dispose();
  }

  Future<void> _loadContext() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getUnlockContext');
      final ctx = raw ?? <String, dynamic>{};

      final pkg = (ctx['packageName'] as String?) ?? '';
      final label = (ctx['appLabel'] as String?) ?? pkg;
      final lockId = (ctx['lockId'] as String?) ?? pkg;
      final kindStr = (ctx['restrictionKind'] as String?) ?? 'schedule';
      final isChallenge = (ctx['isChallenge'] as bool?) ?? false;
      final isCommitmentMode = (ctx['isCommitmentMode'] as bool?) ?? false;
      final grantedToday = (ctx['grantedPassesToday'] as num?)?.toInt() ?? 0;
      final lastPassEndedUtc = (ctx['lastPassEndedUtc'] as num?)?.toInt() ?? 0;
      final trustedNowMs = (ctx['trustedNowUtc'] as num?)?.toInt() ??
          DateTime.now().toUtc().millisecondsSinceEpoch;
      final coldStartMs = (ctx['coldStartMs'] as num?)?.toInt() ?? 0;
      debugPrint('UnlockRequestScreen cold-start latency: ${coldStartMs}ms');

      final isUninstall = kindStr == 'uninstall_jeda';
      final restrictionKind = kindStr == 'quota'
          ? LockRestrictionKind.quota
          : kindStr == 'detox'
              ? LockRestrictionKind.detox
              : LockRestrictionKind.schedule;

      int? minutesSinceLastEnded;
      if (!isUninstall && lastPassEndedUtc > 0 && trustedNowMs >= lastPassEndedUtc) {
        minutesSinceLastEnded = (trustedNowMs - lastPassEndedUtc) ~/ 60000;
      }

      // Load previous written intents today from local SQLite
      List<String> prevIntents = const [];
      if (!isUninstall) {
        try {
          final db = await UnlockAttemptsDb.open();
          final nowLocal = DateTime.fromMillisecondsSinceEpoch(trustedNowMs, isUtc: true).toLocal();
          final startOfDayUtc = DateTime(nowLocal.year, nowLocal.month, nowLocal.day).toUtc().millisecondsSinceEpoch;
          final endOfDayUtc = startOfDayUtc + const Duration(days: 1).inMilliseconds;
          prevIntents = await db.getPreviousIntentsInRange(startOfDayUtc, endOfDayUtc);
          await db.close();
        } catch (e) {
          debugPrint('Failed loading previous intents from SQLite: $e');
        }
      }

      final step = isUninstall
          ? const LadderStep(
              ladderLevel: 1,
              attemptNoToday: 1,
              durationMinutes: PolicyConstants.passDurationMinutes,
              pauseSeconds: 0,
              showPreviousIntent: false,
              warnStreakBreak: false,
              blocked: false,
              requiresApproval: true,
            )
          : FrictionLadder.ladderFor(
              attemptNoToday: grantedToday + 1,
              mode: isCommitmentMode ? EnforcementMode.komitmen : EnforcementMode.mandiri,
              restrictionKind: restrictionKind,
              isChallengeLinked: isChallenge,
              minutesSinceLastPassEnded: minutesSinceLastEnded,
            );

      if (!mounted) return;
      setState(() {
        _isUninstallRequest = isUninstall;
        _packageName = pkg;
        _appLabel = label;
        _lockId = lockId;
        _trustedNowUtcMs = trustedNowMs;
        _previousIntents = prevIntents;
        _step = step;
        _remainingPauseSeconds = step.pauseSeconds;
        _loading = false;
      });

      if (step.blocked) {
        await _recordAttempt(UnlockAttemptOutcome.blocked, grantedMinutes: 0);
      } else if (!step.warnStreakBreak) {
        _startBreathPause();
      }
    } catch (e) {
      debugPrint('Error initializing UnlockRequestScreen: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  void _startBreathPause() {
    _breathTimer?.cancel();
    if (_remainingPauseSeconds <= 0) return;
    _breathTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_remainingPauseSeconds <= 1) {
        timer.cancel();
        setState(() => _remainingPauseSeconds = 0);
      } else {
        setState(() => _remainingPauseSeconds -= 1);
      }
    });
  }

  Future<void> _recordAttempt(
    UnlockAttemptOutcome outcome, {
    required int grantedMinutes,
  }) async {
    final step = _step;
    if (step == null) return;
    try {
      final nowMs = _trustedNowUtcMs > 0
          ? _trustedNowUtcMs
          : DateTime.now().toUtc().millisecondsSinceEpoch;
      final local = DateTime.fromMillisecondsSinceEpoch(nowMs, isUtc: true).toLocal();
      final db = await UnlockAttemptsDb.open();
      await db.insertAttempt(
        UnlockAttemptRecord(
          id: const Uuid().v4(),
          packageName: _packageName,
          appLabel: _appLabel,
          lockId: _lockId,
          attemptNo: step.attemptNoToday,
          ladderLevel: step.ladderLevel,
          intentText: _intentController.text.trim(),
          requestedMinutes: PolicyConstants.passDurationMinutes,
          grantedMinutes: grantedMinutes,
          outcome: outcome,
          createdAtUtc: nowMs,
          localHour: local.hour,
          localDow: local.weekday,
        ),
      );
      if (outcome == UnlockAttemptOutcome.passGranted) {
        await StreakService.recordPassGrantedToday(
          trustedNowUtc: DateTime.fromMillisecondsSinceEpoch(nowMs, isUtc: true),
          db: db,
        );
      }
      await db.close();
    } catch (e) {
      debugPrint('Failed to persist unlock_attempt: $e');
    }
  }

  Future<void> _cancelAndGoHome() async {
    await _recordAttempt(UnlockAttemptOutcome.cancelled, grantedMinutes: 0);
    try {
      await _channel.invokeMethod('cancelAndGoHome');
    } catch (_) {}
  }

  Future<void> _submitGrantPass() async {
    final step = _step;
    if (step == null || _submitting) return;

    final validation = IntentValidator.validate(_intentController.text);
    if (!validation.isValid) {
      setState(() => _validationError = validation.errorMessage);
      return;
    }

    setState(() {
      _submitting = true;
      _validationError = null;
    });

    if (step.requiresApproval) {
      // T15c Mode Komitmen: send temp_pass or uninstall_jeda approval request to trusted person
      try {
        final api = ApiService();
        final req = await api.createUnlockRequest(
          kind: _isUninstallRequest ? 'uninstall_jeda' : 'temp_pass',
          appLabel: _appLabel,
          reason: _intentController.text.trim(),
        );
        if (!_isUninstallRequest) {
          await _recordAttempt(
            UnlockAttemptOutcome.approvalRequested,
            grantedMinutes: 0,
          );
        }
        if (!mounted) return;
        setState(() => _submitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Permintaan sudah dikirim, menunggu respons dari orang yang kamu percaya.'),
            backgroundColor: JedaColors.primaryDark,
          ),
        );
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => RequestStatusScreen(
              initialRequest: req,
              apiOverride: api,
              onConsumed: (result) async {
                if (_isUninstallRequest) {
                  await _channel.invokeMethod('grantUninstallApproval', {
                    'durationMinutes': result.requestedMinutes,
                  });
                } else {
                  await _recordAttempt(
                    UnlockAttemptOutcome.passGranted,
                    grantedMinutes: result.requestedMinutes,
                  );
                  await _channel.invokeMethod('grantTemporaryPass', {
                    'packageName': _packageName,
                    'intentText': _intentController.text.trim(),
                    'durationMinutes': result.requestedMinutes,
                  });
                }
              },
            ),
          ),
        );
      } catch (e) {
        if (mounted) {
          setState(() {
            _submitting = false;
            _validationError = 'Butuh internet untuk meminta persetujuan ($e). Kunci tetap berlaku.';
          });
        }
      }
      return;
    }

    await _recordAttempt(
      UnlockAttemptOutcome.passGranted,
      grantedMinutes: step.durationMinutes,
    );

    try {
      await _channel.invokeMethod('grantTemporaryPass', {
        'packageName': _packageName,
        'intentText': _intentController.text.trim(),
        'durationMinutes': step.durationMinutes,
      });
    } catch (e) {
      debugPrint('Failed granting temporary pass: $e');
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancelAndGoHome();
      },
      child: Scaffold(
        backgroundColor: JedaColors.background,
        body: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: _buildBody(),
                ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    final step = _step;
    if (step == null) {
      return Column(
        children: [
          const Text('Tidak dapat memuat permintaan izin.', style: JedaTypography.body),
          const SizedBox(height: 16),
          JedaButton(
            label: 'Kembali ke Beranda',
            onPressed: _cancelAndGoHome,
            variant: JedaButtonVariant.primary,
          ),
        ],
      );
    }

    if (step.blocked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Izin Belum Tersedia — $_appLabel', style: JedaTypography.heading2),
          const SizedBox(height: 12),
          JedaCard(
            child: Text(
              step.message ?? 'Izin buka sementara tidak tersedia saat ini.',
              style: JedaTypography.body,
            ),
          ),
          const SizedBox(height: 24),
          JedaButton(
            label: 'Kembali ke Beranda',
            onPressed: _cancelAndGoHome,
            variant: JedaButtonVariant.primary,
          ),
        ],
      );
    }

    // Pass #3: show explicit streak-break warning BEFORE breath pause starts
    if (step.warnStreakBreak && !_streakBreakAcknowledged) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.warning_amber_rounded, color: JedaColors.error, size: 40),
          const SizedBox(height: 12),
          const Text('Izin ini memutus streak', style: JedaTypography.heading2),
          const SizedBox(height: 8),
          Text(
            'Ini adalah izin ke-${step.attemptNoToday} dari ${PolicyConstants.maxPassesPerDay} hari ini untuk membuka $_appLabel selama ${step.durationMinutes} menit. Jika kamu lanjut, streak fokusmu hari ini akan terputus.',
            style: JedaTypography.bodySecondary.copyWith(height: 1.5),
          ),
          if (_previousIntents.isNotEmpty) ...[
            const SizedBox(height: 16),
            _buildPreviousIntentsCard(),
          ],
          const SizedBox(height: 24),
          JedaButton(
            label: 'Batal & Jaga Streak',
            onPressed: _cancelAndGoHome,
            variant: JedaButtonVariant.primary,
          ),
          const SizedBox(height: 12),
          JedaButton(
            label: 'Lanjut dan putuskan streak',
            onPressed: () {
              setState(() => _streakBreakAcknowledged = true);
              _startBreathPause();
            },
            variant: JedaButtonVariant.destructive,
          ),
        ],
      );
    }

    // Active breath pause & written intent form
    final pauseDone = _remainingPauseSeconds <= 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _isUninstallRequest
              ? 'Minta Izin Hapus Jeda'
              : 'Minta Izin Buka — $_appLabel',
          style: JedaTypography.heading2,
        ),
        if (_isUninstallRequest) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: const BoxDecoration(
              color: Color(0xFFFCEAD9),
              borderRadius: JedaRadii.borderR12,
            ),
            child: Text(
              'Pemberitahuan: Saat sedang berada di Mode Komitmen, Anda tidak dapat menghapus Jeda secara langsung tanpa persetujuan Orang Terpercaya.',
              style: JedaTypography.body.copyWith(color: const Color(0xFF5A3114)),
            ),
          ),
        ],
        const SizedBox(height: 6),
        Text(
          'Izin ke-${step.attemptNoToday} dari ${PolicyConstants.maxPassesPerDay} hari ini • Durasi ${step.durationMinutes} menit (tanpa perpanjangan)',
          style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary),
        ),
        if (step.message != null && !step.warnStreakBreak) ...[
          const SizedBox(height: 10),
          JedaCard(
            backgroundColor: JedaColors.warningSoft,
            child: Text(
              step.message!,
              style: JedaTypography.labelBold.copyWith(color: JedaColors.warning),
            ),
          ),
        ],
        if (step.showPreviousIntent && _previousIntents.isNotEmpty) ...[
          const SizedBox(height: 12),
          _buildPreviousIntentsCard(),
        ],
        const SizedBox(height: 18),
        if (!pauseDone)
          JedaCard(
            child: Column(
              children: [
                const Text('Tarik napas sejenak...', style: JedaTypography.heading3),
                const SizedBox(height: 8),
                Text(
                  '$_remainingPauseSeconds detik',
                  style: JedaTypography.heading1.copyWith(color: JedaColors.primary),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Gunakan waktu singkat ini untuk memastikan kamu benar-benar perlu membuka aplikasi ini sekarang.',
                  textAlign: TextAlign.center,
                  style: JedaTypography.caption,
                ),
              ],
            ),
          )
        else ...[
          const Text('Apa tujuanmu membuka aplikasi ini?', style: JedaTypography.labelBold),
          const SizedBox(height: 8),
          TextField(
            controller: _intentController,
            maxLines: 3,
            autofocus: true,
            decoration: InputDecoration(
              hintText:
                  'Tulis niat singkat (minimal ${PolicyConstants.intentMinChars} karakter & ${PolicyConstants.intentMinWords} kata)...',
              errorText: _validationError,
              border: const OutlineInputBorder(borderRadius: JedaRadii.borderR12),
            ),
            onChanged: (_) {
              if (_validationError != null) {
                setState(() => _validationError = null);
              }
            },
          ),
          const SizedBox(height: 8),
          Text(
            step.requiresApproval
                ? 'Niat ini akan dikirim ke orang terpercayamu untuk meminta persetujuan izin buka 10 menit.'
                : 'Privasi: niat tertulis hanya disimpan lokal di perangkatmu (tidak dikirim ke server kecuali saat meminta persetujuan Orang Terpercaya).',
            style: JedaTypography.caption.copyWith(
              color: step.requiresApproval ? JedaColors.warning : JedaColors.textTertiary,
            ),
          ),
          const SizedBox(height: 20),
          JedaButton(
            label: _submitting
                ? (step.requiresApproval ? 'Mengirim permintaan...' : 'Membuka...')
                : (step.requiresApproval
                    ? 'Minta persetujuan orang terpercaya'
                    : 'Buka ${step.durationMinutes} Menit'),
            onPressed: _submitting ? null : _submitGrantPass,
            variant: JedaButtonVariant.primary,
          ),
        ],
        const SizedBox(height: 12),
        JedaButton(
          label: 'Batal & Kembali ke Beranda',
          onPressed: _cancelAndGoHome,
          variant: JedaButtonVariant.ghost,
        ),
      ],
    );
  }

  Widget _buildPreviousIntentsCard() {
    return JedaCard(
      backgroundColor: JedaColors.surfaceSecondary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Niatmu sebelumnya hari ini:', style: JedaTypography.labelBold),
          const SizedBox(height: 6),
          for (int i = 0; i < _previousIntents.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '${i + 1}. "${_previousIntents[i]}"',
                style: JedaTypography.caption.copyWith(color: JedaColors.textPrimary),
              ),
            ),
        ],
      ),
    );
  }
}
