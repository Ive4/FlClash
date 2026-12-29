import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

const tailscaleAccentCount = 6;

GlyphTone tailscaleAccentTone(int colorIndex) {
  return switch (colorIndex % tailscaleAccentCount) {
    0 || 4 => GlyphTone.connection,
    1 || 3 => GlyphTone.data,
    2 => GlyphTone.settings,
    _ => GlyphTone.system,
  };
}

Color tailscaleAccentColor(BuildContext context, int colorIndex) {
  final scheme = context.colorScheme;
  return switch (colorIndex % tailscaleAccentCount) {
    0 => scheme.glyphFills.of(GlyphTone.connection).$1,
    1 => scheme.glyphFills.of(GlyphTone.data).$1,
    2 => scheme.glyphFills.of(GlyphTone.settings).$1,
    3 => scheme.successFill,
    4 => scheme.warningFill,
    _ => scheme.glyphFills.of(GlyphTone.system).$1,
  };
}

class TailscaleAccountDot extends StatelessWidget {
  const TailscaleAccountDot({
    super.key,
    required this.colorIndex,
    this.size = 10,
  });

  final int colorIndex;
  final double size;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: tailscaleAccentColor(context, colorIndex),
        shape: AppShape.circle,
      ),
      child: SizedBox.square(dimension: size),
    );
  }
}
