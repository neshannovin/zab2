import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'classroom/class_ui.dart';
import 'classroom/sync.dart';
import 'core/store.dart';
import 'core/voice.dart';
import 'data/vocab.dart';
import 'ui/common.dart';
import 'ui/pages.dart';
import 'ui/vocab_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.init();
  await Vocab.load();
  Voice.init();
  runApp(const ShavixApp());
}

class ShavixApp extends StatelessWidget {
  const ShavixApp({super.key});

  ThemeData _theme(Brightness b) {
    final dark = b == Brightness.dark;
    final scheme = ColorScheme.fromSeed(seedColor: kBrand, brightness: b, primary: dark ? kBrand2 : kBrand, secondary: kPink);
    final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: b, fontFamily: 'AppFont');
    final radius = BorderRadius.circular(16);
    return base.copyWith(
      scaffoldBackgroundColor: dark ? const Color(0xFF0E0B1F) : const Color(0xFFF6F4FF),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        foregroundColor: dark ? Colors.white : kInk,
        titleTextStyle: TextStyle(fontFamily: 'AppFont', fontSize: 20, fontWeight: FontWeight.w900, color: dark ? Colors.white : kInk),
        systemOverlayStyle: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      ),
      textTheme: base.textTheme.apply(bodyColor: dark ? Colors.white : kInk, displayColor: dark ? Colors.white : kInk, fontFamily: 'AppFont'),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? const Color(0xFF1C1836) : Colors.white,
        border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: kBrand.withAlpha(35))),
        focusedBorder: OutlineInputBorder(borderRadius: radius, borderSide: const BorderSide(color: kBrand, width: 2)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: radius),
          textStyle: const TextStyle(fontFamily: 'AppFont', fontWeight: FontWeight.w800, fontSize: 15),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: radius),
          side: BorderSide(color: kBrand.withAlpha(90), width: 1.5),
          textStyle: const TextStyle(fontFamily: 'AppFont', fontWeight: FontWeight.w700),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: Store.dark,
      builder: (context, dark, _) => MaterialApp(
        title: 'Shavix',
        debugShowCheckedModeBanner: false,
        locale: const Locale('fa'),
        supportedLocales: const [Locale('fa'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        home: const Root(),
      ),
    );
  }
}

class Root extends StatefulWidget {
  const Root({super.key});
  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> {
  bool onboarded = Store.onboarded;
  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 500),
      child: onboarded ? const Shell() : Onboarding(onDone: () => setState(() => onboarded = true)),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.delayed(const Duration(seconds: 3), () => ClassSync.studentSync());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && DateTime.now().millisecondsSinceEpoch - Store.lastSync > 10 * 60000) {
      ClassSync.studentSync();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      HomePage(goTab: (t) => setState(() => tab = t)),
      const VocabHome(),
      const SkillsPage(),
      const ClassLobby(),
      const ProfilePage(),
    ];
    return Scaffold(
      extendBody: true,
      body: IndexedStack(index: tab, children: pages),
      bottomNavigationBar: ShavixNavBar(index: tab, onTap: (i) => setState(() => tab = i)),
    );
  }
}

/// Floating glass-like navigation bar with an animated gradient pill.
class ShavixNavBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;
  const ShavixNavBar({super.key, required this.index, required this.onTap});

  static const items = <List<dynamic>>[
    [Icons.home_rounded, 'خانه'],
    [Icons.style_rounded, 'واژگان'],
    [Icons.extension_rounded, 'مهارت‌ها'],
    [Icons.video_call_rounded, 'کلاس'],
    [Icons.person_rounded, 'من'],
  ];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        height: 68,
        decoration: BoxDecoration(
          color: isDark(context) ? const Color(0xFF1C1836) : Colors.white,
          borderRadius: BorderRadius.circular(26),
          boxShadow: [BoxShadow(color: kBrand.withAlpha(45), blurRadius: 26, offset: const Offset(0, 10))],
        ),
        child: Row(children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onTap(i),
                child: ValueListenableBuilder<int>(
                  valueListenable: Store.tick,
                  builder: (context, _, __) {
                    final sel = i == index;
                    final badge = i == 3 ? Store.pendingCount : 0;
                    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Stack(clipBehavior: Clip.none, children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                          padding: EdgeInsets.symmetric(horizontal: sel ? 16 : 8, vertical: 6),
                          decoration: BoxDecoration(
                            gradient: sel ? const LinearGradient(colors: kAurora) : null,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Icon(items[i][0] as IconData, color: sel ? Colors.white : softText(context), size: 24),
                        ),
                        if (badge > 0)
                          Positioned(
                            top: -4,
                            right: -2,
                            child: CircleAvatar(radius: 9, backgroundColor: kBad, child: Text('$badge', style: const TextStyle(color: Colors.white, fontSize: 10))),
                          ),
                      ]),
                      const SizedBox(height: 3),
                      AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 200),
                        style: TextStyle(
                          fontFamily: 'AppFont',
                          fontSize: 11,
                          fontWeight: sel ? FontWeight.w900 : FontWeight.w500,
                          color: sel ? kBrand : softText(context),
                        ),
                        child: Text(items[i][1] as String),
                      ),
                    ]);
                  },
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
