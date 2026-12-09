class ApiConstants {
  // Base URL backend Jeda
  static const String baseUrl = 'https://jeda-backend.vercel.app/api';

  // Google Sign-In Server Client ID
  static const String googleServerClientId = '1015775557122-mdb1logctrin8f1momqhcb0ida08ogeh.apps.googleusercontent.com';

  // Auth endpoints
  static const String register = '/auth/register';
  static const String verifyOtp = '/auth/verify-otp';
  static const String resendOtp = '/auth/resend-otp';
  static const String login = '/auth/login';
  static const String loginGoogle = '/auth/google';
  static const String demoLogin = '/auth/demo-login';
  static const String me = '/auth/me';
  static const String logout = '/auth/logout';

  // Users endpoints
  static const String updateProfile = '/users/me';
  static const String searchUsers = '/users/search';
  static const String syncLocks = '/users/me/sync-locks';
  static const String syncStreak = '/users/me/sync-streak';
  static const String reportForcedOpen = '/users/me/report-forced-open';
  static String userProfile(String id) => '/users/$id/profile';

  // Follow endpoints
  static String followUser(String userId) => '/follows/$userId';
  static String unfollowUser(String userId) => '/follows/$userId';
  static const String getFriends = '/follows/friends';
  static const String getFollowers = '/follows/followers';
  static const String getFollowing = '/follows/following';

  // Leaderboard endpoints
  static const String leaderboard = '/leaderboard';

  // Challenge endpoints
  static const String challenges = '/challenges';
  static const String globalChallenges = '/challenges/global';
  static const String myChallenges = '/challenges/my';
  static String challengeDetail(String id) => '/challenges/$id';
  static String joinChallenge(String id) => '/challenges/$id/join';
  static String respondChallenge(String id) => '/challenges/$id/respond';
  static String surrenderChallenge(String id) => '/challenges/$id/surrender';
  static String recordChallengeAttempt(String id) => '/challenges/$id/attempt';

  // Badge endpoints
  static const String badges = '/badges';
  static const String myBadges = '/badges/my';
  static const String checkBadges = '/badges/check';

  // Notification endpoints
  static const String notifications = '/notifications';
  static const String markNotificationsRead = '/notifications/read';

  // T15 — Trusted Person, Unlock Requests, & Devices
  static const String trustedInvite = '/trusted/invite';
  static const String trustedMe = '/trusted/me';
  static String trustedRespond(String id) => '/trusted/$id/respond';
  static String trustedCancelInvite(String id) => '/trusted/$id/cancel-invite';
  static String trustedRemove(String id) => '/trusted/$id/remove';
  static String trustedCancelRemoval(String id) => '/trusted/$id/cancel-removal';

  static const String unlockRequests = '/unlock-requests';
  static const String unlockRequestsIncoming = '/unlock-requests/incoming';
  static const String unlockRequestsMine = '/unlock-requests/mine';
  static String unlockRequestDetail(String id) => '/unlock-requests/$id';
  static String unlockRequestDecision(String id) => '/unlock-requests/$id/decision';
  static String unlockRequestCancel(String id) => '/unlock-requests/$id/cancel';
  static String unlockRequestConsume(String id) => '/unlock-requests/$id/consume';

  static const String devicesRegister = '/devices/register';
}
