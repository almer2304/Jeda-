import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../services/api_service.dart';
import '../services/fcm_service.dart';
import '../models/api_models.dart';

final authStateProvider = StateNotifierProvider<AuthNotifier, AsyncValue<UserModel?>>((ref) {
  return AuthNotifier(ref.read(apiServiceProvider));
});

class AuthNotifier extends StateNotifier<AsyncValue<UserModel?>> {
  final ApiService _apiService;

  AuthNotifier(this._apiService) : super(const AsyncValue.loading()) {
    _apiService.onUnauthorized = () {
      if (mounted) {
        state = const AsyncValue.data(null);
      }
    };
    checkCurrentUser();
  }

  Future<void> checkCurrentUser() async {
    try {
      final isLoggedIn = await _apiService.isLoggedIn();
      if (!isLoggedIn) {
        state = const AsyncValue.data(null);
        return;
      }
      final user = await _apiService.getMe();
      state = AsyncValue.data(user);
    } catch (_) {
      // Offline fallback: don't crash the app with an error state, treat as offline mode
      state = const AsyncValue.data(null);
    }
  }

  Future<void> loginManual(String identifier, String password) async {
    state = const AsyncValue.loading();
    try {
      await _apiService.loginManual(identifier: identifier, password: password);
      final user = await _apiService.getMe();
      state = AsyncValue.data(user);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
      rethrow;
    }
  }

  Future<void> loginGoogle(String idToken) async {
    state = const AsyncValue.loading();
    try {
      await _apiService.loginGoogle(idToken);
      final user = await _apiService.getMe();
      state = AsyncValue.data(user);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
      rethrow;
    }
  }

  /// Switches to one of the two pre-paired demo accounts ('owner' | 'trusted')
  /// without revoking the other demo account's server token.
  Future<UserModel?> loginDemo(String role) async {
    state = const AsyncValue.loading();
    try {
      await FcmService.instance.onLogout();
      await _apiService.loginDemo(role);
      final user = await _apiService.getMe();
      state = AsyncValue.data(user);
      return user;
    } catch (e, st) {
      state = AsyncValue.error(e, st);
      rethrow;
    }
  }

  Future<void> verifyOtpAndLogin(String email, String otpCode) async {
    state = const AsyncValue.loading();
    try {
      await _apiService.verifyOtp(email: email, otpCode: otpCode);
      final user = await _apiService.getMe();
      state = AsyncValue.data(user);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
      rethrow;
    }
  }

  Future<void> refreshProfile() async {
    try {
      final user = await _apiService.getMe();
      state = AsyncValue.data(user);
    } catch (_) {}
  }

  Future<void> logout() async {
    await FcmService.instance.onLogout();
    await _apiService.logout();
    try {
      final GoogleSignIn googleSignIn = GoogleSignIn();
      await googleSignIn.signOut();
    } catch (_) {}
    state = const AsyncValue.data(null);
  }
}
