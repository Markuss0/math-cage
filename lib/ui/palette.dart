import 'package:material_ui/material_ui.dart';

const backgroundColor = Color(0xff17171a);
const panelColor = Color(0xff24242a);
const primaryTextColor = Color(0xffe0e0e0);
const secondaryTextColor = Color(0xffaaaaaa);
const wrongColor = Color(0xffff6b6b);

class SizePalette {
  const SizePalette(this.accent, this.light, this.selected);

  final Color accent;
  final Color light;
  final Color selected;
}

const sizePalettes = <int, SizePalette>{
  3: SizePalette(Color(0xff4fd1c5), Color(0xff88fff4), Color(0xff183d3d)),
  4: SizePalette(Color(0xfff4b860), Color(0xffffd98c), Color(0xff4a3418)),
  5: SizePalette(Color(0xff7dd36f), Color(0xffa8f59c), Color(0xff23431f)),
  6: SizePalette(Color(0xff9b87f5), Color(0xffb3a4f7), Color(0xff3a3a4e)),
  7: SizePalette(Color(0xff5aa7ff), Color(0xff91c6ff), Color(0xff1c3554)),
  8: SizePalette(Color(0xffff8f70), Color(0xffffb09a), Color(0xff4b2a22)),
  9: SizePalette(Color(0xfff06aa6), Color(0xffff9bc6), Color(0xff4a2036)),
};

SizePalette paletteFor(int size) => sizePalettes[size] ?? sizePalettes[6]!;

String sizeDescription(int size) => switch (size) {
  3 => 'Quick',
  4 => 'Casual',
  5 => 'Classic',
  6 => 'Tricky',
  7 => 'Advanced',
  8 => 'Expert',
  _ => 'Master',
};

String formatDuration(num? seconds) {
  if (seconds == null || !seconds.isFinite) return '-';
  final value = seconds.floor().clamp(0, 999999999);
  final hours = value ~/ 3600;
  final minutes = (value % 3600) ~/ 60;
  final remainder = (value % 60).toString().padLeft(2, '0');
  return hours > 0
      ? '$hours:${minutes.toString().padLeft(2, '0')}:$remainder'
      : '$minutes:$remainder';
}
