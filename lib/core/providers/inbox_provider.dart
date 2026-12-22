import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/api_models.dart';
import '../models/trusted_models.dart';
import '../services/api_service.dart';
import 'auth_provider.dart';

class InboxState {
  final List<UnlockRequestModel> incomingPendingRequests;
  final List<UnlockRequestModel> incomingHistoryRequests;
  final List<UnlockRequestModel> myRequests;
  final List<TrustedRelation> incomingInvites;
  final List<NotificationItemModel> notifications;
  final bool isLoading;
  final bool isLoggedIn;
  final String? error;

  const InboxState({
    this.incomingPendingRequests = const [],
    this.incomingHistoryRequests = const [],
    this.myRequests = const [],
    this.incomingInvites = const [],
    this.notifications = const [],
    this.isLoading = false,
    this.isLoggedIn = false,
    this.error,
  });

  int get pendingIncomingCount =>
      incomingPendingRequests.length + incomingInvites.length;

  int get activeMyRequestsCount => myRequests
      .where((r) => r.status == 'pending' || r.status == 'approved')
      .length;

  int get unreadNotificationsCount =>
      notifications.where((n) => !n.isRead).length;

  /// Total actionable + unread items shown on the bottom navbar Inbox badge.
  int get totalBadgeCount => pendingIncomingCount + unreadNotificationsCount;

  InboxState copyWith({
    List<UnlockRequestModel>? incomingPendingRequests,
    List<UnlockRequestModel>? incomingHistoryRequests,
    List<UnlockRequestModel>? myRequests,
    List<TrustedRelation>? incomingInvites,
    List<NotificationItemModel>? notifications,
    bool? isLoading,
    bool? isLoggedIn,
    String? error,
    bool clearError = false,
  }) {
    return InboxState(
      incomingPendingRequests:
          incomingPendingRequests ?? this.incomingPendingRequests,
      incomingHistoryRequests:
          incomingHistoryRequests ?? this.incomingHistoryRequests,
      myRequests: myRequests ?? this.myRequests,
      incomingInvites: incomingInvites ?? this.incomingInvites,
      notifications: notifications ?? this.notifications,
      isLoading: isLoading ?? this.isLoading,
      isLoggedIn: isLoggedIn ?? this.isLoggedIn,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class InboxNotifier extends StateNotifier<InboxState> {
  final ApiService _api;

  InboxNotifier(this._api) : super(const InboxState()) {
    refresh();
  }

  void clear() {
    state = const InboxState(isLoggedIn: false, isLoading: false);
  }

  Future<void> refresh({bool silent = false}) async {
    final loggedIn = await _api.isLoggedIn();
    if (!loggedIn) {
      if (mounted) {
        state = const InboxState(isLoggedIn: false, isLoading: false);
      }
      return;
    }

    if (!silent && mounted) {
      state = state.copyWith(isLoading: true, isLoggedIn: true, clearError: true);
    }

    try {
      final results = await Future.wait([
        _api
            .getIncomingUnlockRequests(status: 'all')
            .catchError((_) => <UnlockRequestModel>[]),
        _api
            .getMyUnlockRequests(limit: 20)
            .catchError((_) => <UnlockRequestModel>[]),
        _api.getTrustedMe().then<TrustedMeSnapshot?>((v) => v).catchError((_) => null),
        _api
            .getNotifications(limit: 30)
            .catchError((_) => <NotificationItemModel>[]),
      ]);

      final allIncoming = results[0] as List<UnlockRequestModel>;
      final myReqs = results[1] as List<UnlockRequestModel>;
      final trustedSnap = results[2] as TrustedMeSnapshot?;
      final notifs = results[3] as List<NotificationItemModel>;

      final incomingPending =
          allIncoming.where((r) => r.status == 'pending').toList();
      final incomingHistory =
          allIncoming.where((r) => r.status != 'pending').toList();
      final incomingInvites = (trustedSnap?.asTrusted ?? const <TrustedRelation>[])
          .where((rel) => rel.status == 'invited')
          .toList();

      if (mounted) {
        state = state.copyWith(
          incomingPendingRequests: incomingPending,
          incomingHistoryRequests: incomingHistory,
          myRequests: myReqs,
          incomingInvites: incomingInvites,
          notifications: notifs,
          isLoading: false,
          isLoggedIn: true,
          clearError: true,
        );
      }
    } catch (e) {
      if (mounted) {
        state = state.copyWith(
          isLoading: false,
          isLoggedIn: true,
          error: e.toString(),
        );
      }
    }
  }

  Future<void> decideUnlockRequest(String requestId, String action) async {
    await _api.decideUnlockRequest(requestId, action);
    await refresh(silent: true);
  }

  Future<void> respondTrustedInvite(String relationId, String action) async {
    await _api.respondTrustedInvite(relationId, action);
    await refresh(silent: true);
  }

  Future<void> markAllNotificationsRead() async {
    if (state.unreadNotificationsCount == 0) return;
    await _api.markNotificationsRead();
    if (mounted) {
      state = state.copyWith(
        notifications: state.notifications
            .map((n) => NotificationItemModel(
                  id: n.id,
                  userId: n.userId,
                  type: n.type,
                  title: n.title,
                  body: n.body,
                  data: n.data,
                  isRead: true,
                  createdAt: n.createdAt,
                ))
            .toList(),
      );
    }
  }

  Future<void> markNotificationRead(String notificationId) async {
    final target = state.notifications.where((n) => n.id == notificationId);
    if (target.isEmpty || target.first.isRead) return;
    await _api.markNotificationsRead([notificationId]);
    if (mounted) {
      state = state.copyWith(
        notifications: state.notifications
            .map((n) => n.id == notificationId
                ? NotificationItemModel(
                    id: n.id,
                    userId: n.userId,
                    type: n.type,
                    title: n.title,
                    body: n.body,
                    data: n.data,
                    isRead: true,
                    createdAt: n.createdAt,
                  )
                : n)
            .toList(),
      );
    }
  }
}

final inboxProvider = StateNotifierProvider<InboxNotifier, InboxState>((ref) {
  final api = ref.read(apiServiceProvider);
  final notifier = InboxNotifier(api);

  // Automatically refresh whenever auth user changes (login or logout)
  ref.listen<AsyncValue<UserModel?>>(authStateProvider, (previous, next) {
    final prevId = previous?.valueOrNull?.id;
    final nextId = next.valueOrNull?.id;
    if (next is AsyncData<UserModel?>) {
      if (nextId == null) {
        notifier.clear();
      } else if (prevId != nextId) {
        notifier.refresh();
      }
    }
  });

  return notifier;
});
