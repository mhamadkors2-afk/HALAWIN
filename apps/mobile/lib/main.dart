import 'package:flutter/material.dart';

void main() {
  runApp(const HalawinApp());
}

class HalawinApp extends StatelessWidget {
  const HalawinApp({super.key});

  static const Color plum = Color(0xFF81245F);
  static const Color ivory = Color(0xFFFFFBF6);
  static const Color gold = Color(0xFFC69A45);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HALAWIN',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: ivory,
        colorScheme: ColorScheme.fromSeed(
          seedColor: plum,
          primary: plum,
          secondary: gold,
          surface: Colors.white,
        ),
        fontFamily: null,
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: HomeScreen(),
      ),
    );
  }
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: const Text(
          'HALAWIN',
          style: TextStyle(
            color: HalawinApp.plum,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.4,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'الإشعارات',
            onPressed: () {},
            icon: const Icon(Icons.notifications_none_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [HalawinApp.plum, Color(0xFF4E1A45)],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
              borderRadius: BorderRadius.circular(24),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'PLAY • CONNECT • WIN',
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    color: HalawinApp.gold,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2,
                  ),
                ),
                SizedBox(height: 12),
                Text(
                  'عالمك للترفيه والجوائز',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 23,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'اكتشف الفعاليات والتحديات والمكافآت في مكان واحد.',
                  style: TextStyle(color: Colors.white70, height: 1.5),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          const Text(
            'اكتشف هلا وين',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          const Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _FeatureTile(icon: Icons.emoji_events_rounded, title: 'المسابقات'),
              _FeatureTile(icon: Icons.casino_rounded, title: 'عجلة الجوائز'),
              _FeatureTile(icon: Icons.radio_rounded, title: 'الراديو'),
              _FeatureTile(icon: Icons.graphic_eq_rounded, title: 'الغرفة المباشرة'),
              _FeatureTile(icon: Icons.stars_rounded, title: 'المكافآت'),
              _FeatureTile(icon: Icons.account_balance_wallet_rounded, title: 'المحفظة'),
            ],
          ),
          const SizedBox(height: 20),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'نسخة التأسيس\n'
                'يتم حالياً تجهيز الحسابات والخدمات الأساسية. ستظهر الميزات تدريجياً بعد اكتمال الاختبار.',
                style: TextStyle(height: 1.6),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: 0,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_rounded), label: 'الرئيسية'),
          NavigationDestination(icon: Icon(Icons.explore_rounded), label: 'اكتشف'),
          NavigationDestination(icon: Icon(Icons.card_giftcard_rounded), label: 'المكافآت'),
          NavigationDestination(icon: Icon(Icons.person_outline_rounded), label: 'حسابي'),
        ],
      ),
    );
  }
}

class _FeatureTile extends StatelessWidget {
  const _FeatureTile({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: (MediaQuery.sizeOf(context).width - 48) / 2,
      child: Card(
        elevation: 1,
        color: Colors.white,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 19, horizontal: 12),
          child: Column(
            children: [
              Icon(icon, size: 29, color: HalawinApp.plum),
              const SizedBox(height: 9),
              Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}
