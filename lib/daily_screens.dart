import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';

import 'daily_model.dart';
import 'foundation.dart';

export 'daily_model.dart' show currentHijriLabel;

final _notifications = FlutterLocalNotificationsPlugin();
String? _alertSignature;
Future<String>? _scheduling;

Future<String?> initializeDailyNotifications({
  required void Function(String?) onSelect,
}) async {
  await _notifications.initialize(
    const InitializationSettings(
      android: AndroidInitializationSettings('ic_stat_prayer'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    ),
    onDidReceiveNotificationResponse: (result) => onSelect(result.payload),
  );
  final initial = await _notifications.getNotificationAppLaunchDetails();
  return initial?.didNotificationLaunchApp == true
      ? initial?.notificationResponse?.payload
      : null;
}

Future<String> syncDailyNotifications(
  TaqwaStore store, {
  bool requestPermissions = false,
}) async {
  final running = _scheduling;
  if (running != null) await running;
  final task = _schedule(store, requestPermissions);
  _scheduling = task;
  try {
    return await task;
  } finally {
    if (identical(_scheduling, task)) _scheduling = null;
  }
}

Future<String> _schedule(TaqwaStore store, bool ask) async {
  final values = store.get<Map<String, dynamic>>('alerts', {});
  final atTime = values['atTime'] == true;
  final before = values['before'] == true;
  final friday = values['friday'] == true;
  if (!atTime && !before && !friday) {
    if (ask || _alertSignature != null) await _notifications.cancelAll();
    _alertSignature = null;
    return 'تنبيهات الصلاة والجمعة متوقفة.';
  }
  final place = dailyPlace(store);
  final zone = dailyPlaceZone(place);
  final now = tz.TZDateTime.now(zone);
  final today = dailyToday(place, now);
  final signature = '${dailyDateKey(today)}|$place|$values';
  if (!ask && signature == _alertSignature) {
    return 'تمّت جدولة التنبيهات على الجهاز.';
  }
  final android = _notifications
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  final ios = _notifications
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();
  if (ask) {
    final allowed = android != null
        ? await android.requestNotificationsPermission()
        : await ios?.requestPermissions(alert: true, badge: false, sound: true);
    if (allowed == false) {
      return 'اسمح لتطبيق تقوى بإرسال الإشعارات من إعدادات الجهاز.';
    }
    if (android != null &&
        await android.canScheduleExactNotifications() == false) {
      await android.requestExactAlarmsPermission();
    }
  }
  final exact = await android?.canScheduleExactNotifications() ?? true;
  final scheduleMode = exact
      ? AndroidScheduleMode.exactAllowWhileIdle
      : AndroidScheduleMode.inexactAllowWhileIdle;
  await _notifications.cancelAll();
  const channel = NotificationDetails(
    android: AndroidNotificationDetails('taqwa-prayer', 'الصلاة والجمعة'),
    iOS: DarwinNotificationDetails(),
  );
  Future<void> schedule(
    int id,
    String title,
    String body,
    DateTime instant,
    String payload, {
    DateTimeComponents? repeat,
  }) async {
    if (!instant.isAfter(now)) return;
    await _notifications.zonedSchedule(
      id,
      title,
      body,
      tz.TZDateTime.from(instant, zone),
      channel,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      androidScheduleMode: scheduleMode,
      payload: payload,
      matchDateTimeComponents: repeat,
    );
  }

  if (friday) {
    final hour = (values['hour'] as int? ?? 8).clamp(0, 23);
    var day = dailyShift(today, (DateTime.friday - today.weekday + 7) % 7);
    var when = tz.TZDateTime(zone, day.year, day.month, day.day, hour);
    if (!when.isAfter(now)) {
      day = dailyShift(day, 7);
      when = tz.TZDateTime(zone, day.year, day.month, day.day, hour);
    }
    await schedule(
      1,
      'تذكير بسورة الكهف',
      'النهارده الجمعة. افتح سورة الكهف واقرأها.',
      when,
      'friday',
      repeat: DateTimeComponents.dayOfWeekAndTime,
    );
  }
  if (atTime || before) {
    var id = 100;
    final days = defaultTargetPlatform == TargetPlatform.iOS ? 6 : 30;
    for (var i = 0; i < days; i++) {
      final times = dailyPrayerTimes(dailyShift(today, i), place);
      for (final p in dailyPrayerIndices) {
        final time = times[p];
        if (time == null) continue;
        final label = dailyPrayerLabels[p];
        if (before) {
          await schedule(
            id++,
            'قربت صلاة $label',
            'باقي خمس دقايق على الصلاة.',
            time.subtract(const Duration(minutes: 5)),
            'prayer',
          );
        }
        if (atTime) {
          await schedule(
            id++,
            'حان وقت صلاة $label',
            'مواقيت الصلاة حسب المدينة المختارة في تقوى.',
            time,
            'prayer',
          );
        }
      }
    }
  }
  _alertSignature = signature;
  if (!exact) {
    return 'التنبيهات مجدولة. اسمح بالمنبّهات الدقيقة من إعدادات أندرويد عشان توصلك في الموعد.';
  }
  return 'تمّت جدولة التنبيهات على الجهاز.';
}

Widget _heading(BuildContext context, String label, [String? subtitle]) =>
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontFamily: 'Amiri',
            fontSize: 32,
            fontWeight: FontWeight.w700,
            color: palette(context).primary,
          ),
        ),
        if (subtitle != null)
          Text(
            subtitle,
            style: TextStyle(color: palette(context).onSurfaceVariant),
          ),
        const SizedBox(height: 12),
      ],
    );

Widget _panel(List<Widget> children) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  ),
);

Widget _picker<T>(
  String label,
  T value,
  Map<T, String> entries,
  ValueChanged<T> onChanged,
) => Padding(
  padding: const EdgeInsets.only(bottom: 8),
  child: DropdownButtonFormField<T>(
    key: ValueKey((label, value)),
    value: value,
    isExpanded: true,
    menuMaxHeight: 380,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final item in entries.entries)
        DropdownMenuItem(
          value: item.key,
          child: Text(item.value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (item) {
      if (item != null) onChanged(item);
    },
  ),
);

class PrayerScreen extends StatefulWidget {
  const PrayerScreen({super.key, this.onSettings, this.onFasting});
  final VoidCallback? onSettings;
  final VoidCallback? onFasting;

  @override
  State<PrayerScreen> createState() => _PrayerScreenState();
}

class _PrayerScreenState extends State<PrayerScreen> {
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final place = dailyPlace(TaqwaScope.of(context).store);
    final today = dailyToday(place);
    final times = dailyPrayerTimes(today, place);
    final now = DateTime.now();
    (int, DateTime)? next;
    for (final date in [today, dailyShift(today, 1)]) {
      final entries = date == today ? times : dailyPrayerTimes(date, place);
      for (final i in dailyPrayerIndices) {
        final time = entries[i];
        if (time != null && time.isAfter(now)) {
          next = (i, time);
          break;
        }
      }
      if (next != null) break;
    }
    final minutes = next?.$2.difference(now).inMinutes ?? 0;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _heading(
          context,
          'مواقيت الصلاة',
          '${place.name} • ${dailyGregorianLabel(today)}',
        ),
        _panel([
          if (next != null)
            Text(
              'الصلاة التالية: ${dailyPrayerLabels[next.$1]} • بعد ${ar(minutes ~/ 60)} س و${ar(minutes % 60)} د',
            ),
          _prayerGrid(context, times, place, highlight: next?.$1),
        ]),
        _panel([
          if (widget.onSettings != null)
            OutlinedButton(
              onPressed: widget.onSettings,
              child: const Text('إعدادات الصلاة والتنبيهات'),
            ),
          if (widget.onFasting != null)
            OutlinedButton(
              onPressed: widget.onFasting,
              child: const Text('تقويم الصيام'),
            ),
          if (place.zone == 'Africa/Cairo')
            TextButton(
              onPressed: () => launchUrl(
                Uri.parse('https://www.esa.gov.eg/praytimes.aspx'),
                mode: LaunchMode.externalApplication,
              ),
              child: const Text('مواقيت هيئة المساحة المصرية'),
            ),
        ]),
      ],
    );
  }
}

Widget _prayerGrid(
  BuildContext context,
  List<DateTime?> times,
  DailyPlace place, {
  int? highlight,
  bool fasting = false,
}) {
  final colors = palette(context);
  return GridView.count(
    crossAxisCount: 2,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    mainAxisSpacing: 8,
    crossAxisSpacing: 8,
    childAspectRatio: 2.4,
    padding: const EdgeInsets.only(top: 9),
    children: [
      for (var i = 0; i < times.length; i++)
        DecoratedBox(
          decoration: BoxDecoration(
            color: i == highlight || (fasting && (i == 0 || i == 4))
                ? colors.primaryContainer
                : colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(dailyPrayerLabels[i]),
              Text(
                dailyTimeLabel(times[i], place),
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 19,
                  color: colors.primary,
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

class HijriScreen extends StatelessWidget {
  const HijriScreen({super.key, required this.onClose});
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final scope = TaqwaScope.of(context);
    final today = dailyToday(dailyPlace(scope.store));
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _heading(
                context,
                'التقويم الهجري',
                '${currentHijriLabel(scope.data, scope.store)} • ${dailyGregorianLabel(today)}',
              ),
            ),
            IconButton.filledTonal(
              onPressed: onClose,
              tooltip: 'إغلاق التقويم الهجري',
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        const _Calendar(),
      ],
    );
  }
}

Color _fastColor(DailyFast reason, bool dark) => Color(switch (reason) {
  DailyFast.whiteDays => dark ? 0xff253950 : 0xffdcebf3,
  DailyFast.weekly => dark ? 0xff254237 : 0xffdfefe4,
  DailyFast.ramadan => dark ? 0xff32284e : 0xffece2f7,
  DailyFast.eid || DailyFast.tashriq => dark ? 0xff4c2b32 : 0xfff8dfdf,
  _ => dark ? 0xff49391d : 0xfffaebcf,
});

class _Calendar extends StatelessWidget {
  const _Calendar();

  @override
  Widget build(BuildContext context) {
    final scope = TaqwaScope.of(context);
    final place = dailyPlace(scope.store);
    final today = dailyToday(place);
    final date = dailySelectedDate(scope.store, today);
    final adjustment = dailyAdjustment(scope.store);
    final month = dailyHijriMonth(scope.data, date, adjustment);
    if (month == null) return const Text('التاريخ غير متاح.');
    final colors = palette(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final times = dailyPrayerTimes(date, place);
    final selectedFast = dailyFast(date, month);
    final leading = (month.first.weekday + 1) % 7;
    void select(DateTime value) {
      if (dailySupported(value)) {
        unawaited(scope.store.put('calendar-date', dailyDateKey(value)));
      }
    }

    return _panel([
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton.filledTonal(
            onPressed: () => select(dailyShift(month.first, -1)),
            icon: const Icon(Icons.chevron_right),
            tooltip: 'الشهر الهجري السابق',
          ),
          Flexible(
            child: Text(
              month.title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Amiri',
                fontWeight: FontWeight.w700,
                fontSize: 24,
              ),
            ),
          ),
          IconButton.filledTonal(
            onPressed: () => select(dailyShift(month.first, month.days)),
            icon: const Icon(Icons.chevron_left),
            tooltip: 'الشهر الهجري التالي',
          ),
        ],
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final reason in [
            DailyFast.whiteDays,
            DailyFast.weekly,
            DailyFast.ramadan,
            DailyFast.eid,
          ])
            Chip(
              label: Text(reason.label, style: const TextStyle(fontSize: 11)),
              side: BorderSide.none,
              backgroundColor: _fastColor(reason, dark),
            ),
        ],
      ),
      Row(
        children: [
          for (final day in ['س', 'ح', 'ن', 'ث', 'ر', 'خ', 'ج'])
            Expanded(child: Center(child: Text(day))),
        ],
      ),
      const SizedBox(height: 5),
      GridView.count(
        crossAxisCount: 7,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
        children: [
          for (var i = 0; i < leading; i++) const SizedBox.shrink(),
          for (var i = 0; i < month.days; i++)
            Builder(
              builder: (context) {
                final day = dailyShift(month.first, i);
                final active = date == day;
                final reason = dailyFast(day, month);
                return Semantics(
                  selected: active,
                  label: month.label(day),
                  child: Material(
                    borderRadius: BorderRadius.circular(8),
                    color: active
                        ? colors.primary
                        : (reason == null
                              ? colors.surfaceContainerHighest
                              : _fastColor(reason, dark)),
                    shape: null,
                    child: InkWell(
                      onTap: () => select(day),
                      borderRadius: BorderRadius.circular(8),
                      child: Center(
                        child: Text(
                          ar(i + 1),
                          style: TextStyle(
                            color: active ? colors.onPrimary : colors.onSurface,
                            decoration: today == day
                                ? TextDecoration.underline
                                : null,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
      const SizedBox(height: 9),
      Text(
        month.label(date),
        style: TextStyle(color: colors.primary, fontWeight: FontWeight.w800),
      ),
      Text(
        dailyGregorianLabel(date) +
            (selectedFast == null ? '' : ' • ${selectedFast.label}'),
      ),
      Text(
        'الفجر ${dailyTimeLabel(times[0], place)}  •  المغرب ${dailyTimeLabel(times[4], place)}',
      ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          onPressed: () => unawaited(scope.store.put('calendar-date', '')),
          child: const Text('العودة إلى اليوم'),
        ),
      ),
    ]);
  }
}

class FastingScreen extends StatelessWidget {
  const FastingScreen({super.key, this.onSettings, this.onHadith});
  final VoidCallback? onSettings;
  final void Function(int)? onHadith;

  @override
  Widget build(BuildContext context) {
    final scope = TaqwaScope.of(context);
    final place = dailyPlace(scope.store);
    final date = dailySelectedDate(scope.store, dailyToday(place));
    final times = dailyPrayerTimes(date, place);
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _heading(context, 'تقويم الصيام', dailyGregorianLabel(date)),
        const _Calendar(),
        _panel([
          Text(
            'مواقيت ${place.name}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          _prayerGrid(context, times, place, fasting: true),
          if (onSettings != null)
            TextButton(
              onPressed: onSettings,
              child: const Text('إعدادات الموقع والتاريخ'),
            ),
        ]),
        _panel([
          const Text(
            'جدول المواقيت الميلادي',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          Wrap(
            spacing: 5,
            children: [
              for (final (label, change) in const [
                ('الشهر السابق', -1),
                ('الشهر التالي', 1),
              ])
                TextButton(
                  onPressed: () {
                    final selected = DateTime.utc(
                      date.year,
                      date.month + change,
                    );
                    if (dailySupported(selected)) {
                      unawaited(
                        scope.store.put(
                          'calendar-date',
                          dailyDateKey(selected),
                        ),
                      );
                    }
                  },
                  child: Text(label),
                ),
              TextButton(
                onPressed: () =>
                    unawaited(scope.store.put('calendar-date', '')),
                child: const Text('اليوم'),
              ),
            ],
          ),
          ExpansionTile(
            title: Text(
              '${dailyGregorianMonths[date.month - 1]} ${ar(date.year)} • الفجر والمغرب',
            ),
            children: [
              for (
                var i = 1;
                i <= DateUtils.getDaysInMonth(date.year, date.month);
                i++
              )
                Builder(
                  builder: (context) {
                    final day = DateTime.utc(date.year, date.month, i);
                    final daily = dailyPrayerTimes(day, place);
                    return ListTile(
                      dense: true,
                      title: Text(dailyGregorianLabel(day)),
                      subtitle: Text(
                        'الفجر ${dailyTimeLabel(daily[0], place)} • المغرب ${dailyTimeLabel(daily[4], place)}',
                      ),
                    );
                  },
                ),
            ],
          ),
        ]),
        _heading(context, 'مناسبات الصيام في السنة'),
        for (final (label, description, hadith) in const [
          (
            'الأيام البيض',
            'الثالث عشر والرابع عشر والخامس عشر من الشهر الهجري.',
            10108,
          ),
          ('الاثنين والخميس', 'يومان من كل أسبوع.', 5908),
          ('ستة أيام من شوال', 'أي ستة أيام من شوال بعد يوم عيد الفطر.', 65523),
          ('يوم عرفة', 'التاسع من ذي الحجة. يُستحب صيامه لغير الحاج.', 65874),
          ('تاسوعاء وعاشوراء', 'اليومان التاسع والعاشر من محرّم.', null),
          (
            'العيدان وأيام التشريق',
            'عيد الفطر وأول أيام عيد الأضحى، ثم أيام التشريق ١١–١٣ من ذي الحجة.',
            65518,
          ),
        ])
          _panel([
            Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
            Text(description),
            if (onHadith != null && hadith != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => onHadith!(hadith),
                  child: const Text('الحديث والشرح'),
                ),
              ),
          ]),
      ],
    );
  }
}

class QiblaScreen extends StatefulWidget {
  const QiblaScreen({super.key});
  @override
  State<QiblaScreen> createState() => _QiblaScreenState();
}

class _QiblaScreenState extends State<QiblaScreen> {
  double? _headingAngle;
  double _declination = 0;
  StreamSubscription<CompassEvent>? _subscription;
  DailyPlace? _place;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final place = dailyPlace(TaqwaScope.of(context).store);
    if (_place != place) {
      _place = place;
      unawaited(_start(place));
    }
  }

  Future<void> _start(DailyPlace place) async {
    await _subscription?.cancel();
    if (!mounted) return;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        _declination =
            await const MethodChannel(
              'org.mishkat.app/compass',
            ).invokeMethod<double>('declination', {
              'latitude': place.latitude,
              'longitude': place.longitude,
            }) ??
            0;
      }
      if (!mounted || _place != place) return;
      _subscription = FlutterCompass.events?.listen(
        (reading) {
          if (mounted) setState(() => _headingAngle = reading.heading);
        },
        onError: (Object _) {
          if (mounted) setState(() => _headingAngle = null);
        },
      );
    } on Exception {
      if (mounted) setState(() => _headingAngle = null);
    }
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final place = dailyPlace(TaqwaScope.of(context).store);
    final qibla = dailyQibla(place);
    final angle =
        (qibla - (_headingAngle == null ? 0 : _headingAngle! + _declination)) *
        math.pi /
        180;
    final colors = palette(context);
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _heading(context, 'اتجاه القبلة', place.name),
        _panel([
          Center(
            child: Container(
              width: 175,
              height: 175,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.surfaceContainerHighest,
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (_headingAngle == null)
                    const Positioned(top: 8, child: Text('N')),
                  Transform.rotate(
                    angle: angle,
                    child: Align(
                      alignment: const Alignment(0, -.55),
                      child: Icon(Icons.north, size: 73, color: colors.primary),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '${ar(qibla.round() % 360)}° من الشمال الحقيقي',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          Text(
            _headingAngle == null
                ? 'قراءة البوصلة غير متاحة. الاتجاه المكتوب محسوب من الشمال الحقيقي.'
                : 'البوصلة شغّالة. أمسك الهاتف أفقيًا وابتعد عن المعادن.',
          ),
        ]),
      ],
    );
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Future<Map<String, dynamic>>? _directory;
  final _manual = GlobalKey<FormState>();
  List<dynamic>? _coordinates;
  Map<String, dynamic>? _alerts;
  bool _locating = false;
  bool _saving = false;
  String _locationStatus = '';
  String _alertStatus = 'اختَر التنبيهات واضغط حفظ.';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = TaqwaScope.of(context);
    _directory ??= scope.data.load('places');
    _alerts ??= {...scope.store.get<Map<String, dynamic>>('alerts', {})};
    _coordinates ??= [...dailyCustomPlace(scope.store)];
  }

  Future<void> _saveLocation(
    TaqwaStore store, {
    Map<String, dynamic>? record,
    List<dynamic>? custom,
  }) async {
    if (record != null) await store.put('world-place', record);
    if (custom != null) await store.put('location', custom);
    await store.put('city', record == null ? 'custom' : 'world');
    await store.put('method', '');
    await store.put('calendar-date', '');
    try {
      await syncDailyNotifications(store);
    } on Exception catch (error) {
      debugPrint('تعذّر تحديث التنبيهات بعد اختيار الموقع: $error');
    }
  }

  Future<void> _locate(
    TaqwaStore store,
    Map<dynamic, dynamic> countries,
  ) async {
    setState(() {
      _locating = true;
      _locationStatus = 'جارٍ تحديد موقعك من الهاتف…';
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw StateError('location disabled');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw StateError('location permission denied');
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          timeLimit: Duration(seconds: 20),
        ),
      );
      final city = dailyNearestCity(
        countries,
        position.latitude,
        position.longitude,
      );
      if (city == null) throw StateError('city not found');
      if (!mounted) return;
      await _saveLocation(
        store,
        record: dailyCityRecord(
          countries,
          city,
          latitude: position.latitude,
          longitude: position.longitude,
        ),
      );
      if (mounted) {
        setState(
          () => _locationStatus =
              'اتحسبت المواقيت من إحداثياتك، واتعرض اسم أقرب مدينة.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _locationStatus =
              'تعذّر تحديد الموقع. اختار المدينة يدويًا أو راجع إذن الموقع.',
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Widget _locationFields(
    TaqwaStore store,
    DailyPlace place,
    Map<dynamic, dynamic> countries,
  ) {
    final mode = store.get('city', '0');
    final persisted = store.get<Map<String, dynamic>>('world-place', {});
    final closest = mode == 'world' || mode == 'custom'
        ? null
        : dailyNearestCity(countries, place.latitude, place.longitude);
    final availableCountries = <String, String>{
      for (final entry in countries.entries)
        if (entry.value['preferred'] != null)
          entry.key as String: entry.value['name'] as String,
    };
    Map<String, String> sort(Map<String, String> value) => Map.fromEntries(
      value.entries.toList()..sort((a, b) => a.value.compareTo(b.value)),
    );
    final country = mode == 'custom'
        ? 'custom'
        : (closest?.country ?? persisted['country']?.toString() ?? 'EG');
    final countryData = countries[country] as Map?;
    final regions = countryData?['regions'] as Map? ?? {};
    final initialRegion = closest?.region ?? persisted['region']?.toString();
    final region = regions.containsKey(initialRegion)
        ? initialRegion!
        : countryData?['preferred']?.toString();
    final cities = (regions[region]?['cities'] as List? ?? [])
        .cast<List<dynamic>>();
    final initialCity = closest?.item[0] ?? persisted['id'];
    final current =
        cities.where((city) => city[0] == initialCity).firstOrNull ??
        cities.firstOrNull;
    void choose(String c, String r, List<dynamic> entry) {
      unawaited(
        _saveLocation(
          store,
          record: dailyCityRecord(countries, (
            country: c,
            region: r,
            item: entry,
          )),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _picker(
          'الدولة',
          country,
          {...sort(availableCountries), 'custom': 'إحداثيات يدوية'},
          (code) {
            if (code == 'custom') {
              unawaited(_saveLocation(store));
              return;
            }
            final details = countries[code];
            final preferred = details['preferred'] as String;
            choose(
              code,
              preferred,
              details['regions'][preferred]['cities'][0] as List<dynamic>,
            );
          },
        ),
        if (region != null && regions.isNotEmpty && current != null) ...[
          _picker(
            country == 'EG' ? 'المحافظة' : 'المنطقة',
            region,
            sort({
              for (final r in regions.entries)
                r.key as String: r.value['name']?.toString() ?? 'منطقة أخرى',
            }),
            (r) => choose(country, r, regions[r]['cities'][0] as List<dynamic>),
          ),
          _picker(
            'المدينة',
            current[0].toString(),
            sort({
              for (final city in cities) city[0].toString(): city[1].toString(),
            }),
            (id) => choose(
              country,
              region,
              cities.firstWhere((city) => city[0].toString() == id),
            ),
          ),
        ],
        if (mode == 'custom') _manualForm(store),
        OutlinedButton.icon(
          onPressed: _locating ? null : () => _locate(store, countries),
          icon: const Icon(Icons.my_location),
          label: const Text('استخدم موقعي'),
        ),
        const SizedBox(height: 10),
        if (_locationStatus.isNotEmpty)
          Semantics(liveRegion: true, child: Text(_locationStatus)),
      ],
    );
  }

  Widget _manualForm(TaqwaStore store) {
    final fields = _coordinates!;
    return Form(
      key: _manual,
      child: Column(
        children: [
          for (final (index, label, limit) in const [
            (0, 'خط العرض', 89.9),
            (1, 'خط الطول', 180.0),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextFormField(
                initialValue: fields[index].toString(),
                textDirection: TextDirection.ltr,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: InputDecoration(labelText: label),
                validator: (value) {
                  final n = double.tryParse(normalizeArabic(value ?? ''));
                  return n == null || !n.isFinite || n.abs() > limit
                      ? 'أدخل إحداثيًا صالحًا'
                      : null;
                },
                onSaved: (value) =>
                    fields[index] = double.parse(normalizeArabic(value!)),
              ),
            ),
          TextFormField(
            initialValue: fields[2].toString(),
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              labelText: 'المنطقة الزمنية',
              hintText: 'Africa/Cairo',
            ),
            validator: (value) => dailyZone(value?.trim() ?? '') == null
                ? 'أدخل منطقة زمنية صالحة'
                : null,
            onSaved: (value) => fields[2] = value!.trim(),
          ),
          FilledButton.tonal(
            onPressed: () {
              if (!_manual.currentState!.validate()) return;
              _manual.currentState!.save();
              unawaited(_saveLocation(store, custom: [...fields]));
            },
            child: const Text('حفظ الموقع'),
          ),
        ],
      ),
    );
  }

  Widget _alertPanel(TaqwaStore store) {
    final fields = _alerts!;
    return _panel([
      const Text(
        'تنبيهات الصلاة والجمعة',
        style: TextStyle(
          fontFamily: 'Amiri',
          fontSize: 24,
          fontWeight: FontWeight.w700,
        ),
      ),
      for (final (key, label) in const [
        ('atTime', 'عند دخول وقت كل صلاة'),
        ('before', 'قبل كل صلاة بخمس دقائق'),
        ('friday', 'صباح كل جمعة لقراءة سورة الكهف'),
      ])
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          value: fields[key] == true,
          onChanged: (enabled) => setState(() => fields[key] = enabled == true),
        ),
      if (fields['friday'] == true)
        _picker(
          'وقت تذكير الجمعة',
          fields['hour'] as int? ?? 8,
          {for (var i = 7; i <= 10; i++) i: '${ar(i)} صباحًا'},
          (hour) => setState(() => fields['hour'] = hour),
        ),
      FilledButton(
        onPressed: _saving
            ? null
            : () async {
                setState(() {
                  _saving = true;
                  _alertStatus = 'جارٍ جدولة التنبيهات…';
                });
                try {
                  await store.put('alerts', {...fields});
                  final status = await syncDailyNotifications(
                    store,
                    requestPermissions: true,
                  );
                  if (mounted) setState(() => _alertStatus = status);
                } on Exception {
                  if (mounted) {
                    setState(
                      () => _alertStatus =
                          'تعذّرت جدولة التنبيهات. راجع إعدادات الجهاز وجرّب مرة تانية.',
                    );
                  }
                } finally {
                  if (mounted) setState(() => _saving = false);
                }
              },
        child: const Text('حفظ إعدادات التنبيهات'),
      ),
      Semantics(liveRegion: true, child: Text(_alertStatus)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final scope = TaqwaScope.of(context);
    final store = scope.store;
    final place = dailyPlace(store);
    final today = dailyToday(place);
    final date = dailySelectedDate(store, today);
    final dateLabel = dailyHijriMonth(
      scope.data,
      date,
      dailyAdjustment(store),
    )?.label(date);
    final local = tz.TZDateTime.now(dailyPlaceZone(place));
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _heading(context, 'الإعدادات'),
        _panel([
          const Text(
            'الموقع والتوقيت',
            style: TextStyle(
              fontFamily: 'Amiri',
              fontSize: 24,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text('التوقيت المحلي حسب المدينة • ${local.timeZoneName}'),
          const SizedBox(height: 8),
          FutureBuilder<Map<String, dynamic>>(
            future: _directory,
            builder: (context, snapshot) {
              if (snapshot.hasError) return const Text('تعذّر فتح دليل المدن.');
              if (!snapshot.hasData) return const LinearProgressIndicator();
              return _locationFields(
                store,
                place,
                snapshot.data!['countries'] as Map,
              );
            },
          ),
          const SizedBox(height: 12),
          _picker(
            'طريقة حساب مواقيت الصلاة',
            store.get('method', ''),
            dailyMethods,
            (method) async {
              await store.put('method', method);
              try {
                await syncDailyNotifications(store);
              } on Exception catch (error) {
                debugPrint(
                  'تعذّر تحديث التنبيهات بعد تغيير طريقة الحساب: $error',
                );
              }
            },
          ),
        ]),
        _panel([
          const Text(
            'التاريخ والتقويم الهجري',
            style: TextStyle(
              fontFamily: 'Amiri',
              fontSize: 24,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.calendar_month_outlined),
            label: Text('تاريخ العرض • ${dailyGregorianLabel(date)}'),
            onPressed: () async {
              final selected = await showDatePicker(
                context: context,
                initialDate: date,
                firstDate: DateTime(2023),
                lastDate: DateTime(2099, 12, 31),
              );
              if (selected != null) {
                await store.put('calendar-date', dailyDateKey(selected));
              }
            },
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _picker(
              'ضبط التاريخ الهجري',
              dailyAdjustment(store),
              const {
                -2: 'ناقص يومين',
                -1: 'ناقص يوم',
                0: 'أم القرى',
                1: 'زائد يوم',
                2: 'زائد يومين',
              },
              (value) => unawaited(store.put('adjustment', value)),
            ),
          ),
          if (dateLabel != null) ...[
            const SizedBox(height: 8),
            Text(dateLabel),
          ],
        ]),
        _alertPanel(store),
      ],
    );
  }
}
