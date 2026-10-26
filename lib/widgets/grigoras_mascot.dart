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

class MascotImage extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return Image.asset(
      mood.asset,
      width: width,
      height: height,
      fit: BoxFit.contain,
      alignment: Alignment.bottomCenter,
      gaplessPlayback: true,
      cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round(),
      semanticLabel: 'Grigoraș: ${mood.label}',
    );
  }
}
