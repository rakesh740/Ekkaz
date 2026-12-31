import 'package:flutter/material.dart';

import 'fan.dart';
import 'quad_transform.dart';
import 'uno_card_view.dart';

/// An opponent's hand, face down: cards standing upright on the felt at
/// [middle] from the owner, held out toward [facing]. The box has the size of the biggest hand
/// whatever [count] is, so only the cards ever move.
class OpponentFan extends StatefulWidget {
  final int count;
  final double cardWidth;

  /// The middle of the fan, seen from the middle of the owner.
  final Offset middle;

  /// The way the cards are held out, and whether from the side of the table.
  final double facing;
  final bool side;

  const OpponentFan({
    super.key,
    required this.count,
    required this.cardWidth,
    required this.middle,
    required this.facing,
    required this.side,
  });

  List<List<Offset>> _cards(int n) =>
      fanCards(n, width: cardWidth, facing: facing, side: side);

  /// Where a card's shadow falls on the felt, past its foot.
  Offset get _cast => Offset(cardWidth * .08, cardWidth * .14);

  /// Room for the fullest hand, seen from the owner.
  Rect get _bounds => fanBounds(_cards(fanSpread)).shift(middle).inflate(1);

  Size get size => _bounds.size;

  /// The point of the box to put on the middle of the owner's avatar.
  Offset get anchor => -_bounds.topLeft;

  @override
  State<OpponentFan> createState() => _OpponentFanState();
}

class _OpponentFanState extends State<OpponentFan> {
  static const _time = Duration(milliseconds: 200);

  /// Where each slot's card was last put, fading ones included.
  final _placed = <int, List<Offset>>{};

  @override
  Widget build(BuildContext context) {
    final f = widget;
    final cards = f._cards(f.count);
    for (var i = 0; i < cards.length; i++) {
      _placed[i] = cards[i];
    }
    final at = f.anchor + f.middle;
    final card = Size(f.cardWidth, f.cardWidth * 1.5);
    // from the back of the felt to the front
    double depth(int i) => _placed[i]![3].dy + _placed[i]![2].dy;
    final order = _placed.keys.toList()
      ..sort((a, b) => depth(a).compareTo(depth(b)));
    return SizedBox.fromSize(
      size: f.size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // crisp shadows where the cards meet the felt
          Positioned.fill(
            child: CustomPaint(
              painter: _Shadows([
                for (final c in cards) [at + c[3], at + c[2]],
              ], f._cast),
            ),
          ),
          for (final i in order)
            Positioned(
              key: ValueKey(i),
              left: 0,
              top: 0,
              width: card.width,
              height: card.height,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: i < cards.length ? 1 : 0),
                duration: _time,
                onEnd: () {
                  if (i >= cards.length) setState(() => _placed.remove(i));
                },
                builder: (_, v, child) => Opacity(opacity: v, child: child),
                child: TweenAnimationBuilder<Offset>(
                  // the card slides when the hand's shape changes
                  tween: Tween(end: at + _placed[i]![0]),
                  duration: _time,
                  curve: Curves.easeOut,
                  builder: (_, topLeft, child) {
                    final q = _placed[i]!;
                    return Transform(
                      transform: quadMatrix(card, [
                        for (final p in q) topLeft + (p - q[0]),
                      ]),
                      child: child,
                    );
                  },
                  child: UnoCardView(back: true, width: card.width),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A hard-edged shadow under each card's foot, cast [cast] past it.
class _Shadows extends CustomPainter {
  final List<List<Offset>> feet; // the two bottom corners of each card
  final Offset cast;
  const _Shadows(this.feet, this.cast);

  @override
  void paint(Canvas canvas, Size size) {
    // one path, so overlapping shadows are no darker
    final path = Path()..fillType = PathFillType.nonZero;
    for (final f in feet) {
      path.addPolygon([f[0], f[1], f[1] + cast, f[0] + cast], true);
    }
    canvas.drawPath(path, Paint()..color = const Color(0x73000000));
  }

  @override
  bool shouldRepaint(_Shadows old) => true;
}
