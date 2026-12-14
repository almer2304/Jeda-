import 'package:flutter/material.dart';
import '../theme/jeda_colors.dart';
import '../theme/jeda_radii.dart';
import '../theme/jeda_typography.dart';

/// Lightweight, pure-Flutter contextual spotlight coach-mark (no external dependencies).
/// Uses a real modal dialog route ([showGeneralDialog]) so Android Back button and
/// outside taps ALWAYS dismiss it cleanly and it can never freeze or orphan on top of
/// other tabs/routes.
class SpotlightCoachMark {
  SpotlightCoachMark._();

  static bool _isShowing = false;
  static BuildContext? _dialogContext;

  static void dismiss() {
    if (!_isShowing) return;
    final ctx = _dialogContext;
    _isShowing = false;
    _dialogContext = null;
    if (ctx != null && ctx.mounted) {
      Navigator.of(ctx, rootNavigator: true).maybePop();
    }
  }

  static void show({
    required BuildContext context,
    required GlobalKey targetKey,
    required String title,
    required String subtitle,
    required VoidCallback onTargetTap,
    VoidCallback? onDismissed,
  }) {
    if (_isShowing) return;
    if (!context.mounted) return;

    // Never show on top of another pushed route (e.g. Settings, TrustedPerson, AddLock)
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;

    final renderBox = targetKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize || !renderBox.attached) return;

    final offset = renderBox.localToGlobal(Offset.zero);
    final size = renderBox.size;
    if (size.width <= 0 || size.height <= 0) return;
    final targetRect = Rect.fromLTWH(offset.dx, offset.dy, size.width, size.height);

    _isShowing = true;
    bool invokeTargetOnClose = false;

    showGeneralDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: 'Tutup panduan',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (dialogCtx, _, __) {
        _dialogContext = dialogCtx;
        return _SpotlightOverlayWidget(
          targetRect: targetRect,
          title: title,
          subtitle: subtitle,
          onTargetTap: () {
            invokeTargetOnClose = true;
            if (dialogCtx.mounted) {
              Navigator.of(dialogCtx, rootNavigator: true).pop();
            }
          },
          onDismiss: () {
            if (dialogCtx.mounted) {
              Navigator.of(dialogCtx, rootNavigator: true).pop();
            }
          },
        );
      },
      transitionBuilder: (_, anim, __, child) {
        return FadeTransition(opacity: anim, child: child);
      },
    ).whenComplete(() {
      _isShowing = false;
      _dialogContext = null;
      onDismissed?.call();
      if (invokeTargetOnClose) {
        onTargetTap();
      }
    });
  }
}

class _SpotlightOverlayWidget extends StatefulWidget {
  final Rect targetRect;
  final String title;
  final String subtitle;
  final VoidCallback onTargetTap;
  final VoidCallback onDismiss;

  const _SpotlightOverlayWidget({
    required this.targetRect,
    required this.title,
    required this.subtitle,
    required this.onTargetTap,
    required this.onDismiss,
  });

  @override
  State<_SpotlightOverlayWidget> createState() => _SpotlightOverlayWidgetState();
}

class _SpotlightOverlayWidgetState extends State<_SpotlightOverlayWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bounceCtrl;
  late final Animation<double> _bounceOffset;

  @override
  void initState() {
    super.initState();
    _bounceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..repeat(reverse: true);
    _bounceOffset = Tween<double>(begin: 0, end: 8).animate(
      CurvedAnimation(parent: _bounceCtrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _bounceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    final screenWidth = screenSize.width;
    final highlightRect = widget.targetRect.inflate(6);
    final centerX = highlightRect.center.dx;
    final cardWidth = (screenWidth - 40).clamp(220.0, 300.0);
    final cardLeft = (centerX - cardWidth / 2).clamp(20.0, screenWidth - cardWidth - 20.0);

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          // Dimmed backdrop with hole around the target icon — tapping anywhere dismisses
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onDismiss,
              child: CustomPaint(
                painter: _SpotlightHolePainter(highlightRect),
              ),
            ),
          ),

          // Highlight ring + generous interactive hit area right on top of the target icon
          Positioned.fromRect(
            rect: highlightRect.inflate(12),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTargetTap,
              child: Center(
                child: Container(
                  width: highlightRect.width,
                  height: highlightRect.height,
                  decoration: BoxDecoration(
                    color: const Color(0x01FFFFFF),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2.5),
                    boxShadow: [
                      BoxShadow(
                        color: JedaColors.primary.withValues(alpha: 0.45),
                        blurRadius: 14,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Animated upward arrow pointing directly to the highlighted icon
          Positioned(
            left: (centerX - 18).clamp(8.0, screenWidth - 44.0),
            top: highlightRect.bottom + 4,
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _bounceOffset,
                builder: (context, child) {
                  return Transform.translate(
                    offset: Offset(0, _bounceOffset.value),
                    child: child,
                  );
                },
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: JedaColors.primary,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.25),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.arrow_upward_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
              ),
            ),
          ),

          // Concise tooltip card below the arrow
          Positioned(
            left: cardLeft,
            top: highlightRect.bottom + 52,
            width: cardWidth,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: JedaColors.surface,
                borderRadius: JedaRadii.borderR16,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.22),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.title, style: JedaTypography.labelBold),
                  const SizedBox(height: 4),
                  Text(
                    widget.subtitle,
                    style: JedaTypography.caption.copyWith(color: JedaColors.textSecondary),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: widget.onDismiss,
                        child: const Text('Nanti'),
                      ),
                      const SizedBox(width: 6),
                      ElevatedButton(
                        onPressed: widget.onTargetTap,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: JedaColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        ),
                        child: const Text('Lihat'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SpotlightHolePainter extends CustomPainter {
  final Rect holeRect;

  _SpotlightHolePainter(this.holeRect);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.black.withValues(alpha: 0.62);
    final outer = Path()..addRect(Offset.zero & size);
    final hole = Path()..addOval(holeRect);
    final combined = Path.combine(PathOperation.difference, outer, hole);
    canvas.drawPath(combined, paint);
  }

  @override
  bool shouldRepaint(covariant _SpotlightHolePainter oldDelegate) =>
      oldDelegate.holeRect != holeRect;
}
