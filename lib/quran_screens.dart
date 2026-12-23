import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:screen_brightness/screen_brightness.dart';

import 'foundation.dart';

typedef _Address = (int, int);

enum QuranIndexTab { surahs, juz, pages, search, verses, bookmarks }

typedef _WirdRange = ({
  int start,
  int next,
  int end,
  int firstPage,
  int lastPage,
});

final _catalogs = Expando<_QuranCatalog>();

_QuranCatalog _catalog(BuildContext context) {
  final data = TaqwaScope.of(context).data;
  return _catalogs[data.quran] ??= _QuranCatalog(
    data.chapters,
    data.pages,
    data.juz,
    data.quran['hizbQuarters'] as List<dynamic>,
  );
}

class _Chapter {
  _Chapter(Map<String, dynamic> json)
    : name = json['name'] as String,
      verses = (json['verses'] as List).cast<String>();

  final String name;
  final List<String> verses;
}

class _QuranCatalog {
  _QuranCatalog(
    List<dynamic> chapters,
    List<dynamic> pages,
    this.juz,
    List<dynamic> hizbQuarters,
  ) : chapters = chapters
          .map((chapter) => _Chapter((chapter as Map).cast<String, dynamic>()))
          .toList() {
    for (final chapter in this.chapters) {
      chapterOffsets.add(chapterOffsets.last + chapter.verses.length);
    }
    for (final start in pages) {
      pageOffsets.add(offset(start[0] as int, start[1] as int));
    }
    pageOffsets.add(chapterOffsets.last);
    for (final start in juz) {
      _juzOffsets.add(offset(start[1] as int, start[2] as int));
    }
    _juzOffsets.add(chapterOffsets.last);
    for (final start in hizbQuarters) {
      _hizbQuarterOffsets.add(offset(start[0] as int, start[1] as int));
    }
    _hizbQuarterOffsets.add(chapterOffsets.last);
  }

  final List<_Chapter> chapters;
  final List<dynamic> juz;
  final List<int> chapterOffsets = [0];
  final List<int> pageOffsets = [];
  final List<int> _juzOffsets = [];
  final List<int> _hizbQuarterOffsets = [];
  List<String>? _normalizedVerses;

  int get pageCount => pageOffsets.length - 1;
  int offset(int surah, int verse) => chapterOffsets[surah - 1] + verse - 1;

  int _find(List<int> offsets, int position) {
    var low = 0;
    var high = offsets.length - 2;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (offsets[middle + 1] <= position) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }

  int pageAt(int position) => _find(pageOffsets, position) + 1;

  int juzAt(int position) => _find(_juzOffsets, position) + 1;
  int hizbAt(int position) => _find(_hizbQuarterOffsets, position) ~/ 4 + 1;

  _Address address(int position) {
    final index = _find(chapterOffsets, position);
    return (index + 1, position - chapterOffsets[index] + 1);
  }

  _Address checked(int surah, int verse) {
    surah = surah.clamp(1, chapters.length);
    return (surah, verse.clamp(1, chapters[surah - 1].verses.length));
  }

  String reference(_Address address) =>
      '${chapters[address.$1 - 1].name} • آية ${ar(address.$2)}';

  String verse(_Address address) =>
      chapters[address.$1 - 1].verses[address.$2 - 1];

  Iterable<_Address> matchingVerses(String query) sync* {
    if (_savedAddress(query, this) case final address?) {
      yield address;
      return;
    }
    final verses = _normalizedVerses ??= [
      for (final chapter in chapters)
        for (final verse in chapter.verses) normalizeArabic(verse),
    ];
    for (var position = 0; position < verses.length; position++) {
      if (verses[position].contains(query)) yield address(position);
    }
  }

  _WirdRange? wird(Map<String, dynamic> plan, String today) {
    final start = plan['start'];
    final next = plan['next'];
    final pages = plan['pages'];
    if (start is! int ||
        next is! int ||
        pages is! int ||
        start < 0 ||
        next < start ||
        next >= chapterOffsets.last ||
        plan['doneOn'] == today) {
      return null;
    }
    final firstPage = pageAt(start);
    final lastPage = math.min(firstPage + pages.clamp(1, 30) - 1, pageCount);
    final end = pageOffsets[lastPage] - 1;
    if (next > end) return null;
    return (
      start: start,
      next: next,
      end: end,
      firstPage: firstPage,
      lastPage: lastPage,
    );
  }
}

String _today(TaqwaStore store) {
  final date = localCivilDate(store);
  return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

_Address? _savedAddress(Object? key, _QuranCatalog catalog) {
  if (key is! String) return null;
  final parts = key.split(':');
  if (parts.length != 2) return null;
  final surah = int.tryParse(parts.first);
  final verse = int.tryParse(parts.last);
  if (surah == null || verse == null) return null;
  final checked = catalog.checked(surah, verse);
  return checked == (surah, verse) ? checked : null;
}

class QuranIndexScreen extends StatefulWidget {
  const QuranIndexScreen({
    super.key,
    required this.openReader,
    this.leading,
    this.initialTab = QuranIndexTab.surahs,
  });

  final OpenReader openReader;
  final Widget? leading;
  final QuranIndexTab initialTab;

  @override
  State<QuranIndexScreen> createState() => _QuranIndexScreenState();
}

class _QuranIndexScreenState extends State<QuranIndexScreen> {
  final _search = TextEditingController();
  late QuranIndexTab _tab = widget.initialTab;
  String _query = '';

  static const _labels = [
    'السور',
    'الأجزاء',
    'الصفحات',
    'بحث في الآيات',
    'العلامات',
    'الصفحات المحفوظة',
  ];
  static const _hints = [
    'اسم السورة أو رقمها',
    'رقم الجزء',
    'رقم الصفحة',
    'كلمة أو آية (مثل ٢:٢٥٥)',
    'اسم السورة',
    'رقم الصفحة أو اسم السورة',
  ];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _open(_Address address) {
    FocusScope.of(context).unfocus();
    widget.openReader(address.$1, address.$2, inWird: false);
  }

  @override
  Widget build(BuildContext context) {
    final catalog = _catalog(context);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: CustomScrollView(
        key: const PageStorageKey('quran-index'),
        slivers: [
          SliverPadding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 10),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.leading case final leading?)
                    leading
                  else ...[
                    Text(
                      'المصحف',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const Text('١١٤ سورة • ٣٠ جزءًا • الرسم العثماني'),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final tab in QuranIndexTab.values)
                        ChoiceChip(
                          label: Text(_labels[tab.index]),
                          selected: _tab == tab,
                          onSelected: (_) => setState(() {
                            _tab = tab;
                            _search.clear();
                            _query = '';
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    autofocus: widget.initialTab == QuranIndexTab.search,
                    controller: _search,
                    decoration: InputDecoration(
                      labelText: _hints[_tab.index],
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'مسح البحث',
                              onPressed: () => setState(() {
                                _search.clear();
                                _query = '';
                              }),
                              icon: const Icon(Icons.close),
                            ),
                    ),
                    keyboardType:
                        _tab == QuranIndexTab.juz || _tab == QuranIndexTab.pages
                        ? TextInputType.number
                        : TextInputType.text,
                    onChanged: (value) =>
                        setState(() => _query = normalizeArabic(value).trim()),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 0, 14, 20),
            sliver: _results(catalog),
          ),
        ],
      ),
    );
  }

  Widget _message(String message) => SliverToBoxAdapter(
    child: Padding(padding: const EdgeInsets.all(12), child: Text(message)),
  );

  Widget _rows(List<Widget> rows) => rows.isEmpty
      ? _message('لا توجد نتائج.')
      : SliverList(delegate: SliverChildListDelegate(rows));

  Widget _results(_QuranCatalog catalog) {
    final store = TaqwaScope.of(context).store;
    if (_tab == QuranIndexTab.surahs) {
      final chapters = [
        for (var index = 0; index < catalog.chapters.length; index++)
          if (normalizeArabic(catalog.chapters[index].name).contains(_query) ||
              '${index + 1}' == _query)
            index + 1,
      ];
      if (chapters.isEmpty) return _message('لا توجد نتائج.');
      return SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: 7,
          mainAxisSpacing: 7,
          mainAxisExtent: 78,
        ),
        delegate: SliverChildBuilderDelegate((context, index) {
          final surah = chapters[index];
          return Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _open((surah, 1)),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _QuranNumber(ar(surah)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Text(
                      catalog.chapters[surah - 1].name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
          );
        }, childCount: chapters.length),
      );
    }
    if (_tab == QuranIndexTab.juz) {
      return _rows([
        for (final part in catalog.juz)
          if ('${part[0]}'.contains(_query))
            _QuranEntry(
              number: part[0] as int,
              title: 'الجزء ${ar(part[0])}',
              subtitle: catalog.reference((part[1] as int, part[2] as int)),
              onTap: () => _open((part[1] as int, part[2] as int)),
            ),
      ]);
    }
    if (_tab == QuranIndexTab.pages) {
      final pages = [
        for (var page = 1; page <= catalog.pageCount; page++)
          if ('$page'.contains(_query)) page,
      ];
      if (pages.isEmpty) return _message('لا توجد نتائج.');
      return SliverList(
        delegate: SliverChildBuilderDelegate((context, index) {
          final page = pages[index];
          final address = catalog.address(catalog.pageOffsets[page - 1]);
          return _QuranEntry(
            number: page,
            title: 'صفحة ${ar(page)}',
            subtitle: catalog.reference(address),
            onTap: () => _open(address),
          );
        }, childCount: pages.length),
      );
    }
    if (_tab == QuranIndexTab.bookmarks) {
      final bookmarks = _pageBookmarks(
        store.get<List<dynamic>>('page-bookmarks', []),
      );
      if (bookmarks.isEmpty) {
        return _message('لسه مفيش صفحات محفوظة. احفظ صفحة من داخل القارئ.');
      }
      return _rows([
        for (final mark in bookmarks)
          if ('${mark['page']}'.contains(_query) ||
              normalizeArabic(
                catalog.reference(
                  catalog.checked(mark['surah']!, mark['verse']!),
                ),
              ).contains(_query))
            _QuranEntry(
              number: mark['page']!,
              title: 'صفحة ${ar(mark['page']!)}',
              subtitle: catalog.reference(
                catalog.checked(mark['surah']!, mark['verse']!),
              ),
              onTap: () =>
                  _open(catalog.checked(mark['surah']!, mark['verse']!)),
              trailing: IconButton(
                tooltip: 'إزالة الصفحة المحفوظة',
                icon: const Icon(Icons.bookmark_remove_outlined),
                onPressed: () {
                  bookmarks.remove(mark);
                  unawaited(store.put('page-bookmarks', bookmarks));
                  setState(() {});
                },
              ),
            ),
      ]);
    }
    if (_tab == QuranIndexTab.search && _query.length < 2) {
      return _message('اكتب حرفين على الأقل للبحث في الآيات.');
    }
    final matches = _tab == QuranIndexTab.search
        ? catalog.matchingVerses(_query).take(80)
        : store
              .get<List<dynamic>>('verses', [])
              .map((key) => _savedAddress(key, catalog))
              .whereType<_Address>()
              .where(
                (address) => normalizeArabic(
                  catalog.chapters[address.$1 - 1].name,
                ).contains(_query),
              );
    final rows = [
      for (final address in matches)
        _QuranEntry(
          number: address.$2,
          title: catalog.reference(address),
          subtitle: catalog.verse(address),
          quranText: true,
          onTap: () => _open(address),
        ),
    ];
    if (rows.isEmpty && _tab == QuranIndexTab.verses && _query.isEmpty) {
      return _message('لا توجد علامات محفوظة.');
    }
    return _rows(rows);
  }
}

List<Map<String, int>> _pageBookmarks(List<dynamic> raw) => [
  for (final mark in raw)
    if (mark is Map &&
        mark['page'] is int &&
        mark['surah'] is int &&
        mark['verse'] is int)
      {
        'page': mark['page'] as int,
        'surah': mark['surah'] as int,
        'verse': mark['verse'] as int,
      },
]..sort((a, b) => a['page']!.compareTo(b['page']!));

class _QuranNumber extends StatelessWidget {
  const _QuranNumber(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: colors.onSecondaryContainer,
          ),
        ),
      ),
    );
  }
}

class _QuranEntry extends StatelessWidget {
  const _QuranEntry({
    required this.number,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.quranText = false,
    this.trailing,
  });

  final int number;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool quranText;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 7),
    child: ListTile(
      leading: _QuranNumber(ar(number)),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
      subtitle: Text(
        subtitle,
        style: quranText
            ? const TextStyle(fontFamily: 'Mushaf', fontSize: 20, height: 1.7)
            : null,
      ),
      trailing: trailing,
      onTap: onTap,
    ),
  );
}

const _reciters = {
  'Husary_128kbps': 'محمود خليل الحصري',
  'Alafasy_128kbps': 'مشاري العفاسي',
  'Minshawy_Murattal_128kbps': 'محمد صديق المنشاوي',
};

const _fontChoices = {
  'small': 'صغير',
  'medium': 'متوسط',
  'large': 'كبير',
  'largest': 'كبير جدًا',
};

const _tajweedRules = {
  'madd': ('المد', 0xff9e341d, 0xffff9c84),
  'ghunnah': ('الغنّة', 0xff17694a, 0xff95dbb6),
  'ikhfa': ('الإخفاء', 0xff93510e, 0xffffc477),
  'idghaam': ('الإدغام', 0xff1d4e89, 0xffa6caff),
  'qalqalah': ('القلقلة', 0xff087589, 0xff85dceb),
  'iqlab': ('الإقلاب', 0xff733590, 0xffdda7f8),
  'silent': ('حروف لا تُنطق حال الوصل', 0xff6b6865, 0xffc9c0ba),
};

Color? _tajweedColor(String? rule, bool dark) {
  final values = _tajweedRules[rule];
  return values == null ? null : Color(dark ? values.$3 : values.$2);
}

final _diacritic = RegExp(r'\p{M}', unicode: true);

List<TextSpan> _colorVerse(dynamic encoded, String text, bool dark) {
  final characters = text.runes.map(String.fromCharCode).toList();
  final rules = List<String?>.filled(characters.length, null);
  for (final range in encoded[1] as List) {
    var rule = (range[2] as String).split('_').first;
    if (rule == 'hamzat' || rule == 'lam') rule = 'silent';
    var start = (range[0] as int).clamp(0, characters.length);
    var end = (range[1] as int).clamp(start, characters.length);
    while (start > 0 &&
        start < characters.length &&
        _diacritic.hasMatch(characters[start])) {
      start--;
    }
    while (end < characters.length && _diacritic.hasMatch(characters[end])) {
      end++;
    }
    rules.fillRange(start, end, rule);
  }
  final spans = <TextSpan>[];
  for (var start = 0; start < characters.length;) {
    var end = start + 1;
    while (end < characters.length && rules[end] == rules[start]) {
      end++;
    }
    spans.add(
      TextSpan(
        text: characters.sublist(start, end).join(),
        style: TextStyle(color: _tajweedColor(rules[start], dark)),
      ),
    );
    start = end;
  }
  return spans;
}

final _openingWords = RegExp(r'^(?:[^ ]+ ){3}[^ ]+ ');

String _basmalaLineBreak(String text, String basmala) {
  final opening = _openingWords.firstMatch(text);
  if (opening == null) return text;
  final separator = opening.end - 1;
  return normalizeArabic(text.substring(0, separator)) ==
          normalizeArabic(basmala)
      ? text.replaceRange(separator, separator + 1, '\n')
      : text;
}

TextSpan _sliceMushafSpan(TextSpan source, int start, int end) {
  var offset = 0;
  TextSpan? visit(TextSpan span) {
    final text = span.text ?? '';
    final from = math.max(0, start - offset);
    final to = math.min(text.length, end - offset);
    offset += text.length;
    final children = [
      for (final child
          in span.children?.whereType<TextSpan>() ?? const <TextSpan>[])
        if (visit(child) case final part?) part,
    ];
    if (from >= to && children.isEmpty) return null;
    return TextSpan(
      text: from < to ? text.substring(from, to) : null,
      children: children.isEmpty ? null : children,
      style: span.style,
      recognizer: span.recognizer,
      semanticsLabel: from == 0 && to == text.length
          ? span.semanticsLabel
          : null,
    );
  }

  return visit(source) ?? TextSpan(style: source.style);
}

final _mushafWords = RegExp(r'[^ \n]+');

const _mushafMaxKashidaPerJoin = 3;

Set<int> _balancedMushafBreaks(
  String text,
  TextPainter layout,
  double pageWidth, {
  required double baseSpace,
  required double markerSpace,
  required double gapTarget,
  required double kashidaUnit,
}) {
  final width = pageWidth - 2;
  final breaks = <int>{};
  var offset = 0;
  for (final paragraph in text.split('\n')) {
    final words = _mushafWords.allMatches(paragraph).toList();
    final n = words.length;
    if (n > 1) {
      final tokenWidths = List<double>.filled(n, 0);
      final tokenJoins = List<int>.filled(n, 0);
      for (var i = 0; i < n; i++) {
        final boxes = layout.getBoxesForSelection(
          TextSelection(
            baseOffset: offset + words[i].start,
            extentOffset: offset + words[i].end,
          ),
        );
        tokenWidths[i] = boxes.fold(
          0.0,
          (sum, box) => sum + box.right - box.left,
        );
        final token = paragraph.substring(words[i].start, words[i].end);
        tokenJoins[i] = _plainKashidaJoins(token);
      }
      final gapNats = List<double>.filled(n - 1, 0);
      final gapCounts = List<int>.filled(n - 1, 1);
      for (var i = 0; i < n - 1; i++) {
        final token = paragraph.substring(words[i].start, words[i].end);
        final between = paragraph.substring(words[i].end, words[i + 1].start);
        final count = math.max(1, ' '.allMatches(between).length);
        gapCounts[i] = count;
        gapNats[i] = (token.contains('﴿') ? markerSpace : baseSpace) * count;
      }
      final prefT = List<double>.filled(n + 1, 0);
      final prefG = List<double>.filled(n, 0);
      final prefC = List<int>.filled(n, 0);
      final prefJ = List<int>.filled(n + 1, 0);
      for (var i = 0; i < n; i++) {
        prefT[i + 1] = prefT[i] + tokenWidths[i];
        prefJ[i + 1] = prefJ[i] + tokenJoins[i];
        if (i < n - 1) {
          prefG[i + 1] = prefG[i] + gapNats[i];
          prefC[i + 1] = prefC[i] + gapCounts[i];
        }
      }
      double segW(int i, int j) =>
          prefT[j + 1] - prefT[i] + (prefG[j] - prefG[i]);
      int segC(int i, int j) => prefC[j] - prefC[i];
      int segJ(int i, int j) => prefJ[j + 1] - prefJ[i];

      const inf = 1e18;
      final cost = List<double>.filled(n + 1, inf);
      final rowsAt = List<int>.filled(n + 1, 1 << 30);
      final next = List<int>.filled(n, n);
      cost[n] = 0;
      rowsAt[n] = 0;
      for (var i = n - 1; i >= 0; i--) {
        for (var j = i; j < n; j++) {
          final w = segW(i, j);
          final c = segC(i, j);
          // Every gap on the row receives `gapTarget` extra space. A row
          // cannot be wider than the full measure at that gap.
          if (w + c * gapTarget > width + .01) {
            if (j == i) continue;
            break;
          }
          final need = math.max(0.0, width - w - c * gapTarget);
          final capacity = segJ(i, j) * _mushafMaxKashidaPerJoin * kashidaUnit;
          final overflow = math.max(0.0, need - capacity);
          final double rowCost;
          if (c > 0) {
            final gapOverflow = overflow / c;
            rowCost = gapOverflow * gapOverflow;
          } else {
            rowCost = overflow * overflow;
          }
          final candidateRows = 1 + rowsAt[j + 1];
          final candidateCost = cost[j + 1] + rowCost;
          if (candidateRows < rowsAt[i] ||
              (candidateRows == rowsAt[i] && candidateCost < cost[i])) {
            rowsAt[i] = candidateRows;
            cost[i] = candidateCost;
            next[i] = j;
          }
        }
      }
      var i = 0;
      while (i < n) {
        final j = next[i];
        if (j >= n - 1 || j < i) break;
        breaks.add(offset + words[j + 1].start - 1);
        i = j + 1;
      }
    }
    offset += paragraph.length + 1;
  }
  return breaks;
}

int _plainKashidaJoins(String text) {
  var count = 0;
  var hasPrev = false;
  var prevCode = 0;
  var chain = false;
  for (var i = 0; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    if (_isKashidaBaseLetter(c)) {
      if (hasPrev &&
          chain &&
          _kashidaConnectsForward(prevCode) &&
          _kashidaConnectsBackward(c)) {
        count++;
      }
      hasPrev = true;
      prevCode = c;
      chain = true;
    } else if (hasPrev && chain && _isKashidaMark(c)) {
      // Harakat keep the join chain open.
    } else {
      hasPrev = false;
      chain = false;
    }
  }
  return count;
}

List<TextSpan> _applyMushafBreaks(List<TextSpan> spans, Set<int> breaks) {
  final wrapped = <TextSpan>[];
  var offset = 0;
  for (final span in spans) {
    final source = span.text!;
    final start = offset;
    offset += source.length;
    var text = source;
    for (final index in breaks) {
      if (index >= start && index < offset) {
        text = text.replaceRange(index - start, index - start + 1, '\n');
      }
    }
    wrapped.add(
      text == source
          ? span
          : TextSpan(
              text: text,
              style: span.style,
              recognizer: span.recognizer,
              semanticsLabel: span.semanticsLabel,
            ),
    );
  }
  return wrapped;
}

class _MushafLeaf {
  const _MushafLeaf(this.start, this.end, this.span);

  final int start;
  final int end;
  final TextSpan span;
}

List<_MushafLeaf> _mushafLeaves(TextSpan root) {
  final leaves = <_MushafLeaf>[];
  var offset = 0;
  void visit(TextSpan span) {
    final text = span.text ?? '';
    if (text.isNotEmpty) {
      leaves.add(_MushafLeaf(offset, offset + text.length, span));
      offset += text.length;
    }
    for (final child
        in span.children?.whereType<TextSpan>() ?? const <TextSpan>[]) {
      visit(child);
    }
  }

  visit(root);
  return leaves;
}

bool _mushafLeafKashidaSafe(TextSpan span) =>
    span.recognizer == null &&
    span.semanticsLabel == null &&
    span.style?.fontSize == null;

bool _isKashidaBaseLetter(int c) =>
    (c >= 0x0621 && c <= 0x063A) || (c >= 0x0641 && c <= 0x064A) || c == 0x0671;

bool _isKashidaMark(int c) => c >= 0x064B && c <= 0x0654;

bool _kashidaConnectsForward(int c) {
  const nonConnecting = <int>{
    0x0621,
    0x0622,
    0x0623,
    0x0624,
    0x0625,
    0x0627,
    0x0629,
    0x062F,
    0x0630,
    0x0631,
    0x0632,
    0x0648,
    0x0649,
    0x0671,
  };
  return !nonConnecting.contains(c);
}

bool _kashidaConnectsBackward(int c) => c != 0x0621;

List<int> _mushafKashidaJoins(String plain, List<_MushafLeaf> leaves) {
  final owner = List<int>.filled(plain.length, -1);
  for (var i = 0; i < leaves.length; i++) {
    final leaf = leaves[i];
    for (var k = leaf.start; k < leaf.end && k < owner.length; k++) {
      owner[k] = i;
    }
  }
  final joins = <int>[];
  var hasPrev = false;
  var prevCode = 0;
  var prevSafe = false;
  var chain = false;
  for (var i = 0; i < plain.length; i++) {
    final c = plain.codeUnitAt(i);
    if (_isKashidaBaseLetter(c)) {
      final leaf = owner[i];
      final safe = leaf >= 0 && _mushafLeafKashidaSafe(leaves[leaf].span);
      if (hasPrev &&
          chain &&
          prevSafe &&
          safe &&
          _kashidaConnectsForward(prevCode) &&
          _kashidaConnectsBackward(c)) {
        joins.add(i);
      }
      hasPrev = true;
      prevCode = c;
      prevSafe = safe;
      chain = true;
    } else if (hasPrev && chain && _isKashidaMark(c)) {
      // Harakat keep the join chain open.
    } else {
      hasPrev = false;
      chain = false;
    }
  }
  return joins;
}

Map<int, int> _kashidaCounts(
  List<int> joins,
  int total, {
  int maxPerJoin = _mushafMaxKashidaPerJoin,
}) {
  final counts = <int, int>{};
  if (joins.isEmpty || total <= 0) return counts;
  final k = math.min(total, joins.length * maxPerJoin);
  final base = k ~/ joins.length;
  final extra = k % joins.length;
  for (var i = 0; i < joins.length; i++) {
    counts[joins[i]] = base;
  }
  for (var t = 0; t < extra; t++) {
    final index = (t * joins.length) ~/ extra;
    counts[joins[index]] = counts[joins[index]]! + 1;
  }
  return counts;
}

TextSpan _insertKashidas(TextSpan source, Map<int, int> counts) {
  final entries = counts.entries.where((entry) => entry.value > 0).toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  var pointer = 0;
  var offset = 0;
  TextSpan visit(TextSpan span) {
    final text = span.text ?? '';
    final start = offset;
    final end = start + text.length;
    offset = end;
    String? textOut;
    if (text.isNotEmpty) {
      final buffer = StringBuffer();
      var cursor = 0;
      while (pointer < entries.length && entries[pointer].key <= end) {
        final entry = entries[pointer];
        pointer++;
        final local = entry.key - start;
        if (local < cursor || local > text.length) continue;
        buffer.write(text.substring(cursor, local));
        for (var t = 0; t < entry.value; t++) {
          buffer.write('\u0640');
        }
        cursor = local;
      }
      if (cursor < text.length) buffer.write(text.substring(cursor));
      textOut = buffer.toString();
    }
    final sourceChildren = span.children?.whereType<TextSpan>().toList();
    final children = sourceChildren == null
        ? null
        : [for (final child in sourceChildren) visit(child)];
    return TextSpan(
      text: textOut ?? span.text,
      children: children == null || children.isEmpty ? null : children,
      style: span.style,
      recognizer: span.recognizer,
      semanticsLabel: span.semanticsLabel,
    );
  }

  return visit(source);
}

class _MushafRowPlan {
  _MushafRowPlan({
    required this.start,
    required this.end,
    required this.section,
    required this.plain,
    required this.centered,
    required this.basmalaSize,
    required this.natural,
    required this.spaces,
    required this.joins,
    required this.verses,
    required this.heightBehavior,
  });

  final int start;
  final int end;
  final TextSpan section;
  final String plain;
  final bool centered;
  final double basmalaSize;
  final double natural;
  final int spaces;
  final List<int> joins;
  final List<int> verses;
  final TextHeightBehavior heightBehavior;
  double spacing = 0;
  int kashidas = 0;
  TextSpan? rendered;
}

class _MushafBlockPlan {
  _MushafBlockPlan({
    required this.rows,
    required this.verseOffsets,
    this.height = 0,
    this.lineCount = 0,
  });

  final List<_MushafRowPlan> rows;
  final Map<int, int> verseOffsets;
  final double height;
  final int lineCount;
}

void _solveMushafRow(
  _MushafRowPlan row, {
  required double target,
  required double pageGap,
  required double Function(TextSpan span) widthOf,
}) {
  // The planner caps kashida conservatively; a row that would otherwise need
  // an outsized word gap may stretch its joins a little further instead.
  const renderMaxPerJoin = 5;
  final cap = row.joins.length * renderMaxPerJoin;
  TextSpan buildSpan(int k) {
    if (k <= 0 || row.joins.isEmpty) return row.section;
    return _insertKashidas(
      row.section,
      _kashidaCounts(row.joins, k, maxPerJoin: renderMaxPerJoin),
    );
  }

  final c = row.spaces;
  final gap = c > 0 ? pageGap : 0.0;
  TextSpan wrap(TextSpan inner) => TextSpan(
    style: row.section.style?.copyWith(wordSpacing: gap),
    children: [inner],
  );
  if (cap == 0 || row.natural + gap * c >= target) {
    row.kashidas = 0;
    row.rendered = row.section;
    row.spacing = c > 0 ? pageGap + (target - (row.natural + gap * c)) / c : 0;
    return;
  }

  final cachedWidths = <int, double>{};
  final cachedSpans = <int, TextSpan>{};
  TextSpan spanAt(int k) => cachedSpans.putIfAbsent(k, () => buildSpan(k));
  double widthAt(int k) =>
      cachedWidths.putIfAbsent(k, () => widthOf(wrap(spanAt(k))));

  // Kashida advances vary slightly by letter pair, so find the exact count
  // that lands closest to the full measure instead of trusting a fixed step.
  var low = 1;
  var high = cap;
  while (low < high) {
    final mid = (low + high) ~/ 2;
    if (widthAt(mid) >= target) {
      high = mid;
    } else {
      low = mid + 1;
    }
  }
  var bestK = low;
  var bestWidth = widthAt(bestK);
  var bestError = (target - bestWidth).abs();
  if (bestK > 0) {
    final lowerK = bestK - 1;
    final lowerWidth = lowerK == 0 ? row.natural + gap * c : widthAt(lowerK);
    final lowerError = (target - lowerWidth).abs();
    if (lowerError < bestError - 1e-6) {
      bestK = lowerK;
      bestWidth = lowerWidth;
      bestError = lowerError;
    }
  }
  row.kashidas = bestK;
  row.rendered = spanAt(bestK);
  row.spacing = c > 0 ? pageGap + (target - bestWidth) / c : 0;
}

class QuranReaderScreen extends StatefulWidget {
  const QuranReaderScreen({
    super.key,
    required this.surah,
    required this.verse,
    this.inWird = false,
  });

  final int surah;
  final int verse;
  final bool inWird;

  @override
  State<QuranReaderScreen> createState() => _QuranReaderScreenState();
}

class _MushafBuiltRow {
  const _MushafBuiltRow({
    required this.text,
    required this.align,
    required this.heightBehavior,
  });

  final TextSpan text;
  final TextAlign align;
  final TextHeightBehavior heightBehavior;
}

class _MushafBuiltBlock {
  const _MushafBuiltBlock({required this.heading, required this.rows});

  final Widget? heading;
  final List<_MushafBuiltRow> rows;
}

class _CachedMushafPage {
  const _CachedMushafPage({
    required this.blocks,
    required this.verseTops,
    required this.taps,
  });

  final List<_MushafBuiltBlock> blocks;
  final Map<int, double> verseTops;
  final Map<int, TapGestureRecognizer> taps;
}

TextSpan _highlightMushafMarker(
  TextSpan span,
  TapGestureRecognizer tap,
  Color color,
) {
  if (span.recognizer == tap) {
    return TextSpan(
      text: span.text,
      children: span.children,
      style: span.style?.copyWith(backgroundColor: color),
      recognizer: span.recognizer,
      semanticsLabel: span.semanticsLabel,
    );
  }
  final children = span.children;
  if (children == null || children.isEmpty) return span;
  List<InlineSpan>? mapped;
  for (var i = 0; i < children.length; i++) {
    final child = children[i];
    if (child is! TextSpan) {
      mapped?.add(child);
      continue;
    }
    final replacement = _highlightMushafMarker(child, tap, color);
    if (mapped == null) {
      if (identical(replacement, child)) continue;
      mapped = children.sublist(0, i);
    }
    mapped.add(replacement);
  }
  if (mapped == null) return span;
  return TextSpan(
    text: span.text,
    children: mapped,
    style: span.style,
    recognizer: span.recognizer,
    semanticsLabel: span.semanticsLabel,
  );
}

class _QuranReaderScreenState extends State<QuranReaderScreen>
    with SingleTickerProviderStateMixin {
  AudioPlayer? _audio;
  final _verseTops = <int, double>{};
  final _pageCache = <Object, _CachedMushafPage>{};
  static const _maxCachedPages = 14;
  late final AnimationController _turnController;
  late final Listenable _pageAnimations;
  double _turnOffsetFrom = 0;
  final _dragOffset = ValueNotifier<double>(0);
  Timer? _prefetchTimer;
  Object? _prefetchKey;
  int _lastTurnDirection = 1;

  late final _QuranCatalog _book;
  late _Address _address;
  late int _page;
  late int _active;
  late String _reciter;
  late String _font;
  bool _loaded = false;
  bool _dock = false;
  bool _details = false;
  bool _brightnessPanel = false;
  bool _tafsir = false;
  bool _tafsirFull = false;
  bool _tajweed = false;
  bool _tajweedFailed = false;
  bool _brightnessApplied = false;
  int? _selected;
  int? _brightness;
  double _swipe = 0;
  double _swipeY = 0;
  double _tafsirDrag = 0;
  Future<Map<String, dynamic>>? _tafsirData;
  List<dynamic>? _tajweedChapters;
  (_Address, String)? _playing;
  String _audioMessage = '';
  Offset? _audioPosition;
  bool _audioCompact = false;
  Object? _pageLayoutKey;
  Widget? _paragraph;
  _CachedMushafPage? _paragraphEntry;
  int? _paragraphSelected;
  StreamSubscription<void>? _audioCompletion;
  StreamSubscription<PlayerState>? _audioState;

  int get _first => _book.pageOffsets[_page - 1];
  int get _end => _book.pageOffsets[_page];

  @override
  void initState() {
    super.initState();
    _turnController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
      value: 1,
    );
    _pageAnimations = Listenable.merge([_turnController, _dragOffset]);
    unawaited(
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
    );
  }

  AudioPlayer _createAudio() {
    final player = AudioPlayer();
    _audioCompletion = player.onPlayerComplete.listen((_) {
      final playing = _playing;
      if (playing == null) return;
      final (address, reciter) = playing;
      if (address.$2 < _book.chapters[address.$1 - 1].verses.length) {
        unawaited(_play((address.$1, address.$2 + 1), reciter));
      }
    });
    _audioState = player.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() {
        if (state == PlayerState.playing) _audioMessage = '';
      });
    });
    return player;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _book = _catalog(context);
    final store = TaqwaScope.of(context).store;
    _address = _book.checked(widget.surah, widget.verse);
    _active = _book.offset(_address.$1, _address.$2);
    _page = _book.pageAt(_active);
    _reciter = store.get('reciter', _reciters.keys.first);
    if (!_reciters.containsKey(_reciter)) _reciter = _reciters.keys.first;
    _font = store.get('size', 'medium');
    if (!_fontChoices.containsKey(_font)) _font = 'medium';
    _tajweed = store.get('tajweed', false);
    _brightness = store.get<int?>('reader-brightness', null)?.clamp(15, 100);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _remember();
    });
    if (_tajweed) unawaited(_loadTajweed());
    if (_brightness != null) unawaited(_applyBrightness());
  }

  void _clearPageCache() {
    for (final entry in _pageCache.values) {
      for (final tap in entry.taps.values) {
        tap.dispose();
      }
    }
    _pageCache.clear();
  }

  @override
  void dispose() {
    _prefetchTimer?.cancel();
    _turnController.dispose();
    _dragOffset.dispose();
    _clearPageCache();
    unawaited(_audioCompletion?.cancel());
    unawaited(_audioState?.cancel());
    unawaited(_audio?.dispose());
    if (_brightnessApplied) unawaited(_resetBrightness());
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  void _remember() {
    final store = TaqwaScope.read(context).store;
    // High-frequency position saves must not notify the whole app: rebuilding
    // every TaqwaScope dependent on each page turn drops swipe frames.
    unawaited(store.put('reading', [_address.$1, _address.$2], notify: false));
  }

  void _goTo(int next, {int turnDirection = 0}) {
    final page = _book.pageAt(next);
    final changedPage = page != _page;
    setState(() {
      _active = next;
      _address = _book.address(next);
      _page = page;
      _selected = null;
      _dragOffset.value = 0;
      if (changedPage && turnDirection != 0) {
        _lastTurnDirection = turnDirection;
        _turnOffsetFrom = turnDirection > 0 ? -40.0 : 40.0;
        _turnController.forward(from: 0);
      } else {
        _turnOffsetFrom = 0;
        _turnController.value = 1;
      }
    });
    _remember();
  }

  void _turn(int direction) {
    if (_tafsir) return;
    if (direction > 0 && _end < _book.chapterOffsets.last) {
      _goTo(_end, turnDirection: direction);
    } else if (direction < 0 && _first > 0) {
      _goTo(_book.pageOffsets[_page - 2], turnDirection: direction);
    }
  }

  void _toggleDock() => setState(() {
    if (_tafsir) return;
    _dock = !_dock;
    if (!_dock) {
      _details = false;
      _selected = null;
    }
  });

  void _selectVerse(int position) {
    setState(() {
      _dock = true;
      _details = true;
      _selected = _selected == position ? null : position;
      _active = position;
      _address = _book.address(position);
    });
    _remember();
  }

  Future<void> _play(_Address address, String reciter) async {
    if (!mounted) return;
    final selection = (address, reciter);
    final file =
        '${address.$1.toString().padLeft(3, '0')}${address.$2.toString().padLeft(3, '0')}';
    setState(() {
      _playing = selection;
      _audioMessage = 'جارٍ تحميل التلاوة';
    });
    try {
      final player = _audio ??= _createAudio();
      await player.play(
        UrlSource('https://everyayah.com/data/$reciter/$file.mp3'),
      );
    } catch (_) {
      if (mounted && _playing == selection) {
        setState(() => _audioMessage = 'تعذّر التشغيل. تحقق من الاتصال.');
      }
    }
  }

  Future<void> _stop() async {
    setState(() => _playing = null);
    await _audio?.stop();
  }

  Future<void> _applyBrightness() async {
    final brightness = _brightness;
    if (brightness == null) return;
    try {
      await ScreenBrightness.instance.setApplicationScreenBrightness(
        brightness / 100,
      );
      _brightnessApplied = true;
      if (!mounted) await _resetBrightness();
    } catch (_) {
      // The reader overlay still reflects this preference.
    }
  }

  Future<void> _resetBrightness() async {
    try {
      await ScreenBrightness.instance.resetApplicationScreenBrightness();
    } catch (_) {
      // This platform may not expose application brightness.
    }
  }

  Future<void> _loadTajweed() async {
    if (_tajweedChapters != null) return;
    try {
      final data = await TaqwaScope.of(context).data.load('tajweed');
      if (mounted) setState(() => _tajweedChapters = data['chapters'] as List);
    } catch (_) {
      if (mounted) setState(() => _tajweedFailed = true);
    }
  }

  void _toggleTafsir() => setState(() {
    _tafsir = !_tafsir;
    _tafsirFull = false;
    _details = false;
    _tafsirData ??= TaqwaScope.of(context).data.load('tafsir');
  });

  void _saveWird(int position) {
    final store = TaqwaScope.of(context).store;
    final plan = store.get<Map<String, dynamic>>('wird', {});
    final today = _today(store);
    final range = _book.wird(plan, today);
    if (range == null || position < range.next || position > range.end) return;
    final next = position + 1;
    unawaited(
      store.put('wird', {
        ...plan,
        'next': next,
        if (position == range.end) ...{'start': next, 'doneOn': today},
      }),
    );
    if (position == range.end) {
      Navigator.of(context).pop();
    } else {
      _goTo(next);
    }
  }

  Future<void> _showSavedPages() async {
    final store = TaqwaScope.of(context).store;
    final bookmarks = _pageBookmarks(
      store.get<List<dynamic>>('page-bookmarks', []),
    );
    final mark = await showModalBottomSheet<Map<String, int>>(
      context: context,
      showDragHandle: true,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            children: [
              Text(
                'الصفحات المحفوظة',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              if (bookmarks.isEmpty) const Text('لسه مفيش صفحات محفوظة.'),
              for (final mark in bookmarks)
                _QuranEntry(
                  title: 'صفحة ${ar(mark['page']!)}',
                  number: mark['page']!,
                  subtitle: _book.reference(
                    _book.checked(mark['surah']!, mark['verse']!),
                  ),
                  onTap: () => Navigator.pop(context, mark),
                ),
            ],
          ),
        ),
      ),
    );
    if (mark != null && mounted) {
      final address = _book.checked(mark['surah']!, mark['verse']!);
      _goTo(_book.offset(address.$1, address.$2));
    }
  }

  Future<void> _openIndex(QuranIndexTab tab) async {
    final address = await Navigator.of(context).push<_Address>(
      MaterialPageRoute(
        builder: (context) => Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            appBar: AppBar(title: const Text('تصفّح المصحف')),
            body: QuranIndexScreen(
              initialTab: tab,
              leading: const SizedBox.shrink(),
              openReader: (surah, verse, {required inWird}) {
                Navigator.of(context).pop((surah, verse));
              },
            ),
          ),
        ),
      ),
    );
    if (!mounted || address == null) return;
    _dock = false;
    _details = false;
    _goTo(_book.offset(address.$1, address.$2));
  }

  Future<void> _shareVerse() async {
    final address = _book.address(_selected ?? _active);
    final text =
        '${_book.verse(address)}\n'
        'سورة ${_book.reference(address)}';
    try {
      await const MethodChannel(
        'org.taqwa.app/share',
      ).invokeMethod<void>('shareText', text);
      return;
    } on MissingPluginException {
      await Clipboard.setData(ClipboardData(text: text));
    } on PlatformException {
      await Clipboard.setData(ClipboardData(text: text));
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('تم نسخ الآية للمشاركة.')));
    }
  }

  bool _pageHasHeading(int page) =>
      _book.address(_book.pageOffsets[page - 1]).$2 == 1;

  bool _pageHasFooter(int page) {
    final address = _book.address(_book.pageOffsets[page - 1]);
    return (address.$1 == 1 && address.$2 == 1) ||
        (address.$1 == 2 && address.$2 == 1);
  }

  // Canonical body height for a page. Computing it with the same arithmetic
  // for the live page and for prefetched neighbours keeps the cache key
  // bit-identical, so a prefetched page is always a cache hit even when the
  // floating-point height comes from different layout constraints.
  double _mushafPageHeight(int page, double fullWidth, double totalHeight) {
    final heading = _mushafHeadingHeight(fullWidth);
    final body = totalHeight - (_pageHasHeading(page) ? heading : 0.0);
    final footer = _pageHasFooter(page) ? math.min(heading, body * .32) : 0.0;
    return math.max(0.0, body - footer);
  }

  Object _pageKey({
    required int page,
    required double fullWidth,
    required double usableWidth,
    required double height,
    required ColorScheme colors,
    required TextScaler scaler,
  }) => (
    _book.pageOffsets[page - 1],
    _book.pageOffsets[page],
    fullWidth,
    usableWidth,
    height,
    colors,
    scaler,
    _font,
    _tajweed ? _tajweedChapters : null,
  );

  _CachedMushafPage _pageEntry({
    required int page,
    required double fullWidth,
    required double usableWidth,
    required double height,
    required ColorScheme colors,
    required TextScaler scaler,
  }) {
    final key = _pageKey(
      page: page,
      fullWidth: fullWidth,
      usableWidth: usableWidth,
      height: height,
      colors: colors,
      scaler: scaler,
    );
    final cached = _pageCache.remove(key);
    if (cached != null) {
      _pageCache[key] = cached;
      return cached;
    }
    final taps = <int, TapGestureRecognizer>{};
    final built = _fitPage(
      page: page,
      fullWidth: fullWidth,
      usableWidth: usableWidth,
      height: height,
      colors: colors,
      scaler: scaler,
      taps: taps,
    );
    final entry = _CachedMushafPage(
      blocks: built.blocks,
      verseTops: built.verseTops,
      taps: taps,
    );
    _pageCache[key] = entry;
    while (_pageCache.length > _maxCachedPages) {
      final oldestKey = _pageCache.keys.first;
      final evicted = _pageCache.remove(oldestKey);
      if (evicted != null) {
        for (final tap in evicted.taps.values) {
          tap.dispose();
        }
      }
    }
    return entry;
  }

  Widget _buildMushafPage(
    _CachedMushafPage entry,
    int? selected,
    ColorScheme colors,
    TextScaler scaler,
  ) {
    final tap = selected == null ? null : entry.taps[selected];
    final children = <Widget>[];
    for (final block in entry.blocks) {
      final heading = block.heading;
      if (heading != null) children.add(heading);
      for (final row in block.rows) {
        final text = tap == null
            ? row.text
            : _highlightMushafMarker(row.text, tap, colors.primaryContainer);
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15),
            child: RichText(
              text: text,
              textDirection: TextDirection.rtl,
              textAlign: row.align,
              textScaler: scaler,
              textHeightBehavior: row.heightBehavior,
            ),
          ),
        );
      }
    }
    return ClipRect(
      child: Column(
        key: const ValueKey('mushaf-page-text'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }

  void _schedulePrefetch(
    Object key,
    int page,
    double fullWidth,
    double usableWidth,
    double totalHeight,
    ColorScheme colors,
    TextScaler scaler,
  ) {
    if (_prefetchKey == key) return;
    _prefetchKey = key;
    _prefetchTimer?.cancel();
    final forward = _lastTurnDirection >= 0;
    final candidates = [
      if (forward) page + 1 else page - 1,
      if (forward) page - 1 else page + 1,
    ].where((target) => target >= 1 && target <= _book.pageCount).toList();
    if (candidates.isEmpty) return;

    bool isCached(int target) => _pageCache.containsKey(
      _pageKey(
        page: target,
        fullWidth: fullWidth,
        usableWidth: usableWidth,
        height: _mushafPageHeight(target, fullWidth, totalHeight),
        colors: colors,
        scaler: scaler,
      ),
    );

    // Never spend a delay slot on a neighbour that is already cached.
    void warm(int index, Duration delay) {
      while (index < candidates.length && isCached(candidates[index])) {
        index++;
      }
      if (index >= candidates.length) return;
      _prefetchTimer = Timer(delay, () {
        if (!mounted || _pageLayoutKey != key) return;
        final target = candidates[index];
        _pageEntry(
          page: target,
          fullWidth: fullWidth,
          usableWidth: usableWidth,
          height: _mushafPageHeight(target, fullWidth, totalHeight),
          colors: colors,
          scaler: scaler,
        );
        // Warm the opposite neighbour after a pause so a single turn never
        // pays for both pages back-to-back.
        if (index + 1 < candidates.length) {
          warm(index + 1, const Duration(milliseconds: 140));
        }
      });
    }

    // Wait for an in-flight page-turn animation to finish before doing layout
    // work, but warm a freshly opened page's neighbours almost immediately.
    final animation = _turnController;
    final delay = animation.isAnimating
        ? Duration(
            milliseconds:
                ((1 - animation.value) *
                        (animation.duration?.inMilliseconds ?? 0))
                    .round() +
                24,
          )
        : const Duration(milliseconds: 40);
    warm(0, delay);
  }

  Widget _pageText(double fullWidth, double totalHeight, ColorScheme colors) {
    final usableWidth = math.max(20.0, fullWidth - 30);
    final height = _mushafPageHeight(_page, fullWidth, totalHeight);
    final scaler = MediaQuery.textScalerOf(context);
    final key = _pageKey(
      page: _page,
      fullWidth: fullWidth,
      usableWidth: usableWidth,
      height: height,
      colors: colors,
      scaler: scaler,
    );
    if (key != _pageLayoutKey) {
      final entry = _pageEntry(
        page: _page,
        fullWidth: fullWidth,
        usableWidth: usableWidth,
        height: height,
        colors: colors,
        scaler: scaler,
      );
      _paragraphEntry = entry;
      _paragraph = _buildMushafPage(entry, _selected, colors, scaler);
      _paragraphSelected = _selected;
      _verseTops
        ..clear()
        ..addAll(entry.verseTops);
      _pageLayoutKey = key;
      _schedulePrefetch(
        key,
        _page,
        fullWidth,
        usableWidth,
        totalHeight,
        colors,
        scaler,
      );
    } else if (_paragraphSelected != _selected) {
      _paragraph = _buildMushafPage(
        _paragraphEntry!,
        _selected,
        colors,
        scaler,
      );
      _paragraphSelected = _selected;
    }
    // Fixed printed-page layout: no vertical scrolling, pages turn
    // horizontally. _fitPage sizes the text to fill this height exactly.
    return SizedBox(
      width: fullWidth,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 12),
        child: _paragraph!,
      ),
    );
  }

  ({List<_MushafBuiltBlock> blocks, Map<int, double> verseTops}) _fitPage({
    required int page,
    required double fullWidth,
    required double usableWidth,
    required double height,
    required ColorScheme colors,
    required TextScaler scaler,
    required Map<int, TapGestureRecognizer> taps,
  }) {
    final first = _book.pageOffsets[page - 1];
    final pageEnd = _book.pageOffsets[page];
    // A page is one fixed screen-height block. Search the largest font scale
    // whose laid-out height still fits, so long pages shrink and short pages
    // grow to fill the screen without ever overflowing.
    final availableHeight = math.max(1.0, height - 26);
    // Leave a little headroom: a row's painted height can differ from the
    // measured one (TextHeightBehavior), which would overflow the Column.
    final fitLimit = availableHeight - 16;
    final target = usableWidth - 2;
    final bodyBase = switch (_font) {
      'small' => 19.0,
      'large' => 27.0,
      'largest' => 31.0,
      _ => 23.0,
    };

    final descriptors = <({int start, int end})>[];
    for (var start = first; start < pageEnd;) {
      final surah = _book.address(start).$1;
      final end = math.min(pageEnd, _book.chapterOffsets[surah]);
      descriptors.add((start: start, end: end));
      start = end;
    }
    final headingHeight = _mushafHeadingHeight(fullWidth);
    // Fast layout probes: only wrap the text at the candidate scale and read
    // the block's height. Kashida solving, line balancing and row widgets are
    // deferred to the single full build of the winning scale.
    ({double height, int rows}) measure(double fs, double lhs) {
      var total = 0.0;
      var rows = 0;
      for (final descriptor in descriptors) {
        if (descriptor.start != first) total += headingHeight;
        final plan = _planChapterBlock(
          descriptor.start,
          descriptor.end,
          usableWidth,
          colors,
          scaler,
          fontScale: fs,
          lineHeightScale: lhs,
          gapTarget: 0,
          taps: const <int, TapGestureRecognizer>{},
          detailed: false,
          probe: true,
        );
        total += plan.height;
        rows += plan.lineCount;
      }
      return (height: total, rows: rows);
    }

    ({
      List<_MushafBuiltBlock> blocks,
      double height,
      Map<int, double> verseTops,
    })
    build(double fs, double lhs) {
      final size = bodyBase * fs;
      final measurePainter = TextPainter(
        textDirection: TextDirection.rtl,
        textScaler: scaler,
      );
      double widthOf(TextSpan span) {
        measurePainter
          ..text = span
          ..layout();
        return measurePainter.width;
      }

      final naturalSpace = widthOf(
        TextSpan(
          text: ' ',
          style: TextStyle(fontFamily: 'Mushaf', fontSize: size),
        ),
      );
      final gMax = 0.55 * naturalSpace;
      const gapFractions = <double>[1.0, .5, 0.0];
      List<({_MushafBlockPlan plan, int start, double headingHeight})>
      chosenBlocks = const [];
      var chosenGap = 0.0;
      var bestCost = double.infinity;
      var bestRows = 1 << 30;
      const zeroCost = .25;
      for (final fraction in gapFractions) {
        final candidateGap = gMax * fraction;
        final candidate =
            <({_MushafBlockPlan plan, int start, double headingHeight})>[];
        var cost = 0.0;
        var rows = 0;
        for (final descriptor in descriptors) {
          final plan = _planChapterBlock(
            descriptor.start,
            descriptor.end,
            usableWidth,
            colors,
            scaler,
            fontScale: fs,
            lineHeightScale: lhs,
            gapTarget: candidateGap,
            taps: taps,
            detailed: true,
          );
          candidate.add((
            plan: plan,
            start: descriptor.start,
            headingHeight: descriptor.start != first ? headingHeight : 0.0,
          ));
          rows += plan.rows.length;
          for (final row in plan.rows) {
            if (row.centered) continue;
            final need = math.max(
              0.0,
              target - row.natural - row.spaces * candidateGap,
            );
            final capacity =
                row.joins.length * _mushafMaxKashidaPerJoin * .185 * size;
            final overflow = math.max(0.0, need - capacity);
            cost += row.spaces > 0
                ? (overflow / row.spaces) * (overflow / row.spaces)
                : overflow * overflow;
          }
        }
        final candidateZero = cost <= zeroCost;
        final bestZero = bestCost <= zeroCost;
        var better = bestCost == double.infinity;
        if (!better) {
          if (candidateZero != bestZero) {
            better = candidateZero;
          } else if (candidateZero) {
            better =
                rows < bestRows ||
                (rows == bestRows && candidateGap > chosenGap + 1e-9);
          } else {
            better =
                rows < bestRows || (rows == bestRows && cost < bestCost - 1e-6);
          }
        }
        if (better) {
          chosenBlocks = candidate;
          chosenGap = candidateGap;
          bestCost = cost;
          bestRows = rows;
        }
      }
      final blocks = chosenBlocks;

      // Never let the shared gap push a row past the measure.
      var pageGap = chosenGap;
      for (final block in blocks) {
        for (final row in block.plan.rows) {
          if (row.centered || row.spaces <= 0) continue;
          final room = (target - row.natural) / row.spaces;
          if (room < pageGap) pageGap = room;
        }
      }
      if (!pageGap.isFinite || pageGap < 0) pageGap = 0;

      for (final block in blocks) {
        for (final row in block.plan.rows) {
          if (row.centered) continue;
          _solveMushafRow(
            row,
            target: target,
            pageGap: pageGap,
            widthOf: widthOf,
          );
        }
      }
      measurePainter.dispose();

      final builtBlocks = <_MushafBuiltBlock>[];
      final verseTops = <int, double>{};
      var top = 0.0;
      final layout = TextPainter(
        textDirection: TextDirection.rtl,
        textScaler: scaler,
      );
      for (final block in blocks) {
        final headingTop = top;
        Widget? headingWidget;
        if (block.start != first) {
          final surah = _book.address(block.start).$1;
          headingWidget = SizedBox(
            width: fullWidth,
            child: RepaintBoundary(
              child: _MushafHeading(
                key: ValueKey('mushaf-heading-$surah'),
                chapter: _book.chapters[surah - 1],
                surah: surah,
              ),
            ),
          );
          top += block.headingHeight;
          verseTops[block.start] = headingTop;
        }
        var blockHeight = 0.0;
        final builtRows = <_MushafBuiltRow>[];
        for (final row in block.plan.rows) {
          TextSpan rowText;
          if (row.centered) {
            rowText = TextSpan(
              text: row.section.text,
              children: row.section.children,
              style: row.section.style?.copyWith(fontSize: row.basmalaSize),
            );
          } else {
            rowText = TextSpan(
              style: row.section.style?.copyWith(wordSpacing: row.spacing),
              children: [row.rendered ?? row.section],
            );
          }
          for (final verse in row.verses) {
            verseTops[verse] = top + blockHeight;
          }
          final align = row.centered ? TextAlign.center : TextAlign.start;
          layout
            ..text = rowText
            ..textAlign = align
            ..textHeightBehavior = row.heightBehavior
            ..layout(minWidth: usableWidth, maxWidth: usableWidth);
          if (!row.centered && layout.computeLineMetrics().length > 1) {
            // Safety net: never let a stretched row wrap.
            var spacing = row.spacing;
            var guard = 0;
            while (spacing.abs() > 0.05 && guard++ < 8) {
              spacing /= 2;
              rowText = TextSpan(
                style: row.section.style?.copyWith(wordSpacing: spacing),
                children: [row.rendered ?? row.section],
              );
              layout
                ..text = rowText
                ..layout(minWidth: usableWidth, maxWidth: usableWidth);
              if (layout.computeLineMetrics().length <= 1) break;
            }
            if (layout.computeLineMetrics().length > 1) {
              rowText = row.section;
              layout
                ..text = rowText
                ..layout(minWidth: usableWidth, maxWidth: usableWidth);
            }
          }
          builtRows.add(
            _MushafBuiltRow(
              text: rowText,
              align: align,
              heightBehavior: row.heightBehavior,
            ),
          );
          blockHeight += layout.height;
        }
        builtBlocks.add(
          _MushafBuiltBlock(heading: headingWidget, rows: builtRows),
        );
        top += blockHeight;
      }
      layout.dispose();
      return (blocks: builtBlocks, height: top, verseTops: verseTops);
    }

    // Height grows monotonically with the line-height multiplier. Start from
    // a linear estimate and refine with a few guarded interpolation steps;
    // pixel snapping can make the curve locally non-linear, so every step
    // still measures the real height.
    double fitLhs(double fs, double loL, double hiL, [double? lowHeight]) {
      var lo = loL;
      var hi = hiL;
      var low = lowHeight ?? measure(fs, lo).height;
      if (low > fitLimit) return loL;
      var high = measure(fs, hi).height;
      if (high <= fitLimit) return hiL;
      var best = lo;
      for (var attempt = 0; attempt < 4; attempt++) {
        final t = ((fitLimit - low) / (high - low)).clamp(.08, .92);
        final mid = lo + (hi - lo) * t;
        final height = measure(fs, mid).height;
        if (height <= fitLimit) {
          best = mid;
          lo = mid;
          low = height;
        } else {
          hi = mid;
          high = height;
        }
        if (hi - lo < 1e-4) break;
      }
      return best;
    }

    var bestFs = 1.0;
    var bestLhs = 1.0;
    var probe = measure(bestFs, bestLhs);
    final shrank = probe.height > fitLimit;
    if (shrank) {
      // Shrink the font until the page fits.
      var lo = .3;
      var hi = 1.0;
      for (var attempt = 0; attempt < 7; attempt++) {
        final mid = (lo + hi) / 2;
        final candidate = measure(mid, 1.0);
        if (candidate.height <= fitLimit) {
          probe = candidate;
          bestFs = mid;
          bestLhs = 1.0;
          lo = mid;
        } else {
          hi = mid;
        }
      }
      if (probe.height > fitLimit) {
        // Fallback: tighten line spacing at the smallest font without replanning.
        bestLhs = fitLhs(bestFs, .55, 1.0);
      }
    }
    if (!shrank && probe.height < fitLimit - 2) {
      // Short pages: grow the font first (a larger font means fewer, wider
      // words, so word gaps stay small), then use modest line spacing to
      // fill the rest of the page height.
      final isOpeningPage = page <= 2;
      final isBaqaraOpening = page == 2;
      final isFatiha = page == 1;
      final baseLhs = isBaqaraOpening ? .9 : (isFatiha ? 1.15 : 1.0);
      final fontCap = isBaqaraOpening ? 1.55 : (isFatiha ? 1.85 : 1.35);
      var lo = bestFs;
      var hi = math.max(lo, fontCap);
      if (hi > lo + 1e-6) {
        for (var attempt = 0; attempt < 7; attempt++) {
          final mid = (lo + hi) / 2;
          final candidate = measure(mid, baseLhs);
          if (candidate.height <= fitLimit) {
            probe = candidate;
            bestFs = mid;
            bestLhs = baseLhs;
            lo = mid;
          } else {
            hi = mid;
          }
        }
      }
      if (probe.rows > 1) {
        var loL = bestLhs;
        var hiL = isBaqaraOpening ? 2.15 : (isOpeningPage ? 1.5 : 1.15);
        if (hiL > loL + 1e-6) {
          bestLhs = fitLhs(bestFs, loL, hiL, probe.height);
        }
      }
    }
    var finalLayout = build(bestFs, bestLhs);
    var overflowGuard = 0;
    while (finalLayout.height > fitLimit &&
        bestFs > .3 &&
        overflowGuard++ < 4) {
      bestFs = math.max(.3, bestFs * .96);
      bestLhs = math.min(bestLhs, 1.0);
      finalLayout = build(bestFs, bestLhs);
    }
    return (blocks: finalLayout.blocks, verseTops: finalLayout.verseTops);
  }

  _MushafBlockPlan _planChapterBlock(
    int from,
    int to,
    double usableWidth,
    ColorScheme colors,
    TextScaler scaler, {
    required double fontScale,
    required double lineHeightScale,
    required double gapTarget,
    required Map<int, TapGestureRecognizer> taps,
    required bool detailed,
    bool probe = false,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final markerSize =
        (switch (_font) {
          'small' => 19.0 * .70,
          'large' => 27.0 * .70,
          'largest' => 31.0 * .70,
          _ => 23.0 * .70,
        }) *
        fontScale;
    final content = <TextSpan>[];
    final verseOffsets = <int, int>{};
    var cursor = 0;
    var openingBreak = -1;
    for (var position = from; position < to; position++) {
      final address = _book.address(position);
      final encoded = _tajweed && _tajweedChapters != null
          ? _tajweedChapters![address.$1 - 1][address.$2 - 1]
          : null;
      final verse = encoded == null
          ? _book.verse(address)
          : encoded[0] as String;
      final text = address.$2 == 1 && address.$1 != 1 && address.$1 != 9
          ? _basmalaLineBreak(verse, _book.verse((1, 1)))
          : verse;
      if (position == from) openingBreak = text.indexOf('\n');
      verseOffsets[position] = cursor;
      if (encoded == null) {
        content.add(TextSpan(text: text));
      } else {
        content.addAll(_colorVerse(encoded, text, dark));
      }
      cursor += text.length;
      final endsLine = address == (1, 1);
      final hasNext = position + 1 < to;
      final markerText = '\u00a0﴿${ar(address.$2)}﴾';
      // Keep the inter-verse space inside the marker span: a space that
      // starts its own run is not widened by wordSpacing.
      final separator = hasNext ? (endsLine ? '\n' : ' ') : '';
      final markerStart = cursor;
      final tap = probe
          ? null
          : (taps.putIfAbsent(position, TapGestureRecognizer.new)
              ..onTap = () => _selectVerse(position));
      content.add(
        TextSpan(
          text: '$markerText$separator',
          style: TextStyle(
            fontFamily: 'Mushaf',
            fontSize: markerSize,
            color: colors.primary,
            fontWeight: FontWeight.w700,
          ),
          recognizer: tap,
          semanticsLabel: probe ? null : 'خيارات الآية ${ar(address.$2)}',
        ),
      );
      if (endsLine && hasNext) {
        openingBreak = markerStart + markerText.length;
      }
      cursor += markerText.length + separator.length;
    }
    const alignment = TextAlign.start;
    final lineHeight = 1.68 * lineHeightScale;
    const layoutHeightBehavior = TextHeightBehavior(
      applyHeightToFirstAscent: false,
      applyHeightToLastDescent: false,
    );
    final baseSize =
        (switch (_font) {
          'small' => 19.0,
          'large' => 27.0,
          'largest' => 31.0,
          _ => 23.0,
        }) *
        fontScale;
    final size = baseSize;
    var basmalaSize = size;
    var wrappedContent = content;
    // Center the opening basmala line in every surah, including Al-Fatiha.
    final syntheticOpening = openingBreak > 0;
    final openingMeasure = syntheticOpening
        ? TextPainter(textDirection: TextDirection.rtl, textScaler: scaler)
        : null;
    final openingSpan = openingMeasure == null
        ? null
        : _sliceMushafSpan(TextSpan(children: content), 0, openingBreak);
    TextSpan span() {
      final text = TextSpan(
        style: TextStyle(
          fontFamily: 'Mushaf',
          fontSize: size,
          height: lineHeight,
          leadingDistribution: TextLeadingDistribution.even,
          color: colors.onSurface,
        ),
        children: wrappedContent,
      );
      if (openingMeasure == null || openingSpan == null) return text;

      basmalaSize = size * 1.08;
      openingMeasure
        ..text = TextSpan(
          style: text.style?.copyWith(fontSize: basmalaSize),
          children: openingSpan.children,
        )
        ..layout();
      if (openingMeasure.width > usableWidth - 2) {
        // Reserve a full line for the basmala and its marker on narrow screens.
        basmalaSize *= (usableWidth - 2) / openingMeasure.width;
      }

      final opening = _sliceMushafSpan(text, 0, openingBreak);
      return TextSpan(
        style: text.style,
        children: [
          TextSpan(
            style: TextStyle(fontSize: basmalaSize),
            children: opening.children,
          ),
          _sliceMushafSpan(text, openingBreak, cursor),
        ],
      );
    }

    final layout = TextPainter(
      textDirection: TextDirection.rtl,
      textAlign: alignment,
      textScaler: scaler,
      textHeightBehavior: layoutHeightBehavior,
    );
    TextSpan layOut() {
      final text = span();
      layout
        ..text = text
        ..layout(minWidth: usableWidth, maxWidth: usableWidth);
      return text;
    }

    var text = layOut();
    if (probe) {
      // Search probes only need the laid-out height and row count; skip the
      // line-breaking DP, row slicing and per-row painters entirely.
      final height = layout.height;
      final lineCount = layout.computeLineMetrics().length;
      layout.dispose();
      openingMeasure?.dispose();
      return _MushafBlockPlan(
        rows: const [],
        verseOffsets: const {},
        height: height,
        lineCount: lineCount,
      );
    }
    final measure = TextPainter(
      textDirection: TextDirection.rtl,
      textScaler: scaler,
    );
    double widthOf(TextSpan value) {
      measure
        ..text = value
        ..layout();
      return measure.width;
    }

    final baseSpace = widthOf(
      TextSpan(
        text: ' ',
        style: TextStyle(fontFamily: 'Mushaf', fontSize: size),
      ),
    );
    final markerSpace = widthOf(
      TextSpan(
        text: ' ',
        style: TextStyle(fontFamily: 'Mushaf', fontSize: markerSize),
      ),
    );
    final originalText = text.toPlainText(includeSemanticsLabels: false);
    final breaks = _balancedMushafBreaks(
      originalText,
      layout,
      usableWidth,
      baseSpace: baseSpace,
      markerSpace: markerSpace,
      gapTarget: gapTarget,
      kashidaUnit: .185 * scaler.scale(size),
    )..removeWhere((offset) => offset < openingBreak);
    if (breaks.isNotEmpty) {
      wrappedContent = _applyMushafBreaks(content, breaks);
      text = layOut();
      final wrappedLineCount = layout.computeLineMetrics().length;
      final expectedLineCount =
          '\n'.allMatches(originalText).length + breaks.length + 1;
      if (wrappedLineCount != expectedLineCount) {
        wrappedContent = content;
        text = layOut();
      }
    }
    final plain = text.toPlainText(includeSemanticsLabels: false);
    final starts = <int>{0, plain.length};
    starts.addAll('\n'.allMatches(plain).map((match) => match.end));
    for (final line in layout.computeLineMetrics().skip(1)) {
      final middle = Offset(
        line.left + line.width / 2,
        line.baseline - line.ascent / 2,
      );
      final pos = layout.getPositionForOffset(middle);
      final boundary = layout.getLineBoundary(pos);
      starts.add(boundary.start);
    }
    if (openingBreak > 0) starts.add(openingBreak + 1);
    final boundaries = starts.toList()..sort();
    final rows = <_MushafRowPlan>[];
    for (var row = 0; row < boundaries.length - 1; row++) {
      var start = boundaries[row];
      var end = boundaries[row + 1];
      while (start < end && (plain[start] == ' ' || plain[start] == '\n')) {
        start++;
      }
      while (end > start && (plain[end - 1] == ' ' || plain[end - 1] == '\n')) {
        end--;
      }
      if (start == end) continue;
      final basmala =
          syntheticOpening && openingBreak > 0 && start < openingBreak;
      final section = _sliceMushafSpan(text, start, end);
      var rowPlain = '';
      var natural = 0.0;
      var spaces = 0;
      var joins = const <int>[];
      if (detailed) {
        rowPlain = section.toPlainText(includeSemanticsLabels: false);
        if (!basmala) {
          natural = widthOf(section);
          spaces = ' '.allMatches(rowPlain).length;
          joins = _mushafKashidaJoins(rowPlain, _mushafLeaves(section));
        }
      }
      final rowHeightBehavior = TextHeightBehavior(
        applyHeightToFirstAscent: start != 0,
        applyHeightToLastDescent: end != plain.length,
      );
      rows.add(
        _MushafRowPlan(
          start: start,
          end: end,
          section: section,
          plain: rowPlain,
          centered: basmala,
          basmalaSize: basmalaSize,
          natural: natural,
          spaces: spaces,
          joins: joins,
          verses: detailed
              ? [
                  for (final entry in verseOffsets.entries)
                    if (entry.value >= start && entry.value < end) entry.key,
                ]
              : const [],
          heightBehavior: rowHeightBehavior,
        ),
      );
    }
    measure.dispose();
    layout.dispose();
    openingMeasure?.dispose();
    return _MushafBlockPlan(rows: rows, verseOffsets: verseOffsets);
  }

  Widget _readingStatusBar(ColorScheme colors) {
    final name = _book.chapters[_address.$1 - 1].name;
    return Material(
      key: const ValueKey('mushaf-reading-status'),
      color: colors.surface.withValues(alpha: .94),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: DefaultTextStyle.merge(
          style: Theme.of(context).textTheme.labelMedium,
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(child: Text('الجزء ${ar(_book.juzAt(_active))}')),
                    const SizedBox(width: 10),
                    Flexible(child: Text('الحزب ${ar(_book.hizbAt(_active))}')),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text('سورة $name', textAlign: TextAlign.left)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _audioControls(
    (_Address, String) playing,
    Size viewport,
    double headingHeight,
  ) {
    final player = _audio;
    final paused = player?.state == PlayerState.paused;
    const inset = 8.0;
    const height = 60.0;
    final width = math.min(
      _audioCompact ? 174.0 : math.min(390.0, viewport.width * .88),
      math.max(0.0, viewport.width - inset * 2),
    );
    final maxX = math.max(inset, viewport.width - width - inset);
    final maxY = math.max(inset, viewport.height - height - inset);
    Offset keepVisible(Offset offset) =>
        Offset(offset.dx.clamp(inset, maxX), offset.dy.clamp(inset, maxY));
    final offset = keepVisible(
      _audioPosition ?? Offset((viewport.width - width) / 2, headingHeight + 6),
    );
    return Positioned(
      left: offset.dx,
      top: offset.dy,
      height: height,
      width: width,
      child: GestureDetector(
        onPanUpdate: (event) {
          setState(() {
            final current = keepVisible(_audioPosition ?? offset);
            _audioPosition = keepVisible(current + event.delta);
          });
        },
        child: Card(
          margin: EdgeInsets.zero,
          elevation: 4,
          child: Row(
            children: [
              const Padding(
                padding: EdgeInsetsDirectional.only(start: 6),
                child: Icon(
                  Icons.drag_indicator,
                  size: 20,
                  semanticLabel: 'اسحب لتحريك المشغّل',
                ),
              ),
              IconButton(
                tooltip: paused ? 'استئناف التلاوة' : 'إيقاف التلاوة مؤقتًا',
                onPressed: player == null
                    ? null
                    : () =>
                          unawaited(paused ? player.resume() : player.pause()),
                icon: Icon(paused ? Icons.play_arrow : Icons.pause),
              ),
              if (!_audioCompact)
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _reciters[playing.$2]!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        _audioMessage.isEmpty
                            ? _book.reference(playing.$1)
                            : _audioMessage,
                        style: Theme.of(context).textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              IconButton(
                tooltip: _audioCompact
                    ? 'تكبير مشغّل التلاوة'
                    : 'تصغير مشغّل التلاوة',
                onPressed: () => setState(() {
                  _audioPosition = offset;
                  _audioCompact = !_audioCompact;
                }),
                icon: Icon(
                  _audioCompact ? Icons.open_in_full : Icons.close_fullscreen,
                  size: 18,
                ),
              ),
              IconButton(
                onPressed: _stop,
                icon: const Icon(Icons.close),
                tooltip: 'إغلاق مشغّل التلاوة',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _readerDock(double viewportHeight) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: dark ? const Color(0xff434549) : const Color(0xffc6c8c7),
      elevation: 6,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(9),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final optionsHeight = math.min(
              viewportHeight * .4,
              math.max(0.0, constraints.maxHeight - 104),
            );
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    _readerShortcut(
                      'الفهرس',
                      Icons.list_alt,
                      () => _openIndex(QuranIndexTab.surahs),
                    ),
                    _readerShortcut(
                      'الأجزاء',
                      Icons.pie_chart_outline,
                      () => _openIndex(QuranIndexTab.juz),
                    ),
                    _readerShortcut(
                      'الصفحات',
                      Icons.menu_book_outlined,
                      () => _openIndex(QuranIndexTab.pages),
                    ),
                    _readerShortcut(
                      'بحث',
                      Icons.search,
                      () => _openIndex(QuranIndexTab.search),
                    ),
                    _readerShortcut(
                      'مشاركة',
                      Icons.share_outlined,
                      _shareVerse,
                    ),
                  ],
                ),
                if (_details && optionsHeight > 0)
                  SizedBox(
                    height: optionsHeight,
                    child: SingleChildScrollView(child: _readerOptions()),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                        onPressed: () => _play((_address.$1, 1), _reciter),
                        child: const Text('استمع'),
                      ),
                    ),
                    Expanded(
                      child: TextButton(
                        onPressed: _toggleTafsir,
                        child: const Text('التفسير'),
                      ),
                    ),
                    Expanded(
                      child: Semantics(
                        expanded: _details,
                        child: TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            backgroundColor: _details
                                ? colors.primaryContainer
                                : null,
                            foregroundColor: _details
                                ? colors.onPrimaryContainer
                                : null,
                          ),
                          onPressed: () => setState(() => _details = !_details),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  'المزيد',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (_details) ...[
                                const SizedBox(width: 3),
                                const Icon(Icons.check, size: 16),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: IconButton(
                        tooltip: 'الرجوع للصفحة السابقة',
                        onPressed: () => Navigator.pop(context),
                        icon: Icon(
                          Icons.arrow_back,
                          textDirection: TextDirection.ltr,
                          color: colors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _readerShortcut(String label, IconData icon, VoidCallback action) =>
      Expanded(
        child: TextButton(
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          onPressed: action,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 19),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      );

  Widget _readerOptions() {
    final store = TaqwaScope.of(context).store;
    final pageMarks = _pageBookmarks(
      store.get<List<dynamic>>('page-bookmarks', []),
    );
    final markIndex = pageMarks.indexWhere((mark) => mark['page'] == _page);
    final selected = _selected ?? _active;
    final selectedAddress = _book.address(selected);
    final savedVerses = store.get<List<dynamic>>('verses', []);
    final key = '${selectedAddress.$1}:${selectedAddress.$2}';
    final verseSaved = savedVerses.contains(key);
    final plan = widget.inWird
        ? _book.wird(store.get<Map<String, dynamic>>('wird', {}), _today(store))
        : null;
    final chapter = _book.chapters[_address.$1 - 1];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Text('صفحة ${ar(_page)} • الآية ${ar(_address.$2)}'),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            FilledButton.tonalIcon(
              onPressed: () {
                if (markIndex >= 0) {
                  pageMarks.removeAt(markIndex);
                } else {
                  pageMarks.add({
                    'surah': _address.$1,
                    'verse': _address.$2,
                    'page': _page,
                  });
                }
                unawaited(store.put('page-bookmarks', pageMarks));
              },
              icon: Icon(
                markIndex < 0 ? Icons.bookmark_add_outlined : Icons.bookmark,
              ),
              label: Text(markIndex < 0 ? 'حفظ الصفحة' : 'إزالة العلامة'),
            ),
            FilledButton.tonalIcon(
              onPressed: _showSavedPages,
              icon: const Icon(Icons.bookmarks_outlined),
              label: const Text('المحفوظة'),
            ),
            FilledButton.tonalIcon(
              onPressed: () =>
                  setState(() => _brightnessPanel = !_brightnessPanel),
              icon: const Icon(Icons.brightness_6_outlined),
              label: const Text('السطوع'),
            ),
          ],
        ),
        if (_brightnessPanel) ...[
          Slider(
            min: 15,
            max: 100,
            value: (_brightness ?? 100).toDouble(),
            onChanged: (v) {
              setState(() => _brightness = v.round());
              unawaited(_applyBrightness());
            },
            onChangeEnd: (v) =>
                unawaited(store.put('reader-brightness', v.round())),
          ),
          TextButton(
            onPressed: () {
              setState(() => _brightness = null);
              unawaited(store.put('reader-brightness', null));
              unawaited(_resetBrightness());
            },
            child: const Text('إضاءة الجهاز'),
          ),
        ],
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            FilledButton.tonalIcon(
              onPressed: () => _play(selectedAddress, _reciter),
              icon: const Icon(Icons.headphones_outlined),
              label: Text('استمع إلى الآية ${ar(selectedAddress.$2)}'),
            ),
            FilledButton.tonalIcon(
              onPressed: () => unawaited(
                store.put('verses', [
                  ...savedVerses.where((item) => item != key),
                  if (!verseSaved) key,
                ]),
              ),
              icon: Icon(verseSaved ? Icons.star : Icons.star_border),
              label: Text(
                verseSaved
                    ? 'إزالة حفظ الآية ${ar(selectedAddress.$2)}'
                    : 'حفظ الآية ${ar(selectedAddress.$2)}',
              ),
            ),
            if (plan != null && selected >= plan.next && selected <= plan.end)
              FilledButton.tonalIcon(
                onPressed: () => _saveWird(selected),
                icon: const Icon(Icons.task_alt),
                label: Text(
                  selected == plan.end ? 'أنهيت ورد اليوم' : 'احفظ التقدّم هنا',
                ),
              ),
          ],
        ),
        _readerChoice('القارئ', _reciter, _reciters, (value) {
          setState(() => _reciter = value);
          unawaited(store.put('reciter', value));
        }),
        _readerChoice('حجم الخط', _font, _fontChoices, (value) {
          setState(() => _font = value);
          unawaited(store.put('size', value));
        }),
        _readerChoice(
          'انتقل إلى آية',
          _address.$2.toString(),
          {
            for (var verse = 1; verse <= chapter.verses.length; verse++)
              '$verse': ar(verse),
          },
          (value) => _goTo(_book.offset(_address.$1, int.parse(value))),
        ),
        Wrap(
          children: [
            TextButton(
              onPressed: () {
                setState(() => _tajweed = !_tajweed);
                unawaited(store.put('tajweed', _tajweed));
                if (_tajweed) unawaited(_loadTajweed());
              },
              child: Text(_tajweed ? 'إخفاء ألوان التجويد' : 'ألوان التجويد'),
            ),
            if (_first > 0)
              TextButton(
                onPressed: () => _turn(-1),
                child: const Text('الصفحة السابقة'),
              ),
            if (_end < _book.chapterOffsets.last)
              TextButton(
                onPressed: () => _turn(1),
                child: const Text('الصفحة التالية'),
              ),
          ],
        ),
        if (_tajweed)
          Wrap(
            spacing: 8,
            children: [
              if (_tajweedFailed) const Text('تعذّر عرض ألوان التجويد.'),
              for (final rule in _tajweedRules.entries)
                Text(
                  rule.value.$1,
                  style: TextStyle(
                    color: _tajweedColor(
                      rule.key,
                      Theme.of(context).brightness == Brightness.dark,
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _readerChoice(
    String label,
    String value,
    Map<String, String> options,
    ValueChanged<String> change,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final background = theme.brightness == Brightness.dark
        ? colors.surface
        : Colors.white;
    return Material(
      key: ValueKey(label),
      color: background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          menuMaxHeight: 300,
          itemHeight: null,
          dropdownColor: background,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          selectedItemBuilder: (context) => [
            for (final option in options.values)
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: theme.textTheme.labelMedium),
                  const SizedBox(height: 2),
                  Text(option, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
          ],
          items: [
            for (final option in options.entries)
              DropdownMenuItem(
                value: option.key,
                child: Text(option.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (selection) {
            if (selection != null) change(selection);
          },
        ),
      ),
    );
  }

  Widget _tafsirSheet() {
    final colors = Theme.of(context).colorScheme;
    final surah = _address.$1;
    return Align(
      alignment: Alignment.bottomCenter,
      child: FractionallySizedBox(
        widthFactor: 1,
        heightFactor: _tafsirFull ? 1 : .5,
        child: Material(
          color: colors.surface,
          elevation: 16,
          borderRadius: _tafsirFull
              ? BorderRadius.zero
              : const BorderRadius.vertical(top: Radius.circular(22)),
          clipBehavior: Clip.antiAlias,
          child: GestureDetector(
            onVerticalDragStart: _tafsirFull ? null : (_) => _tafsirDrag = 0,
            onVerticalDragUpdate: _tafsirFull
                ? null
                : (d) => _tafsirDrag += d.delta.dy,
            onVerticalDragEnd: _tafsirFull
                ? null
                : (_) {
                    if (_tafsirDrag < -35) setState(() => _tafsirFull = true);
                  },
            child: Column(
              children: [
                GestureDetector(
                  onVerticalDragStart: _tafsirFull
                      ? (_) => _tafsirDrag = 0
                      : null,
                  onVerticalDragUpdate: _tafsirFull
                      ? (d) => _tafsirDrag += d.delta.dy
                      : null,
                  onVerticalDragEnd: _tafsirFull
                      ? (_) {
                          if (_tafsirDrag > 35) {
                            setState(() => _tafsirFull = false);
                          }
                        }
                      : null,
                  child: Center(
                    child: TextButton(
                      onPressed: () =>
                          setState(() => _tafsirFull = !_tafsirFull),
                      child: Semantics(
                        label: _tafsirFull ? 'تصغير التفسير' : 'توسيع التفسير',
                        child: Container(
                          width: 42,
                          height: 5,
                          decoration: BoxDecoration(
                            color: colors.onSurfaceVariant,
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'التفسير الميسر',
                        style: TextStyle(
                          fontFamily: 'Amiri',
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      FilledButton.tonal(
                        onPressed: _toggleTafsir,
                        child: const Text('التفسير'),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                Expanded(
                  child: FutureBuilder<Map<String, dynamic>>(
                    future: _tafsirData,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return const Center(child: Text('تعذّر عرض التفسير.'));
                      }
                      if (!snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final data = snapshot.data!;
                      final entries = data['chapters'][surah - 1] as List;
                      return ListView.separated(
                        physics: _tafsirFull
                            ? null
                            : const NeverScrollableScrollPhysics(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        itemCount: entries.length + 1,
                        separatorBuilder: (_, _) => const Divider(),
                        itemBuilder: (context, index) {
                          if (index == entries.length) {
                            return Text(
                              '${data['publisher']} • ${data['version']}',
                            );
                          }
                          final entry = entries[index] as List;
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'الآية ${ar(index + 1)}',
                                  style: TextStyle(
                                    color: colors.primary,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(entry[0].toString()),
                                if (entry.length > 1 &&
                                    entry[1].toString().isNotEmpty)
                                  Text(entry[1].toString()),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (pageSurah, firstVerse) = _book.address(_first);
    final showHeading = firstVerse == 1;
    final footerCaption = switch ((pageSurah, firstVerse)) {
      (1, 1) => 'وآياتها سبع',
      (2, 1) => 'وآياتها مائتان وست وثمانون',
      _ => null,
    };
    final chapter = _book.chapters[pageSurah - 1];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: PopScope(
        canPop: !_tafsir,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && _tafsir) _toggleTafsir();
        },
        child: Scaffold(
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = math.min(constraints.maxWidth, 760.0);
                final height = constraints.maxHeight;
                final showTools = _dock && !_tafsir;
                // Keep surah headings edge-to-edge on both top and mid-page
                // positions while the body text keeps its side margins.
                final headingWidth = width;
                final headingHeight = showHeading
                    ? _mushafHeadingHeight(headingWidth)
                    : 0.0;
                return Stack(
                  alignment: Alignment.topCenter,
                  children: [
                    Center(
                      child: SizedBox(
                        width: width,
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onHorizontalDragStart: (_) {
                            _swipe = 0;
                            _swipeY = 0;
                          },
                          onHorizontalDragUpdate: (details) {
                            _swipe += details.delta.dx;
                            _swipeY += details.delta.dy;
                            if (!_tafsir &&
                                _swipe.abs() >= _swipeY.abs() * 0.7) {
                              _dragOffset.value = (_swipe * 0.35).clamp(
                                -48.0,
                                48.0,
                              );
                            }
                          },
                          onHorizontalDragCancel: () {
                            _dragOffset.value = 0;
                          },
                          onHorizontalDragEnd: (details) {
                            final velocity = details.primaryVelocity ?? 0;
                            final isFlick =
                                velocity.abs() >= 200 && _swipe.abs() >= 18;
                            final isSwipe =
                                _swipe.abs() >= 34 &&
                                _swipe.abs() >= _swipeY.abs();
                            if (isFlick || isSwipe) {
                              final dir = velocity.abs() >= 200
                                  ? (velocity > 0 ? 1 : -1)
                                  : (_swipe > 0 ? 1 : -1);
                              _turn(dir);
                            } else {
                              _dragOffset.value = 0;
                            }
                          },
                          child: AnimatedBuilder(
                            animation: _pageAnimations,
                            builder: (context, child) {
                              final slide =
                                  _turnOffsetFrom *
                                  (1 -
                                      Curves.easeOutCubic.transform(
                                        _turnController.value,
                                      ));
                              return Transform.translate(
                                offset: Offset(_dragOffset.value + slide, 0),
                                child: child,
                              );
                            },
                            child: RepaintBoundary(
                              child: Column(
                                children: [
                                  if (showHeading)
                                    GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: _toggleDock,
                                      child: SizedBox(
                                        width: headingWidth,
                                        child: RepaintBoundary(
                                          child: _MushafHeading(
                                            key: ValueKey(
                                              'mushaf-heading-$pageSurah',
                                            ),
                                            chapter: chapter,
                                            surah: pageSurah,
                                          ),
                                        ),
                                      ),
                                    ),
                                  Expanded(
                                    child: LayoutBuilder(
                                      builder: (context, body) {
                                        final footerHeight =
                                            footerCaption == null
                                            ? 0.0
                                            : math.min(
                                                _mushafHeadingHeight(
                                                  headingWidth,
                                                ),
                                                body.maxHeight * .32,
                                              );
                                        return Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            Positioned(
                                              left: 0,
                                              right: 0,
                                              top: 0,
                                              bottom: footerHeight,
                                              child: GestureDetector(
                                                behavior:
                                                    HitTestBehavior.opaque,
                                                onTap: _toggleDock,
                                                child: LayoutBuilder(
                                                  builder: (context, page) =>
                                                      _pageText(
                                                        page.maxWidth,
                                                        body.maxHeight +
                                                            (showHeading
                                                                ? headingHeight
                                                                : 0.0),
                                                        colors,
                                                      ),
                                                ),
                                              ),
                                            ),
                                            if (footerCaption != null)
                                              Positioned(
                                                left: 0,
                                                right: 0,
                                                bottom: 0,
                                                height: footerHeight,
                                                child: RepaintBoundary(
                                                  child: _MushafFooter(
                                                    key: ValueKey(
                                                      'mushaf-footer-$pageSurah',
                                                    ),
                                                    caption: footerCaption,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (showTools)
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 10,
                        child: Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: 650,
                              maxHeight: height * .48,
                            ),
                            child: _readerDock(height),
                          ),
                        ),
                      ),
                    if (showTools)
                      Positioned(
                        top: 4,
                        left: 8,
                        right: 8,
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 650),
                            child: IgnorePointer(
                              child: _readingStatusBar(colors),
                            ),
                          ),
                        ),
                      ),
                    if (_playing case final playing? when !_tafsir)
                      _audioControls(
                        playing,
                        constraints.biggest,
                        math.max(headingHeight, showTools ? 42.0 : 0.0),
                      ),
                    if (_tafsir) Positioned.fill(child: _tafsirSheet()),
                    if (_brightness != null && _brightness != 100)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: ColoredBox(
                            color: Colors.black.withValues(
                              alpha: (100 - _brightness!) / 175,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

double _mushafHeadingHeight(double width) => width * 0.215;

class _MushafHeading extends StatelessWidget {
  const _MushafHeading({super.key, required this.chapter, required this.surah});

  final _Chapter chapter;
  final int surah;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limits) {
      final width = limits.maxWidth;
      final height = _mushafHeadingHeight(width);
      const paper = Color(0xffd5d3c6);
      final art = CustomPaint(
        painter: const _MushafHeaderFramePainter(),
        size: Size(width, height),
      );
      final badgeSize = math.min(width * .062, height * .45);
      Widget badge(double x, int value) => Positioned(
        left: width * x - badgeSize / 2,
        top: (height - badgeSize) / 2,
        width: badgeSize,
        height: badgeSize,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: paper,
            shape: BoxShape.circle,
            border: Border.all(
              color: _MushafHeaderFramePainter._dark,
              width: 1.2,
            ),
            boxShadow: const [
              BoxShadow(
                color: _MushafHeaderFramePainter._gold,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: FittedBox(
              child: Text(
                ar(value),
                style: const TextStyle(
                  color: Color(0xff211a12),
                  fontFamily: 'Amiri',
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      );
      return SizedBox(
        width: width,
        height: height,
        child: Stack(
          children: [
            Positioned.fill(child: art),
            Positioned(
              left: width * .24,
              right: width * .24,
              top: height * .14,
              bottom: height * .14,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'سورة ${chapter.name}',
                    style: TextStyle(
                      color: const Color(0xff211a12),
                      fontFamily: 'Amiri',
                      fontWeight: FontWeight.w700,
                      height: 1,
                      fontSize: math.min(60, width * .085),
                    ),
                  ),
                ),
              ),
            ),
            badge(.206, chapter.verses.length),
            badge(.7835, surah),
          ],
        ),
      );
    },
  );
}

class _MushafFooter extends StatelessWidget {
  const _MushafFooter({super.key, required this.caption});

  final String caption;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limits) {
      final width = limits.maxWidth;
      final height = limits.maxHeight;
      return SizedBox(
        width: width,
        height: height,
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: const _MushafHeaderFramePainter(),
                size: Size(width, height),
              ),
            ),
            Positioned(
              left: width * .24,
              right: width * .24,
              top: height * .14,
              bottom: height * .14,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    caption,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: const Color(0xff211a12),
                      fontFamily: 'Amiri',
                      fontWeight: FontWeight.w700,
                      height: 1,
                      fontSize: math.min(60, width * .085),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _MushafHeaderFramePainter extends CustomPainter {
  const _MushafHeaderFramePainter();

  static const _paper = Color(0xffd5d3c6);
  static const _gold = Color(0xffb78a45);
  static const _dark = Color(0xff49372a);
  static const _blue = Color(0xff49627b);
  static const _green = Color(0xff55745f);

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(bounds, Paint()..color = _paper);
    canvas.drawRect(
      bounds.deflate(1.5),
      Paint()
        ..color = _dark
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    canvas.drawRect(
      bounds.deflate(5),
      Paint()
        ..color = _gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    final center = Path()
      ..moveTo(size.width * .245, size.height * .12)
      ..lineTo(size.width * .755, size.height * .12)
      ..quadraticBezierTo(
        size.width * .735,
        size.height * .18,
        size.width * .765,
        size.height * .28,
      )
      ..lineTo(size.width * .78, size.height * .5)
      ..lineTo(size.width * .765, size.height * .72)
      ..quadraticBezierTo(
        size.width * .735,
        size.height * .82,
        size.width * .755,
        size.height * .88,
      )
      ..lineTo(size.width * .245, size.height * .88)
      ..quadraticBezierTo(
        size.width * .265,
        size.height * .82,
        size.width * .235,
        size.height * .72,
      )
      ..lineTo(size.width * .22, size.height * .5)
      ..lineTo(size.width * .235, size.height * .28)
      ..quadraticBezierTo(
        size.width * .265,
        size.height * .18,
        size.width * .245,
        size.height * .12,
      )
      ..close();
    canvas.drawPath(center, Paint()..color = _paper);
    canvas.drawPath(
      center,
      Paint()
        ..color = _dark
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    canvas.drawPath(
      center,
      Paint()
        ..color = _gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8,
    );

    _paintOrnament(canvas, size, mirror: false);
    _paintOrnament(canvas, size, mirror: true);
  }

  void _paintOrnament(Canvas canvas, Size size, {required bool mirror}) {
    canvas.save();
    if (mirror) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final w = size.width;
    final h = size.height;
    final line = Paint()
      ..color = _dark
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, h * .025)
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = _blue;
    final green = Paint()..color = _green;
    final gold = Paint()..color = _gold;
    final curl = Path()
      ..moveTo(w * .025, h * .2)
      ..cubicTo(w * .12, h * -.12, w * .18, h * .4, w * .085, h * .5)
      ..cubicTo(w * .18, h * .6, w * .12, h * 1.12, w * .025, h * .8)
      ..moveTo(w * .07, h * .22)
      ..cubicTo(w * .14, h * .25, w * .12, h * .4, w * .07, h * .5)
      ..cubicTo(w * .12, h * .6, w * .14, h * .75, w * .07, h * .78)
      ..moveTo(w * .16, h * .24)
      ..quadraticBezierTo(w * .21, h * .5, w * .16, h * .76);
    canvas.drawPath(curl, line);
    canvas.drawPath(
      curl,
      Paint()
        ..color = _gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(.7, h * .012),
    );

    final flower = Offset(w * .12, h * .5);
    for (var petal = 0; petal < 8; petal++) {
      canvas
        ..save()
        ..translate(flower.dx, flower.dy)
        ..rotate(petal * math.pi / 4);
      final petalColor = petal.isEven ? fill : green;
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(0, -h * .105),
          width: h * .078,
          height: h * .14,
        ),
        petalColor,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(0, -h * .105),
          width: h * .078,
          height: h * .14,
        ),
        Paint()
          ..color = _gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(.6, h * .009),
      );
      canvas.restore();
    }
    canvas.drawCircle(flower, h * .052, gold);
    canvas.drawCircle(flower, h * .025, Paint()..color = _paper);
    for (final y in [h * .29, h * .71]) {
      canvas.drawCircle(Offset(w * .18, y), h * .025, green);
      canvas.drawCircle(Offset(w * .18, y), h * .012, gold);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MushafHeaderFramePainter oldDelegate) => false;
}

class WirdScreen extends StatefulWidget {
  const WirdScreen({super.key, required this.openReader});

  final OpenReader openReader;

  @override
  State<WirdScreen> createState() => _WirdScreenState();
}

class _WirdScreenState extends State<WirdScreen> {
  int? _pages;
  String? _start;
  int _chapter = 1;
  int _verse = 1;

  @override
  Widget build(BuildContext context) {
    final book = _catalog(context);
    final store = TaqwaScope.of(context).store;
    final plan = store.get<Map<String, dynamic>>('wird', {});
    final today = _today(store);
    final range = book.wird(plan, today);
    final hasPlan = plan.isNotEmpty;
    final start = _start ?? (hasPlan ? 'keep' : 'begin');
    final count = _pages ?? (plan['pages'] as int? ?? 4);
    final options = <String, String>{
      if (hasPlan) 'keep': 'من موضع الورد الحالي',
      'begin': 'من أول المصحف',
      'current': 'من آخر موضع قراءة',
      'choose': 'من سورة وآية أختارها',
    };
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const Text(
          'ورد اليوم',
          style: TextStyle(
            fontFamily: 'Amiri',
            fontWeight: FontWeight.w700,
            fontSize: 32,
          ),
        ),
        if (range != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('الصفحات ${ar(range.firstPage)}–${ar(range.lastPage)}'),
                  Text('تبدأ من ${book.reference(book.address(range.next))}'),
                  Text('تنتهي عند ${book.reference(book.address(range.end))}'),
                  const SizedBox(height: 7),
                  LinearProgressIndicator(
                    value:
                        (range.next - range.start) /
                        (range.end - range.start + 1),
                  ),
                  const SizedBox(height: 7),
                  FilledButton(
                    onPressed: () {
                      final (surah, verse) = book.address(range.next);
                      widget.openReader(surah, verse, inWird: true);
                    },
                    child: const Text('اقرأ ورد اليوم'),
                  ),
                  const Text('اضغط رقم آخر آية قرأتها ثم «احفظ التقدّم هنا».'),
                ],
              ),
            ),
          )
        else
          Text(
            !hasPlan
                ? 'قسّم قراءة المصحف إلى عدد صفحات يناسبك كل يوم.'
                : (plan['next'] as int) >= book.chapterOffsets.last
                ? 'أتممت القراءة في هذه الخطة.'
                : 'تمّ ورد اليوم. غدًا تكمل من الموضع التالي.',
          ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  hasPlan
                      ? 'تعديل مقدار الورد أو بدء خطة جديدة'
                      : 'إعداد خطة القراءة',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  value: count,
                  isExpanded: true,
                  menuMaxHeight: 290,
                  decoration: const InputDecoration(
                    labelText: 'صفحات في اليوم',
                  ),
                  items: [
                    for (var i = 1; i <= 30; i++)
                      DropdownMenuItem(value: i, child: Text(ar(i))),
                  ],
                  onChanged: (value) => setState(() => _pages = value),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: start,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'بداية القراءة'),
                  items: [
                    for (final option in options.entries)
                      DropdownMenuItem(
                        value: option.key,
                        child: Text(option.value),
                      ),
                  ],
                  onChanged: (value) => setState(() => _start = value),
                ),
                if (start == 'choose') ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int>(
                    value: _chapter,
                    menuMaxHeight: 280,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'السورة'),
                    items: [
                      for (var i = 0; i < book.chapters.length; i++)
                        DropdownMenuItem(
                          value: i + 1,
                          child: Text(book.chapters[i].name),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() {
                          _chapter = value;
                          _verse = 1;
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int>(
                    key: ValueKey(_chapter),
                    value: _verse,
                    isExpanded: true,
                    menuMaxHeight: 280,
                    decoration: const InputDecoration(labelText: 'الآية'),
                    items: [
                      for (
                        var i = 1;
                        i <= book.chapters[_chapter - 1].verses.length;
                        i++
                      )
                        DropdownMenuItem(value: i, child: Text(ar(i))),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _verse = value);
                    },
                  ),
                ],
                const SizedBox(height: 8),
                const Text('تقسيم الصفحات حسب فهرس مصحف المدينة.'),
                FilledButton(
                  onPressed: () {
                    if (start == 'keep') {
                      unawaited(store.put('wird', {...plan, 'pages': count}));
                      return;
                    }
                    final reading = store.get<List<dynamic>>('reading', [1, 1]);
                    final position = switch (start) {
                      'current' => book.offset(
                        reading.first as int,
                        reading.last as int,
                      ),
                      'choose' => book.offset(_chapter, _verse),
                      _ => 0,
                    };
                    unawaited(
                      store.put('wird', {
                        'start': position,
                        'next': position,
                        'pages': count,
                        'doneOn': '',
                      }),
                    );
                    setState(() => _start = 'keep');
                  },
                  child: const Text('حفظ خطة الورد'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
