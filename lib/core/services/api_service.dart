import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../constants/api_constants.dart';
import '../models/api_models.dart';
import '../models/trusted_models.dart';
import 'native_bridge_service.dart';

final apiServiceProvider = Provider<ApiService>((ref) {
  return ApiService(nativeBridge: ref.read(nativeBridgeServiceProvider));
});

class ApiService {
  late final Dio _dio;
  final NativeBridgeService? _nativeBridge;
  final _secureStorage = const FlutterSecureStorage();
  static const String _tokenKey = 'jeda_jwt_token';

  /// Optional callback invoked when any authenticated request returns 401
  /// (expired JWT or revoked token_version) so AuthNotifier resets cleanly.
  VoidCallback? onUnauthorized;

  ApiService({NativeBridgeService? nativeBridge}) : _nativeBridge = nativeBridge {
    _dio = Dio(
      BaseOptions(
        baseUrl: ApiConstants.baseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
      ),
    );

    // Add interceptor to inject Bearer Token automatically
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await getToken();
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          return handler.next(options);
        },
        onResponse: (response, handler) {
          // Sync authoritative server UTC time from HTTP Date header to native ClockGuard
          final dateHeader = response.headers.value('date');
          if (dateHeader != null && _nativeBridge != null) {
            try {
              final serverUtc = HttpDate.parse(dateHeader).toUtc();
              _nativeBridge.syncServerTimeUtc(serverUtc);
            } catch (e) {
              debugPrint('Failed to parse HTTP Date header for ClockGuard: $e');
            }
          }
          return handler.next(response);
        },
        onError: (DioException error, handler) async {
          if (error.response?.statusCode == 401 &&
              !error.requestOptions.path.contains(ApiConstants.login) &&
              !error.requestOptions.path.contains(ApiConstants.loginGoogle)) {
            await clearToken();
            onUnauthorized?.call();
          }
          return handler.next(error);
        },
      ),
    );
  }

  // Token management
  Future<void> saveToken(String token) async {
    await _secureStorage.write(key: _tokenKey, value: token);
  }

  Future<String?> getToken() async {
    return await _secureStorage.read(key: _tokenKey);
  }

  Future<void> clearToken() async {
    await _secureStorage.delete(key: _tokenKey);
  }

  Future<bool> isLoggedIn() async {
    final token = await getToken();
    return token != null && token.isNotEmpty;
  }

  /// Calls POST /auth/logout to revoke server-side JWT (increment token_version),
  /// then clears local secure token regardless of network availability.
  Future<void> logout() async {
    try {
      if (await isLoggedIn()) {
        await _dio.post(ApiConstants.logout);
      }
    } catch (_) {
      // Offline-safe: still clear local token
    } finally {
      await clearToken();
    }
  }

  // =========================================================================
  // AUTH METHODS
  // =========================================================================

  Future<Map<String, dynamic>> registerManual({
    required String email,
    required String username,
    required String password,
    String? displayName,
  }) async {
    try {
      final res = await _dio.post(
        ApiConstants.register,
        data: {
          'email': email,
          'username': username,
          'password': password,
          'display_name': displayName ?? username,
        },
      );
      return res.data as Map<String, dynamic>;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<Map<String, dynamic>> verifyOtp({
    required String email,
    required String otpCode,
  }) async {
    try {
      final res = await _dio.post(
        ApiConstants.verifyOtp,
        data: {
          'email': email,
          'otp_code': otpCode,
        },
      );
      final data = res.data as Map<String, dynamic>;
      if (data['token'] != null) {
        await saveToken(data['token'].toString());
      }
      return data;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<Map<String, dynamic>> resendOtp(String email) async {
    try {
      final res = await _dio.post(
        ApiConstants.resendOtp,
        data: {'email': email},
      );
      return res.data as Map<String, dynamic>;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<Map<String, dynamic>> loginManual({
    required String identifier,
    required String password,
  }) async {
    try {
      final res = await _dio.post(
        ApiConstants.login,
        data: {
          'identifier': identifier,
          'password': password,
        },
      );
      final data = res.data as Map<String, dynamic>;
      if (data['token'] != null) {
        await saveToken(data['token'].toString());
      }
      return data;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<Map<String, dynamic>> loginGoogle(String idToken) async {
    try {
      final res = await _dio.post(
        ApiConstants.loginGoogle,
        data: {'id_token': idToken},
      );
      final data = res.data as Map<String, dynamic>;
      if (data['token'] != null) {
        await saveToken(data['token'].toString());
      }
      return data;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// One-tap demo account login for judges ('owner' or 'trusted').
  Future<Map<String, dynamic>> loginDemo(String role) async {
    try {
      final res = await _dio.post(
        ApiConstants.demoLogin,
        data: {'role': role},
      );
      final data = res.data as Map<String, dynamic>;
      if (data['token'] != null) {
        await saveToken(data['token'].toString());
      }
      return data;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<UserModel?> getMe() async {
    try {
      final res = await _dio.get(ApiConstants.me);
      if (res.data != null && res.data['user'] != null) {
        return UserModel.fromJson(res.data['user'] as Map<String, dynamic>);
      }
      return null;
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        await clearToken();
        return null;
      }
      throw _handleError(e);
    }
  }

  // =========================================================================
  // USER & PROFILE METHODS
  // =========================================================================

  Future<UserModel?> updateProfile({String? displayName, String? bio}) async {
    try {
      final res = await _dio.put(
        ApiConstants.updateProfile,
        data: {
          if (displayName != null) 'display_name': displayName,
          if (bio != null) 'bio': bio,
        },
      );
      if (res.data != null && res.data['user'] != null) {
        return UserModel.fromJson(res.data['user'] as Map<String, dynamic>);
      }
      return null;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<List<UserModel>> searchUsers(String query) async {
    try {
      final res = await _dio.get(
        ApiConstants.searchUsers,
        queryParameters: {'q': query},
      );
      if (res.data != null && res.data['users'] != null) {
        final list = res.data['users'] as List;
        return list.map((e) => UserModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<Map<String, dynamic>?> getUserProfile(String userId) async {
    try {
      final res = await _dio.get(ApiConstants.userProfile(userId));
      return res.data?['profile'] as Map<String, dynamic>?;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<void> syncLocks(List<Map<String, dynamic>> locks) async {
    try {
      await _dio.post(
        ApiConstants.syncLocks,
        data: {'locks': locks},
      );
    } on DioException catch (_) {
      // Non-blocking sync error
    }
  }

  Future<Map<String, dynamic>> syncStreak({
    required int currentStreakDays,
    required int longestStreakDays,
    required String dateLocal,
  }) async {
    try {
      final res = await _dio.post(
        ApiConstants.syncStreak,
        data: {
          'current_streak_days': currentStreakDays,
          'longest_streak_days': longestStreakDays,
          'date_local': dateLocal,
        },
      );
      return res.data as Map<String, dynamic>;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<Map<String, dynamic>> reportForcedOpen(String packageName, {String? lockedAppId}) async {
    try {
      final res = await _dio.post(
        ApiConstants.reportForcedOpen,
        data: {
          'package_name': packageName,
          if (lockedAppId != null) 'locked_app_id': lockedAppId,
        },
      );
      return res.data as Map<String, dynamic>;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  // =========================================================================
  // SOCIAL & FOLLOW METHODS
  // =========================================================================

  Future<void> followUser(String userId) async {
    try {
      await _dio.post(ApiConstants.followUser(userId));
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<void> unfollowUser(String userId) async {
    try {
      await _dio.delete(ApiConstants.unfollowUser(userId));
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<List<UserModel>> getFriends() async {
    try {
      final res = await _dio.get(ApiConstants.getFriends);
      if (res.data != null && res.data['friends'] != null) {
        final list = res.data['friends'] as List;
        return list.map((e) => UserModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<List<UserModel>> getFollowers() async {
    try {
      final res = await _dio.get(ApiConstants.getFollowers);
      if (res.data != null && res.data['followers'] != null) {
        final list = res.data['followers'] as List;
        return list.map((e) => UserModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<List<UserModel>> getFollowing() async {
    try {
      final res = await _dio.get(ApiConstants.getFollowing);
      if (res.data != null && res.data['following'] != null) {
        final list = res.data['following'] as List;
        return list.map((e) => UserModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  // =========================================================================
  // LEADERBOARD METHODS
  // =========================================================================

  Future<List<dynamic>> getLeaderboard({
    String type = 'points', // 'points', 'streak', 'forced_open_lowest'
    String scope = 'global', // 'global', 'friends'
    int limit = 50,
  }) async {
    try {
      final res = await _dio.get(
        ApiConstants.leaderboard,
        queryParameters: {
          'type': type,
          'scope': scope,
          'limit': limit,
        },
      );
      if (res.data != null && res.data['leaderboard'] != null) {
        return res.data['leaderboard'] as List<dynamic>;
      }
      return [];
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  // =========================================================================
  // BADGES METHODS
  // =========================================================================

  Future<List<BadgeModel>> getAllBadges() async {
    try {
      final res = await _dio.get(ApiConstants.badges);
      if (res.data != null && res.data['badges'] != null) {
        final list = res.data['badges'] as List;
        return list.map((e) => BadgeModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<List<dynamic>> checkBadges() async {
    try {
      final res = await _dio.post(ApiConstants.checkBadges);
      return res.data?['new_badges'] as List<dynamic>? ?? [];
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  // =========================================================================
  // CHALLENGE METHODS
  // =========================================================================

  Future<List<ChallengeModel>> getGlobalChallenges() async {
    try {
      final res = await _dio.get(ApiConstants.globalChallenges);
      if (res.data != null && res.data['challenges'] != null) {
        final list = res.data['challenges'] as List;
        return list.map((e) => ChallengeModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<List<ChallengeModel>> getMyChallenges() async {
    try {
      final res = await _dio.get(ApiConstants.myChallenges);
      if (res.data != null && res.data['challenges'] != null) {
        final list = res.data['challenges'] as List;
        return list.map((e) => ChallengeModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<ChallengeModel?> getChallengeDetail(String challengeId) async {
    try {
      final res = await _dio.get(ApiConstants.challengeDetail(challengeId));
      if (res.data != null && res.data['challenge'] != null) {
        return ChallengeModel.fromJson(res.data['challenge'] as Map<String, dynamic>);
      }
      return null;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<void> respondChallengeInvite(String challengeId, String action) async {
    try {
      await _dio.post(
        ApiConstants.respondChallenge(challengeId),
        data: {'action': action},
      );
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<void> joinChallenge(String challengeId) async {
    try {
      await _dio.post(ApiConstants.joinChallenge(challengeId));
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<void> surrenderChallenge(String challengeId) async {
    try {
      await _dio.post(ApiConstants.surrenderChallenge(challengeId));
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<void> recordChallengeAttempt(String challengeId) async {
    try {
      await _dio.post(ApiConstants.recordChallengeAttempt(challengeId));
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<ChallengeModel?> createChallenge({
    required String title,
    String? description,
    required String packageName,
    required String appName,
    required int durationHours,
    int maxForcedOpens = 0,
    String challengeType = 'global',
    List<String> inviteUserIds = const [],
  }) async {
    try {
      final res = await _dio.post(
        ApiConstants.challenges,
        data: {
          'title': title,
          'description': description,
          'package_name': packageName,
          'app_name': appName,
          'duration_hours': durationHours,
          'max_forced_opens': maxForcedOpens,
          'challenge_type': challengeType,
          if (inviteUserIds.isNotEmpty) 'invite_user_ids': inviteUserIds,
        },
      );
      if (res.data != null && res.data['challenge'] != null) {
        return ChallengeModel.fromJson(res.data['challenge'] as Map<String, dynamic>);
      }
      return null;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  // =========================================================================
  // NOTIFICATIONS METHODS
  // =========================================================================

  Future<List<NotificationItemModel>> getNotifications({int limit = 20}) async {
    try {
      final res = await _dio.get(
        ApiConstants.notifications,
        queryParameters: {'limit': limit},
      );
      if (res.data != null && res.data['notifications'] != null) {
        final list = res.data['notifications'] as List;
        return list.map((e) => NotificationItemModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } on DioException catch (e) {
      debugPrint("Failed to fetch notifications: '${e.message}'.");
      return [];
    }
  }

  Future<void> markNotificationsRead([List<String>? ids]) async {
    try {
      await _dio.post(
        ApiConstants.markNotificationsRead,
        data: {'ids': ids ?? []},
      );
    } on DioException catch (e) {
      debugPrint("Failed to mark notifications read: '${e.message}'.");
    }
  }

  // =========================================================================
  // T15 — TRUSTED PERSON, UNLOCK REQUESTS, & DEVICES
  // =========================================================================

  Future<String?> registerDevice({
    required String deviceId,
    String? fcmToken,
    String? appVersion,
  }) async {
    try {
      final res = await _dio.post(
        ApiConstants.devicesRegister,
        data: {
          'device_id': deviceId,
          if (fcmToken != null) 'fcm_token': fcmToken,
          if (appVersion != null) 'app_version': appVersion,
          'platform': 'android',
        },
      );
      if (res.data is Map<String, dynamic>) {
        return res.data['device_secret']?.toString();
      }
      return null;
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<TrustedMeSnapshot> getTrustedMe() async {
    try {
      final res = await _dio.get(ApiConstants.trustedMe);
      return TrustedMeSnapshot.fromJson(
        res.data as Map<String, dynamic>,
        fetchedAtUtc: DateTime.now().toUtc(),
      );
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<TrustedRelation> inviteTrustedPerson(String trustedUserId) async {
    try {
      final res = await _dio.post(
        ApiConstants.trustedInvite,
        data: {'trusted_user_id': trustedUserId},
      );
      return TrustedRelation.fromJson(
        res.data['relation'] as Map<String, dynamic>,
        asOwner: true,
      );
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<TrustedRelation> respondTrustedInvite(String relationId, String action) async {
    try {
      final res = await _dio.post(
        ApiConstants.trustedRespond(relationId),
        data: {'action': action},
      );
      return TrustedRelation.fromJson(
        res.data['relation'] as Map<String, dynamic>,
        asOwner: false,
      );
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<TrustedRelation> cancelTrustedInvite(String relationId) async {
    try {
      final res = await _dio.post(ApiConstants.trustedCancelInvite(relationId));
      return TrustedRelation.fromJson(
        res.data['relation'] as Map<String, dynamic>,
        asOwner: true,
      );
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<TrustedRelation> requestTrustedRemoval(String relationId, {required bool asOwner}) async {
    try {
      final res = await _dio.post(ApiConstants.trustedRemove(relationId));
      return TrustedRelation.fromJson(
        res.data['relation'] as Map<String, dynamic>,
        asOwner: asOwner,
      );
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<TrustedRelation> cancelTrustedRemoval(String relationId, {required bool asOwner}) async {
    try {
      final res = await _dio.post(ApiConstants.trustedCancelRemoval(relationId));
      return TrustedRelation.fromJson(
        res.data['relation'] as Map<String, dynamic>,
        asOwner: asOwner,
      );
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<UnlockRequestModel> createUnlockRequest({
    required String kind,
    required String appLabel,
    String? changeSummary,
    required String reason,
  }) async {
    try {
      final res = await _dio.post(
        ApiConstants.unlockRequests,
        data: {
          'kind': kind,
          'app_label': appLabel,
          if (changeSummary != null) 'change_summary': changeSummary,
          'reason': reason,
        },
      );
      return UnlockRequestModel.fromJson(res.data['request'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<List<UnlockRequestModel>> getIncomingUnlockRequests({String status = 'pending'}) async {
    try {
      final res = await _dio.get(
        ApiConstants.unlockRequestsIncoming,
        queryParameters: {'status': status},
      );
      final list = (res.data['requests'] as List?) ?? const [];
      return list.whereType<Map<String, dynamic>>().map(UnlockRequestModel.fromJson).toList();
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<List<UnlockRequestModel>> getMyUnlockRequests({int limit = 10}) async {
    try {
      final res = await _dio.get(
        ApiConstants.unlockRequestsMine,
        queryParameters: {'limit': limit},
      );
      final list = (res.data['requests'] as List?) ?? const [];
      return list.whereType<Map<String, dynamic>>().map(UnlockRequestModel.fromJson).toList();
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<UnlockRequestModel> getUnlockRequestDetail(String requestId) async {
    try {
      final res = await _dio.get(ApiConstants.unlockRequestDetail(requestId));
      return UnlockRequestModel.fromJson(res.data['request'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<UnlockRequestModel> decideUnlockRequest(String requestId, String action) async {
    try {
      final res = await _dio.post(
        ApiConstants.unlockRequestDecision(requestId),
        data: {'action': action},
      );
      return UnlockRequestModel.fromJson(res.data['request'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<UnlockRequestModel> cancelUnlockRequest(String requestId) async {
    try {
      final res = await _dio.post(ApiConstants.unlockRequestCancel(requestId));
      return UnlockRequestModel.fromJson(res.data['request'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<ConsumeResult> consumeUnlockRequest(String requestId, String idempotencyKey) async {
    try {
      final res = await _dio.post(
        ApiConstants.unlockRequestConsume(requestId),
        data: {'idempotency_key': idempotencyKey},
      );
      return ConsumeResult.fromJson(res.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  // Error parser helper
  String _handleError(DioException e) {
    if (e.response != null && e.response?.data != null) {
      final data = e.response?.data;
      if (data is Map<String, dynamic> && data['error'] != null) {
        return data['error'].toString();
      }
    }
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout) {
      return 'Koneksi ke server timeout. Periksa internet atau backend.';
    }
    if (e.type == DioExceptionType.connectionError) {
      return 'Gagal terhubung ke server backend Jeda.';
    }
    return e.message ?? 'Terjadi kesalahan pada jaringan';
  }
}
