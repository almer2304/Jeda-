import 'dart:async';
import 'package:flutter/material.dart';
import '../theme/jeda_colors.dart';
import '../theme/jeda_radii.dart';
import '../theme/jeda_typography.dart';

/// Top-floating in-app notification banner that ALWAYS auto-dismisses via an explicit [Timer]
/// (immune to Flutter's Material SnackBar accessibleNavigation hang when Accessibility Service is ON).
class InAppNotificationBanner {
  InAppNotificationBanner._();

  static OverlayEntry? _activeEntry;
  static Timer? _dismissTimer;

  static void dismiss() {
    _dismissTimer?.cancel();
    _dismissTimer = null;
    try {
      _activeEntry?.remove();
    } catch (_) {}
    _activeEntry = null;
  }

  static void show({
    required BuildContext context,
    required String title,
    required String body,
    String actionLabel = 'Lihat',
    VoidCallback? onTap,
    Duration duration = const Duration(seconds: 4),
  }) {
    dismiss();
    if (!context.mounted) return;

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final entry = OverlayEntry(
      builder: (overlayCtx) {
        final topInset = MediaQuery.of(overlayCtx).padding.top;
        return Positioned(
          top: topInset + 10,
          left: 14,
          right: 14,
          child: Material(
            color: Colors.transparent,
            child: Dismissible(
              key: ValueKey('jeda_banner_${DateTime.now().microsecondsSinceEpoch}'),
              direction: DismissDirection.up,
              onDismissed: (_) => dismiss(),
              child: GestureDetector(
                onTap: () {
                  dismiss();
                  onTap?.call();
                },
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                  decoration: BoxDecoration(
                    color: JedaColors.primaryDark,
                    borderRadius: JedaRadii.borderR16,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.22),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.notifications_active_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: JedaTypography.caption.copyWith(
                                color: Colors.white.withValues(alpha: 0.82),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              body,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: JedaTypography.body.copyWith(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (onTap != null) ...[
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: () {
                            dismiss();
                            onTap();
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                            backgroundColor: Colors.white.withValues(alpha: 0.18),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: Text(
                            actionLabel,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                      const IconButton(
                        onPressed: dismiss,
                        icon: Icon(Icons.close_rounded, color: Colors.white70, size: 18),
                        padding: EdgeInsets.all(4),
                        constraints: BoxConstraints(minWidth: 28, minHeight: 28),
                        tooltip: 'Tutup',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    _activeEntry = entry;
    overlay.insert(entry);
    _dismissTimer = Timer(duration, dismiss);
  }
}
