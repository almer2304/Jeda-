import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/services/native_bridge_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/models/lock_entry.dart';
import '../../core/models/pending_change.dart';
import '../../core/models/quota_entry.dart';
import '../../core/models/trusted_models.dart';
import '../../core/widgets/in_app_notification_banner.dart';
import '../../core/widgets/spotlight_coach_mark.dart';
import '../../core/policy/policy_constants.dart';
import '../../core/policy/rule_change_gate.dart';
import '../../core/policy/rule_policy.dart';
import '../../core/services/streak_service.dart';
import '../../core/services/unlock_attempts_db.dart';
import '../../core/theme/jeda_colors.dart';
import '../../core/theme/jeda_radii.dart';
import '../../core/theme/jeda_spacing.dart';
import '../../core/theme/jeda_typography.dart';
import '../../core/widgets/app_icon_widget.dart';
import '../../core/widgets/app_usage_comparison_card.dart';
import '../../core/widgets/jeda_badge.dart';
import '../../core/widgets/jeda_bottom_sheet.dart';
import '../../core/widgets/jeda_button.dart';
import '../../core/widgets/jeda_card.dart';
import '../lock_manager/add_lock_screen.dart';
import '../lock_manager/add_quota_screen.dart';
import '../education/education_screen.dart';
import '../inbox/inbox_screen.dart';
import '../settings/settings_screen.dart';
import '../gamification/gamification_screen.dart';
import '../../core/models/api_models.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/providers/inbox_provider.dart';
import '../../core/services/api_service.dart';
import '../../core/services/fcm_service.dart';
import '../trusted/incoming_requests_screen.dart';
import '../trusted/request_status_screen.dart';
import '../trusted/trusted_person_screen.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  int _currentIndex = 0;
  final Set<int> _loadedTabs = {0};

  Widget _buildInboxNavIcon({required bool selected, required int badgeCount}) {
    final icon = Icon(selected ? Icons.inbox_rounded : Icons.inbox_outlined);
    if (badgeCount <= 0) return icon;
    return Badge(
      label: Text(badgeCount > 99 ? '99+' : '$badgeCount'),
      backgroundColor: JedaColors.error,
      textColor: Colors.white,
      child: icon,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDemoMode = ref.watch(demoModeProvider);
    final inboxBadgeCount = ref.watch(inboxProvider.select((s) => s.totalBadgeCount));
    return Scaffold(
      body: Column(
        children: [
          if (isDemoMode)
            Container(
              width: double.infinity,
              color: const Color(0xFFD9822B),
              padding: EdgeInsets.fromLTRB(
                16,
                MediaQuery.of(context).padding.top + 6,
                16,
                6,
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.science_outlined, size: 15, color: Colors.white),
                  SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'MODE DEMO • Tunggu 1–2 mnt & kunci demo bebas dihapus',
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: IndexedStack(
              index: _currentIndex,
              children: [
                DashboardBody(isTabVisible: _currentIndex == 0),
                _loadedTabs.contains(1) ? const InboxScreen() : const SizedBox.shrink(),
                _loadedTabs.contains(2) ? const GamificationScreen() : const SizedBox.shrink(),
                _loadedTabs.contains(3) ? const EducationScreen() : const SizedBox.shrink(),
                _loadedTabs.contains(4) ? const SettingsScreen() : const SizedBox.shrink(),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) {
          if (index != 0) {
            SpotlightCoachMark.dismiss();
          }
          if (index == 1) {
            ref.read(inboxProvider.notifier).refresh(silent: true);
          }
          setState(() {
            _currentIndex = index;
            _loadedTabs.add(index);
          });
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Beranda',
          ),
          NavigationDestination(
            icon: _buildInboxNavIcon(selected: false, badgeCount: inboxBadgeCount),
            selectedIcon: _buildInboxNavIcon(selected: true, badgeCount: inboxBadgeCount),
            label: 'Inbox',
          ),
          const NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people),
            label: 'Komunitas',
          ),
          const NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book),
            label: 'Edukasi',
          ),
          const NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune),
            label: 'Pengaturan',
          ),
        ],
      ),
    );
  }
}

class DashboardBody extends ConsumerStatefulWidget {
  final bool isTabVisible;
  const DashboardBody({super.key, this.isTabVisible = true});

  @override
  ConsumerState<DashboardBody> createState() => _DashboardBodyState();
}

class _DashboardBodyState extends ConsumerState<DashboardBody> with WidgetsBindingObserver {
  Timer? _countdownTimer;
  StreamSubscription? _blockEventSub;
  StreamSubscription<NeutralPushEvent>? _pushEventSub;
  List<LockEntry> _activeLocks = [];
  List<QuotaEntry> _quotas = [];
  int _hoursSaved = 0;
  int _streakDays = 0;
  int _incomingTrustedRequestsCount = 0;
  bool _isCommitmentMode = false;
  List<TrustedRelation> _asTrustedRelations = const [];
  UnlockRequestModel? _latestActiveRequest;
  PendingChange? _activePendingChange;
  final GlobalKey _modeIconKey = GlobalKey();
  final GlobalKey _guardianBadgeKey = GlobalKey();
  final GlobalKey _requestStatusIconKey = GlobalKey();
  final Set<String> _shownCoachMarksSession = {};
  String? _downtimeBannerMessage;
  DateTime? _trustedAnchorUtc;
  final Stopwatch _trustedElapsed = Stopwatch();
  bool _pendingRefreshTriggered = false;
  final Set<String> _activeChallengePackages = {};

  DateTime _currentTrustedNowUtc() {
    if (_trustedAnchorUtc != null && _trustedElapsed.isRunning) {
      return _trustedAnchorUtc!.add(_trustedElapsed.elapsed);
    }
    return DateTime.now().toUtc();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadLocalDataSync();
    // Initialize FCM listener on Frame 0 so foreground pushes arrive immediately without delay
    FcmService.instance.initialize();
    _initData();
    _pushEventSub = FcmService.instance.events.listen(_handleNeutralPushEvent);
    
    final nativeBridge = ref.read(nativeBridgeServiceProvider);
    _blockEventSub = nativeBridge.appBlockedEvents.listen((event) async {
      if (event.startsWith('EMERGENCY_TICKET_USED:')) {
        final parts = event.split(':');
        if (parts.length >= 3) {
          final quotaId = parts[1];
          final durationMinutes = int.tryParse(parts[2]) ?? 5;
          final storage = ref.read(storageServiceProvider);
          await storage.useEmergencyTicket(quotaId, durationMinutes);
          _initData();
        }
      } else if (event.startsWith('QUOTA_USAGE:')) {
        final parts = event.split(':');
        if (parts.length >= 3) {
          final packageName = parts[1];
          final seconds = int.tryParse(parts[2]) ?? 0;
          final storage = ref.read(storageServiceProvider);
          await storage.addQuotaUsage(packageName, seconds);
          _initData();
        }
      } else if (event.startsWith('FORCED_OPEN:') || event.startsWith('BLOCKED:') || event.startsWith('ATTEMPT:')) {
        final packageName = event.split(':').last.trim();
        await _handleBlockedAppAttempt(packageName);
      } else if (event.isNotEmpty && event.contains('.')) {
        final packageName = event.trim();
        await _handleBlockedAppAttempt(packageName);
      }
    });
  }

  Future<void> _handleBlockedAppAttempt(String packageName) async {
    // Privacy guarantee: only report forced-open attempts when user is actively participating in a challenge for this package.
    // Streak Stage 2: solo/local streak is governed strictly by daily_log + T14 temporary passes, NOT by the old 4x tolerance rule.
    if (!_activeChallengePackages.contains(packageName)) return;
    try {
      final api = ref.read(apiServiceProvider);
      if (await api.isLoggedIn()) {
        await api.reportForcedOpen(packageName);
      }
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant DashboardBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isTabVisible && widget.isTabVisible) {
      // Immediately reflect cached Mode Komitmen & coach-mark on Frame 1 when returning to Beranda
      final storage = ref.read(storageServiceProvider);
      final cachedCommitment = storage.isCommitmentMode();
      final cachedAsTrusted = storage.getCachedTrustedMe()?.asTrusted ?? const [];
      final cachedPending = storage.getActivePendingChange();
      if (cachedCommitment != _isCommitmentMode ||
          cachedAsTrusted.length != _asTrustedRelations.length ||
          cachedPending?.id != _activePendingChange?.id) {
        setState(() {
          _isCommitmentMode = cachedCommitment;
          _asTrustedRelations = cachedAsTrusted;
          _activePendingChange = cachedPending;
        });
      }
      _maybeShowStatusCoachMark(storage);
      _initData();
    } else if (oldWidget.isTabVisible && !widget.isTabVisible) {
      SpotlightCoachMark.dismiss();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _initData();
      ref.read(inboxProvider.notifier).refresh(silent: true);
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      _countdownTimer?.cancel();
      _countdownTimer = null;
    }
  }

  void _loadLocalDataSync() {
    final storage = ref.read(storageServiceProvider);
    _activeLocks = storage.getActiveLocksSync();
    _quotas = storage.getAllQuotasSync();
    _hoursSaved = storage.getTotalHoursSavedSync();
    _streakDays = storage.getStreakDaysSync();
    _isCommitmentMode = storage.isCommitmentMode();
    _asTrustedRelations = storage.getCachedTrustedMe()?.asTrusted ?? const [];
    _activePendingChange = storage.getActivePendingChange();
    // Trigger coach-mark immediately from cached state (zero network delay)
    _maybeShowStatusCoachMark(storage);
  }

  Future<void> _initData() async {
    final storage = ref.read(storageServiceProvider);
    final nativeBridge = ref.read(nativeBridgeServiceProvider);

    // Fetch ClockGuard monotonic trustedNow FIRST so tampered device clocks never expire/reset rules
    final nowUtc = await nativeBridge.getTrustedNowUtc();
    _trustedAnchorUtc = nowUtc;
    _trustedElapsed
      ..reset()
      ..start();
    _pendingRefreshTriggered = false;

    await storage.cleanExpiredLocks(nowUtc: nowUtc);

    try {
      final nativeUsage = await nativeBridge.getNativeQuotaUsage();
      if (nativeUsage.isNotEmpty) {
        await storage.syncNativeQuotaUsage(nativeUsage, nowUtc: nowUtc);
      }
    } catch (_) {}

    final active = await storage.getActiveLocks(nowUtc: nowUtc);
    final quotaList = await storage.getAllQuotas(nowUtc: nowUtc);
    final hours = await storage.getTotalHoursSaved();
    final streakResult = await StreakService.reconcileLocalStreak(
      trustedNowUtc: nowUtc,
      activeLocks: active,
      activeQuotas: quotaList,
      storage: storage,
    );
    final int streak = streakResult.currentStreakDays;

    // Update UI immediately with fresh local storage data (Frame 0/1)
    if (mounted) {
      setState(() {
        _activeLocks = active;
        _quotas = quotaList;
        _hoursSaved = hours;
        _streakDays = streak;
      });
      _updateCountdownTimer();
    }

    // Immediately sync local rules to Android Native so blocking never waits on network latency
    final rules = storage.getActiveRules(nowUtc: nowUtc);
    if (rules.isNotEmpty) {
      await nativeBridge.startMonitoring(rules);
      await nativeBridge.updateBlockedList(rules);
    }

    // Remote sync in background: local daily_log is the single source of truth; push snapshot to server for leaderboard/badges
    final api = ref.read(apiServiceProvider);
    StreakService.syncToServerIfLoggedIn(api: api, result: streakResult);
    _syncTrustedAndFcmInBackground(api: api, storage: storage, nativeBridge: nativeBridge);

    // Opt-in rule sync only (default OFF for solo privacy). Minimal payload: no app_name or schedule details.
    if (storage.isCloudRuleSyncEnabled() && await api.isLoggedIn() && active.isNotEmpty) {
      final lockDataList = active.map((l) => {
        'id': l.id,
        'package_name': l.packageName,
        'lock_type': l.isScheduled ? 'scheduled' : 'direct',
        'duration_hours': l.durationHours,
        'is_active': l.isActive,
      }).toList();
      api.syncLocks(lockDataList);
    }

    bool addedChallengeRules = false;
    try {
      if (await api.isLoggedIn()) {
        final myChallenges = await api.getMyChallenges();
        _activeChallengePackages.clear();
        for (final ch in myChallenges) {
          if (ch.status == 'active' && ch.myStatus != 'invited' && ch.myStatus != 'declined' && ch.myStatus != 'surrendered') {
            _activeChallengePackages.add(ch.packageName);
            final endMillis = ch.endTime?.millisecondsSinceEpoch ?? DateTime.now().add(Duration(hours: ch.durationHours)).millisecondsSinceEpoch;
            final alreadyBlocked = rules.any((r) => r['packageName'] == ch.packageName);
            if (!alreadyBlocked && DateTime.now().millisecondsSinceEpoch < endMillis) {
              rules.add({
                'packageName': ch.packageName,
                'isScheduled': false,
                'endTimeMillis': endMillis,
                'isChallenge': true,
                'challengeId': ch.id,
              });
              addedChallengeRules = true;
            }
          }
        }
      }
    } catch (_) {}

    if (rules.isNotEmpty) {
      if (addedChallengeRules) {
        await ref.read(nativeBridgeServiceProvider).startMonitoring(rules);
        await ref.read(nativeBridgeServiceProvider).updateBlockedList(rules);
      }
    } else {
      try { await ref.read(nativeBridgeServiceProvider).stopMonitoring(); } catch (_) {}
    }

    // T13c fail-closed refresh of PendingChange on init/resume using ClockGuard trustedNow
    final refreshedPending = await storage.refreshPendingChangeStatus(nowUtc);
    // Resilience check: detect service downtime gap while active rules existed
    final downtime = await nativeBridge.checkServiceDowntime();
    final detectedDowntimeMsg =
        (downtime != null && downtime['detected'] == true && (downtime['message'] as String?)?.isNotEmpty == true)
            ? downtime['message'] as String
            : null;
    if (mounted) {
      setState(() {
        _activePendingChange = refreshedPending;
        if (detectedDowntimeMsg != null) {
          _downtimeBannerMessage = detectedDowntimeMsg;
        }
      });
      _updateCountdownTimer();
    }
  }

  void _updateCountdownTimer() {
    bool needsTimer() {
      final hasDirect = _activeLocks.any((l) => l.isActive && !l.isScheduled);
      final hasPendingWait = _activePendingChange != null &&
          _activePendingChange!.status == PendingChangeStatus.pending &&
          _activePendingChange!.modeAtRequest == 'mandiri';
      return hasDirect || hasPendingWait;
    }

    if (needsTimer()) {
      if (_countdownTimer == null || !_countdownTimer!.isActive) {
        _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
          if (!mounted) {
            timer.cancel();
            _countdownTimer = null;
            return;
          }
          final pending = _activePendingChange;
          if (pending != null &&
              pending.status == PendingChangeStatus.pending &&
              pending.modeAtRequest == 'mandiri' &&
              !_pendingRefreshTriggered &&
              !_currentTrustedNowUtc().isBefore(pending.effectiveAtUtc)) {
            _pendingRefreshTriggered = true;
            _initData();
            return;
          }
          if (!needsTimer()) {
            timer.cancel();
            _countdownTimer = null;
          }
          setState(() {});
        });
      }
    } else {
      _countdownTimer?.cancel();
      _countdownTimer = null;
    }
  }

  @override
  void dispose() {
    SpotlightCoachMark.dismiss();
    WidgetsBinding.instance.removeObserver(this);
    _countdownTimer?.cancel();
    _blockEventSub?.cancel();
    _pushEventSub?.cancel();
    super.dispose();
  }

  Future<void> _openPushDestination(NeutralPushEvent event) async {
    if (!mounted) return;
    if (event.type == 'unlock_request') {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const IncomingRequestsScreen()));
      _initData();
      return;
    }
    if (event.type == 'unlock_decision') {
      final api = ref.read(apiServiceProvider);
      final storage = ref.read(storageServiceProvider);
      final nativeBridge = ref.read(nativeBridgeServiceProvider);
      try {
        final reqId = event.data['request_id']?.toString();
        UnlockRequestModel? targetReq;
        if (reqId != null && reqId.isNotEmpty) {
          targetReq = await api.getUnlockRequestDetail(reqId);
        } else {
          final mine = await api.getMyUnlockRequests(limit: 1);
          if (mine.isNotEmpty) targetReq = mine.first;
        }
        if (targetReq != null && mounted) {
          await _openRequestStatusScreen(targetReq, api: api, storage: storage, nativeBridge: nativeBridge);
          return;
        }
      } catch (_) {}
    }
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const TrustedPersonScreen()));
    _initData();
  }

  Future<void> _openRequestStatusScreen(
    UnlockRequestModel req, {
    required ApiService api,
    required StorageService storage,
    required NativeBridgeService nativeBridge,
  }) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RequestStatusScreen(
          initialRequest: req,
          apiOverride: api,
          onConsumed: (result) async {
            if (result.kind == 'loosen_rule') {
              final nowUtc = await nativeBridge.getTrustedNowUtc();
              await storage.applyConsumedCommitmentPendingChange(nowUtc);
            }
          },
          onTerminalNotApproved: () {
            if (req.kind == 'loosen_rule') {
              storage.cancelActivePendingChange();
            }
          },
        ),
      ),
    );
    _initData();
    ref.read(inboxProvider.notifier).refresh(silent: true);
  }

  void _handleNeutralPushEvent(NeutralPushEvent event) {
    if (!mounted) return;
    if (event.openedFromTap) {
      _openPushDestination(event);
      return;
    }
    // Foreground push: show auto-dismissing top floating banner (immune to Android Accessibility SnackBar hang)
    InAppNotificationBanner.show(
      context: context,
      title: event.title,
      body: event.body,
      actionLabel: 'Lihat',
      duration: const Duration(seconds: 4),
      onTap: () => _openPushDestination(event),
    );
    _initData();
    ref.read(inboxProvider.notifier).refresh(silent: true);
  }

  void _maybeShowStatusCoachMark(StorageService storage) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.isTabVisible) return;
      final route = ModalRoute.of(context);
      if (route != null && !route.isCurrent) return;

      final hasRequestIcon = _latestActiveRequest != null ||
          _activePendingChange?.status == PendingChangeStatus.awaitingApproval;

      if (hasRequestIcon &&
          !_shownCoachMarksSession.contains('request_status_v1') &&
          !storage.hasSeenCoachMark('request_status_v1')) {
        _shownCoachMarksSession.add('request_status_v1');
        storage.markCoachMarkSeen('request_status_v1');
        SpotlightCoachMark.show(
          context: context,
          targetKey: _requestStatusIconKey,
          title: 'Status Permintaan Aktif',
          subtitle: 'Ketuk ikon ini kapan saja untuk memantau atau membuka kembali status persetujuanmu.',
          onTargetTap: _showActiveRequestInfoSheet,
        );
        return;
      }

      if (_isCommitmentMode &&
          !_shownCoachMarksSession.contains('mode_komitmen_v1') &&
          !storage.hasSeenCoachMark('mode_komitmen_v1')) {
        _shownCoachMarksSession.add('mode_komitmen_v1');
        storage.markCoachMarkSeen('mode_komitmen_v1');
        SpotlightCoachMark.show(
          context: context,
          targetKey: _modeIconKey,
          title: 'Mode Komitmen Aktif',
          subtitle: 'Ketuk ikon ini untuk melihat status mode saat ini dan menu Orang Terpercaya.',
          onTargetTap: _showModeInfoSheet,
        );
        return;
      }

      final activeGuarded = _asTrustedRelations.where((r) => r.isCommitmentActive).toList();
      if (activeGuarded.isNotEmpty &&
          !_shownCoachMarksSession.contains('guardian_badge_v1') &&
          !storage.hasSeenCoachMark('guardian_badge_v1')) {
        final names = activeGuarded.map((r) => r.displayLabel).join(', ');
        _shownCoachMarksSession.add('guardian_badge_v1');
        storage.markCoachMarkSeen('guardian_badge_v1');
        SpotlightCoachMark.show(
          context: context,
          targetKey: _guardianBadgeKey,
          title: 'Kamu Orang Terpercaya',
          subtitle: 'Kamu menjadi orang terpercaya bagi $names. Ketuk badge ini untuk melihat detailnya.',
          onTargetTap: _showGuardianInfoSheet,
        );
      }
    });
  }

  Future<void> _showModeInfoSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: JedaColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: JedaRadii.sheetTop),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    _isCommitmentMode ? Icons.verified_user_rounded : Icons.shield_outlined,
                    color: _isCommitmentMode ? JedaColors.primaryDark : JedaColors.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    _isCommitmentMode ? 'Mode Komitmen Aktif' : 'Mode Mandiri Aktif',
                    style: JedaTypography.heading3,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                _isCommitmentMode
                    ? 'Semua permintaan akses sementara dan pelonggaran aturan memerlukan persetujuan dari orang terpercayamu.'
                    : 'Kamu menjaga komitmen secara mandiri (maks 3 izin sementara/hari dan masa tunggu pelonggaran 24/72 jam).',
                style: JedaTypography.body.copyWith(color: JedaColors.textSecondary),
              ),
              if (_incomingTrustedRequestsCount > 0) ...[
                const SizedBox(height: 12),
                JedaButton(
                  label: 'Lihat $_incomingTrustedRequestsCount Permintaan Masuk',
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const IncomingRequestsScreen()),
                    ).then((_) => _initData());
                  },
                ),
              ],
              const SizedBox(height: 12),
              JedaButton(
                label: 'Buka Pengaturan Orang Terpercaya',
                variant: _incomingTrustedRequestsCount > 0
                    ? JedaButtonVariant.secondary
                    : JedaButtonVariant.primary,
                onPressed: () {
                  Navigator.pop(ctx);
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const TrustedPersonScreen()),
                  ).then((_) => _initData());
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showGuardianInfoSheet() async {
    final activeGuarded = _asTrustedRelations.where((r) => r.isCommitmentActive).toList();
    final pendingInvites = _asTrustedRelations.where((r) => r.status == 'invited').toList();

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: JedaColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: JedaRadii.sheetTop),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F766E).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.handshake_rounded,
                      color: Color(0xFF0F766E),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Peran Orang Terpercaya',
                      style: JedaTypography.heading3,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (activeGuarded.isNotEmpty) ...[
                Text(
                  'Kamu adalah Orang Terpercaya bagi:',
                  style: JedaTypography.labelBold.copyWith(color: JedaColors.textPrimary),
                ),
                const SizedBox(height: 8),
                ...activeGuarded.map(
                  (rel) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: JedaColors.background,
                        borderRadius: JedaRadii.borderR12,
                        border: Border.all(color: JedaColors.border),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.person_rounded, size: 18, color: Color(0xFF0F766E)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(rel.displayLabel, style: JedaTypography.labelBold),
                                if (rel.counterpartyUsername != null)
                                  Text(
                                    '@${rel.counterpartyUsername}',
                                    style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary),
                                  ),
                              ],
                            ),
                          ),
                          JedaBadge(
                            label: rel.status == 'pending_removal' ? 'Masa tunggu 72j' : 'Aktif',
                            variant: rel.status == 'pending_removal'
                                ? JedaBadgeVariant.warning
                                : JedaBadgeVariant.success,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              if (pendingInvites.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Undangan menunggu jawaban (${pendingInvites.length}): '
                  '${pendingInvites.map((r) => r.displayLabel).join(', ')}',
                  style: JedaTypography.caption.copyWith(color: JedaColors.warning),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                'Kamu dapat menyetujui atau menolak permintaan izin buka sementara dan pelonggaran aturan dari mereka melalui Inbox atau menu Orang Terpercaya.',
                style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary),
              ),
              if (_incomingTrustedRequestsCount > 0) ...[
                const SizedBox(height: 14),
                JedaButton(
                  label: 'Lihat $_incomingTrustedRequestsCount Permintaan Masuk',
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const IncomingRequestsScreen()),
                    ).then((_) => _initData());
                  },
                ),
              ],
              const SizedBox(height: 10),
              JedaButton(
                label: 'Buka Menu Orang Terpercaya',
                variant: _incomingTrustedRequestsCount > 0
                    ? JedaButtonVariant.secondary
                    : JedaButtonVariant.primary,
                onPressed: () {
                  Navigator.pop(ctx);
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const TrustedPersonScreen()),
                  ).then((_) => _initData());
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showActiveRequestInfoSheet() async {
    final req = _latestActiveRequest;
    final pending = _activePendingChange;
    final isApproved = req?.status == 'approved';

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: JedaColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: JedaRadii.sheetTop),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isApproved ? Icons.mark_chat_read_rounded : Icons.hourglass_top_rounded,
                    color: isApproved ? JedaColors.primaryDark : JedaColors.warning,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isApproved
                          ? 'Permintaan Sudah Disetujui'
                          : 'Menunggu Persetujuan Orang Terpercaya',
                      style: JedaTypography.heading3,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                req != null
                    ? '${req.kind == 'loosen_rule' ? 'Pelonggaran aturan' : 'Izin buka ${req.requestedMinutes} menit'} untuk ${req.appLabel}.'
                    : 'Permintaan pelonggaran untuk ${pending?.targetLabel ?? 'aturan'} sedang menunggu jawaban.',
                style: JedaTypography.body.copyWith(color: JedaColors.textSecondary),
              ),
              const SizedBox(height: 14),
              JedaButton(
                label: 'Buka Status Permintaan',
                onPressed: () async {
                  Navigator.pop(ctx);
                  final api = ref.read(apiServiceProvider);
                  final storage = ref.read(storageServiceProvider);
                  final nativeBridge = ref.read(nativeBridgeServiceProvider);
                  try {
                    final target = req ??
                        (pending?.requestId != null
                            ? await api.getUnlockRequestDetail(pending!.requestId!)
                            : null);
                    if (target != null && mounted) {
                      await _openRequestStatusScreen(
                        target,
                        api: api,
                        storage: storage,
                        nativeBridge: nativeBridge,
                      );
                    }
                  } catch (_) {}
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _syncTrustedAndFcmInBackground({
    required ApiService api,
    required StorageService storage,
    required NativeBridgeService nativeBridge,
  }) async {
    final cachedCommitment = storage.isCommitmentMode();
    if (mounted && _isCommitmentMode != cachedCommitment) {
      setState(() => _isCommitmentMode = cachedCommitment);
    }
    await nativeBridge.setCommitmentMode(cachedCommitment);

    try {
      if (!await api.isLoggedIn()) return;
      // Register FCM token + native heartbeat credentials (graceful fallback if Play Services/permission missing)
      FcmService.instance.registerDeviceIfLoggedIn(
        api: api,
        storage: storage,
        nativeBridge: nativeBridge,
      );

      final snap = await api.getTrustedMe();
      final modeState = await storage.saveCachedTrustedMe(snap);
      await nativeBridge.setCommitmentMode(modeState.isCommitmentMode);

      // Reflect Mode Komitmen & Orang Terpercaya badge immediately without waiting for secondary request calls
      if (mounted &&
          (_isCommitmentMode != modeState.isCommitmentMode ||
              _asTrustedRelations.length != snap.asTrusted.length)) {
        setState(() {
          _isCommitmentMode = modeState.isCommitmentMode;
          _asTrustedRelations = snap.asTrusted;
        });
        _maybeShowStatusCoachMark(storage);
      }

      int incomingPending = 0;
      try {
        final incoming = await api.getIncomingUnlockRequests(status: 'pending');
        incomingPending = incoming.length;
      } catch (_) {}

      UnlockRequestModel? latestActiveReq;
      try {
        final mine = await api.getMyUnlockRequests(limit: 5);
        for (final r in mine) {
          if (r.status == 'pending' || r.status == 'approved') {
            latestActiveReq = r;
            break;
          }
        }
      } catch (_) {}

      // Recover any awaitingApproval PendingChange if user force-closed app before consume completed
      final pending = storage.getActivePendingChange();
      if (pending != null &&
          pending.status == PendingChangeStatus.awaitingApproval &&
          pending.requestId != null) {
        try {
          final latestReq = await api.getUnlockRequestDetail(pending.requestId!);
          if (latestReq.status == 'approved') {
            final key = await storage.getOrCreateConsumeKey(latestReq.id);
            await api.consumeUnlockRequest(latestReq.id, key);
            final nowUtc = await nativeBridge.getTrustedNowUtc();
            await storage.applyConsumedCommitmentPendingChange(nowUtc);
          } else if (latestReq.isFinalForPolling && latestReq.status != 'consumed') {
            await storage.cancelActivePendingChange();
          }
        } catch (_) {}
      }

      if (mounted) {
        setState(() {
          _isCommitmentMode = modeState.isCommitmentMode;
          _asTrustedRelations = snap.asTrusted;
          _incomingTrustedRequestsCount = incomingPending;
          _latestActiveRequest = latestActiveReq;
          _activePendingChange = storage.getActivePendingChange();
        });
        _maybeShowStatusCoachMark(storage);
      }
    } catch (_) {
      // Fail-closed: keep cached commitment mode when offline
    }
  }

  String _formatDuration(Duration duration) {
    if (duration.isNegative) return "00:00:00";
    if (duration.inDays > 0) {
      int remainingDays = duration.inDays;
      final months = remainingDays ~/ 30;
      remainingDays %= 30;
      final weeks = remainingDays ~/ 7;
      final days = remainingDays % 7;
      final hours = duration.inHours.remainder(24);

      final parts = <String>[];
      if (months > 0) parts.add("$months bln");
      if (weeks > 0) parts.add("$weeks mgg");
      if (days > 0) parts.add("$days hr");
      if (hours > 0 && months == 0) parts.add("$hours jam");
      return parts.isEmpty ? "0 jam" : parts.join(" ");
    }
    String twoDigits(int n) => n.toString().padLeft(2, "0");
    return "${twoDigits(duration.inHours)}:${twoDigits(duration.inMinutes.remainder(60))}:${twoDigits(duration.inSeconds.remainder(60))}";
  }

  String _formatTotalDetoxHours(int totalHours) {
    int remaining = totalHours;
    final months = remaining ~/ (30 * 24);
    remaining %= (30 * 24);
    final weeks = remaining ~/ (7 * 24);
    remaining %= (7 * 24);
    final days = remaining ~/ 24;
    final hours = remaining % 24;

    final parts = <String>[];
    if (months > 0) parts.add('$months Bulan');
    if (weeks > 0) parts.add('$weeks Minggu');
    if (days > 0) parts.add('$days Hari');
    if (hours > 0) parts.add('$hours Jam');
    if (parts.isEmpty) return '$totalHours Jam';
    return parts.join(' ');
  }

  String _formatSecondsToMinutes(int seconds) {
    final mins = seconds ~/ 60;
    return "$mins mnt";
  }

  void _showAddOptionModal() {
    JedaBottomSheet.show(
      context: context,
      title: 'Pilih Mode Pembatasan',
      subtitle: 'Tentukan bagaimana Anda ingin mengelola waktu layar hari ini.',
      child: Column(
        children: [
          _buildModeOptionTile(
            title: 'Kuota Harian (Budget Waktu)',
            desc: 'Bebas membuka aplikasi terpilih sampai jatah menit harian tercapai.',
            icon: Icons.timelapse_outlined,
            onTap: () async {
              Navigator.pop(context);
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (context) => const AddQuotaScreen()),
              );
              _initData();
            },
          ),
          const SizedBox(height: 12),
          _buildModeOptionTile(
            title: 'Detoks Penuh & Jadwal Rutin',
            desc: 'Kunci langsung dengan durasi penuh atau jadwalkan di jam-jam tertentu.',
            icon: Icons.shield_outlined,
            onTap: () async {
              Navigator.pop(context);
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (context) => const AddLockScreen()),
              );
              _initData();
            },
          ),
        ],
      ),
    );
  }

  Widget _buildModeOptionTile({
    required String title,
    required String desc,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return JedaCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
              color: JedaColors.primarySoft,
              borderRadius: JedaRadii.borderR12,
            ),
            child: Icon(icon, color: JedaColors.primaryDark, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: JedaTypography.labelBold),
                const SizedBox(height: 4),
                Text(desc, style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary, height: 1.35)),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: JedaColors.textTertiary, size: 20),
        ],
      ),
    );
  }

  String _formatDaysToText(List<int> days) {
    if (days.isEmpty) return 'Tidak ada hari dipilih';
    final sorted = List<int>.from(days)..sort();
    if (sorted.length == 7) return 'Setiap Hari';
    if (sorted.length == 5 && sorted.every((d) => d >= 1 && d <= 5)) {
      return 'Senin - Jumat (Hari Kerja)';
    }
    if (sorted.length == 2 && sorted.contains(6) && sorted.contains(7)) {
      return 'Sabtu - Minggu (Akhir Pekan)';
    }
    const dayMap = {
      1: 'Senin',
      2: 'Selasa',
      3: 'Rabu',
      4: 'Kamis',
      5: 'Jumat',
      6: 'Sabtu',
      7: 'Minggu',
    };
    return sorted.map((d) => dayMap[d] ?? '$d').join(', ');
  }

  Widget _buildDetailRow({
    required String label,
    required String value,
    required IconData icon,
    Color? valueColor,
    bool isBold = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Row(
            children: [
              Icon(icon, size: 16, color: JedaColors.textSecondary),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  style: JedaTypography.bodySecondary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: isBold
                ? JedaTypography.labelBold.copyWith(color: valueColor ?? JedaColors.textPrimary)
                : JedaTypography.body.copyWith(color: valueColor ?? JedaColors.textPrimary),
          ),
        ),
      ],
    );
  }

  String _formatDeletionCooldown(Duration d) {
    final days = d.inDays;
    final hours = d.inHours % 24;
    final mins = d.inMinutes % 60;
    if (days > 0) {
      return '$days Hari $hours Jam';
    }
    if (hours > 0) {
      return '$hours Jam $mins Menit';
    }
    return '${mins.clamp(1, 59)} Menit';
  }

  Widget _buildPsychologicalGoalSection({
    required String? focusGoal,
    required String? description,
    required VoidCallback onEditTap,
  }) {
    final hasGoal = focusGoal != null && focusGoal.trim().isNotEmpty;
    final hasDesc = description != null && description.trim().isNotEmpty;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: JedaColors.primarySoft.withValues(alpha: 0.55),
        borderRadius: JedaRadii.borderR12,
        border: Border.all(color: JedaColors.primary.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.psychology_outlined, size: 18, color: JedaColors.primaryDark),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Jangkar Psikologis & Tujuan Fokus',
                  style: JedaTypography.caption.copyWith(
                    color: JedaColors.primaryDark,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              InkWell(
                onTap: onEditTap,
                borderRadius: JedaRadii.borderR8,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(
                    'Ubah',
                    style: JedaTypography.caption.copyWith(
                      color: JedaColors.primaryDark,
                      fontWeight: FontWeight.w700,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            hasGoal ? '🎯 ${focusGoal.trim()}' : '🎯 Menjaga kendali diri & ketenangan pikiran',
            style: JedaTypography.labelBold.copyWith(color: JedaColors.textPrimary),
          ),
          const SizedBox(height: 4),
          Text(
            hasDesc
                ? '“${description.trim()}”'
                : '“Setiap kali kamu menahan impuls membuka aplikasi ini, kamu sedang memperkuat otot fokus dan ketenangan pikiranmu.”',
            style: JedaTypography.caption.copyWith(
              color: JedaColors.textSecondary,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openEditLock(LockEntry lock, BuildContext sheetCtx) async {
    if (sheetCtx.mounted) {
      Navigator.pop(sheetCtx);
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AddLockScreen(
          editingLock: lock,
          isChallengeLinked: _activeChallengePackages.contains(lock.packageName),
        ),
      ),
    );
    _initData();
    ref.read(inboxProvider.notifier).refresh(silent: true);
  }

  Future<void> _openEditQuota(QuotaEntry quota, BuildContext sheetCtx) async {
    if (sheetCtx.mounted) {
      Navigator.pop(sheetCtx);
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AddQuotaScreen(editingQuota: quota),
      ),
    );
    _initData();
    ref.read(inboxProvider.notifier).refresh(silent: true);
  }

  Future<List<UnlockAttemptRecord>> _loadTodayGrantedPasses() async {
    try {
      final trustedLocal = _currentTrustedNowUtc().toLocal();
      final dayStartLocal = DateTime(trustedLocal.year, trustedLocal.month, trustedLocal.day);
      final dayEndLocal = dayStartLocal.add(const Duration(days: 1));
      final db = await UnlockAttemptsDb.open();
      try {
        return await db.getGrantedPassesInRange(
          dayStartLocal.toUtc().millisecondsSinceEpoch,
          dayEndLocal.toUtc().millisecondsSinceEpoch,
        );
      } finally {
        await db.close();
      }
    } catch (_) {
      return const [];
    }
  }

  Widget _buildDailyPassUsageCard({
    required List<String> packageNames,
    required bool isDetox,
  }) {
    return FutureBuilder<List<UnlockAttemptRecord>>(
      future: _loadTodayGrantedPasses(),
      builder: (context, snapshot) {
        final allToday = snapshot.data ?? const <UnlockAttemptRecord>[];
        final totalUsed = allToday.length;
        const maxPasses = PolicyConstants.maxPassesPerDay;
        final remaining = (maxPasses - totalUsed).clamp(0, maxPasses);

        final pkgSet = packageNames.toSet();
        final forThisRule = allToday.where((r) => pkgSet.contains(r.packageName)).toList();
        final forOtherApps = allToday.where((r) => !pkgSet.contains(r.packageName)).toList();

        final String streakLabel;
        final JedaBadgeVariant badgeVariant;
        if (totalUsed < PolicyConstants.cleanDayMaxPasses) {
          streakLabel = 'Streak aman';
          badgeVariant = JedaBadgeVariant.success;
        } else if (totalUsed == PolicyConstants.cleanDayMaxPasses) {
          streakLabel = 'Izin berikutnya memutus streak';
          badgeVariant = JedaBadgeVariant.warning;
        } else {
          streakLabel = 'Streak hari ini terputus';
          badgeVariant = JedaBadgeVariant.error;
        }

        return JedaCard(
          backgroundColor: JedaColors.surfaceSecondary,
          borderColor: JedaColors.border,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.key_outlined, size: 18, color: JedaColors.primaryDark),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Izin Sementara Hari Ini',
                      style: JedaTypography.labelBold,
                    ),
                  ),
                  JedaBadge(
                    label: '$totalUsed / $maxPasses terpakai',
                    variant: badgeVariant,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Sisa $remaining izin hari ini • $streakLabel',
                style: JedaTypography.caption.copyWith(
                  color: totalUsed >= PolicyConstants.cleanDayMaxPasses
                      ? (totalUsed > PolicyConstants.cleanDayMaxPasses
                          ? JedaColors.error
                          : JedaColors.warning)
                      : JedaColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (isDetox) ...[
                const SizedBox(height: 4),
                Text(
                  'Detoks Penuh tidak mendukung izin sementara.',
                  style: JedaTypography.caption.copyWith(color: JedaColors.textTertiary),
                ),
              ],
              if (snapshot.connectionState == ConnectionState.waiting) ...[
                const SizedBox(height: 8),
                Text(
                  'Memuat riwayat izin...',
                  style: JedaTypography.caption.copyWith(color: JedaColors.textTertiary),
                ),
              ] else if (allToday.isEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Belum ada izin sementara yang dipakai hari ini.',
                  style: JedaTypography.caption.copyWith(color: JedaColors.textTertiary),
                ),
              ] else ...[
                if (forThisRule.isNotEmpty) ...[
                  const Divider(height: 18, color: JedaColors.border),
                  ...forThisRule.map((rec) {
                    final localTime = DateTime.fromMillisecondsSinceEpoch(
                      rec.createdAtUtc,
                      isUtc: true,
                    ).toLocal();
                    final timeStr = DateFormat('HH:mm').format(localTime);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            timeStr,
                            style: JedaTypography.caption.copyWith(
                              color: JedaColors.primaryDark,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '“${rec.intentText}” (${rec.grantedMinutes} mnt)',
                              style: JedaTypography.caption.copyWith(color: JedaColors.textPrimary),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
                if (forOtherApps.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Dipakai juga di aplikasi lain: ${forOtherApps.map((r) {
                      final t = DateFormat('HH:mm').format(
                        DateTime.fromMillisecondsSinceEpoch(r.createdAtUtc, isUtc: true).toLocal(),
                      );
                      return '${r.appLabel} ($t)';
                    }).join(', ')}',
                    style: JedaTypography.caption.copyWith(color: JedaColors.textTertiary),
                  ),
                ],
              ],
            ],
          ),
        );
      },
    );
  }

  void _showLockDetailModal(LockEntry lock) {
    final isScheduled = lock.isScheduled;
    final trustedNow = _currentTrustedNowUtc();
    final isCurrentlyBlocking = lock.isCurrentlyBlockingAt(trustedNow);
    final intervals = lock.allIntervals;
    final storage = ref.read(storageServiceProvider);
    final canDeleteNow = storage.canDeleteLockNow(itemId: lock.id);
    final remainingCooldown = storage.getRemainingDeletionCooldown();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: JedaColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: JedaRadii.sheetTop),
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 20),
                    decoration: BoxDecoration(
                      color: JedaColors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    AppIconWidget(
                      packageName: lock.packageName,
                      size: 54,
                      borderRadius: JedaRadii.borderR16,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            lock.appName,
                            style: JedaTypography.heading3.copyWith(fontSize: 18),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            lock.packageName,
                            style: JedaTypography.caption.copyWith(color: JedaColors.textTertiary),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => _openEditLock(lock, ctx),
                      icon: const Icon(Icons.edit_outlined, color: JedaColors.primaryDark),
                      tooltip: 'Edit Penguncian',
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    JedaBadge(
                      label: isScheduled ? 'Jadwal Jam (1–24)' : 'Detoks Penuh',
                      variant: JedaBadgeVariant.neutral,
                      icon: isScheduled ? Icons.calendar_today_outlined : Icons.timer_outlined,
                    ),
                    if (isScheduled)
                      JedaBadge(
                        label: isCurrentlyBlocking ? 'Aktif Memblokir Sekarang' : 'Di Luar Jam Jadwal',
                        variant: isCurrentlyBlocking ? JedaBadgeVariant.success : JedaBadgeVariant.neutral,
                        icon: isCurrentlyBlocking ? Icons.lock_outline : Icons.schedule_outlined,
                      )
                    else
                      JedaBadge(
                        label: !lock.isExpiredAt(trustedNow) ? 'Fokus Berjalan' : 'Selesai',
                        variant: !lock.isExpiredAt(trustedNow) ? JedaBadgeVariant.success : JedaBadgeVariant.neutral,
                        icon: !lock.isExpiredAt(trustedNow) ? Icons.lock_outline : Icons.check_circle_outline,
                      ),
                  ],
                ),
                const SizedBox(height: 16),

                // Psychological Goal & Reflection Note Section
                _buildPsychologicalGoalSection(
                  focusGoal: lock.focusGoal,
                  description: lock.description,
                  onEditTap: () => _openEditLock(lock, ctx),
                ),

                const SizedBox(height: 16),
                AppUsageComparisonCard(
                  packageName: lock.packageName,
                  appName: lock.appName,
                  lockStartTime: lock.startTime,
                ),

                const SizedBox(height: 16),
                if (!isScheduled) ...[
                  JedaCard(
                    backgroundColor: JedaColors.surfaceSecondary,
                    borderColor: JedaColors.border,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        _buildDetailRow(
                          label: 'Total Durasi Fokus',
                          value: _formatTotalDetoxHours(lock.durationHours),
                          icon: Icons.hourglass_top_outlined,
                        ),
                        const Divider(height: 20, color: JedaColors.border),
                        _buildDetailRow(
                          label: 'Dimulai Pada',
                          value: DateFormat('d MMM yyyy, HH:mm').format(lock.startTime),
                          icon: Icons.play_circle_outline,
                        ),
                        const Divider(height: 20, color: JedaColors.border),
                        _buildDetailRow(
                          label: 'Berakhir Pada',
                          value: DateFormat('d MMM yyyy, HH:mm').format(lock.endTime),
                          icon: Icons.flag_outlined,
                        ),
                        const Divider(height: 20, color: JedaColors.border),
                        _buildDetailRow(
                          label: 'Sisa Waktu',
                          value: _formatDuration(lock.remainingAt(trustedNow)),
                          icon: Icons.alarm,
                          valueColor: JedaColors.primaryDark,
                          isBold: true,
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  Text(
                    'Rincian Interval Jadwal (${intervals.length})',
                    style: JedaTypography.labelBold,
                  ),
                  const SizedBox(height: 10),
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: intervals.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, idx) {
                      final interval = intervals[idx];
                      final isIntervalActive = interval.isCurrentlyActive();
                      final dayNames = _formatDaysToText(interval.days);

                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: isIntervalActive ? JedaColors.primarySoft : JedaColors.surfaceSecondary,
                          borderRadius: JedaRadii.borderR12,
                          border: Border.all(
                            color: isIntervalActive ? JedaColors.primary : JedaColors.border,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              isIntervalActive ? Icons.lock_clock : Icons.access_time_rounded,
                              color: isIntervalActive ? JedaColors.primaryDark : JedaColors.textSecondary,
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${interval.start} - ${interval.end}',
                                    style: JedaTypography.labelBold.copyWith(
                                      color: isIntervalActive ? JedaColors.primaryDark : JedaColors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    dayNames,
                                    style: JedaTypography.caption.copyWith(
                                      color: isIntervalActive ? JedaColors.primaryDark : JedaColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (isIntervalActive)
                              const JedaBadge(
                                label: 'Aktif',
                                variant: JedaBadgeVariant.success,
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
                const SizedBox(height: 14),
                _buildDailyPassUsageCard(
                  packageNames: [lock.packageName],
                  isDetox: !isScheduled,
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: canDeleteNow
                        ? JedaColors.surfaceSecondary.withValues(alpha: 0.7)
                        : JedaColors.warningSoft.withValues(alpha: 0.65),
                    borderRadius: JedaRadii.borderR12,
                    border: Border.all(
                      color: canDeleteNow ? JedaColors.border : const Color(0xFFE8D3B4),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        canDeleteNow ? Icons.shield_outlined : Icons.lock_clock_outlined,
                        size: 18,
                        color: canDeleteNow ? JedaColors.primary : JedaColors.warning,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          canDeleteNow
                              ? 'Aturan Komitmen Jeda: Kamu hanya dapat menghapus maksimal 1 penguncian setiap 4 hari.'
                              : 'Kuota hapus sedang terkunci demi menjaga komitmenmu. Tersedia kembali dalam ${_formatDeletionCooldown(remainingCooldown)}.',
                          style: JedaTypography.caption.copyWith(
                            color: canDeleteNow ? JedaColors.textSecondary : JedaColors.warning,
                            fontWeight: canDeleteNow ? FontWeight.normal : FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: JedaButton(
                        label: 'Edit',
                        icon: Icons.edit_outlined,
                        variant: JedaButtonVariant.secondary,
                        onPressed: () => _openEditLock(lock, ctx),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: JedaButton(
                        label: canDeleteNow ? 'Hapus' : 'Terkunci',
                        icon: Icons.delete_outline_rounded,
                        variant: JedaButtonVariant.destructive,
                        onPressed: () => _confirmDeleteLock(lock, ctx),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmDeleteLock(LockEntry lock, BuildContext sheetCtx) async {
    final storage = ref.read(storageServiceProvider);
    final nativeBridge = ref.read(nativeBridgeServiceProvider);
    final isDemo = storage.isDemoLock(lock.id);
    final oldSnap = RuleSnapshot.fromLockEntry(
      lock,
      isDemo: isDemo,
      isChallengeLinked: _activeChallengePackages.contains(lock.packageName),
    );
    final activeWindowEndUtc = !lock.isScheduled && !lock.isExpiredAt(_currentTrustedNowUtc()) ? lock.endTime.toUtc() : null;

    // Unified single policy gate (T13a/T13c): handles challenge-block, grace period, 4-day cooldown, & PendingChange
    final canApplyNow = await RuleChangeGate.requestChange(
      context: context,
      storage: storage,
      nativeBridge: nativeBridge,
      oldRule: oldSnap,
      newRule: null,
      kind: PendingChangeKind.deleteLock,
      targetLabel: lock.appName,
      oldJson: RulePayloadCodec.encodeLock(lock),
      newJson: null,
      activeWindowEndUtc: activeWindowEndUtc,
    );

    if (!canApplyNow) {
      if (sheetCtx.mounted) Navigator.pop(sheetCtx);
      _initData();
      return;
    }

    if (!mounted) return;
    final confirmed = await JedaBottomSheet.showConfirmation(
      context: context,
      title: 'Hapus Penguncian "${lock.appName}"?',
      message: isDemo
          ? 'Kunci Mode Demo ini akan langsung dihapus tanpa mempengaruhi kunci nyata.'
          : 'Aturan ini masih dalam masa tenggang 5 menit dan dapat langsung dihapus.',
      confirmLabel: 'Ya, Hapus',
      cancelLabel: 'Tetap Fokus',
      isDestructive: true,
      icon: Icons.delete_outline_rounded,
    );

    if (confirmed == true && mounted) {
      await storage.removeLock(lock.id);
      final activeRules = storage.getActiveRules();
      await nativeBridge.updateBlockedList(activeRules);

      if (sheetCtx.mounted) {
        Navigator.pop(sheetCtx);
      }

      _loadLocalDataSync();
      setState(() {});
      _initData();
    }
  }

  void _showQuotaDetailModal(QuotaEntry quota) {
    final usedMinutes = quota.usedTodaySeconds ~/ 60;
    final remainingMinutes = quota.remainingSeconds ~/ 60;
    final isExhausted = quota.isQuotaExhausted;
    final isEmergency = quota.isEmergencyActive;
    final storage = ref.read(storageServiceProvider);
    final canDeleteNow = storage.canDeleteLockNow(itemId: quota.id);
    final remainingCooldown = storage.getRemainingDeletionCooldown();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: JedaColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: JedaRadii.sheetTop),
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 20),
                    decoration: BoxDecoration(
                      color: JedaColors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    if (quota.packageNames.isNotEmpty)
                      AppIconWidget(
                        packageName: quota.packageNames.first,
                        size: 54,
                        borderRadius: JedaRadii.borderR16,
                      ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(quota.groupName, style: JedaTypography.heading3.copyWith(fontSize: 18)),
                          const SizedBox(height: 2),
                          Text(
                            '${quota.packageNames.length} aplikasi terdaftar',
                            style: JedaTypography.caption.copyWith(color: JedaColors.textTertiary),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => _openEditQuota(quota, ctx),
                      icon: const Icon(Icons.edit_outlined, color: JedaColors.primaryDark),
                      tooltip: 'Edit Kuota',
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    const JedaBadge(
                      label: 'Kuota Waktu Harian',
                      variant: JedaBadgeVariant.neutral,
                      icon: Icons.timelapse_outlined,
                    ),
                    if (isEmergency)
                      const JedaBadge(label: 'Darurat Aktif (5m)', variant: JedaBadgeVariant.warning)
                    else if (isExhausted)
                      const JedaBadge(label: 'Kuota Habis', variant: JedaBadgeVariant.error, icon: Icons.lock_outline)
                    else
                      JedaBadge(label: '$remainingMinutes mnt tersisa', variant: JedaBadgeVariant.success),
                  ],
                ),
                const SizedBox(height: 16),

                // Psychological Goal & Reflection Note Section
                _buildPsychologicalGoalSection(
                  focusGoal: quota.focusGoal,
                  description: quota.description,
                  onEditTap: () => _openEditQuota(quota, ctx),
                ),

                if (quota.packageNames.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  AppUsageComparisonCard(
                    packageName: quota.packageNames.first,
                    appName: quota.appNames.isNotEmpty ? quota.appNames.first : quota.groupName,
                    lockStartTime: quota.lastResetDate,
                  ),
                ],

                const SizedBox(height: 16),
                JedaCard(
                  backgroundColor: JedaColors.surfaceSecondary,
                  borderColor: JedaColors.border,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _buildDetailRow(
                        label: 'Jatah Kuota Harian',
                        value: '${quota.dailyQuotaMinutes} Menit',
                        icon: Icons.timer_outlined,
                      ),
                      const Divider(height: 20, color: JedaColors.border),
                      _buildDetailRow(
                        label: 'Terpakai Hari Ini',
                        value: '$usedMinutes Menit',
                        icon: Icons.history,
                      ),
                      const Divider(height: 20, color: JedaColors.border),
                      _buildDetailRow(
                        label: 'Sisa Waktu',
                        value: '$remainingMinutes Menit',
                        icon: Icons.alarm,
                        valueColor: isExhausted ? JedaColors.error : JedaColors.primaryDark,
                        isBold: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _buildDailyPassUsageCard(
                  packageNames: quota.packageNames,
                  isDetox: false,
                ),
                const SizedBox(height: 16),
                const Text('Aplikasi Dalam Grup Ini:', style: JedaTypography.labelBold),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: List.generate(quota.packageNames.length, (i) {
                    final pkg = quota.packageNames[i];
                    final name = i < quota.appNames.length ? quota.appNames[i] : pkg;
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: JedaColors.surfaceSecondary,
                        borderRadius: JedaRadii.borderR8,
                        border: Border.all(color: JedaColors.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppIconWidget(packageName: pkg, size: 20, borderRadius: JedaRadii.borderR8),
                          const SizedBox(width: 8),
                          Text(name, style: JedaTypography.caption.copyWith(fontWeight: FontWeight.w600)),
                        ],
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: canDeleteNow
                        ? JedaColors.surfaceSecondary.withValues(alpha: 0.7)
                        : JedaColors.warningSoft.withValues(alpha: 0.65),
                    borderRadius: JedaRadii.borderR12,
                    border: Border.all(
                      color: canDeleteNow ? JedaColors.border : const Color(0xFFE8D3B4),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        canDeleteNow ? Icons.shield_outlined : Icons.lock_clock_outlined,
                        size: 18,
                        color: canDeleteNow ? JedaColors.primary : JedaColors.warning,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          canDeleteNow
                              ? 'Aturan Komitmen Jeda: Kamu hanya dapat menghapus maksimal 1 aturan setiap 4 hari.'
                              : 'Kuota hapus sedang terkunci demi menjaga komitmenmu. Tersedia kembali dalam ${_formatDeletionCooldown(remainingCooldown)}.',
                          style: JedaTypography.caption.copyWith(
                            color: canDeleteNow ? JedaColors.textSecondary : JedaColors.warning,
                            fontWeight: canDeleteNow ? FontWeight.normal : FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: JedaButton(
                        label: 'Edit',
                        icon: Icons.edit_outlined,
                        variant: JedaButtonVariant.secondary,
                        onPressed: () => _openEditQuota(quota, ctx),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: JedaButton(
                        label: canDeleteNow ? 'Hapus' : 'Terkunci',
                        icon: Icons.delete_outline_rounded,
                        variant: JedaButtonVariant.destructive,
                        onPressed: () => _confirmDeleteQuota(quota, ctx),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmDeleteQuota(QuotaEntry quota, BuildContext sheetCtx) async {
    final storage = ref.read(storageServiceProvider);
    final nativeBridge = ref.read(nativeBridgeServiceProvider);
    final isDemo = storage.isDemoLock(quota.id);
    final oldSnap = RuleSnapshot.fromQuotaEntry(quota, isDemo: isDemo);

    // Unified single policy gate (T13a/T13c)
    final canApplyNow = await RuleChangeGate.requestChange(
      context: context,
      storage: storage,
      nativeBridge: nativeBridge,
      oldRule: oldSnap,
      newRule: null,
      kind: PendingChangeKind.deleteQuota,
      targetLabel: quota.groupName,
      oldJson: RulePayloadCodec.encodeQuota(quota),
      newJson: null,
    );

    if (!canApplyNow) {
      if (sheetCtx.mounted) Navigator.pop(sheetCtx);
      _initData();
      return;
    }

    if (!mounted) return;
    final confirmed = await JedaBottomSheet.showConfirmation(
      context: context,
      title: 'Hapus Grup Kuota "${quota.groupName}"?',
      message: isDemo
          ? 'Kuota Mode Demo ini akan langsung dihapus tanpa mempengaruhi aturan nyata.'
          : 'Aturan ini masih dalam masa tenggang 5 menit dan dapat langsung dihapus.',
      confirmLabel: 'Ya, Hapus',
      cancelLabel: 'Tetap Fokus',
      isDestructive: true,
      icon: Icons.delete_outline_rounded,
    );

    if (confirmed == true && mounted) {
      await storage.removeQuota(quota.id);
      final activeRules = storage.getActiveRules();
      await nativeBridge.updateBlockedList(activeRules);

      if (sheetCtx.mounted) {
        Navigator.pop(sheetCtx);
      }

      _loadLocalDataSync();
      setState(() {});
      _initData();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<UserModel?>>(authStateProvider, (previous, next) {
      final prevId = previous?.valueOrNull?.id;
      final nextId = next.valueOrNull?.id;
      if (next is AsyncData<UserModel?> && prevId != nextId) {
        _initData();
      }
    });

    final displayStreak = _streakDays;

    final trustedNow = _currentTrustedNowUtc();
    final activelyBlockingLocks = _activeLocks.where((l) => l.isCurrentlyBlockingAt(trustedNow)).toList();
    final exhaustedQuotas = _quotas.where((q) => q.isCurrentlyBlocking).toList();
    final isAnyAppActivelyBlocked = activelyBlockingLocks.isNotEmpty || exhaustedQuotas.isNotEmpty;

    return Scaffold(
      backgroundColor: JedaColors.background,
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Jeda', style: JedaTypography.heading2),
            const SizedBox(width: 8),
            InkWell(
              key: _modeIconKey,
              borderRadius: BorderRadius.circular(20),
              onTap: _showModeInfoSheet,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      _isCommitmentMode ? Icons.verified_user_rounded : Icons.shield_outlined,
                      size: 20,
                      color: _isCommitmentMode ? JedaColors.primaryDark : JedaColors.textTertiary,
                    ),
                    if (_incomingTrustedRequestsCount > 0)
                      Positioned(
                        right: -3,
                        top: -3,
                        child: Container(
                          width: 9,
                          height: 9,
                          decoration: const BoxDecoration(
                            color: JedaColors.warning,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (_asTrustedRelations.any((r) => r.isCommitmentActive || r.status == 'invited')) ...[
              const SizedBox(width: 4),
              InkWell(
                key: _guardianBadgeKey,
                borderRadius: BorderRadius.circular(16),
                onTap: _showGuardianInfoSheet,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F766E).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: const Color(0xFF0F766E).withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.handshake_rounded,
                        size: 14,
                        color: Color(0xFF0F766E),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        () {
                          final active = _asTrustedRelations.where((r) => r.isCommitmentActive).toList();
                          if (active.length == 1) {
                            final name = active.first.displayLabel;
                            return name.length > 10 ? '${name.substring(0, 10)}…' : name;
                          }
                          if (active.length > 1) return 'Penjaga (${active.length})';
                          return 'Undangan';
                        }(),
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F766E),
                        ),
                      ),
                      if (_incomingTrustedRequestsCount > 0) ...[
                        const SizedBox(width: 4),
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            color: JedaColors.warning,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
            if (_latestActiveRequest != null ||
                _activePendingChange?.status == PendingChangeStatus.awaitingApproval) ...[
              const SizedBox(width: 2),
              InkWell(
                key: _requestStatusIconKey,
                borderRadius: BorderRadius.circular(20),
                onTap: _showActiveRequestInfoSheet,
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Icon(
                    _latestActiveRequest?.status == 'approved'
                        ? Icons.mark_chat_read_rounded
                        : Icons.hourglass_top_rounded,
                    size: 20,
                    color: _latestActiveRequest?.status == 'approved'
                        ? JedaColors.primaryDark
                        : JedaColors.warning,
                  ),
                ),
              ),
            ],
          ],
        ),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            icon: const Icon(Icons.add, color: JedaColors.textPrimary),
            tooltip: 'Tambah Pembatasan',
            onPressed: _showAddOptionModal,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _initData,
        color: JedaColors.primary,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: JedaSpacing.screenPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 0a. NEUTRAL DOWNTIME NOTICE (ResilienceTracker)
              if (_downtimeBannerMessage != null) ...[
                JedaCard(
                  backgroundColor: JedaColors.surfaceSecondary,
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline_rounded, color: JedaColors.warning, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _downtimeBannerMessage!,
                          style: JedaTypography.caption.copyWith(color: JedaColors.textPrimary),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => setState(() => _downtimeBannerMessage = null),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // 0b. PENDING CHANGE CARD (T13c fail-closed confirmation / cancel)
              if (_activePendingChange != null) ...[
                _buildPendingChangeCard(_activePendingChange!),
                const SizedBox(height: 16),
              ],

              // 1. HERO STATUS CARD (Fokus visual utama)
              _buildHeroStatus(isAnyAppActivelyBlocked, activelyBlockingLocks, exhaustedQuotas),

              const SizedBox(height: 20),

              // 2. RINGKASAN PROGRES (Metrik yang tenang & berguna)
              _buildProgressSummary(displayStreak),

              const SizedBox(height: 24),

              // 3. SECTION: KUOTA HARIAN
              if (_quotas.isNotEmpty) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Kuota Waktu Harian', style: JedaTypography.heading3),
                    Text('${_quotas.length} grup', style: JedaTypography.caption),
                  ],
                ),
                const SizedBox(height: 12),
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _quotas.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) => _buildQuotaCard(_quotas[index]),
                ),
                const SizedBox(height: 28),
              ],

              // 4. SECTION: DETOKS PENUH & JADWAL
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Detoks & Jadwal Rutin', style: JedaTypography.heading3),
                  if (_activeLocks.isNotEmpty)
                    Text('${_activeLocks.length} aturan', style: JedaTypography.caption),
                ],
              ),
              const SizedBox(height: 12),
              if (_activeLocks.isEmpty)
                _buildEmptyStateCard()
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _activeLocks.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) => _buildLockCard(_activeLocks[index]),
                ),

              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPendingChangeCard(PendingChange pending) {
    final isAwaitingConfirm = pending.status == PendingChangeStatus.awaitingConfirmation;
    final isKomitmen = pending.modeAtRequest == 'komitmen';
    final effectiveLocal = DateFormat('dd MMM, HH:mm').format(pending.effectiveAtUtc.toLocal());
    final remaining = pending.effectiveAtUtc.difference(_currentTrustedNowUtc());
    final remainingLabel = remaining.isNegative
        ? '0d'
        : remaining.inHours > 0
            ? '${remaining.inHours}j ${remaining.inMinutes % 60}m ${remaining.inSeconds % 60}d'
            : '${remaining.inMinutes}m ${remaining.inSeconds % 60}d';
    final actionLabel = (pending.kind == PendingChangeKind.deleteLock ||
            pending.kind == PendingChangeKind.deleteQuota)
        ? 'menghapus'
        : 'mengubah';

    return JedaCard(
      backgroundColor: JedaColors.surfaceSecondary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.hourglass_top_rounded, color: JedaColors.warning, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isAwaitingConfirm
                      ? 'Konfirmasi Pelonggaran — ${pending.targetLabel}'
                      : isKomitmen
                          ? 'Menunggu Orang Terpercaya — ${pending.targetLabel}'
                          : 'Permintaan Pending — ${pending.targetLabel}',
                  style: JedaTypography.labelBold,
                ),
              ),
            ],
          ),
          if (pending.status == PendingChangeStatus.awaitingApproval && pending.requestId != null) ...[
            const SizedBox(height: 10),
            JedaButton(
              label: 'Cek Status Persetujuan',
              variant: JedaButtonVariant.secondary,
              onPressed: () async {
                try {
                  final api = ref.read(apiServiceProvider);
                  final storage = ref.read(storageServiceProvider);
                  final nativeBridge = ref.read(nativeBridgeServiceProvider);
                  final req = await api.getUnlockRequestDetail(pending.requestId!);
                  if (!mounted) return;
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RequestStatusScreen(
                        initialRequest: req,
                        apiOverride: api,
                        onConsumed: (_) async {
                          final nowUtc = await nativeBridge.getTrustedNowUtc();
                          await storage.applyConsumedCommitmentPendingChange(nowUtc);
                        },
                        onTerminalNotApproved: () {
                          storage.cancelActivePendingChange();
                        },
                      ),
                    ),
                  );
                  _initData();
                } catch (_) {}
              },
            ),
          ],
          if (!isAwaitingConfirm && !isKomitmen) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: const BoxDecoration(
                color: JedaColors.warningSoft,
                borderRadius: JedaRadii.borderR8,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.timer_outlined, size: 15, color: JedaColors.warning),
                  const SizedBox(width: 6),
                  Text(
                    'Sisa waktu tunggu: $remainingLabel',
                    style: JedaTypography.labelBold.copyWith(color: JedaColors.warning, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            isAwaitingConfirm
                ? 'Kamu minta $actionLabel "${pending.targetLabel}" karena "${pending.reason}". Masih ingin?'
                : isKomitmen
                    ? 'Mode Komitmen: butuh persetujuan Orang Terpercaya sebelum diterapkan. Alasan: "${pending.reason}"'
                    : 'Aturan lama tetap aktif hingga $effectiveLocal. Alasan: "${pending.reason}"',
            style: JedaTypography.caption.copyWith(color: JedaColors.textPrimary, height: 1.4),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (isAwaitingConfirm && !isKomitmen) ...[
                Expanded(
                  child: JedaButton(
                    label: 'Konfirmasi',
                    variant: JedaButtonVariant.primary,
                    onPressed: () async {
                      final storage = ref.read(storageServiceProvider);
                      final nativeBridge = ref.read(nativeBridgeServiceProvider);
                      final nowUtc = await nativeBridge.getTrustedNowUtc();
                      final applied = await storage.applyConfirmedPendingChange(nowUtc);
                      if (applied) {
                        final rules = storage.getActiveRules();
                        if (rules.isNotEmpty) {
                          await nativeBridge.updateBlockedList(rules);
                        } else {
                          await nativeBridge.stopMonitoring();
                        }
                      }
                      _initData();
                    },
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: JedaButton(
                  label: 'Batalkan',
                  variant: JedaButtonVariant.ghost,
                  onPressed: () async {
                    await ref.read(storageServiceProvider).cancelActivePendingChange();
                    _initData();
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroStatus(
    bool isBlocking,
    List<LockEntry> blockingLocks,
    List<QuotaEntry> exhaustedQuotas,
  ) {
    if (!isBlocking) {
      return JedaCard(
        backgroundColor: JedaColors.surfaceSecondary,
        borderColor: JedaColors.border,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                JedaBadge(
                  label: 'Kondisi Tenang',
                  variant: JedaBadgeVariant.neutral,
                  icon: Icons.check_circle_outline,
                ),
                Icon(Icons.spa_outlined, color: JedaColors.primary, size: 20),
              ],
            ),
            const SizedBox(height: 14),
            const Text(
              'Tidak ada aplikasi yang sedang diblokir.',
              style: JedaTypography.heading3,
            ),
            const SizedBox(height: 6),
            const Text(
              'Pikiran Anda bebas. Buat pembatasan saat Anda ingin melindungi waktu kerja atau istirahat.',
              style: JedaTypography.bodySecondary,
            ),
            const SizedBox(height: 18),
            JedaButton(
              label: 'Mulai Pembatasan Baru',
              onPressed: _showAddOptionModal,
              variant: JedaButtonVariant.primary,
              height: 44,
              icon: Icons.add,
            ),
          ],
        ),
      );
    }

    final blockedNames = <String>[];
    for (var l in blockingLocks) {
      blockedNames.add(l.appName);
    }
    for (var q in exhaustedQuotas) {
      blockedNames.addAll(q.appNames);
    }
    final summaryApps = blockedNames.toSet().take(3).join(', ');

    return JedaCard(
      backgroundColor: JedaColors.primarySoft,
      borderColor: const Color(0xFFC7DAC9),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const JedaBadge(
                label: 'Pembatasan Sedang Berjalan',
                variant: JedaBadgeVariant.success,
                icon: Icons.lock_clock,
              ),
              Text(
                '${blockedNames.toSet().length} aplikasi',
                style: JedaTypography.caption.copyWith(color: JedaColors.primaryDark),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            summaryApps.isNotEmpty ? 'Menjaga jarak dari $summaryApps' : 'Sesi Fokus Terlindungi',
            style: JedaTypography.heading3.copyWith(color: JedaColors.primaryDark),
          ),
          const SizedBox(height: 6),
          Text(
            'Layar jeda akan muncul jika aplikasi terkait dibuka untuk mengembalikan fokus Anda.',
            style: JedaTypography.bodySecondary.copyWith(color: JedaColors.primaryDark.withValues(alpha: 0.8)),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressSummary(int streak) {
    return JedaCard(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$_hoursSaved jam',
                  style: JedaTypography.heading2.copyWith(color: JedaColors.primaryDark),
                ),
                const SizedBox(height: 2),
                const Text('Waktu terselamatkan', style: JedaTypography.caption),
              ],
            ),
          ),
          Container(width: 1, height: 36, color: JedaColors.border),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$streak hari',
                  style: JedaTypography.heading2.copyWith(color: JedaColors.primaryDark),
                ),
                const SizedBox(height: 2),
                const Text('Komitmen beruntun', style: JedaTypography.caption),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuotaCard(QuotaEntry quota) {
    final totalSec = quota.dailyQuotaMinutes * 60;
    final progress = (quota.usedTodaySeconds / totalSec).clamp(0.0, 1.0);
    final isExhausted = quota.isQuotaExhausted;
    final isEmergency = quota.isEmergencyActive;

    return JedaCard(
      onTap: () => _showQuotaDetailModal(quota),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (quota.packageNames.isNotEmpty) ...[
                AppIconWidget(
                  packageName: quota.packageNames.first,
                  size: 32,
                  borderRadius: JedaRadii.borderR8,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(quota.groupName, style: JedaTypography.labelBold),
              ),
              if (isEmergency)
                const JedaBadge(
                  label: 'Darurat Aktif (5m)',
                  variant: JedaBadgeVariant.warning,
                )
              else if (isExhausted)
                const JedaBadge(
                  label: 'Kuota Habis',
                  variant: JedaBadgeVariant.error,
                  icon: Icons.lock_outline,
                )
              else
                JedaBadge(
                  label: '${_formatSecondsToMinutes(quota.remainingSeconds)} tersisa',
                  variant: JedaBadgeVariant.neutral,
                ),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right, size: 18, color: JedaColors.textTertiary),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: JedaColors.surfaceSecondary,
              valueColor: AlwaysStoppedAnimation<Color>(
                isExhausted ? JedaColors.error : JedaColors.primary,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  quota.appNames.join(', '),
                  style: JedaTypography.caption,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                '${quota.emergencyTickets}/2 Tiket Darurat',
                style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLockCard(LockEntry lock) {
    final isScheduled = lock.isScheduled;
    final trustedNow = _currentTrustedNowUtc();
    final isCurrentlyActive = lock.isCurrentlyBlockingAt(trustedNow);

    return JedaCard(
      onTap: () => _showLockDetailModal(lock),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          AppIconWidget(
            packageName: lock.packageName,
            size: 40,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(lock.appName, style: JedaTypography.labelBold),
                const SizedBox(height: 2),
                Text(
                  isScheduled
                      ? 'Jadwal: ${lock.schedulePreviewText}'
                      : 'Detoks sisa: ${_formatDuration(lock.remainingAt(trustedNow))}',
                  style: JedaTypography.caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (lock.focusGoal != null && lock.focusGoal!.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    '🎯 ${lock.focusGoal!.trim()}',
                    style: JedaTypography.caption.copyWith(
                      fontSize: 11,
                      color: JedaColors.primaryDark,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (isScheduled) ...[
            JedaBadge(
              label: isCurrentlyActive ? 'Aktif Sekarang' : 'Terjadwal',
              variant: isCurrentlyActive ? JedaBadgeVariant.success : JedaBadgeVariant.neutral,
            ),
            const SizedBox(width: 6),
            const Icon(Icons.chevron_right, size: 18, color: JedaColors.textTertiary),
          ] else ...[
            Text(
              _formatDuration(lock.remainingAt(trustedNow)),
              style: JedaTypography.labelBold.copyWith(color: JedaColors.primaryDark),
            ),
            const SizedBox(width: 6),
            const Icon(Icons.chevron_right, size: 18, color: JedaColors.textTertiary),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyStateCard() {
    return JedaCard(
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
      backgroundColor: JedaColors.surfaceSecondary,
      borderColor: JedaColors.border,
      child: Center(
        child: Column(
          children: [
            const Icon(Icons.hourglass_empty_rounded, color: JedaColors.textTertiary, size: 32),
            const SizedBox(height: 12),
            const Text('Belum ada detoks atau jadwal rutin', style: JedaTypography.labelBold),
            const SizedBox(height: 4),
            Text(
              'Gunakan tombol + di sudut kanan atas untuk menetapkan komitmen baru.',
              style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
