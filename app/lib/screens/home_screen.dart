import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../net/client.dart';
import '../theme.dart';

class HomeScreen extends StatefulWidget {
  final GameClient client;
  const HomeScreen({super.key, required this.client});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _name = TextEditingController();
  final _code = TextEditingController();
  bool _busy = false;
  bool _joining = false;

  GameClient get c => widget.client;

  @override
  void initState() {
    super.initState();
    _name.text = c.name;
    c.addListener(_sync);
  }

  void _sync() {
    if (_name.text.isEmpty && c.name.isNotEmpty) _name.text = c.name;
  }

  @override
  void dispose() {
    c.removeListener(_sync);
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  void _toast(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  Future<void> _go(Future<String?> Function() action) async {
    if (_name.text.trim().isEmpty) return _toast('Enter your name first');
    await c.saveName(_name.text);
    setState(() => _busy = true);
    final err = await action();
    if (mounted) setState(() => _busy = false);
    if (err != null && mounted) _toast(err);
  }

  Future<void> _settings() async {
    final ctl = TextEditingController(text: c.serverUrl);
    final p = Palette.of(context);
    var speed = c.fxSpeed;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Settings', style: displayStyle(ctx, size: 28)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Animations'),
            const SizedBox(height: 8),
            StatefulBuilder(
              builder: (_, set) => SegmentedButton<double>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 1, label: Text('1x')),
                  ButtonSegment(value: 1.5, label: Text('1.5x')),
                  ButtonSegment(value: 0, label: Text('Off')),
                ],
                selected: {speed},
                onSelectionChanged: (v) => set(() => speed = v.first),
              ),
            ),
            const SizedBox(height: 16),
            const Text('Server address'),
            const SizedBox(height: 6),
            Text(
              'Emulator: ws://10.0.2.2:8080/ws\nReal server: wss://your-app.fly.dev/ws',
              style: GoogleFonts.dmSans(
                fontSize: 13,
                color: p.fg.withValues(alpha: .6),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctl,
              autocorrect: false,
              decoration: _fieldDecoration(p, 'ws://…'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              c.saveServer(ctl.text);
              c.saveFxSpeed(speed);
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Scaffold(
      body: Ground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        onPressed: _settings,
                        icon: Icon(
                          Icons.settings_outlined,
                          color: p.fg.withValues(alpha: .7),
                        ),
                        tooltip: 'Settings',
                      ),
                    ),
                    const SizedBox(height: 12),
                    _Fan(),
                    const SizedBox(height: 28),
                    Text(
                      'Eno',
                      textAlign: TextAlign.center,
                      style: displayStyle(context, size: 84),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Play with friends, or with bots.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.dmSans(
                        fontSize: 16,
                        color: p.fg.withValues(alpha: .65),
                      ),
                    ),
                    const SizedBox(height: 32),
                    TextField(
                      controller: _name,
                      maxLength: 16,
                      textCapitalization: TextCapitalization.words,
                      decoration: _fieldDecoration(p, 'Your name'),
                    ),
                    const SizedBox(height: 6),
                    if (!_joining) ...[
                      Pill(
                        'Create a room',
                        icon: Icons.add_rounded,
                        onTap: _busy ? null : () => _go(c.createRoom),
                      ),
                      const SizedBox(height: 12),
                      Pill(
                        'Join with code',
                        primary: false,
                        onTap: _busy
                            ? null
                            : () => setState(() => _joining = true),
                      ),
                    ] else ...[
                      TextField(
                        controller: _code,
                        maxLength: 4,
                        autofocus: true,
                        // The Join button depends on the length of the code.
                        onChanged: (_) => setState(() {}),
                        textAlign: TextAlign.center,
                        textCapitalization: TextCapitalization.characters,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp('[A-Za-z0-9]'),
                          ),
                          TextInputFormatter.withFunction(
                            (o, n) => n.copyWith(text: n.text.toUpperCase()),
                          ),
                        ],
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 30,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 10,
                        ),
                        decoration: _fieldDecoration(p, 'CODE'),
                      ),
                      const SizedBox(height: 6),
                      Pill(
                        'Join room',
                        onTap: _busy || _code.text.length < 4
                            ? null
                            : () => _go(() => c.joinRoom(_code.text)),
                      ),
                      const SizedBox(height: 12),
                      Pill(
                        'Back',
                        primary: false,
                        onTap: _busy
                            ? null
                            : () => setState(() => _joining = false),
                      ),
                    ],
                    if (_busy) ...[
                      const SizedBox(height: 20),
                      Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: p.fg,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

InputDecoration _fieldDecoration(Palette p, String hint) => InputDecoration(
  hintText: hint,
  counterText: '',
  filled: true,
  fillColor: p.surface,
  contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(18),
    borderSide: BorderSide(color: p.border),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(18),
    borderSide: BorderSide(color: p.border),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(18),
    borderSide: BorderSide(color: p.fg, width: 1.5),
  ),
);

/// A small fanned set of four colored cards as the home illustration.
class _Fan extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    const angles = [-.34, -.12, .12, .34];
    const colors = ['red', 'yellow', 'green', 'blue'];
    const labels = ['7', '+2', '⊘', '4'];
    return SizedBox(
      height: 150,
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (var i = 0; i < 4; i++)
            Transform.translate(
              offset: Offset((i - 1.5) * 44, (i == 0 || i == 3) ? 12 : 0),
              child: Transform.rotate(
                angle: angles[i],
                child: Container(
                  width: 82,
                  height: 118,
                  decoration: BoxDecoration(
                    color: p.unoColor(colors[i]),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: .92),
                      width: 4.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: p.shadow.withValues(alpha: .28),
                        blurRadius: 12,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    labels[i],
                    style: GoogleFonts.instrumentSerif(
                      fontSize: 46,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
