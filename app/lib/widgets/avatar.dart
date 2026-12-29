import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../net/models.dart';

/// A player's picture: a rounded tile with their initial, or a robot for bots.
/// Every avatar goes through here, so real images can be added later.
class Avatar extends StatelessWidget {
  final Player pl;
  final double size;
  final Color color, border;
  final double borderWidth;
  final List<BoxShadow> shadows;
  final Alignment face; // raised where a name plate covers the bottom
  const Avatar({
    super.key,
    required this.pl,
    required this.size,
    required this.color,
    required this.border,
    required this.borderWidth,
    this.shadows = const [],
    this.face = Alignment.center,
  });

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: face,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(size * .18),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color.lerp(color, Colors.white, .35)!, color],
      ),
      border: Border.all(color: border, width: borderWidth),
      boxShadow: shadows,
    ),
    child: pl.bot
        ? Icon(Icons.smart_toy_rounded, size: size * .56, color: Colors.white)
        : Text(
            pl.name.isEmpty ? '?' : pl.name[0].toUpperCase(),
            style: GoogleFonts.dmSans(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: size * .48,
            ),
          ),
  );
}
