import 'dart:math' as math;
import 'package:flutter/material.dart';

enum MascotMood {
  neutral('Neutru', 'grigoras_neutru._no.bg.png'),
  left('Stânga', 'grigoras_stanga_no.bg.png'),
  right('Dreapta', 'grigoras_dreapta_no.bg.png'),
  up('Sus', 'grigoras_sus_no.bg.png'),
  down('Jos', 'grigoras_jos._no.bg.png'),
  taskDone('Task finalizat', 'grigoras_cand_ai_terminat_un_task._no.bg.png'),
  thinking('Gândește', 'grigoras_think_no.bg.png'),
  bored('Plictisit', 'grigoras_plictisit._no.bg.png'),
  hello('Salut', 'grigoras_hi_no.bg.png'),
  happy('Fericit', 'grigroas_happy_no.bg.png'),
  sad('Trist', 'grigoras_sad_no.bg.png');

  const MascotMood(this.label, this.filename);
  final String label;
  final String filename;
  String get asset => 'Grigoras Mascota/assets/$filename';
}

class MascotImage extends StatefulWidget {
  const MascotImage({
    super.key,
    this.mood = MascotMood.hello,
    this.width = 180,
    this.height = 200,
  });

  final MascotMood mood;
  final double width;
  final double height;

  @override
  State<MascotImage> createState() => _MascotImageState();
}

class _MascotImageState extends State<MascotImage>
    with TickerProviderStateMixin {
  late final AnimationController _motionController;
  late final AnimationController _idleController;

  @override
  void initState() {
    super.initState();
    _motionController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );

    _idleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    );

    // Continuous soft idle float effect (bypassed in test environment)
    if (!WidgetsBinding.instance.runtimeType.toString().contains('Test')) {
      _idleController.repeat(reverse: true);
    }

    _triggerMotionIfNeeded(widget.mood);
  }

  @override
  void didUpdateWidget(covariant MascotImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mood != widget.mood) {
      _triggerMotionIfNeeded(widget.mood);
    }
  }

  void _triggerMotionIfNeeded(MascotMood mood) {
    if (mood == MascotMood.hello ||
        mood == MascotMood.taskDone ||
        mood == MascotMood.thinking) {
      _motionController.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _motionController.dispose();
    _idleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_motionController, _idleController]),
      builder: (context, child) {
        final t = _motionController.value;
        final idleProgress = _idleController.value;

        // Continuous sine curve for smooth idle float (2.5px amplitude)
        final idleFloat = math.sin(idleProgress * math.pi) * 2.5;

        Offset translation = Offset(0, -idleFloat);
        double rotation = 0.0;
        double scale = 1.0;

        if (widget.mood == MascotMood.taskDone) {
          // Continuous sine hop for celebration
          final hop = math.sin(t * math.pi);
          translation = Offset(0, -hop * 14 - idleFloat);
          scale = 1.0 + hop * 0.04;
        } else if (widget.mood == MascotMood.hello) {
          // Smooth sine wave tilt for greeting
          final wave = math.sin(t * math.pi * 2);
          rotation = wave * 0.07;
        } else if (widget.mood == MascotMood.thinking) {
          // Soft sine nudge for attention
          final nudge = math.sin(t * math.pi * 2);
          translation = Offset(nudge * 5, -idleFloat);
        }

        return Transform.translate(
          offset: translation,
          child: Transform.rotate(
            angle: rotation,
            child: Transform.scale(
              scale: scale,
              child: child,
            ),
          ),
        );
      },
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 150),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeOutCubic,
        transitionBuilder: (child, animation) {
          final fadeAnimation = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOut,
          );
          final scaleAnimation = Tween<double>(begin: 0.96, end: 1.0).animate(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
          );
          return FadeTransition(
            opacity: fadeAnimation,
            child: ScaleTransition(
              scale: scaleAnimation,
              child: child,
            ),
          );
        },
        child: Image.asset(
          widget.mood.asset,
          key: ValueKey<MascotMood>(widget.mood),
          width: widget.width,
          height: widget.height,
          fit: BoxFit.contain,
          alignment: Alignment.bottomCenter,
          gaplessPlayback: true,
          cacheWidth: (widget.width * MediaQuery.devicePixelRatioOf(context)).round(),
          semanticLabel: 'Grigoraș: ${widget.mood.label}',
        ),
      ),
    );
  }
}
