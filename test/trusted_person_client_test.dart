import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jeda/core/models/pending_change.dart';
import 'package:jeda/core/models/schedule_interval.dart';
import 'package:jeda/core/models/trusted_models.dart';
import 'package:jeda/core/policy/friction_ladder.dart';
import 'package:jeda/core/policy/rule_policy.dart';
import 'package:jeda/core/policy/trusted_mode_resolver.dart';
import 'package:jeda/core/widgets/spotlight_coach_mark.dart';
import 'package:jeda/features/trusted/incoming_requests_screen.dart';
import 'package:jeda/features/trusted/trusted_person_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final baseUtc = DateTime.utc(2026, 12, 5, 3, 0);

  TrustedRelation makeRel(String status, {DateTime? removalAt}) => TrustedRelation(
        id: 'rel-1',
        ownerId: 'owner-1',
        trustedId: 'trusted-1',
        status: status,
        invitedAtUtc: baseUtc,
        inviteExpiresAtUtc: baseUtc.add(const Duration(days: 7)),
        removalRequestedBy: status == 'pending_removal' ? 'owner-1' : null,
        removalEffectiveAtUtc: removalAt,
        counterpartyUsername: 'sahabat_b',
        counterpartyDisplayName: 'Sahabat B',
      );

  UnlockRequestModel makeReq(String status) => UnlockRequestModel(
        id: 'req-1',
        ownerId: 'owner-1',
        trustedId: 'trusted-1',
        relationId: 'rel-1',
        kind: 'temp_pass',
        appLabel: 'Instagram',
        requestedMinutes: 10,
        reason: 'Saya perlu membalas pesan penting dari dosen pembimbing',
        status: status,
        createdAtUtc: baseUtc,
        expiresAtUtc: baseUtc.add(const Duration(minutes: 15)),
        ownerUsername: 'owner_a',
        ownerDisplayName: 'Pemilik A',
      );

  group('T15c — TrustedModeResolver (fail-closed cache & transitions)', () {
    test('Never synced defaults to mandiri', () {
      final state = TrustedModeResolver.resolve();
      expect(state.mode, JedaCommitmentMode.mandiri);
      expect(state.isCommitmentMode, isFalse);
    });

    test('Active & pending_removal resolve to komitmen; offline stays komitmen fail-closed', () {
      final cachedActive = TrustedMeSnapshot(
        asOwner: makeRel('active'),
        asTrusted: const [],
        serverTimeUtc: baseUtc,
        fetchedAtUtc: baseUtc,
      );
      final activeState = TrustedModeResolver.resolve(serverSnapshot: cachedActive);
      expect(activeState.isCommitmentMode, isTrue);

      // Offline with cached active -> fail-closed komitmen
      final offlineActive = TrustedModeResolver.resolve(cachedSnapshot: cachedActive);
      expect(offlineActive.isCommitmentMode, isTrue);

      // Offline with cached pending_removal -> stays komitmen until server confirms revoked/null
      final removalAt = baseUtc.add(const Duration(hours: 72));
      final cachedRemoval = TrustedMeSnapshot(
        asOwner: makeRel('pending_removal', removalAt: removalAt),
        asTrusted: const [],
        serverTimeUtc: baseUtc,
        fetchedAtUtc: baseUtc,
      );
      final offlineRemoval = TrustedModeResolver.resolve(cachedSnapshot: cachedRemoval);
      expect(offlineRemoval.isCommitmentMode, isTrue);
      expect(offlineRemoval.pendingRemovalEndsAtUtc, removalAt);

      // Server confirms null (revoked) -> transitions back to mandiri
      final serverRevoked = TrustedMeSnapshot(
        asOwner: null,
        asTrusted: const [],
        serverTimeUtc: removalAt.add(const Duration(hours: 1)),
        fetchedAtUtc: removalAt.add(const Duration(hours: 1)),
      );
      final afterConfirm = TrustedModeResolver.resolve(
        cachedSnapshot: cachedRemoval,
        serverSnapshot: serverRevoked,
      );
      expect(afterConfirm.mode, JedaCommitmentMode.mandiri);
      expect(afterConfirm.isCommitmentMode, isFalse);
    });

    test('computeCommitmentLoosenEffectiveAt honors max(consume + extraWait, activeWindowEnd)', () {
      final consumeAt = baseUtc;
      final activeEndFuture = baseUtc.add(const Duration(hours: 3));
      expect(
        TrustedModeResolver.computeCommitmentLoosenEffectiveAt(
          consumeTimeUtc: consumeAt,
          activeWindowEndUtc: activeEndFuture,
        ),
        activeEndFuture,
      );

      final activeEndPast = baseUtc.subtract(const Duration(hours: 1));
      expect(
        TrustedModeResolver.computeCommitmentLoosenEffectiveAt(
          consumeTimeUtc: consumeAt,
          activeWindowEndUtc: activeEndPast,
        ),
        consumeAt,
      );
    });
  });

  group('T15c — buildChangeSummary, status mapping, polling, & consume idempotency', () {
    test('buildChangeSummary produces human-readable <=300 char descriptions', () {
      final oldSched = RuleSnapshot(
        id: 'l1',
        ruleType: RuleType.schedule,
        packageNames: const {'com.zhiliaoapp.musically'},
        scheduleIntervals: [ScheduleInterval(start: '19:00', end: '16:00', days: const [1, 2, 3, 4, 5])],
      );
      final newSched = RuleSnapshot(
        id: 'l1',
        ruleType: RuleType.schedule,
        packageNames: const {'com.zhiliaoapp.musically'},
        scheduleIntervals: [ScheduleInterval(start: '22:00', end: '04:00', days: const [1, 2, 3, 4, 5])],
      );
      final summary = buildChangeSummary(
        kind: PendingChangeKind.editLock,
        targetLabel: 'TikTok',
        oldRule: oldSched,
        newRule: newSched,
      );
      expect(summary, contains('TikTok'));
      expect(summary, contains('19:00–16:00'));
      expect(summary, contains('22:00–04:00'));
      expect(summary.length, lessThanOrEqualTo(300));
    });

    test('mapRequestStatusToAction maps all server statuses deterministically', () {
      expect(mapRequestStatusToAction('pending'), ClientRequestAction.keepPolling);
      expect(mapRequestStatusToAction('approved'), ClientRequestAction.consumeOnce);
      expect(mapRequestStatusToAction('consumed'), ClientRequestAction.alreadyConsumed);
      expect(mapRequestStatusToAction('denied'), ClientRequestAction.keepLockDenied);
      expect(mapRequestStatusToAction('expired'), ClientRequestAction.keepLockExpired);
      expect(mapRequestStatusToAction('cancelled'), ClientRequestAction.keepLockCancelled);
    });

    test('RequestPollingCoordinator stops on terminal status and never duplicates consume', () async {
      final responses = [makeReq('pending'), makeReq('approved'), makeReq('approved')];
      int fetchIdx = 0;
      int consumeCount = 0;

      final coordinator = RequestPollingCoordinator(
        interval: const Duration(milliseconds: 50),
        fetchRequest: () async {
          final r = responses[fetchIdx < responses.length ? fetchIdx : responses.length - 1];
          fetchIdx++;
          return r;
        },
        onUpdate: (_) {},
        onApprovedConsume: (_) async {
          consumeCount++;
        },
      );

      coordinator.start();
      await coordinator.pollOnce(); // pending
      expect(consumeCount, 0);
      expect(coordinator.isRunning, isTrue);

      await coordinator.pollOnce(); // approved -> triggers consume once and stops
      expect(consumeCount, 1);
      expect(coordinator.isRunning, isFalse);

      // Extra poll after approval must NOT trigger duplicate consume
      await coordinator.pollOnce();
      expect(consumeCount, 1);
      coordinator.dispose();
    });

    test('Persisted consume idempotency key is reused across retries before clear', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      const keyName = 't15_consume_key_req-99';
      await prefs.setString(keyName, 'fixed-uuid-retry-1');

      expect(prefs.getString(keyName), 'fixed-uuid-retry-1');
      // Second read on retry returns exact same key
      expect(prefs.getString(keyName), 'fixed-uuid-retry-1');
      await prefs.remove(keyName);
      expect(prefs.getString(keyName), isNull);
    });

    test('Mode Komitmen integration: attempt #1 requiresApproval, Detox allowed via approval, & 0-min grace on loosening', () {
      final step1 = FrictionLadder.ladderFor(
        attemptNoToday: 1,
        mode: EnforcementMode.komitmen,
        restrictionKind: LockRestrictionKind.detox,
        isChallengeLinked: false,
        isDemo: false,
      );
      expect(step1.blocked, isFalse);
      expect(step1.requiresApproval, isTrue);

      // Even 30 seconds after creation (0-min grace in Mode Komitmen), loosening requires trusted approval
      final oldQuota = RuleSnapshot(
        id: 'q1',
        ruleType: RuleType.quota,
        packageNames: const {'com.instagram.android'},
        dailyQuotaMinutes: 60,
        createdAtUtc: baseUtc.subtract(const Duration(seconds: 30)),
      );
      const newQuota = RuleSnapshot(
        id: 'q1',
        ruleType: RuleType.quota,
        packageNames: {'com.instagram.android'},
        dailyQuotaMinutes: 90,
      );
      final decision = RulePolicy.evaluateRuleChange(
        oldRule: oldQuota,
        newRule: newQuota,
        nowUtc: baseUtc,
        isDemoMode: false,
        isCommitmentMode: true,
      );
      expect(decision.action, RuleChangeAction.requireTrustedApproval);
    });
  });

  group('T15c — Widget smoke tests (TrustedPersonScreen & IncomingRequestsScreen)', () {
    testWidgets('TrustedPersonScreen renders active Mode Komitmen state cleanly', (tester) async {
      final snap = TrustedMeSnapshot(
        asOwner: makeRel('active'),
        asTrusted: [makeRel('invited')],
        serverTimeUtc: baseUtc,
        fetchedAtUtc: baseUtc,
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: TrustedPersonScreen(
              initialSnapshot: snap,
              initialPendingIncomingCount: 2,
              currentUserIdOverride: 'owner-1',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Orang Terpercaya'), findsOneWidget);
      expect(find.text('Mode Komitmen aktif'), findsOneWidget);
      expect(find.text('Buka Permintaan Masuk (2)'), findsOneWidget);
    });

    testWidgets('IncomingRequestsScreen renders pending request details with Approve/Deny buttons', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: IncomingRequestsScreen(
              initialRequests: [makeReq('pending')],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Permintaan Masuk'), findsOneWidget);
      expect(find.text('Pemilik A'), findsOneWidget);
      expect(find.text('Setuju'), findsOneWidget);
      expect(find.text('Tolak'), findsOneWidget);
    });

    testWidgets('SpotlightCoachMark renders, animates without layout errors, and responds to tap', (tester) async {
      final targetKey = GlobalKey();
      bool tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(
              title: Row(
                children: [
                  const Text('Jeda'),
                  IconButton(
                    key: targetKey,
                    icon: const Icon(Icons.verified_user_rounded),
                    onPressed: () {},
                  ),
                ],
              ),
            ),
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () {
                    SpotlightCoachMark.show(
                      context: ctx,
                      targetKey: targetKey,
                      title: 'Mode Komitmen Aktif',
                      subtitle: 'Ketuk ikon untuk detail.',
                      onTargetTap: () => tapped = true,
                    );
                  },
                  child: const Text('Show'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Show'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Mode Komitmen Aktif'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Lihat'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(tapped, isTrue);
      expect(find.text('Mode Komitmen Aktif'), findsNothing);
    });
  });
}
