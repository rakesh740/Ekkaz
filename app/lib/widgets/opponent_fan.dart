import 'package:flutter/material.dart';

import 'fan.dart';
import 'uno_card_view.dart';

/// An opponent's hand, face down: cards standing on the table in a curve around
/// the owner. The box has the
/// size of the biggest hand whatever [count] is, so only the cards ever move.
class OpponentFan extends StatefulWidget {
  final int count;
  final double cardWidth;

  /// The circle the cards sit on, and the side of the owner they are on.
  final double radius, facing, sweep;

  const OpponentFan({
    super.key,
    required this.count,
    required this.cardWidth,
    required this.radius,
    required this.facing,
    required this.sweep,
  });

  double get _height => cardWidth * 1.5;

  List<Offset> _cards(int n) => fanCards(
    n,
    radius: radius,
    facing: facing,
    sweep: sweep,
    cardWidth: cardWidth,
  );

  /// Room for seven cards round the arc and the stack on the last of them, seen
  /// from the owner.
  Rect get _bounds {
    final seven = _cards(fanSpread);
    final centres = seven.fold(
      Rect.fromPoints(seven.first, seven.first),
      (r, p) => r.expandToInclude(Rect.fromPoints(p, p)),
    );
    final stack = cardWidth * .15;
    final lean = fanMaxSlope * cardWidth / 2; // slanted edges stick out
    return Rect.fromLTRB(
      centres.left - cardWidth / 2 - stack,
      centres.top - _height / 2 - lean - stack,
      centres.right + cardWidth / 2 + stack,
      centres.bottom + _height / 2 + lean + stack,
    );
  }

  Size get size => _bounds.size;

  /// The point of the box to put on the middle of the owner's avatar.
  Offset get anchor => -_bounds.topLeft;

  @override
  State<OpponentFan> createState() => _OpponentFanState();
}

class _OpponentFanState extends State<OpponentFan> {
  static const _time = Duration(milliseconds: 200);

  /// Where the corner of each card on screen was last put, fading ones included.
  final _placed = <int, Offset>{};
  final _slopes = <int, double>{};

  void _place() {
    final f = widget;
    final cards = f._cards(f.count);
    final corner = f.anchor - Offset(f.cardWidth / 2, f._height / 2);
    for (var i = 0; i < cards.length; i++) {
      _placed[i] = corner + cards[i];
      _slopes[i] = fanSlope(cards[i]);
    }
  }

  @override
  Widget build(BuildContext context) {
    _place();
    final w = widget.cardWidth, h = widget._height;
    final keys = _placed.keys.toList()..sort(); // paint in order round the arc
    return SizedBox.fromSize(
      size: widget.size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final i in keys)
            AnimatedPositioned(
              key: ValueKey(i),
              duration: _time,
              curve: Curves.easeOut,
              left: _placed[i]!.dx,
              top: _placed[i]!.dy,
              width: w,
              height: h,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: i < widget.count ? 1 : 0),
                duration: _time,
                onEnd: () {
                  if (i >= widget.count) setState(() => _placed.remove(i));
                },
                // past the seventh: every other edge of the stack is shaded
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: _slopes[i]!),
                  duration: _time,
                  // a shear: the card stands, its side edges stay vertical
                  builder: (_, slope, child) => Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()..setEntry(1, 0, slope),
                    child: child,
                  ),
                  child: UnoCardView(
                    back: true,
                    width: w,
                    shadow: i < fanSpread,
                    edge:
                        i >= fanSpread &&
                            i < widget.count - 1 &&
                            (widget.count - 1 - i).isOdd
                        ? const Color(0xFFCFCBC2)
                        : Colors.white,
                  ),
                ),
                builder: (_, v, child) => Opacity(opacity: v, child: child),
              ),
            ),
        ],
      ),
    );
  }
}
