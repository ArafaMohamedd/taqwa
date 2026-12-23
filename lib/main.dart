import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:url_launcher/url_launcher.dart';

import 'daily_screens.dart';
import 'foundation.dart';
import 'hadith_adhkar.dart';
import 'quran_screens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _TaqwaBootstrap());
}

class _TaqwaBootstrap extends StatefulWidget {
  const _TaqwaBootstrap();

  @override
  State<_TaqwaBootstrap> createState() => _TaqwaBootstrapState();
}

class _TaqwaBootstrapState extends State<_TaqwaBootstrap> {
  late Future<({TaqwaData data, TaqwaStore store})> _startup;

  @override
  void initState() {
    super.initState();
    tz_data.initializeTimeZones();
    _startup = _load();
  }

  Future<({TaqwaData data, TaqwaStore store})> _load() async {
    final preferences = SharedPreferences.getInstance();
    final dataset = TaqwaData.open();
    return (data: await dataset, store: TaqwaStore(await preferences));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _startup,
    builder: (context, snapshot) {
      if (snapshot.hasData) {
        final ready = snapshot.data!;
        return TaqwaApp(data: ready.data, store: ready.store);
      }
      return MaterialApp(
        title: 'تقوى',
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar', 'EG'),
        supportedLocales: const [Locale('ar', 'EG')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: _lightTheme,
        home: _StartupScreen(
          error: snapshot.hasError ? snapshot.error : null,
          onRetry: () => setState(() => _startup = _load()),
        ),
      );
    },
  );
}

class _StartupScreen extends StatelessWidget {
  const _StartupScreen({required this.error, required this.onRetry});

  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final failed = error != null;
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              colors.surface,
              colors.primaryContainer.withValues(alpha: .52),
            ],
          ),
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 148,
                  height: 148,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(34),
                    boxShadow: [
                      BoxShadow(
                        color: colors.primary.withValues(alpha: .16),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Image.asset(
                    'assets/images/taqwa-icon.png',
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(height: 22),
                Text(
                  'تقوى',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    color: colors.primary,
                    fontFamily: 'Amiri',
                    fontSize: 42,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  width: 54,
                  height: 2,
                  decoration: BoxDecoration(
                    color: colors.primary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'ألا بذكر الله تطمئن القلوب',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: colors.onSurface,
                    fontSize: 19,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  failed ? 'تعذّر تجهيز التطبيق' : 'جارٍ تجهيز المصحف…',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                if (failed)
                  FilledButton(
                    onPressed: onRetry,
                    child: const Text('إعادة المحاولة'),
                  )
                else
                  SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.3,
                      color: colors.primary,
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

class TaqwaApp extends StatelessWidget {
  const TaqwaApp({super.key, required this.data, required this.store});

  final TaqwaData data;
  final TaqwaStore store;

  @override
  Widget build(BuildContext context) => TaqwaScope(
    data: data,
    store: store,
    child: ValueListenableBuilder(
      valueListenable: store.theme,
      child: TaqwaShell(store: store),
      builder: (context, theme, home) => MaterialApp(
        title: 'تقوى',
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar', 'EG'),
        supportedLocales: const [Locale('ar', 'EG')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        themeMode: theme == 'dark' ? ThemeMode.dark : ThemeMode.light,
        theme: _lightTheme,
        darkTheme: _darkTheme,
        home: home,
      ),
    ),
  );
}

final _lightTheme = _theme(false);
final _darkTheme = _theme(true);

ThemeData _theme(bool dark) {
  final colors =
      ColorScheme.fromSeed(
        seedColor: const Color(0xff225e49),
        brightness: dark ? Brightness.dark : Brightness.light,
      ).copyWith(
        primary: dark ? const Color(0xffe2b96f) : const Color(0xff225e49),
        onPrimary: dark ? const Color(0xff12151a) : Colors.white,
        primaryContainer: dark
            ? const Color(0xff2d271c)
            : const Color(0xffddefe3),
        onPrimaryContainer: dark
            ? const Color(0xffe2b96f)
            : const Color(0xff235442),
        surface: dark ? const Color(0xff1b2028) : Colors.white,
        surfaceContainerHighest: dark
            ? const Color(0xff242b35)
            : const Color(0xffedf4ee),
        onSurface: dark ? const Color(0xfff3efe6) : const Color(0xff18271f),
        onSurfaceVariant: dark
            ? const Color(0xffa6adb8)
            : const Color(0xff4b6055),
        outlineVariant: dark
            ? const Color(0xff2e3642)
            : const Color(0xffd5e3d9),
      );
  final background = dark ? const Color(0xff12151a) : const Color(0xfff5f8f4);
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: background,
    fontFamily: 'Cairo',
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      foregroundColor: colors.primary,
    ),
    dividerColor: colors.outlineVariant,
    cardTheme: CardThemeData(
      color: colors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
    ),
  );
}

enum Section {
  home,
  quran,
  hadith,
  adhkar,
  prayer,
  qibla,
  settings,
  fasting,
  wird,
  sources,
}

const _tabs = [
  (Section.home, 'الرئيسية', Icons.home_outlined),
  (Section.quran, 'المصحف', Icons.menu_book_outlined),
  (Section.hadith, 'الأحاديث', Icons.format_quote_outlined),
  (Section.adhkar, 'الأذكار', Icons.blur_circular),
  (Section.prayer, 'الصلاة', Icons.access_time),
  (Section.qibla, 'القبلة', Icons.explore_outlined),
  (Section.settings, 'الإعدادات', Icons.settings_outlined),
];

class TaqwaShell extends StatefulWidget {
  const TaqwaShell({super.key, required this.store});
  final TaqwaStore store;

  @override
  State<TaqwaShell> createState() => _TaqwaShellState();
}

class _TaqwaShellState extends State<TaqwaShell> with WidgetsBindingObserver {
  Section _section = Section.home;
  bool _calendar = false;
  bool _servicesReady = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(_startServices()),
    );
  }

  Future<void> _startServices() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return;
    }
    try {
      final launch = await initializeDailyNotifications(
        onSelect: _openNotification,
      );
      if (!mounted) return;
      _servicesReady = true;
      if (launch != null) _openNotification(launch);
      await syncDailyNotifications(widget.store);
    } on Exception catch (error) {
      debugPrint('تعذّر بدء خدمة التنبيهات: $error');
    }
  }

  void _openNotification(String? route) {
    if (!mounted) return;
    if (route == 'friday') _openReader(18, 1, inWird: false);
    if (route == 'prayer') _select(Section.prayer);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _servicesReady) {
      unawaited(_refreshAlerts());
    }
  }

  Future<void> _refreshAlerts() async {
    try {
      await syncDailyNotifications(widget.store);
    } on Exception catch (error) {
      debugPrint('تعذّر تحديث التنبيهات: $error');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _select(Section section) => setState(() {
    _section = section;
    _calendar = false;
  });
  void _toggleCalendar() => setState(() => _calendar = !_calendar);

  void _openReader(int surah, int verse, {required bool inWird}) {
    unawaited(_openReaderRoute(surah, verse, inWird: inWird));
  }

  Future<void> _openReaderRoute(
    int surah,
    int verse, {
    required bool inWird,
  }) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            QuranReaderScreen(surah: surah, verse: verse, inWird: inWird),
      ),
    );
    // Reading position is saved quietly while turning pages; refresh the shell
    // once when the reader closes so home cards show the latest verse.
    if (mounted) setState(() {});
  }

  void _openHadith(int id) {
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: const Text('الأحاديث')),
            body: SafeArea(top: false, child: HadithScreen(initialId: id)),
          ),
        ),
      ),
    );
  }

  Widget _content() => switch (_section) {
    Section.home => QuranIndexScreen(
      openReader: _openReader,
      leading: _HomeCards(select: _select, openReader: _openReader),
    ),
    Section.quran => QuranIndexScreen(openReader: _openReader),
    Section.hadith => const HadithScreen(),
    Section.adhkar => AdhkarScreen(openHadith: _openHadith),
    Section.prayer => PrayerScreen(
      onSettings: () => _select(Section.settings),
      onFasting: () => _select(Section.fasting),
    ),
    Section.qibla => const QiblaScreen(),
    Section.settings => const SettingsScreen(),
    Section.fasting => FastingScreen(
      onSettings: () => _select(Section.settings),
      onHadith: _openHadith,
    ),
    Section.wird => WirdScreen(openReader: _openReader),
    Section.sources => const _Sources(),
  };

  @override
  Widget build(BuildContext context) {
    final scope = TaqwaScope.of(context);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final colors = theme.colorScheme;
    final header = SizedBox(
      height: 70,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.outlineVariant)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => _select(Section.home),
                  borderRadius: BorderRadius.circular(14),
                  child: Row(
                    children: [
                      Container(
                        width: 43,
                        height: 43,
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: colors.outlineVariant),
                        ),
                        child: Icon(
                          Icons.auto_awesome,
                          size: 23,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Flexible(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              currentHijriLabel(scope.data, scope.store),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.primary,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Text(
                              'تقوى',
                              style: TextStyle(
                                fontSize: 23,
                                fontWeight: FontWeight.w800,
                                height: 1.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                isSelected: _calendar,
                tooltip: _calendar ? 'إغلاق التقويم الهجري' : 'التقويم الهجري',
                onPressed: _toggleCalendar,
                style: IconButton.styleFrom(
                  backgroundColor: _calendar
                      ? colors.primaryContainer
                      : colors.surfaceContainerHighest,
                  foregroundColor: colors.primary,
                  side: BorderSide(color: colors.outlineVariant),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.calendar_month_outlined, size: 21),
              ),
              const SizedBox(width: 6),
              FilledButton.tonal(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  minimumSize: const Size(0, 44),
                  backgroundColor: colors.surfaceContainerHighest,
                  foregroundColor: colors.primary,
                ),
                onPressed: () => unawaited(
                  widget.store.put('theme', dark ? 'light' : 'dark'),
                ),
                child: Text(
                  dark ? 'الوضع النهاري' : 'الوضع الليلي',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final content = Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: _calendar,
          child: TickerMode(
            enabled: !_calendar,
            child: KeyedSubtree(key: ValueKey(_section), child: _content()),
          ),
        ),
        if (_calendar) HijriScreen(onClose: _toggleCalendar),
      ],
    );
    final sideNavigation = MediaQuery.sizeOf(context).width >= 650;
    return PopScope(
      canPop: !_calendar && _section == Section.home,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_calendar) {
          _toggleCalendar();
        } else if (_section != Section.home) {
          _select(Section.home);
        }
      },
      child: Scaffold(
        body: SafeArea(
          bottom: sideNavigation,
          child: Column(
            children: [
              header,
              Expanded(
                child: sideNavigation
                    ? Row(
                        children: [
                          SizedBox(
                            width: 151,
                            child: _navigation(colors, vertical: true),
                          ),
                          Expanded(child: content),
                        ],
                      )
                    : content,
              ),
            ],
          ),
        ),
        bottomNavigationBar: sideNavigation
            ? null
            : SafeArea(top: false, child: _navigation(colors)),
      ),
    );
  }

  Widget _navigation(ColorScheme colors, {bool vertical = false}) {
    final destinations = [
      for (final (section, label, icon) in _tabs)
        _Destination(
          label: label,
          icon: icon,
          selected: !_calendar && _section == section,
          vertical: vertical,
          onTap: () => _select(section),
        ),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
        child: vertical
            ? ListView(children: destinations)
            : Row(
                children: destinations
                    .map((item) => Expanded(child: item))
                    .toList(growable: false),
              ),
      ),
    );
  }
}

class _Destination extends StatelessWidget {
  const _Destination({
    required this.label,
    required this.icon,
    required this.selected,
    required this.vertical,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final bool selected;
  final bool vertical;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = palette(context);
    final color = selected ? colors.primary : colors.onSurfaceVariant;
    final labelWidget = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: color,
        fontSize: vertical ? 13 : 10,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
    );
    final contents = [
      Icon(icon, size: 20, color: color),
      SizedBox(height: 3, width: vertical ? 8 : 0),
      if (vertical) Flexible(child: labelWidget) else labelWidget,
    ];
    return Semantics(
      button: true,
      selected: selected,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
        child: Material(
          color: selected ? colors.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: SizedBox(
              height: 50,
              child: vertical
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: contents,
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: contents,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeCards extends StatelessWidget {
  const _HomeCards({required this.select, required this.openReader});
  final void Function(Section) select;
  final OpenReader openReader;

  @override
  Widget build(BuildContext context) {
    final scope = TaqwaScope.of(context);
    final colors = palette(context);
    final reading = scope.store.get<List<dynamic>>('reading', [1, 1]);
    final surah = (reading.first as num).toInt().clamp(
      1,
      scope.data.chapters.length,
    );
    final chapter = scope.data.chapters[surah - 1] as Map<String, dynamic>;
    final verses = chapter['verses'] as List<dynamic>;
    final verse = (reading.last as num).toInt().clamp(1, verses.length);
    final shortcuts = [
      (Section.quran, 'المصحف', Icons.menu_book_outlined),
      (Section.hadith, 'مكتبة الأحاديث', Icons.format_quote_outlined),
      (Section.prayer, 'مواقيت الصلاة', Icons.access_time),
      (Section.adhkar, 'الأذكار والسبحة', Icons.blur_circular),
      (Section.fasting, 'تقويم الصيام', Icons.dark_mode_outlined),
    ];
    final width = MediaQuery.sizeOf(context).width;
    final buttonWidth =
        (width - (width >= 650 ? 151 : 0) - 44) / (width >= 830 ? 4 : 2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Chip(
                      label: const Text('موضع القراءة'),
                      side: BorderSide.none,
                      backgroundColor: colors.primaryContainer,
                    ),
                    Text(
                      'الآية ${ar(verse)}',
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
                Text(
                  'سورة ${chapter['name']}',
                  style: TextStyle(
                    fontFamily: 'Amiri',
                    fontWeight: FontWeight.w700,
                    fontSize: 29,
                    color: colors.primary,
                  ),
                ),
                Text(
                  verses[verse - 1].toString(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Mushaf',
                    fontSize: 23,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const Divider(),
                FilledButton(
                  onPressed: () => openReader(surah, verse, inWird: false),
                  child: const Text('تابع القراءة'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (section, label, icon) in shortcuts)
              SizedBox(
                width: buttonWidth,
                child: Card(
                  child: InkWell(
                    onTap: () => select(section),
                    borderRadius: BorderRadius.circular(16),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 14,
                      ),
                      child: Row(
                        children: [
                          Icon(icon, color: colors.primary, size: 21),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              label,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'ورد اليوم',
                  style: TextStyle(
                    fontFamily: 'Amiri',
                    fontWeight: FontWeight.w700,
                    fontSize: 24,
                  ),
                ),
                Text(
                  scope.store.get<dynamic>('wird', null) == null
                      ? 'قسّم قراءة المصحف إلى عدد صفحات يناسبك كل يوم.'
                      : 'كمّل من موضع وردك المحفوظ.',
                ),
                const SizedBox(height: 7),
                FilledButton.tonal(
                  onPressed: () => select(Section.wird),
                  child: Text(
                    scope.store.get<dynamic>('wird', null) == null
                        ? 'إعداد الورد'
                        : 'فتح الورد',
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'فهرس السور',
              style: TextStyle(
                fontFamily: 'Amiri',
                fontWeight: FontWeight.w700,
                fontSize: 25,
              ),
            ),
            TextButton(
              onPressed: () => select(Section.sources),
              child: const Text('المصادر'),
            ),
          ],
        ),
      ],
    );
  }
}

class _Sources extends StatelessWidget {
  const _Sources();

  @override
  Widget build(BuildContext context) {
    const sources = [
      (
        'المصحف العثماني',
        'النص العثماني من مشروع تنزيل',
        'https://tanzil.net/docs/text_license',
      ),
      (
        'التفسير الميسر',
        'مجمع الملك فهد لطباعة المصحف الشريف',
        'https://quranenc.com/ar/browse/arabic_moyassar/',
      ),
      (
        'موسوعة الأحاديث النبوية',
        'نصوص الأحاديث وتخريجها وشروحها',
        'https://hadeethenc.com/ar/home',
      ),
      (
        'التلاوات',
        'تلاوات الحصري والعفاسي والمنشاوي',
        'https://everyayah.com/',
      ),
      (
        'دليل المواقع',
        'أسماء الدول والمدن وإحداثياتها',
        'https://www.geonames.org/',
      ),
      (
        'مواقيت الصلاة',
        'مواقيت الهيئة المصرية العامة للمساحة',
        'https://www.esa.gov.eg/praytimes.aspx',
      ),
    ];
    return ListView(
      padding: const EdgeInsets.all(15),
      children: [
        const Text(
          'المصادر وطرق الحساب',
          style: TextStyle(
            fontFamily: 'Amiri',
            fontSize: 30,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        for (final (title, subtitle, link) in sources)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                title: Text(title),
                subtitle: Text(subtitle),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: () => launchUrl(
                  Uri.parse(link),
                  mode: LaunchMode.externalApplication,
                ),
              ),
            ),
          ),
        const SizedBox(height: 4),
        Card(
          child: ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('سياسة الخصوصية'),
            subtitle: const Text('كيف يتعامل التطبيق مع بياناتك'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const _PrivacyPolicy()),
            ),
          ),
        ),
      ],
    );
  }
}

class _PrivacyPolicy extends StatelessWidget {
  const _PrivacyPolicy();

  static const _sections = <(String, String)>[
    (
      'مقدمة',
      'تنطبق سياسة الخصوصية هذه على تطبيق «تقوى» (Taqwa) للقرآن الكريم والأذكار ومواقيت الصلاة، '
          'المنشور باسم المطور Arafa Mohamed. باستخدامك التطبيق فإنك توافق على الممارسات الموضحة هنا. '
          'آخر تحديث: 23 ديسمبر 2026.',
    ),
    (
      'بيانات لا نجمعها',
      'لا يتطلب التطبيق إنشاء حساب، ولا يجمع الاسم أو البريد الإلكتروني أو رقم الهاتف أو جهات الاتصال '
          'أو الصور أو الرسائل. لا توجد إعلانات ولا أدوات تتبّع أو تحليلات، ولا نبيع أي بيانات أو نشاركها '
          'مع أي طرف لأغراض تجارية.',
    ),
    (
      'الموقع الجغرافي',
      'عند منحك إذن الموقع، يُستخدم موقعك (التقريبي أو الدقيق) داخل جهازك فقط لتحديد المدينة وحساب '
          'مواقيت الصلاة واتجاه القبلة. تُحفظ الإحداثيات المختارة محليًا على جهازك لتذكّر اختيارك، ولا '
          'تُرسل إلى المطور أو إلى أي خادم خارجي. يمكنك رفض إذن الموقع واختيار مدينتك يدويًا، كما يمكنك '
          'تغيير المدينة أو حذف بيانات الموقع بمسح بيانات التطبيق أو إلغاء تثبيته.',
    ),
    (
      'الإنترنت والتلاوات الصوتية',
      'يُستخدم الإنترنت فقط لتنزيل التلاوات الصوتية بثًا من موقع everyayah.com، ولدى فتح روابط المصادر '
          'الخارجية في المتصفح. عند طلب ملف صوتي يتلقى خادم everyayah.com بيانات الطلب المعتادة مثل عنوان '
          'IP ونوع التطبيق، ولا نتحكم في ممارسات هذا الموقع الخارجي. روابط المصادر (تنزيل، موسوعة التفسير، '
          'موسوعة الحديث، GeoNames، الهيئة المصرية العامة للمساحة) تفتح في متصفحك وتخضع لسياسات تلك المواقع.',
    ),
    (
      'الإشعارات والتنبيهات',
      'تُجدول تنبيهات مواقيت الصلاة والأذكار محليًا على جهازك باستخدام نظام إشعارات أندرويد، ولا تُرسل '
          'إلى أي خادم. يمكنك إيقافها في أي وقت من إعدادات التطبيق أو إعدادات النظام.',
    ),
    (
      'البيانات المحفوظة على جهازك',
      'تُحفظ إعداداتك (المظهر، المدينة، طريقة الحساب، الإشعارات، المفضلة، العلامات، آخر صفحة قراءة، '
          'الورد اليومي، عدّاد الأذكار) في ذاكرة التطبيق المحلية على جهازك فقط. لا يستطيع المطور الوصول '
          'إلى هذه البيانات. تبقى محفوظة حتى تمسح بيانات التطبيق أو تلغيه، وقد يشملها النسخ الاحتياطي '
          'التلقائي لنظام أندرويد إن كان مفعّلًا على جهازك.',
    ),
    (
      'الأذونات',
      'يطلب التطبيق إذن الموقع لحساب المواقيت والقبلة، وإذن الإشعارات لتنبيهات الصلاة، وإذن الإنترنت '
          'لبث التلاوات وفتح روابط المصادر. تُستخدم هذه الأذونات فقط للأغراض المذكورة، ويمكن سحبها في أي '
          'وقت من إعدادات الجهاز.',
    ),
    (
      'الأطفال',
      'التطبيق لا يجمع أي بيانات شخصية من أي مستخدم، بما في ذلك الأطفال، ولا يحتوي على إعلانات أو '
          'مشتريات داخلية أو محتوى غير مناسب.',
    ),
    (
      'التعديلات والتواصل',
      'قد نحدّث هذه السياسة عند إضافة ميزات جديدة، وسيظهر التاريخ الجديد في أعلى الصفحة. لأي استفسار '
          'بخصوص الخصوصية تواصل معنا على: arafamohamed1000@gmail.com',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('سياسة الخصوصية')),
      body: ListView(
        padding: const EdgeInsets.all(15),
        children: [
          const Text(
            'سياسة الخصوصية',
            style: TextStyle(
              fontFamily: 'Amiri',
              fontSize: 30,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'تطبيق تقوى — آخر تحديث: 23 ديسمبر 2026',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          for (final (title, body) in _sections)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        body,
                        style: const TextStyle(height: 1.7, fontSize: 15),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
