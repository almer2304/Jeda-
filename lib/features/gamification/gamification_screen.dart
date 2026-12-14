import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/services/api_service.dart';
import '../../core/services/native_bridge_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/models/api_models.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/theme/jeda_colors.dart';
import '../../core/theme/jeda_radii.dart';
import '../../core/theme/jeda_typography.dart';
import '../../core/widgets/jeda_card.dart';
import '../../core/widgets/jeda_badge.dart';
import '../../core/widgets/jeda_button.dart';
import '../../core/widgets/app_icon_widget.dart';
import '../auth/login_screen.dart';
import '../challenges/create_challenge_screen.dart';
import '../challenges/challenge_detail_screen.dart';

class GamificationScreen extends ConsumerStatefulWidget {
  const GamificationScreen({super.key});

  @override
  ConsumerState<GamificationScreen> createState() => _GamificationScreenState();
}

class _GamificationScreenState extends ConsumerState<GamificationScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  bool _isLoading = true;
  String? _error;

  List<dynamic> _leaderboard = [];
  final Map<String, List<dynamic>> _leaderboardCache = {};
  List<BadgeModel> _badges = [];
  List<ChallengeModel> _globalChallenges = [];
  List<ChallengeModel> _myChallenges = [];
  List<UserModel> _friends = [];
  List<UserModel> _following = [];
  List<UserModel> _followers = [];
  final Set<String> _followingUserIds = {};
  final Set<String> _loadingActionUserIds = {};

  List<UserModel> _searchResults = [];
  final _searchController = TextEditingController();
  bool _isSearching = false;
  int _friendSubTabIndex = 0; // 0: Saling Follow, 1: Mengikuti, 2: Pengikut

  String _leaderboardType = 'points';
  final String _leaderboardScope = 'global';

  List<NotificationItemModel> _notifications = [];
  final Set<String> _seenNotificationIds = {};
  int _unreadNotificationsCount = 0;

  // In-memory cache for user profiles to prevent repeated API calls
  final Map<String, Map<String, dynamic>> _userProfileCache = {};
  final Map<String, DateTime> _userProfileCacheTime = {};

  Timer? _autoRefreshTimer;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _loadAllData();
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      if (mounted && !_isSearching) {
        _loadAllData(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadAllData({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      final api = ref.read(apiServiceProvider);
      final isLoggedIn = await api.isLoggedIn();

      // Guard each public request independently to prevent unhandled async errors when offline
      dynamic pointsLb;
      dynamic streakLb;
      List<BadgeModel> badgesRes = [];
      List<ChallengeModel> globalChallengesRes = [];

      try {
        pointsLb = await api.getLeaderboard(type: 'points', scope: _leaderboardScope);
      } catch (_) {}

      try {
        streakLb = await api.getLeaderboard(type: 'streak', scope: _leaderboardScope);
      } catch (_) {}

      try {
        badgesRes = await api.getAllBadges();
      } catch (_) {}

      try {
        globalChallengesRes = await api.getGlobalChallenges();
      } catch (_) {}

      // If all online endpoints fail, device is offline or server is unreachable
      final isOffline = pointsLb == null && streakLb == null && badgesRes.isEmpty && globalChallengesRes.isEmpty;
      if (isOffline) {
        if (mounted) {
          setState(() {
            _error = 'offline';
            _isLoading = false;
          });
        }
        return;
      }

      List<ChallengeModel> myChallengesRes = [];
      List<UserModel> friendsRes = [];
      List<UserModel> followingRes = [];
      List<UserModel> followersRes = [];
      List<NotificationItemModel> notificationsRes = [];

      if (isLoggedIn) {
        try {
          final res = await Future.wait([
            api.getMyChallenges().catchError((_) => <ChallengeModel>[]),
            api.getFriends().catchError((_) => <UserModel>[]),
            api.getFollowing().catchError((_) => <UserModel>[]),
            api.getFollowers().catchError((_) => <UserModel>[]),
            api.getNotifications(limit: 30).catchError((_) => <NotificationItemModel>[]),
          ]);
          myChallengesRes = res[0] as List<ChallengeModel>;
          friendsRes = res[1] as List<UserModel>;
          followingRes = res[2] as List<UserModel>;
          followersRes = res[3] as List<UserModel>;
          notificationsRes = res[4] as List<NotificationItemModel>;
        } catch (_) {}
      }

      final followingIds = followingRes.map((u) => u.id).toSet();
      final unreadCount = notificationsRes.where((n) => !n.isRead).length;

      // Detect any new unread notifications that we haven't seen in this session
      final newNotifs = notificationsRes.where((n) => !n.isRead && !_seenNotificationIds.contains(n.id)).toList();
      for (final n in newNotifs) {
        _seenNotificationIds.add(n.id);
      }

      if (mounted) {
        setState(() {
          if (pointsLb != null) _leaderboardCache['points'] = pointsLb;
          if (streakLb != null) _leaderboardCache['streak'] = streakLb;
          _leaderboard = _leaderboardCache[_leaderboardType] ?? pointsLb ?? [];
          _badges = badgesRes;
          _globalChallenges = globalChallengesRes;
          _myChallenges = myChallengesRes;
          _friends = friendsRes;
          _following = followingRes;
          _followers = followersRes;
          _notifications = notificationsRes;
          _unreadNotificationsCount = unreadCount;
          _followingUserIds.clear();
          _followingUserIds.addAll(followingIds);
          _error = null;
          _isLoading = false;
        });

        // Trigger WhatsApp style popup banner for new notifications
        if (newNotifs.isNotEmpty && silent) {
          _showWhatsAppStyleNotification(newNotifs.first);
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'offline';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _searchUsers(String query) async {
    if (query.trim().isEmpty) {
      setState(() {
        _isSearching = false;
        _searchResults = [];
      });
      return;
    }

    setState(() {
      _isSearching = true;
    });

    try {
      final api = ref.read(apiServiceProvider);
      final results = await api.searchUsers(query.trim());
      if (mounted) {
        for (var u in results) {
          if (u.isFollowing) {
            _followingUserIds.add(u.id);
          }
        }
        setState(() {
          _searchResults = results;
        });
      }
    } catch (_) {}
  }

  Future<void> _toggleFollow(UserModel user) async {
    final isFollowing = _followingUserIds.contains(user.id) || user.isFollowing;
    final targetId = user.id;

    setState(() {
      _loadingActionUserIds.add(targetId);
      if (isFollowing) {
        _followingUserIds.remove(targetId);
      } else {
        _followingUserIds.add(targetId);
      }
    });

    try {
      final api = ref.read(apiServiceProvider);
      if (isFollowing) {
        await api.unfollowUser(targetId);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Batal mengikuti @${user.username}')),
          );
        }
      } else {
        await api.followUser(targetId);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Berhasil mengikuti @${user.username} 🌱'),
              backgroundColor: JedaColors.primary,
            ),
          );
        }
      }
      ref.read(authStateProvider.notifier).refreshProfile();
      _loadAllData(silent: true);
    } catch (e) {
      if (mounted) {
        setState(() {
          if (isFollowing) {
            _followingUserIds.add(targetId);
          } else {
            _followingUserIds.remove(targetId);
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal: ${e.toString().replaceFirst('Exception: ', '')}'),
            backgroundColor: JedaColors.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _loadingActionUserIds.remove(targetId);
        });
      }
    }
  }

  Future<void> _checkBadgesTrigger() async {
    try {
      final api = ref.read(apiServiceProvider);
      final newBadges = await api.checkBadges();
      if (mounted) {
        if (newBadges.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Selamat! Anda mendapatkan ${newBadges.length} Lencana baru 🌱'),
              backgroundColor: JedaColors.primary,
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Status lencana sudah yang terbaru.'),
              backgroundColor: JedaColors.primary,
            ),
          );
        }
        _loadAllData(silent: true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memeriksa lencana: $e'), backgroundColor: JedaColors.error),
        );
      }
    }
  }

  Future<void> _syncChallengeToNative() async {
    try {
      final storage = ref.read(storageServiceProvider);
      final nativeBridge = ref.read(nativeBridgeServiceProvider);
      final api = ref.read(apiServiceProvider);
      if (!await api.isLoggedIn()) return;
      final rules = storage.getActiveRules();
      final myChallenges = await api.getMyChallenges();
      for (final ch in myChallenges) {
        if (ch.status == 'active' && ch.myStatus != 'invited' && ch.myStatus != 'declined' && ch.myStatus != 'surrendered') {
          final endMillis = ch.endTime?.millisecondsSinceEpoch ?? DateTime.now().add(Duration(hours: ch.durationHours)).millisecondsSinceEpoch;
          final already = rules.any((r) => r['packageName'] == ch.packageName);
          if (!already && DateTime.now().millisecondsSinceEpoch < endMillis) {
            rules.add({'packageName': ch.packageName, 'isScheduled': false, 'endTimeMillis': endMillis, 'isChallenge': true, 'challengeId': ch.id});
          }
        }
      }
      if (rules.isNotEmpty) {
        await nativeBridge.startMonitoring(rules);
        await nativeBridge.updateBlockedList(rules);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final authUser = ref.watch(authStateProvider).valueOrNull;
    final isLoggedIn = authUser != null;

    if (!isLoggedIn) {
      return Scaffold(
        backgroundColor: JedaColors.background,
        appBar: AppBar(
          title: Text(
            'Komunitas & Tantangan',
            style: JedaTypography.heading3.copyWith(
              color: JedaColors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          backgroundColor: JedaColors.background,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: JedaCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.people_outline_rounded,
                    size: 46,
                    color: JedaColors.primaryDark,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Masuk atau Buat Akun Terlebih Dahulu',
                    style: JedaTypography.heading3,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Fitur Komunitas, Tantangan bersama teman, dan Papan Peringkat memerlukan akun Jeda. Penguncian aplikasi lokal tetap bisa kamu pakai langsung di Beranda tanpa login.',
                    style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  JedaButton(
                    label: 'Masuk / Buat Akun',
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const LoginScreen()),
                      ).then((_) {
                        ref.read(authStateProvider.notifier).checkCurrentUser();
                        _loadAllData();
                      });
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: JedaColors.background,
      appBar: AppBar(
        title: Text(
          'Komunitas & Tantangan',
          style: JedaTypography.heading3.copyWith(
            color: JedaColors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        backgroundColor: JedaColors.background,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        actions: [
          Stack(
            alignment: Alignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.notifications_none_rounded, color: JedaColors.textSecondary),
                onPressed: _showNotificationsSheet,
                tooltip: 'Notifikasi',
              ),
              if (_unreadNotificationsCount > 0)
                Positioned(
                  top: 10,
                  right: 10,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(
                      color: JedaColors.error,
                      shape: BoxShape.circle,
                    ),
                    constraints: const BoxConstraints(
                      minWidth: 8,
                      minHeight: 8,
                    ),
                  ),
                ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: JedaColors.textSecondary),
            onPressed: () => _loadAllData(),
            tooltip: 'Segarkan Data',
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: JedaColors.primary,
          unselectedLabelColor: JedaColors.textSecondary,
          indicatorColor: JedaColors.primary,
          indicatorWeight: 2.5,
          isScrollable: false,
          labelPadding: const EdgeInsets.symmetric(horizontal: 4),
          labelStyle: JedaTypography.caption.copyWith(fontWeight: FontWeight.w700),
          unselectedLabelStyle: JedaTypography.caption,
          tabs: [
            const Tab(text: 'Peringkat', icon: Icon(Icons.leaderboard_outlined, size: 18)),
            Tab(text: 'Teman (${_following.length})', icon: const Icon(Icons.people_outline, size: 18)),
            Tab(text: 'Tantangan (${_myChallenges.length})', icon: const Icon(Icons.flag_outlined, size: 18)),
            const Tab(text: 'Lencana', icon: Icon(Icons.military_tech_outlined, size: 18)),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: JedaColors.primary))
          : _error != null
              ? _buildOfflineValidationView()
              : TabBarView(
                  controller: _tabController,
                  children: [
                    RefreshIndicator(
                      onRefresh: () => _loadAllData(),
                      color: JedaColors.primary,
                      child: _buildLeaderboardTab(),
                    ),
                    RefreshIndicator(
                      onRefresh: () => _loadAllData(),
                      color: JedaColors.primary,
                      child: _buildFriendsTab(),
                    ),
                    RefreshIndicator(
                      onRefresh: () => _loadAllData(),
                      color: JedaColors.primary,
                      child: _buildChallengesTab(),
                    ),
                    RefreshIndicator(
                      onRefresh: () => _loadAllData(),
                      color: JedaColors.primary,
                      child: _buildBadgesTab(),
                    ),
                  ],
                ),
    );
  }

  Widget _buildOfflineValidationView() {
    return RefreshIndicator(
      onRefresh: () => _loadAllData(),
      color: JedaColors.primary,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: JedaColors.primarySoft.withValues(alpha: 0.3),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.wifi_off_rounded,
                  size: 40,
                  color: JedaColors.primaryDark,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Pastikan Anda Terhubung dengan Internet',
                style: JedaTypography.heading3.copyWith(
                  fontWeight: FontWeight.w700,
                  color: JedaColors.textPrimary,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                'Pastikan internet Anda lancar untuk mengakses data Komunitas, Peringkat, dan Tantangan bersama.',
                style: JedaTypography.body.copyWith(
                  color: JedaColors.textSecondary,
                  height: 1.5,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: JedaColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: JedaColors.border.withValues(alpha: 0.6)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.shield_outlined,
                      color: JedaColors.primary,
                      size: 28,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Fitur penguncian aplikasi, batas waktu layar, dan jadwal tetap aktif bekerja normal di perangkat Anda.',
                        style: JedaTypography.caption.copyWith(
                          color: JedaColors.textSecondary,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _loadAllData(),
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                  label: const Text('Coba Hubungkan Kembali'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: JedaColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // TAB 1: PERINGKAT (LEADERBOARD)
  // =========================================================================
  Widget _buildLeaderboardTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ChoiceChip(
                label: const Text('Poin Tertinggi'),
                selected: _leaderboardType == 'points',
                selectedColor: JedaColors.primary,
                backgroundColor: JedaColors.surface,
                side: BorderSide(
                  color: _leaderboardType == 'points' ? JedaColors.primaryDark : JedaColors.border,
                ),
                labelStyle: JedaTypography.caption.copyWith(
                  color: _leaderboardType == 'points' ? Colors.white : JedaColors.textPrimary,
                  fontWeight: _leaderboardType == 'points' ? FontWeight.w600 : FontWeight.normal,
                ),
                onSelected: (sel) {
                  if (sel && _leaderboardType != 'points') {
                    setState(() {
                      _leaderboardType = 'points';
                      _leaderboard = _leaderboardCache['points'] ?? [];
                    });
                  }
                },
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Streak Terpanjang'),
                selected: _leaderboardType == 'streak',
                selectedColor: JedaColors.primary,
                backgroundColor: JedaColors.surface,
                side: BorderSide(
                  color: _leaderboardType == 'streak' ? JedaColors.primaryDark : JedaColors.border,
                ),
                labelStyle: JedaTypography.caption.copyWith(
                  color: _leaderboardType == 'streak' ? Colors.white : JedaColors.textPrimary,
                  fontWeight: _leaderboardType == 'streak' ? FontWeight.w600 : FontWeight.normal,
                ),
                onSelected: (sel) {
                  if (sel && _leaderboardType != 'streak') {
                    setState(() {
                      _leaderboardType = 'streak';
                      _leaderboard = _leaderboardCache['streak'] ?? [];
                    });
                  }
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: _leaderboard.isEmpty
              ? const Center(
                  child: Text('Belum ada data peringkat', style: JedaTypography.bodySecondary),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  itemCount: _leaderboard.length,
                  itemBuilder: (context, index) {
                    final item = _leaderboard[index];
                    final rank = index + 1;
                    final isTop1 = rank == 1;
                    final isTop3 = rank <= 3;

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8.0),
                      child: JedaCard(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        backgroundColor: isTop1 ? JedaColors.surface : JedaColors.surface,
                        borderColor: isTop1 ? JedaColors.primary : JedaColors.border,
                        onTap: () => _showUserProfileModal(item['id']?.toString() ?? ''),
                        child: Row(
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: isTop1
                                    ? JedaColors.primary
                                    : isTop3
                                        ? JedaColors.primarySoft
                                        : JedaColors.surfaceSecondary,
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                '#$rank',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                  color: isTop1
                                      ? Colors.white
                                      : isTop3
                                          ? JedaColors.primaryDark
                                          : JedaColors.textSecondary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item['display_name'] ?? item['username'] ?? 'Pengguna Jeda',
                                    style: JedaTypography.labelBold.copyWith(
                                      fontSize: 14,
                                      color: JedaColors.textPrimary,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Row(
                                    children: [
                                      Text(
                                        '@${item['username'] ?? 'user'}',
                                        style: JedaTypography.caption.copyWith(
                                          color: JedaColors.textTertiary,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      const Icon(
                                        Icons.local_fire_department_outlined,
                                        size: 13,
                                        color: JedaColors.warning,
                                      ),
                                      const SizedBox(width: 2),
                                      Text(
                                        '${item['current_streak_days'] ?? 0} hari streak',
                                        style: JedaTypography.caption.copyWith(
                                          color: JedaColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  '${item['total_points'] ?? 0}',
                                  style: JedaTypography.labelBold.copyWith(
                                    fontSize: 15,
                                    color: JedaColors.primary,
                                  ),
                                ),
                                Text(
                                  'Poin',
                                  style: JedaTypography.caption.copyWith(
                                    color: JedaColors.textTertiary,
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // =========================================================================
  // TAB 2: TEMAN & PENCARIAN
  // =========================================================================
  Widget _buildFriendsTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _searchController,
            style: JedaTypography.body,
            decoration: InputDecoration(
              hintText: 'Cari nama atau @username...',
              hintStyle: JedaTypography.bodySecondary.copyWith(color: JedaColors.textTertiary),
              prefixIcon: const Icon(Icons.search_rounded, color: JedaColors.primary, size: 20),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        _searchUsers('');
                      },
                    )
                  : null,
              filled: true,
              fillColor: JedaColors.surface,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              enabledBorder: const OutlineInputBorder(
                borderRadius: JedaRadii.borderR12,
                borderSide: BorderSide(color: JedaColors.border),
              ),
              focusedBorder: const OutlineInputBorder(
                borderRadius: JedaRadii.borderR12,
                borderSide: BorderSide(color: JedaColors.primary, width: 1.5),
              ),
            ),
            onChanged: (val) {
              if (val.length >= 2 || val.isEmpty) {
                _searchUsers(val);
              }
            },
          ),
        ),
        if (!_isSearching) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),
            child: Row(
              children: [
                _buildSubFilterChip('Saling Terhubung (${_friends.length})', 0),
                const SizedBox(width: 8),
                _buildSubFilterChip('Mengikuti (${_following.length})', 1),
                const SizedBox(width: 8),
                _buildSubFilterChip('Pengikut (${_followers.length})', 2),
              ],
            ),
          ),
          const SizedBox(height: 6),
        ],
        Expanded(
          child: _isSearching
              ? _buildSearchResultsView()
              : _friendSubTabIndex == 0
                  ? _buildUserListView(_friends, emptyMsg: 'Belum ada teman saling terhubung.\nCari teman dan mulai saling dukung!')
                  : _friendSubTabIndex == 1
                      ? _buildUserListView(_following, emptyMsg: 'Anda belum mengikuti siapa pun.\nGunakan pencarian di atas untuk menemukan teman.')
                      : _buildUserListView(_followers, emptyMsg: 'Belum ada yang mengikuti Anda saat ini.'),
        ),
      ],
    );
  }

  Widget _buildSubFilterChip(String label, int index) {
    final isSelected = _friendSubTabIndex == index;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      selectedColor: JedaColors.primary,
      backgroundColor: JedaColors.surface,
      side: BorderSide(
        color: isSelected ? JedaColors.primaryDark : JedaColors.border,
      ),
      labelStyle: JedaTypography.caption.copyWith(
        color: isSelected ? Colors.white : JedaColors.textPrimary,
        fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
      ),
      onSelected: (sel) {
        if (sel) setState(() => _friendSubTabIndex = index);
      },
    );
  }

  Widget _buildSearchResultsView() {
    if (_searchResults.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.person_search_outlined, size: 48, color: JedaColors.textTertiary),
              SizedBox(height: 8),
              Text('Pengguna tidak ditemukan', style: JedaTypography.bodySecondary),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: _searchResults.length,
      itemBuilder: (context, index) {
        final user = _searchResults[index];
        final isFollowing = _followingUserIds.contains(user.id);
        final isLoadingAction = _loadingActionUserIds.contains(user.id);

        return Padding(
          padding: const EdgeInsets.only(bottom: 8.0),
          child: _buildUserCard(user, isFollowing, isLoadingAction),
        );
      },
    );
  }

  Widget _buildUserListView(List<UserModel> userList, {required String emptyMsg}) {
    if (userList.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.people_outline_rounded, size: 48, color: JedaColors.textTertiary),
              const SizedBox(height: 12),
              Text(
                emptyMsg,
                textAlign: TextAlign.center,
                style: JedaTypography.bodySecondary.copyWith(height: 1.45),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: userList.length,
      itemBuilder: (context, index) {
        final user = userList[index];
        final isFollowing = _followingUserIds.contains(user.id);
        final isLoadingAction = _loadingActionUserIds.contains(user.id);

        return Padding(
          padding: const EdgeInsets.only(bottom: 8.0),
          child: _buildUserCard(user, isFollowing, isLoadingAction),
        );
      },
    );
  }

  Widget _buildUserCard(UserModel user, bool isFollowing, bool isLoadingAction) {
    return JedaCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onTap: () => _showUserProfileModal(user.id),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: JedaColors.primarySoft,
            child: Text(
              user.name.isNotEmpty ? user.name.substring(0, 1).toUpperCase() : 'U',
              style: JedaTypography.labelBold.copyWith(
                color: JedaColors.primary,
                fontSize: 14,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.name,
                  style: JedaTypography.labelBold.copyWith(fontSize: 13.5),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  '@${user.username} • ${user.totalPoints} poin • ${user.currentStreakDays}h streak',
                  style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 84,
            height: 32,
            child: JedaButton(
              label: isFollowing ? 'Mengikuti' : 'Ikuti',
              variant: isFollowing ? JedaButtonVariant.secondary : JedaButtonVariant.primary,
              height: 32,
              isLoading: isLoadingAction,
              onPressed: () => _toggleFollow(user),
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // TAB 3: TANTANGAN (CHALLENGES)
  // =========================================================================
  Widget _buildChallengesTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: JedaButton(
            label: 'Buat Tantangan Bersama Teman',
            icon: Icons.add_rounded,
            variant: JedaButtonVariant.primary,
            height: 46,
            onPressed: () async {
              final res = await Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const CreateChallengeScreen()),
              );
              if (res == true) _loadAllData();
            },
          ),
        ),
        Expanded(
          child: Builder(
            builder: (context) {
              final now = DateTime.now();
              final pendingChallenges = _myChallenges.where((c) => c.status == 'pending' || c.myStatus == 'invited').toList();
              final activeChallenges = _myChallenges.where((c) {
                final isExpired = c.endTime != null && now.isAfter(c.endTime!);
                return c.status == 'active' && c.myStatus != 'invited' && !isExpired;
              }).toList();
              final completedChallenges = _myChallenges.where((c) {
                final isExpired = c.endTime != null && now.isAfter(c.endTime!);
                return c.status == 'completed' || isExpired || c.status == 'cancelled';
              }).toList();

              return ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  if (pendingChallenges.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: JedaColors.warningSoft,
                        borderRadius: JedaRadii.borderR12,
                        border: Border.all(color: JedaColors.warning.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.hourglass_top_rounded, color: JedaColors.warning, size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Menunggu persetujuan teman. Tantangan aktif otomatis saat semua menyetujui.',
                              style: JedaTypography.caption.copyWith(
                                color: JedaColors.warning,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Menunggu Konfirmasi',
                      style: JedaTypography.labelBold.copyWith(
                        fontSize: 14,
                        color: JedaColors.warning,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...pendingChallenges.map((item) => _buildChallengeCard(item, isMyChallenge: true)),
                    const SizedBox(height: 16),
                  ],
                  if (activeChallenges.isNotEmpty) ...[
                    Text(
                      'Tantangan Sedang Berjalan',
                      style: JedaTypography.labelBold.copyWith(
                        fontSize: 15,
                        color: JedaColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...activeChallenges.map((item) => _buildChallengeCard(item, isMyChallenge: true)),
                    const SizedBox(height: 16),
                  ],
                  if (completedChallenges.isNotEmpty) ...[
                    Text(
                      'Riwayat Tantangan',
                      style: JedaTypography.labelBold.copyWith(
                        fontSize: 15,
                        color: JedaColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...completedChallenges.map((item) => _buildChallengeCard(item, isMyChallenge: true)),
                    const SizedBox(height: 16),
                  ],
                  if (_myChallenges.isEmpty) ...[
                    const JedaCard(
                      padding: EdgeInsets.all(20),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(Icons.flag_outlined, size: 36, color: JedaColors.textTertiary),
                            SizedBox(height: 8),
                            Text(
                              'Belum ada tantangan aktif',
                              style: JedaTypography.bodySecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  Text(
                    'Tantangan Komunitas Publik',
                    style: JedaTypography.labelBold.copyWith(
                      fontSize: 15,
                      color: JedaColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_globalChallenges.isEmpty)
                    const JedaCard(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(Icons.public_outlined, size: 36, color: JedaColors.textTertiary),
                            SizedBox(height: 8),
                            Text(
                              'Belum ada tantangan komunitas aktif saat ini',
                              style: JedaTypography.bodySecondary,
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    ..._globalChallenges.map((item) => _buildChallengeCard(item, isMyChallenge: false)),
                  const SizedBox(height: 24),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildChallengeCard(ChallengeModel item, {required bool isMyChallenge}) {
    final isPending = item.status == 'pending';
    final isCancelled = item.status == 'cancelled';
    final isExpired = item.endTime != null && DateTime.now().isAfter(item.endTime!);
    final isCompleted = item.status == 'completed' || isExpired;

    JedaBadgeVariant badgeVariant;
    String badgeLabel;

    if (isCompleted) {
      badgeVariant = JedaBadgeVariant.neutral;
      badgeLabel = 'Selesai';
    } else if (isPending) {
      badgeVariant = JedaBadgeVariant.warning;
      badgeLabel = 'Menunggu';
    } else if (isCancelled) {
      badgeVariant = JedaBadgeVariant.error;
      badgeLabel = 'Batal';
    } else {
      badgeVariant = JedaBadgeVariant.success;
      badgeLabel = '${item.durationHours} Jam';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10.0),
      child: JedaCard(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => ChallengeDetailScreen(challengeId: item.id),
            ),
          ).then((_) => _loadAllData(silent: true));
        },
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    item.title,
                    style: JedaTypography.labelBold.copyWith(
                      fontSize: 14.5,
                      color: JedaColors.textPrimary,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                JedaBadge(
                  label: badgeLabel,
                  variant: badgeVariant,
                ),
              ],
            ),
            if (item.description != null && item.description!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                item.description!,
                style: JedaTypography.bodySecondary.copyWith(fontSize: 12.5),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Row(
                    children: [
                      const Icon(Icons.lock_outline_rounded, size: 14, color: JedaColors.primary),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          item.appName,
                          style: JedaTypography.caption.copyWith(
                            fontWeight: FontWeight.w600,
                            color: JedaColors.textPrimary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                Row(
                  children: [
                    const Icon(Icons.group_outlined, size: 14, color: JedaColors.textSecondary),
                    const SizedBox(width: 4),
                    Text(
                      '${item.participantCount} peserta',
                      style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary),
                    ),
                  ],
                ),
              ],
            ),
            if (item.myStatus == 'invited') ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: JedaButton(
                      label: 'Tolak',
                      variant: JedaButtonVariant.secondary,
                      height: 36,
                      onPressed: () async {
                        try {
                          await ref.read(apiServiceProvider).respondChallengeInvite(item.id, 'decline');
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Anda menolak tantangan.')));
                          await _loadAllData(silent: true);
                          await _syncChallengeToNative();
                        } catch (e) {
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal: $e'), backgroundColor: JedaColors.error));
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: JedaButton(
                      label: 'Terima',
                      variant: JedaButtonVariant.primary,
                      height: 36,
                      onPressed: () async {
                        try {
                          await ref.read(apiServiceProvider).respondChallengeInvite(item.id, 'accept');
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tantangan diterima! 🌱'), backgroundColor: JedaColors.primary));
                          await _loadAllData(silent: true);
                          await _syncChallengeToNative();
                        } catch (e) {
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal: $e'), backgroundColor: JedaColors.error));
                        }
                      },
                    ),
                  ),
                ],
              ),
            ] else if (!isMyChallenge && item.challengeType == 'global' && item.status == 'active' && !isCompleted) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 34,
                child: _myChallenges.any((c) => c.id == item.id && (c.myStatus == 'accepted' || c.myStatus == null))
                    ? Container(
                        decoration: const BoxDecoration(
                          color: JedaColors.surfaceSecondary,
                          borderRadius: JedaRadii.borderR8,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          'Sudah Diikuti',
                          style: JedaTypography.caption.copyWith(
                            color: JedaColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    : JedaButton(
                        label: 'Ikuti Tantangan Komunitas',
                        variant: JedaButtonVariant.primary,
                        height: 34,
                        onPressed: () async {
                          try {
                            await ref.read(apiServiceProvider).joinChallenge(item.id);
                            if (!mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Berhasil bergabung! Mengaktifkan pembatasan...'),
                                backgroundColor: JedaColors.primary,
                              ),
                            );
                            await _loadAllData(silent: true);
                            await _syncChallengeToNative();
                          } catch (e) {
                            if (!mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Gagal bergabung: $e'), backgroundColor: JedaColors.error),
                            );
                          }
                        },
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // TAB 4: LENCANA (BADGES)
  // =========================================================================
  Widget _buildBadgesTab() {
    final earnedCount = _badges.where((b) => b.isEarned).length;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Lencana Tercapai: $earnedCount dari ${_badges.length}',
                style: JedaTypography.labelBold.copyWith(
                  color: JedaColors.textPrimary,
                  fontSize: 13.5,
                ),
              ),
              InkWell(
                onTap: _checkBadgesTrigger,
                borderRadius: JedaRadii.borderR8,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Row(
                    children: [
                      const Icon(Icons.sync_rounded, size: 14, color: JedaColors.primary),
                      const SizedBox(width: 4),
                      Text(
                        'Periksa Lencana',
                        style: JedaTypography.caption.copyWith(
                          color: JedaColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _badges.isEmpty
              ? const Center(
                  child: Text('Katalog lencana belum tersedia', style: JedaTypography.bodySecondary),
                )
              : GridView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: 0.85,
                  ),
                  itemCount: _badges.length,
                  itemBuilder: (context, index) {
                    final badge = _badges[index];
                    return JedaCard(
                      padding: const EdgeInsets.all(12.0),
                      backgroundColor: badge.isEarned ? JedaColors.surface : JedaColors.surfaceSecondary,
                      borderColor: badge.isEarned ? JedaColors.primary : JedaColors.border,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            badge.iconUrl ?? '🌱',
                            style: TextStyle(
                              fontSize: 32,
                              color: badge.isEarned ? null : JedaColors.textTertiary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            badge.name,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: JedaTypography.labelBold.copyWith(
                              fontSize: 13,
                              color: badge.isEarned ? JedaColors.textPrimary : JedaColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            badge.description,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: JedaTypography.caption.copyWith(
                              fontSize: 10.5,
                              color: JedaColors.textTertiary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          JedaBadge(
                            label: badge.isEarned ? 'Tercapai' : '+${badge.pointsReward} Pts',
                            variant: badge.isEarned ? JedaBadgeVariant.success : JedaBadgeVariant.neutral,
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // =========================================================================
  // DETAIL PROFIL USER, MOTIVASI & DETAIL PENGUNCIAN APLIKASI
  // =========================================================================
  Future<Map<String, dynamic>?> _fetchUserProfileWithCache(String userId) async {
    final cached = _userProfileCache[userId];
    final cachedTime = _userProfileCacheTime[userId];

    // Return cached profile if valid (cached within 2 minutes)
    if (cached != null && cachedTime != null && DateTime.now().difference(cachedTime) < const Duration(minutes: 2)) {
      return cached;
    }

    final fresh = await ref.read(apiServiceProvider).getUserProfile(userId);
    if (fresh != null) {
      _userProfileCache[userId] = fresh;
      _userProfileCacheTime[userId] = DateTime.now();
    }
    return fresh ?? cached;
  }

  void _showUserProfileModal(String userId) {
    if (userId.isEmpty) return;

    showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black54,
      builder: (dialogContext) {
        final screenHeight = MediaQuery.of(dialogContext).size.height;
        return Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 36),
            constraints: BoxConstraints(maxHeight: screenHeight * 0.85),
            decoration: BoxDecoration(
              color: JedaColors.surface,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.15),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              color: Colors.transparent,
              child: FutureBuilder<Map<String, dynamic>?>(
                future: _fetchUserProfileWithCache(userId),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const SizedBox(
                      height: 200,
                      child: Center(child: CircularProgressIndicator(color: JedaColors.primary)),
                    );
                  }

                  if (snapshot.hasError || !snapshot.hasData || snapshot.data == null) {
                    return Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.error_outline_rounded, size: 48, color: JedaColors.error),
                          const SizedBox(height: 12),
                          const Text('Gagal memuat profil pengguna', style: JedaTypography.body),
                          const SizedBox(height: 16),
                          JedaButton(
                            label: 'Tutup',
                            onPressed: () => Navigator.pop(dialogContext),
                          ),
                        ],
                      ),
                    );
                  }

                  final profile = snapshot.data!;
                  final user = UserModel.fromJson(profile);
                  final isMutual = profile['is_mutual_friend'] == true;
                  final activeLocks = user.activeLocks;

                  return ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Detail Profil & Aktivitas',
                            style: JedaTypography.labelBold.copyWith(
                              fontSize: 13,
                              color: JedaColors.textTertiary,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 20, color: JedaColors.textSecondary),
                            onPressed: () => Navigator.pop(dialogContext),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                          ),
                        ],
                      ),
                      const Divider(height: 12, color: JedaColors.border),
                      const SizedBox(height: 8),
                      // Header Profile
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 28,
                            backgroundColor: JedaColors.primarySoft,
                            child: Text(
                              user.name.isNotEmpty ? user.name.substring(0, 1).toUpperCase() : 'U',
                              style: JedaTypography.heading2.copyWith(color: JedaColors.primary),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        user.name,
                                        style: JedaTypography.heading3.copyWith(fontWeight: FontWeight.bold),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.close_rounded, size: 20, color: JedaColors.textTertiary),
                                      onPressed: () => Navigator.pop(dialogContext),
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '@${user.username}',
                                  style: JedaTypography.caption.copyWith(color: JedaColors.textTertiary),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    if (isMutual)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: JedaColors.primarySoft,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.handshake_rounded, size: 12, color: JedaColors.primary),
                                            SizedBox(width: 4),
                                            Text(
                                              'Teman Saling Follow',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w600,
                                                color: JedaColors.primaryDark,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    if (!isMutual && user.isFollower)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: JedaColors.surfaceSecondary,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: const Text(
                                          'Mengikuti Anda',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w500,
                                            color: JedaColors.textSecondary,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      // Stats Row
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: const BoxDecoration(
                          color: JedaColors.surfaceSecondary,
                          borderRadius: JedaRadii.borderR12,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _buildProfileStatCol('Poin', '${user.totalPoints}', Icons.stars_rounded, JedaColors.primary),
                            _buildProfileStatCol('Streak', '${user.currentStreakDays}h', Icons.local_fire_department_rounded, JedaColors.warning),
                            _buildProfileStatCol('Terkunci', '${activeLocks.length}', Icons.lock_outline_rounded, JedaColors.information),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Section: Aplikasi yang Sedang Dikunci (Leaderboard transparency)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Aplikasi Sedang Dikunci (${activeLocks.length})',
                            style: JedaTypography.labelBold.copyWith(fontSize: 15),
                          ),
                          Text(
                            'Realtime',
                            style: JedaTypography.caption.copyWith(color: JedaColors.primary, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (activeLocks.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: const BoxDecoration(
                            color: JedaColors.surfaceSecondary,
                            borderRadius: JedaRadii.borderR12,
                          ),
                          child: Center(
                            child: Text(
                              (profile['active_locks_count'] as int? ?? 0) > 0
                                  ? 'Detail aplikasi terkunci dijaga privasinya (${profile['active_locks_count']} kunci aktif).'
                                  : 'Pengguna ini belum memiliki aplikasi yang sedang dikunci saat ini.',
                              textAlign: TextAlign.center,
                              style: JedaTypography.bodySecondary,
                            ),
                          ),
                        )
                      else
                        ...activeLocks.map((lock) => _buildLockedAppDetailCard(lock, isMutual: isMutual)),

                      // Section: Motivasi & Detail Aktivitas Teman (Khusus yang sudah berteman)
                      if (isMutual) ...[
                        const SizedBox(height: 20),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                JedaColors.primary.withValues(alpha: 0.08),
                                JedaColors.primarySoft,
                              ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: JedaRadii.borderR16,
                            border: Border.all(color: JedaColors.primary.withValues(alpha: 0.3)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  Icon(Icons.psychology_rounded, color: JedaColors.primary, size: 20),
                                  SizedBox(width: 8),
                                  Text(
                                    'Aktivitas & Komitmen Teman',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14.5,
                                      color: JedaColors.primaryDark,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                user.bio?.isNotEmpty == true
                                    ? '"${user.bio}"'
                                    : '"Fokus mengurangi screen time dan membangun kebiasaan produktif bersama teman di Jeda."',
                                style: JedaTypography.body.copyWith(
                                  fontStyle: FontStyle.italic,
                                  color: JedaColors.textPrimary,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 12),
                              const Divider(height: 1, color: JedaColors.border),
                              const SizedBox(height: 12),
                              Text(
                                '💡 Tips: Sebagai teman saling follow, Anda dapat saling mengingatkan dan memantau apakah teman Anda berhasil bertahan tanpa membuka paksa aplikasi terkunci!',
                                style: JedaTypography.caption.copyWith(
                                  color: JedaColors.textSecondary,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildProfileStatCol(String label, String value, IconData icon, Color color) {
    return Column(
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(height: 4),
        Text(
          value,
          style: JedaTypography.labelBold.copyWith(fontSize: 15),
        ),
        Text(
          label,
          style: JedaTypography.caption.copyWith(color: JedaColors.textTertiary, fontSize: 11),
        ),
      ],
    );
  }

  Widget _buildLockedAppDetailCard(LockedAppModel lock, {required bool isMutual}) {
    final isScheduled = lock.lockType == 'scheduled';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: JedaColors.surface,
        borderRadius: JedaRadii.borderR12,
        border: Border.all(color: JedaColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppIconWidget(
                packageName: lock.packageName,
                size: 38,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      lock.appName,
                      style: JedaTypography.labelBold.copyWith(fontSize: 14),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: isScheduled ? JedaColors.informationSoft : JedaColors.warningSoft,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            isScheduled ? 'Jadwal Teratur' : 'Kunci (${lock.durationHours} Jam)',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: isScheduled ? JedaColors.information : JedaColors.warning,
                            ),
                          ),
                        ),
                        Text(
                          lock.packageName,
                          style: JedaTypography.caption.copyWith(color: JedaColors.textTertiary, fontSize: 10.5),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          // Tampilkan motivasi/fokus goal jika ada (sangat berguna bagi teman saling terhubung)
          if (lock.focusGoal != null && lock.focusGoal!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: JedaColors.surfaceSecondary,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(Icons.flag_rounded, size: 14, color: JedaColors.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Tujuan: ${lock.focusGoal}',
                      style: JedaTypography.caption.copyWith(
                        fontWeight: FontWeight.w600,
                        color: JedaColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (lock.description != null && lock.description!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4.0),
              child: Text(
                'Catatan: "${lock.description}"',
                style: JedaTypography.caption.copyWith(
                  fontStyle: FontStyle.italic,
                  color: JedaColors.textSecondary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // =========================================================================
  // WHATSAPP STYLE IN-APP NOTIFICATION BANNER & MODAL
  // =========================================================================
  void _showWhatsAppStyleNotification(NotificationItemModel item) {
    if (!mounted) return;

    final isGlobal = item.type == 'challenge_global';

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        backgroundColor: const Color(0xFF075E54), // WhatsApp Dark Green
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        duration: const Duration(seconds: 6),
        content: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: const BoxDecoration(
                color: Color(0xFF25D366), // WhatsApp Light Green
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.chat_bubble_rounded, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.body,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        action: isGlobal
            ? SnackBarAction(
                label: 'Lihat Lainnya',
                textColor: const Color(0xFF25D366),
                onPressed: () {
                  // Switch to Challenges tab
                  _tabController.animateTo(2);
                },
              )
            : SnackBarAction(
                label: 'Buka',
                textColor: Colors.white,
                onPressed: () {
                  if (item.type == 'follow' || item.type == 'follow_back') {
                    final uid = item.data['userId']?.toString();
                    if (uid != null) _showUserProfileModal(uid);
                  } else {
                    _tabController.animateTo(2);
                  }
                },
              ),
      ),
    );
  }

  void _showNotificationsSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.7,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          builder: (context, scrollController) {
            return Container(
              decoration: const BoxDecoration(
                color: JedaColors.surface,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Pemberitahuan',
                          style: JedaTypography.heading3.copyWith(fontWeight: FontWeight.bold),
                        ),
                        if (_notifications.isNotEmpty)
                          TextButton(
                            onPressed: () async {
                              await ref.read(apiServiceProvider).markNotificationsRead();
                              setState(() {
                                _unreadNotificationsCount = 0;
                              });
                              if (context.mounted) Navigator.pop(context);
                            },
                            child: const Text('Tandai Dibaca', style: TextStyle(color: JedaColors.primary, fontSize: 13)),
                          ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: JedaColors.border),
                  Expanded(
                    child: _notifications.isEmpty
                        ? const Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.notifications_off_outlined, size: 48, color: JedaColors.textTertiary),
                                SizedBox(height: 12),
                                Text('Belum ada notifikasi baru', style: JedaTypography.bodySecondary),
                              ],
                            ),
                          )
                        : ListView.separated(
                            controller: scrollController,
                            padding: const EdgeInsets.all(16),
                            itemCount: _notifications.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final item = _notifications[index];
                              final isGlobal = item.type == 'challenge_global';

                              return JedaCard(
                                padding: const EdgeInsets.all(12),
                                backgroundColor: item.isRead ? JedaColors.surface : JedaColors.primarySoft.withValues(alpha: 0.3),
                                borderColor: item.isRead ? JedaColors.border : JedaColors.primary.withValues(alpha: 0.4),
                                onTap: () {
                                  Navigator.pop(context);
                                  if (item.type == 'follow' || item.type == 'follow_back') {
                                    final uid = item.data['userId']?.toString();
                                    if (uid != null) _showUserProfileModal(uid);
                                  } else {
                                    _tabController.animateTo(2);
                                  }
                                },
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          item.type == 'follow'
                                              ? Icons.person_add_rounded
                                              : item.type == 'follow_back'
                                                  ? Icons.handshake_rounded
                                                  : item.type == 'challenge_invite'
                                                      ? Icons.flag_rounded
                                                      : item.type == 'challenge_accepted'
                                                          ? Icons.local_fire_department_rounded
                                                          : Icons.public_rounded,
                                          size: 18,
                                          color: JedaColors.primary,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            item.title,
                                            style: JedaTypography.labelBold.copyWith(fontSize: 13.5),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      item.body,
                                      style: JedaTypography.bodySecondary.copyWith(fontSize: 12.5),
                                    ),
                                    if (isGlobal) ...[
                                      const SizedBox(height: 8),
                                      InkWell(
                                        onTap: () {
                                          Navigator.pop(context);
                                          _tabController.animateTo(2);
                                        },
                                        child: Text(
                                          'Lihat tantangan publik lainnya →',
                                          style: JedaTypography.caption.copyWith(
                                            color: JedaColors.primary,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
