import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../net/client.dart';
import '../net/models.dart';
import '../theme.dart';

class LobbyScreen extends StatelessWidget {
  final GameClient client;
  const LobbyScreen({super.key, required this.client});

  static const _seatColors = ['red', 'green', 'yellow', 'blue', 'red', 'green'];

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final room = client.room!;
    final members = room.members;
    final canStart = client.isHost && members.length >= 2;
    final full = members.length >= 6;

    final head = <Widget>[
      Row(
        children: [
          IconButton(
            onPressed: client.leave,
            icon: Icon(Icons.arrow_back_rounded, color: p.fg),
            tooltip: 'Leave room',
          ),
          const Spacer(),
          if (client.conn != Conn.online)
            Text(
              'reconnecting…',
              style: GoogleFonts.dmSans(
                color: p.accent,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
      Text(
        'Room code',
        textAlign: TextAlign.center,
        style: GoogleFonts.dmSans(color: p.fg.withValues(alpha: .6)),
      ),
      const SizedBox(height: 8),
      GestureDetector(
        onTap: () {
          Clipboard.setData(ClipboardData(text: room.code));
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Code copied')));
        },
        child: Panel(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                room.code,
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 38,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 8,
                  color: p.fg,
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.copy_rounded,
                size: 18,
                color: p.fg.withValues(alpha: .5),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 6),
      Text(
        'Share this code with your friends',
        textAlign: TextAlign.center,
        style: GoogleFonts.dmSans(
          fontSize: 13,
          color: p.fg.withValues(alpha: .55),
        ),
      ),
    ];
    final players = <Widget>[
      const SizedBox(height: 10),
      Row(
        children: [
          Text('Players', style: displayStyle(context, size: 28)),
          const Spacer(),
          Text(
            '${members.length} / 6',
            style: GoogleFonts.jetBrainsMono(color: p.fg.withValues(alpha: .6)),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Expanded(
        child: ListView.separated(
          itemCount: 6,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (_, i) => i < members.length
              ? _SeatTile(client: client, m: members[i], color: _seatColors[i])
              : const _EmptySeat(),
        ),
      ),
    ];
    final actions = <Widget>[
      if (client.isHost) ...[
        Pill(
          'Add a bot',
          primary: false,
          height: 46,
          icon: Icons.smart_toy_outlined,
          onTap: full ? null : client.addBot,
        ),
        const SizedBox(height: 8),
        Pill(
          canStart ? 'Start game' : 'Need 2+ players',
          height: 46,
          onTap: canStart ? client.start : null,
        ),
      ] else
        Padding(
          padding: const EdgeInsets.all(10),
          child: Text(
            'Waiting for the host to start…',
            textAlign: TextAlign.center,
            style: GoogleFonts.dmSans(color: p.fg.withValues(alpha: .65)),
          ),
        ),
    ];

    Widget column(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );

    return Scaffold(
      body: Ground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
                child: LayoutBuilder(
                  builder: (context, box) => box.maxWidth > box.maxHeight
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: column([
                                ...head,
                                const Spacer(),
                                ...actions,
                              ]),
                            ),
                            const SizedBox(width: 28),
                            Expanded(child: column(players)),
                          ],
                        )
                      : column([
                          ...head,
                          const SizedBox(height: 10),
                          ...players,
                          const SizedBox(height: 10),
                          ...actions,
                        ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SeatTile extends StatelessWidget {
  final GameClient client;
  final Member m;
  final String color;
  const _SeatTile({required this.client, required this.m, required this.color});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final you = m.id == client.youId;
    return Panel(
      color: you ? p.youFill : p.surface,
      borderColor: you ? p.youBorder : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: p.unoColor(color),
            child: m.bot
                ? const Icon(
                    Icons.smart_toy_rounded,
                    size: 20,
                    color: Colors.white,
                  )
                : Text(
                    m.name.isEmpty ? '?' : m.name[0].toUpperCase(),
                    style: GoogleFonts.dmSans(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              you ? '${m.name} (you)' : m.name,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.dmSans(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (m.host) _Tag('HOST', p.accent),
          if (!m.connected) _Tag('AWAY', p.fg.withValues(alpha: .5)),
          if (client.isHost && !m.host)
            IconButton(
              onPressed: () => client.removeMember(m.id),
              icon: Icon(
                Icons.close_rounded,
                color: p.fg.withValues(alpha: .55),
              ),
              visualDensity: VisualDensity.compact,
              tooltip: 'Remove',
            ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  final String text;
  final Color color;
  const _Tag(this.text, this.color);

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(left: 6),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: GoogleFonts.dmSans(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        color: color,
        letterSpacing: .6,
      ),
    ),
  );
}

class _EmptySeat extends StatelessWidget {
  const _EmptySeat();

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      height: 58,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border, width: 1.5),
      ),
      child: Text(
        'Open seat',
        style: GoogleFonts.dmSans(color: p.fg.withValues(alpha: .4)),
      ),
    );
  }
}
