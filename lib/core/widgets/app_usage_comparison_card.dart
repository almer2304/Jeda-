import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/native_bridge_service.dart';
import '../theme/jeda_colors.dart';
import '../theme/jeda_radii.dart';
import '../theme/jeda_typography.dart';
import 'jeda_badge.dart';
import 'jeda_card.dart';

class AppUsageComparisonCard extends ConsumerStatefulWidget {
  final String packageName;
  final String appName;
  final DateTime? lockStartTime;

  const AppUsageComparisonCard({
    super.key,
    required this.packageName,
    required this.appName,
    this.lockStartTime,
  });

  @override
  ConsumerState<AppUsageComparisonCard> createState() => _AppUsageComparisonCardState();
}

class _AppUsageComparisonCardState extends ConsumerState<AppUsageComparisonCard> {
  bool _isLoading = true;
  Map<String, dynamic>? _stats;

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  Future<void> _loadStats() async {
    final nativeBridge = ref.read(nativeBridgeServiceProvider);
    final startTimeMs = widget.lockStartTime?.millisecondsSinceEpoch ??
        (DateTime.now().millisecondsSinceEpoch - 86400000);

    final res = await nativeBridge.getAppUsageComparison(
      widget.packageName,
      startTimeMs,
    );

    if (mounted) {
      setState(() {
        _stats = res;
        _isLoading = false;
      });
    }
  }

  String _formatMs(num? ms) {
    if (ms == null || ms <= 0) return '0 mnt';
    final totalMinutes = (ms / 60000).round();
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;

    if (hours > 0 && minutes > 0) {
      return '$hours jam $minutes mnt';
    } else if (hours > 0) {
      return '$hours jam';
    } else {
      return '$minutes mnt';
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Container(
        height: 120,
        alignment: Alignment.center,
        child: const SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2, color: JedaColors.primary),
        ),
      );
    }

    final stats = _stats;
    final avgBeforeMs = (stats?['avgBeforeMs'] as num?) ?? 0;
    final avgAfterMs = (stats?['avgAfterMs'] as num?) ?? 0;
    final savedMsPerDay = (stats?['savedMsPerDay'] as num?) ?? 0;
    final percentageReduction = (stats?['percentageReduction'] as num?)?.toInt() ?? 0;
    final beforeDayCount = (stats?['beforeDayCount'] as num?)?.toInt() ?? 7;

    final maxVal = [avgBeforeMs, avgAfterMs, 1].reduce((a, b) => a > b ? a : b).toDouble();
    final beforeRatio = (avgBeforeMs / maxVal).clamp(0.06, 1.0);
    final afterRatio = (avgAfterMs / maxVal).clamp(0.06, 1.0);

    return JedaCard(
      backgroundColor: JedaColors.surface,
      borderColor: JedaColors.border,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: const BoxDecoration(
                  color: JedaColors.primarySoft,
                  borderRadius: JedaRadii.borderR8,
                ),
                child: const Icon(
                  Icons.analytics_outlined,
                  size: 18,
                  color: JedaColors.primaryDark,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Statistik Screen Time',
                      style: JedaTypography.labelBold.copyWith(fontSize: 14),
                    ),
                    Text(
                      'Perbandingan sebelum & sesudah memakai Jeda',
                      style: JedaTypography.caption.copyWith(
                        color: JedaColors.textTertiary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              if (percentageReduction > 0)
                JedaBadge(
                  label: '-$percentageReduction%',
                  variant: JedaBadgeVariant.success,
                  icon: Icons.trending_down_rounded,
                )
              else if (percentageReduction < 0)
                JedaBadge(
                  label: '+${percentageReduction.abs()}%',
                  variant: JedaBadgeVariant.warning,
                  icon: Icons.trending_up_rounded,
                )
              else
                const JedaBadge(
                  label: 'Stabil',
                  variant: JedaBadgeVariant.neutral,
                ),
            ],
          ),
          const SizedBox(height: 16),

          // Bar 1: Sebelum Jeda
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: Color(0xFFEF5350),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Sebelum Pakai Jeda',
                        style: JedaTypography.caption.copyWith(
                          fontWeight: FontWeight.w600,
                          color: JedaColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '${_formatMs(avgBeforeMs)} / hari',
                    style: JedaTypography.caption.copyWith(
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFFD32F2F),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: JedaRadii.borderFull,
                child: Container(
                  height: 10,
                  width: double.infinity,
                  color: JedaColors.surfaceSecondary,
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: beforeRatio,
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Color(0xFFEF5350), Color(0xFFE57373)],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'Rata-rata $beforeDayCount hari sebelum penguncian aktif',
                style: JedaTypography.caption.copyWith(
                  color: JedaColors.textTertiary,
                  fontSize: 10,
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // Bar 2: Sesudah Jeda
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: JedaColors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Sesudah Pakai Jeda',
                        style: JedaTypography.caption.copyWith(
                          fontWeight: FontWeight.w600,
                          color: JedaColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '${_formatMs(avgAfterMs)} / hari',
                    style: JedaTypography.caption.copyWith(
                      fontWeight: FontWeight.w700,
                      color: JedaColors.primaryDark,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: JedaRadii.borderFull,
                child: Container(
                  height: 10,
                  width: double.infinity,
                  color: JedaColors.surfaceSecondary,
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: afterRatio,
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [JedaColors.primary, JedaColors.primaryDark],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'Rata-rata harian dengan proteksi penguncian Jeda',
                style: JedaTypography.caption.copyWith(
                  color: JedaColors.textTertiary,
                  fontSize: 10,
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // Impact Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: savedMsPerDay > 0
                  ? JedaColors.primarySoft.withValues(alpha: 0.6)
                  : JedaColors.surfaceSecondary,
              borderRadius: JedaRadii.borderR12,
              border: Border.all(
                color: savedMsPerDay > 0
                    ? JedaColors.primary.withValues(alpha: 0.25)
                    : JedaColors.border,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  savedMsPerDay > 0
                      ? Icons.savings_outlined
                      : Icons.info_outline_rounded,
                  size: 16,
                  color: savedMsPerDay > 0 ? JedaColors.primaryDark : JedaColors.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    savedMsPerDay > 0
                        ? 'Hemat ~${_formatMs(savedMsPerDay)} setiap hari! Waktu ini berhasil kamu selamatkan dari distraksi digital.'
                        : 'Jeda sedang mengumpulkan data pemakaian. Terus jaga komitmen fokusmu agar screen time berkurang!',
                    style: JedaTypography.caption.copyWith(
                      fontSize: 11.5,
                      color: savedMsPerDay > 0 ? JedaColors.primaryDark : JedaColors.textSecondary,
                      height: 1.35,
                      fontWeight: savedMsPerDay > 0 ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
