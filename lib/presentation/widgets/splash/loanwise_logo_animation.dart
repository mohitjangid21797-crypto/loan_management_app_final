import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class LoanWiseLogoAnimation extends StatefulWidget {
  const LoanWiseLogoAnimation({
    super.key,
    this.size = 188,
    this.onSequenceComplete,
  });

  final double size;
  final VoidCallback? onSequenceComplete;

  @override
  State<LoanWiseLogoAnimation> createState() => _LoanWiseLogoAnimationState();
}

class _LoanWiseLogoAnimationState extends State<LoanWiseLogoAnimation>
    with TickerProviderStateMixin {
  late final AnimationController _entryController;
  late final AnimationController _idleController;
  bool _completedNotified = false;
  bool _initializedFromDeps = false;

  @override
  void initState() {
    super.initState();
    _entryController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    _idleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4000),
    );

    _entryController.addStatusListener((status) {
      if (status == AnimationStatus.completed && !_completedNotified) {
        _completedNotified = true;
        if (!MediaQuery.disableAnimationsOf(context)) {
          _idleController.repeat(reverse: true);
        }
        widget.onSequenceComplete?.call();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _entryController.value = 1.0;
      _idleController.stop();
      if (!_completedNotified) {
        _completedNotified = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onSequenceComplete?.call();
        });
      }
      _initializedFromDeps = true;
      return;
    }

    if (!_initializedFromDeps) {
      _initializedFromDeps = true;
      _entryController.forward();
    }
  }

  @override
  void dispose() {
    _entryController.dispose();
    _idleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;

    return Semantics(
      label: 'LoanWise',
      image: true,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: Listenable.merge([_entryController, _idleController]),
          builder: (context, child) {
            final entryT = Curves.easeOutBack
                .transform(_entryController.value.clamp(0.0, 1.0));
            final fadeT = Curves.easeOutCubic
                .transform((_entryController.value / 0.45).clamp(0.0, 1.0));
            final idleAngle = _idleController.isAnimating
                ? math.sin(_idleController.value * math.pi * 2) * 0.035
                : 0.0;

            final rotY = -0.65 * (1.0 - entryT) + idleAngle;
            final rotX = 0.35 * (1.0 - entryT);
            final scale = (0.72 + 0.28 * entryT).clamp(0.5, 1.08);

            final matrix = Matrix4.identity()
              ..setEntry(3, 2, 0.0018)
              ..rotateY(rotY)
              ..rotateX(rotX);

            return Opacity(
              opacity: fadeT,
              child: Transform(
                alignment: Alignment.center,
                transform: matrix,
                child: Transform.scale(
                  scale: scale,
                  child: child,
                ),
              ),
            );
          },
          child: Container(
            width: s,
            height: s,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(s * 0.22),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0B1650).withValues(alpha: 0.26),
                  blurRadius: 28,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(s * 0.22),
              child: Image.asset(
                'assets/images/app_logo.png',
                width: s,
                height: s,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) {
                  return Container(
                    width: s,
                    height: s,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF1E3A8A), Color(0xFF0B1650)],
                      ),
                      borderRadius: BorderRadius.circular(s * 0.22),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.account_balance_wallet_rounded,
                      color: Colors.white,
                      size: 56,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
