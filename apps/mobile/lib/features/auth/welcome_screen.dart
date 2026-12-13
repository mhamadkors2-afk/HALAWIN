import 'package:flutter/material.dart';

import '../../core/widgets/halawin_emblem.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key, required this.onContinue});

  final VoidCallback onContinue;

  static const _midnight = Color(0xFF17152F);
  static const _purple = Color(0xFF7548E8);
  static const _gold = Color(0xFFFFB547);
  static const _teal = Color(0xFF21D4C2);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: dark
                ? const [_midnight, Color(0xFF11101B), Color(0xFF21183C)]
                : const [Color(0xFFF9F7FF), Color(0xFFEDE8FF), Color(0xFFFDFBFF)],
          ),
        ),
        child: SafeArea(
          child: Stack(
            children: [
              Positioned(top: -90, right: -70, child: _orb(230, _purple.withValues(alpha: .13))),
              Positioned(bottom: 100, left: -90, child: _orb(210, _teal.withValues(alpha: .10))),
              Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 34),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(22),
                          decoration: BoxDecoration(
                            color: dark ? Colors.white.withValues(alpha: .06) : Colors.white.withValues(alpha: .72),
                            shape: BoxShape.circle,
                            border: Border.all(color: _gold.withValues(alpha: .42)),
                            boxShadow: [BoxShadow(color: _purple.withValues(alpha: .20), blurRadius: 42, spreadRadius: 3)],
                          ),
                          child: const HalawinEmblem(size: 92),
                        ),
                        const SizedBox(height: 28),
                        _brandWordmark(fontSize: 43),
                        const SizedBox(height: 12),
                        const Text(
                          'PLAY  •  CONNECT  •  WIN',
                          textDirection: TextDirection.ltr,
                          style: TextStyle(color: _gold, fontWeight: FontWeight.w900, letterSpacing: 2.2, fontSize: 12),
                        ),
                        const SizedBox(height: 28),
                        Text(
                          'عالمك يبدأ من هنا',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 27, fontWeight: FontWeight.w900, color: dark ? Colors.white : _midnight),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'اكتشف الترفيه، تواصل مع مجتمعك، وشارك في تجارب الجوائز والمكافآت داخل HALAWIN.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 15, height: 1.9, color: dark ? Colors.white70 : const Color(0xFF625C75)),
                        ),
                        const SizedBox(height: 34),
                        _featureStrip(dark),
                        const SizedBox(height: 34),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: onContinue,
                            style: FilledButton.styleFrom(
                              backgroundColor: _purple,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 18),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                              elevation: 8,
                              shadowColor: _purple.withValues(alpha: .35),
                            ),
                            child: const Text('ابدأ رحلتك', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text('ترفيه • تواصل • مكافآت داخلية', style: TextStyle(fontSize: 11, color: dark ? Colors.white54 : Colors.black45)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _orb(double size, Color color) => Container(
    width: size, height: size,
    decoration: BoxDecoration(shape: BoxShape.circle, color: color,
      boxShadow: [BoxShadow(color: color, blurRadius: 70, spreadRadius: 20)]),
  );

  static Widget _brandWordmark({double fontSize = 32}) => Stack(
    alignment: Alignment.center,
    children: [
      Text('HALAWIN', textDirection: TextDirection.ltr,
        style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w900, letterSpacing: 3,
          foreground: Paint()..style = PaintingStyle.stroke..strokeWidth = 1.8..color = _gold.withValues(alpha: .75))),
      Transform.translate(offset: const Offset(0, -2),
        child: Text('HALAWIN', textDirection: TextDirection.ltr,
          style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w900, letterSpacing: 3,
            color: Colors.white, shadows: [
              Shadow(color: _purple.withValues(alpha: .9), blurRadius: 16, offset: const Offset(0, 5)),
              const Shadow(color: _midnight, blurRadius: 1, offset: Offset(0, 3)),
            ]))),
    ],
  );

  static Widget _featureStrip(bool dark) {
    final muted = dark ? Colors.white70 : const Color(0xFF625C75);
    return Row(
      children: [
        Expanded(child: _feature(Icons.emoji_events_rounded, 'جوائز', muted)),
        Expanded(child: _feature(Icons.people_alt_rounded, 'مجتمع', muted)),
        Expanded(child: _feature(Icons.sports_esports_rounded, 'ترفيه', muted)),
      ],
    );
  }

  static Widget _feature(IconData icon, String label, Color muted) => Column(
    children: [
      Container(width: 48, height: 48,
        decoration: BoxDecoration(color: _purple.withValues(alpha: .12), borderRadius: BorderRadius.circular(15)),
        child: Icon(icon, color: _purple, size: 23)),
      const SizedBox(height: 8),
      Text(label, style: TextStyle(color: muted, fontWeight: FontWeight.w700, fontSize: 12)),
    ],
  );
}
