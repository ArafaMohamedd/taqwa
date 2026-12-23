import 'dart:math' as math;

import 'package:adhan/adhan.dart';
import 'package:timezone/timezone.dart' as tz;

import 'foundation.dart';

const dailyPrayerLabels = [
  'الفجر',
  'الشروق',
  'الظهر',
  'العصر',
  'المغرب',
  'العشاء',
];
const dailyPrayerIndices = [0, 2, 3, 4, 5];

const dailyMethods = <String, String>{
  '': 'تلقائي حسب الدولة',
  'Egyptian': 'طريقة الهيئة المصرية للمساحة',
  'MuslimWorldLeague': 'رابطة العالم الإسلامي',
  'UmmAlQura': 'أم القرى',
  'Dubai': 'دبي',
  'NorthAmerica': 'أمريكا الشمالية',
  'Karachi': 'جامعة العلوم الإسلامية، كراتشي',
  'Turkey': 'رئاسة الشؤون الدينية التركية',
  'Singapore': 'المجلس الإسلامي في سنغافورة',
  'Qatar': 'قطر',
  'Kuwait': 'الكويت',
  'Tehran': 'معهد الجيوفيزياء في طهران',
};

const _methodsByCountry = {
  'EG': 'Egyptian',
  'SA': 'UmmAlQura',
  'AE': 'Dubai',
  'QA': 'Qatar',
  'KW': 'Kuwait',
  'US': 'NorthAmerica',
  'CA': 'NorthAmerica',
  'TR': 'Turkey',
  'PK': 'Karachi',
  'SG': 'Singapore',
  'IR': 'Tehran',
};

const _zoneAliases = {
  'Europe/Kyiv': 'Europe/Kiev',
  'Asia/Kolkata': 'Asia/Calcutta',
  'Asia/Yangon': 'Asia/Rangoon',
  'Asia/Ho_Chi_Minh': 'Asia/Saigon',
  'Pacific/Chuuk': 'Pacific/Truk',
  'Pacific/Pohnpei': 'Pacific/Ponape',
};

tz.Location? dailyZone(String name) {
  try {
    return tz.getLocation(name);
  } on tz.LocationNotFoundException {
    final alias = _zoneAliases[name];
    return alias == null ? null : dailyZone(alias);
  }
}

typedef DailyPlace = ({
  String name,
  double latitude,
  double longitude,
  String zone,
  String method,
});

const _cities = <DailyPlace>[
  (
    name: 'القاهرة',
    latitude: 30.0444,
    longitude: 31.2357,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'الإسكندرية',
    latitude: 31.2001,
    longitude: 29.9187,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'الجيزة',
    latitude: 30.0131,
    longitude: 31.2089,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'المنصورة',
    latitude: 31.0409,
    longitude: 31.3785,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'طنطا',
    latitude: 30.7865,
    longitude: 31.0004,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'بورسعيد',
    latitude: 31.2653,
    longitude: 32.3019,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'السويس',
    latitude: 29.9668,
    longitude: 32.5498,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'الإسماعيلية',
    latitude: 30.5965,
    longitude: 32.2715,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'دمياط',
    latitude: 31.4175,
    longitude: 31.8144,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'الزقازيق',
    latitude: 30.5877,
    longitude: 31.502,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'الفيوم',
    latitude: 29.3084,
    longitude: 30.8428,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'بني سويف',
    latitude: 29.0661,
    longitude: 31.0994,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'المنيا',
    latitude: 28.1099,
    longitude: 30.7503,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'أسيوط',
    latitude: 27.1809,
    longitude: 31.1837,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'سوهاج',
    latitude: 26.5591,
    longitude: 31.6957,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'قنا',
    latitude: 26.1551,
    longitude: 32.716,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'الأقصر',
    latitude: 25.6872,
    longitude: 32.6396,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'أسوان',
    latitude: 24.0889,
    longitude: 32.8998,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'مطروح',
    latitude: 31.3543,
    longitude: 27.2373,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'الغردقة',
    latitude: 27.2579,
    longitude: 33.8116,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'العريش',
    latitude: 31.1316,
    longitude: 33.7984,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'شرم الشيخ',
    latitude: 27.9158,
    longitude: 34.33,
    zone: 'Africa/Cairo',
    method: 'Egyptian',
  ),
  (
    name: 'مكة المكرمة',
    latitude: 21.4225,
    longitude: 39.8262,
    zone: 'Asia/Riyadh',
    method: 'UmmAlQura',
  ),
  (
    name: 'الرياض',
    latitude: 24.7136,
    longitude: 46.6753,
    zone: 'Asia/Riyadh',
    method: 'UmmAlQura',
  ),
  (
    name: 'أبوظبي',
    latitude: 24.4539,
    longitude: 54.3773,
    zone: 'Asia/Dubai',
    method: 'Dubai',
  ),
  (
    name: 'لندن',
    latitude: 51.5074,
    longitude: -0.1278,
    zone: 'Europe/London',
    method: 'MuslimWorldLeague',
  ),
];

List<dynamic> dailyCustomPlace(TaqwaStore store) =>
    store.get<List<dynamic>>('location', [30.0444, 31.2357, 'Africa/Cairo']);

DailyPlace dailyPlace(TaqwaStore store) {
  final mode = store.get('city', '0');
  final world = store.get('world-place', <String, dynamic>{});
  final legacyIndex = int.tryParse(mode) ?? 0;
  var place = _cities[legacyIndex.clamp(0, _cities.length - 1)];
  if (mode == 'world' &&
      world['latitude'] is num &&
      world['longitude'] is num) {
    place = (
      name: world['name'] as String,
      latitude: (world['latitude'] as num).toDouble(),
      longitude: (world['longitude'] as num).toDouble(),
      zone: world['zone'] as String,
      method: world['method'] as String? ?? 'MuslimWorldLeague',
    );
  } else if (mode == 'custom') {
    final custom = dailyCustomPlace(store);
    place = (
      name: 'الإحداثيات اليدوية',
      latitude: (custom[0] as num).toDouble(),
      longitude: (custom[1] as num).toDouble(),
      zone: custom[2] as String,
      method: 'Egyptian',
    );
  }
  final override = store.get('method', '');
  return (
    name: place.name,
    latitude: place.latitude,
    longitude: place.longitude,
    zone: place.zone,
    method: override.isEmpty ? place.method : override,
  );
}

tz.Location dailyPlaceZone(DailyPlace place) =>
    dailyZone(place.zone) ?? dailyZone('Africa/Cairo') ?? tz.UTC;

DateTime dailyToday(DailyPlace place, [DateTime? instant]) {
  final local = tz.TZDateTime.from(
    instant ?? DateTime.now(),
    dailyPlaceZone(place),
  );
  return DateTime.utc(local.year, local.month, local.day);
}

DateTime dailyShift(DateTime date, int days) =>
    DateTime.utc(date.year, date.month, date.day + days);

bool dailySupported(DateTime date) => date.year >= 2023 && date.year <= 2099;

DateTime dailySelectedDate(TaqwaStore store, DateTime today) {
  final value = DateTime.tryParse(store.get('calendar-date', ''));
  return value != null && dailySupported(value) ? dailyShift(value, 0) : today;
}

String dailyDateKey(DateTime date) => date.toIso8601String().split('T').first;

const dailyGregorianMonths = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];
const dailyWeekdays = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];

String dailyGregorianLabel(DateTime date) =>
    '${dailyWeekdays[date.weekday - 1]}، ${ar(date.day)} ${dailyGregorianMonths[date.month - 1]} ${ar(date.year)}';

CalculationParameters _parameters(String method) => switch (method) {
  'Egyptian' => CalculationMethod.egyptian.getParameters(),
  'UmmAlQura' => CalculationMethod.umm_al_qura.getParameters(),
  'Dubai' => CalculationMethod.dubai.getParameters(),
  'NorthAmerica' => CalculationMethod.north_america.getParameters(),
  'Karachi' => CalculationMethod.karachi.getParameters(),
  'Turkey' => CalculationMethod.turkey.getParameters(),
  'Singapore' => CalculationMethod.singapore.getParameters(),
  'Qatar' => CalculationMethod.qatar.getParameters(),
  'Kuwait' => CalculationMethod.kuwait.getParameters(),
  'Tehran' => CalculationMethod.tehran.getParameters(),
  _ => CalculationMethod.muslim_world_league.getParameters(),
};

List<DateTime?> dailyPrayerTimes(DateTime date, DailyPlace place) {
  try {
    final times = PrayerTimes.utc(
      Coordinates(place.latitude, place.longitude),
      DateComponents(date.year, date.month, date.day),
      _parameters(place.method),
    );
    return [
      times.fajr,
      times.sunrise,
      times.dhuhr,
      times.asr,
      times.maghrib,
      times.isha,
    ];
  } catch (_) {
    // Some dates at polar latitudes have no valid sunrise or sunset.
    return List.filled(dailyPrayerLabels.length, null);
  }
}

String dailyTimeLabel(DateTime? instant, DailyPlace place) {
  if (instant == null) return '—';
  final local = tz.TZDateTime.from(instant, dailyPlaceZone(place));
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}

double dailyQibla(DailyPlace place) =>
    Qibla(Coordinates(place.latitude, place.longitude)).direction % 360;

typedef DailyCity = ({String country, String region, List<dynamic> item});

DailyCity? dailyNearestCity(
  Map<dynamic, dynamic> countries,
  double latitude,
  double longitude,
) {
  const radians = math.pi / 180;
  final locationCos = math.cos(latitude * radians);
  var best = double.infinity;
  DailyCity? closest;
  for (final country in countries.entries) {
    final regions = country.value['regions'] as Map;
    for (final region in regions.entries) {
      final cities = region.value['cities'] as List;
      for (final item in cities.cast<List<dynamic>>()) {
        final north = math.sin((item[2] - latitude) * radians / 2);
        final east = math.sin((item[3] - longitude) * radians / 2);
        final distance =
            north * north +
            locationCos * math.cos(item[2] * radians) * east * east;
        if (distance < best) {
          best = distance;
          closest = (
            country: country.key as String,
            region: region.key as String,
            item: item,
          );
        }
      }
    }
  }
  return closest;
}

Map<String, dynamic> dailyCityRecord(
  Map<dynamic, dynamic> countries,
  DailyCity city, {
  double? latitude,
  double? longitude,
}) {
  final country = countries[city.country] as Map;
  final region = country['regions'][city.region] as Map;
  final names = <String>{
    city.item[1] as String,
    region['name'] as String,
    country['name'] as String,
  };
  return {
    'country': city.country,
    'region': city.region,
    'id': city.item[0],
    'name': names.where((name) => name.isNotEmpty).join('، '),
    'latitude': latitude ?? city.item[2],
    'longitude': longitude ?? city.item[3],
    'zone': city.item[4],
    'method': _methodsByCountry[city.country] ?? 'MuslimWorldLeague',
  };
}

const _hijriNames = [
  'محرم',
  'صفر',
  'ربيع الأول',
  'ربيع الآخر',
  'جمادى الأولى',
  'جمادى الآخرة',
  'رجب',
  'شعبان',
  'رمضان',
  'شوال',
  'ذو القعدة',
  'ذو الحجة',
];

class DailyHijriMonth {
  const DailyHijriMonth(this.first, this.days, this.year, this.month);

  final DateTime first;
  final int days;
  final int year;
  final int month;

  String get title => '${_hijriNames[month - 1]} ${ar(year)} هـ';

  String label(DateTime date) =>
      '${ar(date.difference(first).inDays + 1)} $title';
}

DailyHijriMonth? dailyHijriMonth(
  TaqwaData data,
  DateTime civil,
  int adjustment,
) {
  final rows = data.hijriMonths;
  final key = dailyDateKey(dailyShift(civil, adjustment));
  var low = 0;
  var high = rows.length;
  while (low < high) {
    final middle = (low + high) ~/ 2;
    if ((rows[middle][0] as String).compareTo(key) <= 0) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  if (low == 0 || low >= rows.length) return null;
  final row = rows[low - 1];
  final first = dailyShift(DateTime.parse(row[0] as String), -adjustment);
  final next = dailyShift(DateTime.parse(rows[low][0] as String), -adjustment);
  return DailyHijriMonth(
    first,
    next.difference(first).inDays,
    row[1] as int,
    row[2] as int,
  );
}

int dailyAdjustment(TaqwaStore store) =>
    store.get('adjustment', 0).clamp(-2, 2);

String currentHijriLabel(TaqwaData data, TaqwaStore store) {
  final today = dailyToday(dailyPlace(store));
  return dailyHijriMonth(data, today, dailyAdjustment(store))?.label(today) ??
      '';
}

enum DailyFast {
  whiteDays('الأيام البيض'),
  weekly('الاثنين والخميس'),
  arafah('يوم عرفة'),
  tasua('تاسوعاء'),
  ashura('عاشوراء'),
  ramadan('رمضان'),
  eid('عيد'),
  tashriq('أيام التشريق');

  const DailyFast(this.label);
  final String label;
}

DailyFast? dailyFast(DateTime date, DailyHijriMonth? hijri) {
  if (hijri != null) {
    final day = date.difference(hijri.first).inDays + 1;
    final month = hijri.month;
    if ((month == 10 && day == 1) || (month == 12 && day == 10)) {
      return DailyFast.eid;
    }
    if (month == 12 && day >= 11 && day <= 13) return DailyFast.tashriq;
    if (month == 9) return DailyFast.ramadan;
    if (month == 12 && day == 9) return DailyFast.arafah;
    if (month == 1 && day == 10) return DailyFast.ashura;
    if (month == 1 && day == 9) return DailyFast.tasua;
    if (day >= 13 && day <= 15) return DailyFast.whiteDays;
  }
  return date.weekday == DateTime.monday || date.weekday == DateTime.thursday
      ? DailyFast.weekly
      : null;
}
