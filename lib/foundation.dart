import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

typedef OpenReader =
    void Function(int surah, int verse, {required bool inWird});

final _westernDigits = RegExp(r'\d');
final _arabicMarks = RegExp(
  '[\\u0610-\\u061a\\u064b-\\u065f\\u0670\\u06d6-\\u06edـ]',
);
final _alefVariants = RegExp('[أإآٱ]');
final _arabicDigits = RegExp('[٠-٩]');

String ar(Object value) {
  const digits = '٠١٢٣٤٥٦٧٨٩';
  return value.toString().replaceAllMapped(_westernDigits, (match) {
    return digits[int.parse(match[0]!)];
  });
}

String normalizeArabic(String value) => value
    .replaceAll(_arabicMarks, '')
    .replaceAll(_alefVariants, 'ا')
    .replaceAll('ى', 'ي')
    .replaceAllMapped(
      _arabicDigits,
      (m) => '٠١٢٣٤٥٦٧٨٩'.indexOf(m[0]!).toString(),
    )
    .trim()
    .toLowerCase();

class TaqwaData {
  TaqwaData(this.quran, this.hijriMonths);

  static Future<TaqwaData> open() async {
    final contents = await Future.wait([
      rootBundle.loadString('assets/data/quran.json'),
      rootBundle.loadString('assets/data/hijri-months.json'),
    ]);
    final quran = await compute(
      _decodeDataset,
      contents[0],
      debugLabel: 'taqwa-quran',
    );
    return TaqwaData(quran, jsonDecode(contents[1]) as List<dynamic>);
  }

  final Map<String, dynamic> quran;
  final List<dynamic> hijriMonths;
  final Map<String, Future<Map<String, dynamic>>> _datasets = {};
  List<dynamic> get chapters => quran['chapters'] as List<dynamic>;
  List<dynamic> get pages => quran['pages'] as List<dynamic>;
  List<dynamic> get juz => quran['juz'] as List<dynamic>;

  Future<Map<String, dynamic>> load(String name) => _datasets.putIfAbsent(
    name,
    () async {
      try {
        final source = await rootBundle.loadString('assets/data/$name.json');
        return await compute(_decodeDataset, source, debugLabel: 'taqwa-$name');
      } catch (_) {
        _datasets.remove(name);
        rethrow;
      }
    },
  );
}

Map<String, dynamic> _decodeDataset(String source) =>
    jsonDecode(source) as Map<String, dynamic>;

class TaqwaStore extends ChangeNotifier {
  TaqwaStore(this._preferences);

  final SharedPreferences _preferences;
  final Map<String, Object?> _values = {};
  late final _theme = ValueNotifier(get('theme', 'light'));
  ValueListenable<String> get theme => _theme;

  T get<T>(String key, T fallback) {
    if (!_values.containsKey(key)) {
      final saved = _preferences.getString('taqwa-$key');
      if (saved == null) return fallback;
      try {
        _values[key] = jsonDecode(saved);
      } on FormatException {
        return fallback;
      }
    }
    final value = _values[key];
    return value is T && value != null ? value : fallback;
  }

  Future<void> put(String key, Object? value, {bool notify = true}) async {
    final encoded = jsonEncode(value);
    if (_preferences.getString('taqwa-$key') == encoded) return;
    _values[key] = value;
    final pending = _preferences.setString('taqwa-$key', encoded);
    if (key == 'theme') _theme.value = get('theme', 'light');
    if (notify) notifyListeners();
    await pending;
  }

  @override
  void dispose() {
    _theme.dispose();
    super.dispose();
  }
}

class TaqwaScope extends InheritedNotifier<TaqwaStore> {
  const TaqwaScope({
    super.key,
    required this.data,
    required this.store,
    required super.child,
  }) : super(notifier: store);

  final TaqwaData data;
  final TaqwaStore store;

  static TaqwaScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TaqwaScope>()!;

  /// Reads the scope without subscribing the caller to store notifications.
  static TaqwaScope read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<TaqwaScope>()!;
}

DateTime localCivilDate(TaqwaStore store, [DateTime? instant]) {
  String zone = 'Africa/Cairo';
  final mode = store.get<String>('city', '0');
  if (mode == 'world') {
    zone =
        store
            .get<Map<String, dynamic>>('world-place', {})['zone']
            ?.toString() ??
        zone;
  } else if (mode == 'custom') {
    final coordinates = store.get<List<dynamic>>('location', []);
    if (coordinates.length > 2) zone = coordinates[2].toString();
  } else {
    zone =
        const {
          '22': 'Asia/Riyadh',
          '23': 'Asia/Riyadh',
          '24': 'Asia/Dubai',
          '25': 'Europe/London',
        }[mode] ??
        zone;
  }
  final now = instant ?? DateTime.now();
  final DateTime local;
  try {
    local = tz.TZDateTime.from(now, tz.getLocation(zone));
  } on tz.LocationNotFoundException {
    return DateTime(now.year, now.month, now.day);
  }
  return DateTime(local.year, local.month, local.day);
}

ColorScheme palette(BuildContext context) => Theme.of(context).colorScheme;
