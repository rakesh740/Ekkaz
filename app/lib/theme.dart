import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Design tokens adapted from the warm "paper" look of leludo.org:
/// cream surfaces, near-black pill buttons, serif display title, soft warm shadows.
class Palette {
  final Color bg, fg, surface, border, ctaBg, ctaFg, accent, youFill, youBorder;
  final bool dark;
  const Palette({
    required this.bg,
    required this.fg,
    required this.surface,
    required this.border,
    required this.ctaBg,
    required this.ctaFg,
    required this.accent,
    required this.youFill,
    required this.youBorder,
    required this.dark,
  });

  static final light = Palette(
    bg: HSLColor.fromAHSL(1, 40, .18, .87).toColor(),
    fg: HSLColor.fromAHSL(1, 36, .18, .10).toColor(),
    surface: HSLColor.fromAHSL(1, 42, .28, .92).toColor(),
    border: HSLColor.fromAHSL(1, 38, .14, .76).toColor(),
    ctaBg: const Color(0xFF1A1410),
    ctaFg: const Color(0xFFEDE4D3),
    accent: const Color(0xFFD97644),
    youFill: const Color(0xFFF8ECCE),
    youBorder: const Color(0xFFE6B52A),
    dark: false,
  );

  static final darkP = Palette(
    bg: HSLColor.fromAHSL(1, 30, .20, .08).toColor(),
    fg: HSLColor.fromAHSL(1, 35, .20, .90).toColor(),
    surface: HSLColor.fromAHSL(1, 30, .15, .14).toColor(),
    border: HSLColor.fromAHSL(1, 30, .10, .25).toColor(),
    ctaBg: const Color(0xFFECDFD0),
    ctaFg: const Color(0xFF1A1410),
    accent: const Color(0xFFE78A5B),
    youFill: const Color(0x17F2B81F),
    youBorder: const Color(0x8CF2B81F),
    dark: true,
  );

  static Palette of(BuildContext c) =>
      Theme.of(c).brightness == Brightness.dark ? darkP : light;

  // Sampled from the reference screenshot (cards.png), converted to sRGB.
  static const lightYellow = Color(0xFFFFE005);
  static const cardRed = Color(0xFFEF1C24);
  // Estimate: green only appears dimmed in that screenshot.
  static const cardGreen = Color(0xFF44AD47);

  /// Card / player colors (red, yellow, green, blue), from the Ludo palette.
  Color unoColor(String name) {
    switch (name) {
      case 'red':
        return cardRed;
      case 'yellow':
        return lightYellow;
      case 'green':
        return cardGreen;
      case 'blue':
        return dark
            ? HSLColor.fromAHSL(1, 212, .84, .56).toColor()
            : HSLColor.fromAHSL(1, 212, .82, .53).toColor();
      default:
        return const Color(0xFF1A1410);
    }
  }

  Color get shadow => dark ? const Color(0xFF000000) : const Color(0xFF1F1B14);
}

ThemeData buildTheme(Brightness b) {
  final p = b == Brightness.dark ? Palette.darkP : Palette.light;
  final base = ThemeData(brightness: b, useMaterial3: true);
  final text = GoogleFonts.dmSansTextTheme(
    base.textTheme,
  ).apply(bodyColor: p.fg, displayColor: p.fg);
  return base.copyWith(
    scaffoldBackgroundColor: p.bg,
    colorScheme: ColorScheme.fromSeed(
      seedColor: p.accent,
      brightness: b,
    ).copyWith(surface: p.surface, primary: p.ctaBg, onPrimary: p.ctaFg),
    textTheme: text,
    dividerColor: p.border,
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.ctaBg,
      contentTextStyle: GoogleFonts.dmSans(
        color: p.ctaFg,
        fontWeight: FontWeight.w500,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}

TextStyle displayStyle(BuildContext c, {double size = 48}) =>
    GoogleFonts.instrumentSerif(
      fontSize: size,
      height: 1.0,
      color: Palette.of(c).fg,
    );

/// Soft warm card shadow (`--card-lift`).
List<BoxShadow> liftShadow(Palette p, {bool small = false}) => [
  BoxShadow(
    color: p.shadow.withValues(
      alpha: p.dark ? (small ? .24 : .32) : (small ? .08 : .10),
    ),
    blurRadius: small ? 10 : 34,
    offset: Offset(0, small ? 3 : 14),
  ),
];

/// Full-screen warm background with the soft vignette from `--surface-ground`.
class Ground extends StatelessWidget {
  final Widget child;
  const Ground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      color: p.bg,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -.72),
            radius: 1.25,
            colors: [
              (p.dark ? const Color(0xFFFFE8C4) : const Color(0xFFFFFAEC))
                  .withValues(alpha: p.dark ? .10 : .5),
              Colors.transparent,
            ],
            stops: const [0, .56],
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              radius: 1.15,
              colors: [
                Colors.transparent,
                (p.dark ? Colors.black : const Color(0xFF483A24)).withValues(
                  alpha: p.dark ? .45 : .2,
                ),
              ],
              stops: const [.5, 1],
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// The dark pill button (`.cta-primary`) or its outlined twin (`.cta-secondary`).
class Pill extends StatefulWidget {
  final String label;
  final VoidCallback? onTap;
  final bool primary;
  final IconData? icon;
  final double height;
  const Pill(
    this.label, {
    super.key,
    this.onTap,
    this.primary = true,
    this.icon,
    this.height = 56,
  });

  @override
  State<Pill> createState() => _PillState();
}

class _PillState extends State<Pill> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final enabled = widget.onTap != null;
    final fg = widget.primary ? p.ctaFg : p.fg;
    return GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? .97 : 1,
        duration: Duration(milliseconds: _down ? 60 : 160),
        child: Opacity(
          opacity: enabled ? 1 : .4,
          child: Container(
            height: widget.height,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 24),
            decoration: BoxDecoration(
              color: widget.primary ? p.ctaBg : Colors.transparent,
              borderRadius: BorderRadius.circular(widget.height / 2),
              border: widget.primary
                  ? null
                  : Border.all(color: p.border, width: 1.5),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.icon != null) ...[
                  Icon(widget.icon, size: 20, color: fg),
                  const SizedBox(width: 8),
                ],
                Text(
                  widget.label,
                  style: GoogleFonts.dmSans(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: fg,
                    letterSpacing: .2,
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

/// A cream rounded panel (`--card-radius` .875rem, hairline border, soft lift).
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final Color? borderColor;
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.color,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor ?? p.fg.withValues(alpha: .05)),
        boxShadow: liftShadow(p, small: true),
      ),
      child: child,
    );
  }
}
