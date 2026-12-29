import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../net/models.dart';
import '../theme.dart';

/// One UNO card. [back] shows the face-down side.
class UnoCardView extends StatelessWidget {
  final UnoCard? card;
  final bool back;
  final double width;
  final bool dimmed;
  final bool glow; // a playable card in my hand
  final bool shadow; // off for cards buried in a stack, or they pile up
  final Color edge; // the border
  const UnoCardView({
    super.key,
    this.card,
    this.back = false,
    this.width = 64,
    this.dimmed = false,
    this.glow = false,
    this.shadow = true,
    this.edge = Colors.white,
  });

  double get height => width * 1.5;

  static String symbol(UnoCard c) {
    switch (c.kind) {
      case 'number':
        return '${c.num}';
      case 'skip':
        return '⊘';
      case 'reverse':
        return '⇄';
      case 'draw2':
        return '+2';
      case 'wild':
        return '★';
      case 'wild4':
        return '+4';
    }
    return '?';
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final radius = BorderRadius.circular(width * .17);
    final border = Border.all(color: edge, width: width * .06);

    Widget face;
    if (back) {
      face = Container(
        decoration: BoxDecoration(
          color: const Color(0xFF1A1410),
          borderRadius: radius,
          border: border,
        ),
        alignment: Alignment.center,
        child: Transform.rotate(
          angle: -.35,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: width * .1,
              vertical: width * .05,
            ),
            decoration: BoxDecoration(
              color: p.accent,
              borderRadius: BorderRadius.circular(width * .3),
            ),
            child: Text(
              'ENO',
              style: GoogleFonts.instrumentSerif(
                fontSize: width * .3,
                color: const Color(0xFF1A1410),
                height: 1,
              ),
            ),
          ),
        ),
      );
    } else {
      final c = card!;
      final wild = c.isWild;
      final bg = wild ? const Color(0xFF1A1410) : p.unoColor(c.color);
      final sym = symbol(c);
      final big = c.kind == 'number' ? width * .62 : width * .5;
      face = Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: radius,
          border: border,
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (wild)
              Positioned.fill(
                child: Padding(
                  padding: EdgeInsets.all(width * .1),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(width * .6),
                    child: Column(
                      children: [
                        for (final row in [
                          ['red', 'yellow'],
                          ['blue', 'green'],
                        ])
                          Expanded(
                            child: Row(
                              children: [
                                for (final col in row)
                                  Expanded(
                                    child: Container(color: p.unoColor(col)),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              )
            else
              Transform.rotate(
                angle: .5,
                child: Container(
                  width: width * .7,
                  height: width * 1.08,
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white, width: width * .03),
                    borderRadius: BorderRadius.all(
                      Radius.elliptical(width * .35, width * .54),
                    ),
                  ),
                ),
              ),
            Text(
              sym,
              style: GoogleFonts.dmSans(
                fontSize: big,
                fontWeight: FontWeight.w800,
                height: 1,
                color: Colors.white,
                shadows: [
                  Shadow(
                    offset: Offset(-width * .025, width * .035),
                    color: Colors.black,
                  ),
                  const Shadow(blurRadius: 2, color: Colors.black87),
                ],
              ),
            ),
            if (!wild)
              Positioned(
                left: width * .09,
                top: width * .04,
                child: Text(
                  sym,
                  style: GoogleFonts.dmSans(
                    fontSize: width * .26,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    shadows: const [
                      Shadow(blurRadius: 2, color: Colors.black87),
                    ],
                  ),
                ),
              ),
            if (!wild)
              Positioned(
                right: width * .09,
                bottom: width * .04,
                child: Transform.rotate(
                  angle: 3.14159,
                  child: Text(
                    sym,
                    style: GoogleFonts.dmSans(
                      fontSize: width * .26,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      shadows: const [
                        Shadow(blurRadius: 2, color: Colors.black87),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    // Cards are always fully opaque; playable ones are marked with a glow instead.
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          if (glow)
            BoxShadow(
              color: p.youBorder.withValues(alpha: .9),
              blurRadius: 10,
              spreadRadius: 2,
            ),
          if (shadow)
            BoxShadow(
              color: p.shadow.withValues(alpha: .28),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
        ],
      ),
      child: face,
    );
  }
}

/// A round swatch showing a color (used for the "current color" indicator and the picker).
class ColorDot extends StatelessWidget {
  final String color;
  final double size;
  const ColorDot(this.color, {super.key, this.size = 28});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: p.unoColor(color),
        shape: BoxShape.circle,
        border: Border.all(color: p.fg.withValues(alpha: .25), width: 2),
      ),
    );
  }
}
