import 'dart:math' as math;

import 'package:finova_ai/design/tokens.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Marco común de todas las pantallas.
///
/// - En ventanas anchas (navegador de escritorio) la app ocupa una columna
///   centrada: las pantallas están diseñadas para teléfono.
/// - Si el servidor tarda en contestar, lo explica arriba.
class AppFrame extends StatelessWidget {
  const new({required this.child, required this.slow, super.key});

  final Widget child;
  final ValueListenable<bool> slow;

  static const maxWidth = 560.0;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final media = MediaQuery.of(context);
    final wide = media.size.width > maxWidth;
    final app = ValueListenableBuilder<bool>(
      valueListenable: slow,
      child: child,
      builder: (context, isSlow, child) => Column(
        children: [
          if (isSlow) const _SlowServerBanner(),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: isSlow,
              child: child!,
            ),
          ),
        ],
      ),
    );
    return ColoredBox(
      color: c.canvas,
      child: Center(
        child: SizedBox(
          width: math.min(media.size.width, maxWidth),
          child: MediaQuery(
            data: media.copyWith(
              size: Size(
                math.min(media.size.width, maxWidth),
                media.size.height,
              ),
            ),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                border: wide
                    ? Border.symmetric(vertical: BorderSide(color: c.line))
                    : null,
              ),
              child: ClipRect(child: app),
            ),
          ),
        ),
      ),
    );
  }
}

class _SlowServerBanner extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Material(
        color: c.hero,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.page,
              vertical: Space.sm,
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: c.onHero,
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Text(
                    'El servidor está arrancando. Puede tardar hasta un '
                    'minuto; no cierres la app.',
                    style: context.text.labelMedium?.copyWith(color: c.onHero),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
