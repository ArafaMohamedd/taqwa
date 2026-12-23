import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'foundation.dart';

const _hadithFilters = {
  'all': 'الكل',
  'fast': 'الصيام',
  'bukhari': 'البخاري',
  'muslim': 'مسلم',
  'saved': 'المحفوظة',
};

final _fastingWords = RegExp(r'صوم|صيام|صائم|رمضان|سحور|افطار');
final _hadithCatalogs = Expando<_HadithCatalog>();

class _Hadith {
  _Hadith(this.fields) : id = int.parse(fields['id'].toString());

  final Map<String, dynamic> fields;
  final int id;
  late final searchableText = normalizeArabic(
    '${fields['title']} ${fields['hadith_text']}',
  );
  late final searchableSource = normalizeArabic(
    fields['takhrij'] as String? ?? '',
  );
  late final _searchIndex = '$searchableText $searchableSource $id';

  String operator [](String key) => fields[key] as String? ?? '';

  bool matches(String filter, String query, Set<String> bookmarks) {
    final inCategory = switch (filter) {
      'fast' => _fastingWords.hasMatch(searchableText),
      'bukhari' =>
        searchableSource.contains('البخاري') ||
            searchableSource.contains('متفق عليه'),
      'muslim' =>
        searchableSource.contains('مسلم') ||
            searchableSource.contains('متفق عليه'),
      'saved' => bookmarks.contains('$id'),
      _ => true,
    };
    return inCategory && (query.isEmpty || _searchIndex.contains(query));
  }
}

class _HadithCatalog {
  _HadithCatalog(Map<String, dynamic> data)
    : entries = [
        for (final entry in data['entries'] as List<dynamic>)
          _Hadith(entry as Map<String, dynamic>),
      ];

  final List<_Hadith> entries;
  late final byId = {for (final entry in entries) entry.id: entry};
}

class HadithScreen extends StatefulWidget {
  const HadithScreen({super.key, this.initialId});

  final int? initialId;

  @override
  State<HadithScreen> createState() => _HadithScreenState();
}

class _HadithScreenState extends State<HadithScreen> {
  static const _pageSize = 35;
  final _queryController = TextEditingController();
  late Future<_HadithCatalog> _catalog;
  late Set<String> _bookmarks;
  late int? _selectedId = widget.initialId;
  TaqwaStore? _store;
  String _filter = 'all';
  String _query = '';
  int _visibleCount = _pageSize;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = TaqwaScope.of(context);
    if (!identical(_store, scope.store)) {
      _store = scope.store;
      _bookmarks = scope.store
          .get<List<dynamic>>('hadith', const [])
          .map((id) => id.toString())
          .toSet();
      _catalog = _loadCatalog();
    }
  }

  Future<_HadithCatalog> _loadCatalog() async {
    final data = await TaqwaScope.of(context).data.load('hadith');
    return _hadithCatalogs[data] ??= _HadithCatalog(data);
  }

  @override
  void didUpdateWidget(covariant HadithScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialId != widget.initialId) {
      _selectedId = widget.initialId;
    }
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  void _toggleBookmark(int id) {
    setState(() {
      if (!_bookmarks.remove('$id')) _bookmarks.add('$id');
    });
    unawaited(_store!.put('hadith', _bookmarks.toList()));
  }

  void _openHadith(int id) {
    FocusScope.of(context).unfocus();
    setState(() => _selectedId = id);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_HadithCatalog>(
      future: _catalog,
      builder: (context, snapshot) {
        final catalog = snapshot.data;
        if (catalog == null) {
          return ListView(
            padding: _screenPadding,
            children: [
              _heading,
              if (snapshot.hasError) ...[
                const Text('تعذّر فتح مكتبة الأحاديث.'),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton(
                    onPressed: () => setState(() => _catalog = _loadCatalog()),
                    child: const Text('إعادة المحاولة'),
                  ),
                ),
              ] else
                const Text('جارٍ فتح المكتبة…'),
            ],
          );
        }

        final entry = catalog.byId[_selectedId];
        if (entry == null) return _library(catalog);
        return _detail(entry);
      },
    );
  }

  static const _heading = _ScreenHeading(
    title: 'مكتبة الأحاديث',
    subtitle: 'موسوعة الأحاديث النبوية • الإصدار العربي ١٫٨٫٠',
  );

  Widget _library(_HadithCatalog catalog) {
    final matches = catalog.entries
        .where((entry) => entry.matches(_filter, _query, _bookmarks))
        .toList(growable: false);
    final visible = math.min(_visibleCount, matches.length);
    final showMore = visible < matches.length;
    return CustomScrollView(
      key: const PageStorageKey('hadith-library'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: _screenPadding.copyWith(bottom: 0),
          sliver: SliverList.list(
            children: [
              _heading,
              _CategoryTabs(
                labels: _hadithFilters,
                selected: _filter,
                onSelected: (filter) => setState(() {
                  _filter = filter;
                  _visibleCount = _pageSize;
                }),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _queryController,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  labelText: 'بحث في الأحاديث',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) => setState(() {
                  _query = normalizeArabic(value);
                  _visibleCount = _pageSize;
                }),
              ),
              const SizedBox(height: 12),
              Text(
                matches.isEmpty
                    ? 'لا توجد نتائج.'
                    : '${ar(matches.length)} حديث',
                style: _mutedStyle(context),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
        SliverPadding(
          padding: _screenPadding.copyWith(top: 0),
          sliver: SliverList.builder(
            itemCount: visible + (showMore ? 1 : 0),
            itemBuilder: (context, index) {
              if (index == visible) {
                return Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton(
                    onPressed: () => setState(() => _visibleCount += _pageSize),
                    child: const Text('عرض أحاديث أخرى'),
                  ),
                );
              }
              final entry = matches[index];
              final description = [
                entry['grade'],
                entry['takhrij'],
              ].where((value) => value.isNotEmpty).join(' • ');
              return Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: _Panel(
                  child: InkWell(
                    onTap: () => _openHadith(entry.id),
                    child: Padding(
                      padding: const EdgeInsets.all(13),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            entry['title'],
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          if (description.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(description, style: _mutedStyle(context)),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _detail(_Hadith entry) {
    final saved = _bookmarks.contains('${entry.id}');
    const fields = {
      'explanation': 'الشرح',
      'word_meanings': 'معاني الكلمات',
      'benefits': 'الفوائد',
    };
    return ListView(
      key: PageStorageKey('hadith-${entry.id}'),
      padding: _screenPadding,
      children: [
        _heading,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () => setState(() => _selectedId = null),
              icon: const Icon(Icons.arrow_back),
              label: const Text('رجوع للمكتبة'),
            ),
            OutlinedButton.icon(
              onPressed: () => _toggleBookmark(entry.id),
              icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border),
              label: Text(saved ? 'إزالة من المحفوظات' : 'حفظ الحديث'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _Panel(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry['title'], style: _headingStyle(context, 29)),
                if (entry['grade'].isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        color: Theme.of(context).colorScheme.surfaceContainer,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        child: Text(
                          entry['grade'],
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                SelectableText(entry['hadith_text'], style: _recitalStyle),
                const SizedBox(height: 6),
                Text(entry['takhrij'], style: _mutedStyle(context)),
                for (final field in fields.entries)
                  if (entry[field.key].isNotEmpty)
                    _Disclosure(
                      label: field.value,
                      children: [
                        SelectableText(
                          entry[field.key],
                          style: const TextStyle(height: 1.9),
                        ),
                      ],
                    ),
                const SizedBox(height: 6),
                TextButton.icon(
                  onPressed: () => _openSource(entry['link']),
                  icon: const Icon(Icons.open_in_new, size: 17),
                  label: const Text('صفحة الحديث في الموسوعة'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openSource(String source) async {
    final uri = Uri.tryParse(source);
    try {
      if (uri != null &&
          await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        return;
      }
    } on Exception {
      // The device may have no handler for the source URL.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('تعذّر فتح صفحة الحديث.')));
  }
}

const _screenPadding = EdgeInsets.fromLTRB(14, 20, 14, 22);
const _recitalStyle = TextStyle(
  fontFamily: 'Mushaf',
  fontSize: 25,
  height: 1.9,
);

TextStyle _headingStyle(BuildContext context, double size) => TextStyle(
  color: Theme.of(context).colorScheme.primary,
  fontFamily: 'Amiri',
  fontWeight: FontWeight.bold,
  fontSize: size,
  height: 1.2,
);

TextStyle _mutedStyle(BuildContext context) => TextStyle(
  color: Theme.of(context).colorScheme.onSurfaceVariant,
  height: 1.7,
);

class _ScreenHeading extends StatelessWidget {
  const _ScreenHeading({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: _headingStyle(context, 36)),
          const SizedBox(height: 6),
          Text(subtitle, style: _mutedStyle(context)),
        ],
      ),
    );
  }
}

class _CategoryTabs extends StatelessWidget {
  const _CategoryTabs({
    required this.labels,
    required this.selected,
    required this.onSelected,
  });

  final Map<String, String> labels;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 7,
      runSpacing: 4,
      children: [
        for (final option in labels.entries)
          ChoiceChip(
            label: Text(option.value),
            selected: option.key == selected,
            showCheckmark: false,
            backgroundColor: colors.surfaceContainerLow,
            selectedColor: colors.secondaryContainer,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            onSelected: (_) => onSelected(option.key),
          ),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _Disclosure extends StatelessWidget {
  const _Disclosure({required this.label, required this.children});

  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      title: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      tilePadding: EdgeInsets.zero,
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      childrenPadding: const EdgeInsets.only(bottom: 10),
      children: children,
    );
  }
}

class _Dhikr {
  const _Dhikr(this.key, this.label, this.text, this.target, this.hadith);

  final String key;
  final String label;
  final Object text;
  final int target;
  final int hadith;
}

const _commonAdhkar = [
  _Dhikr(
    'forgiveness',
    'سيد الاستغفار',
    'اللهم أنت ربي لا إله إلا أنت، خلقتني وأنا عبدك، وأنا على عهدك ووعدك ما استطعت، أعوذ بك من شر ما صنعت، أبوء لك بنعمتك عليّ، وأبوء بذنبي، فاغفر لي فإنه لا يغفر الذنوب إلا أنت.',
    1,
    5503,
  ),
  _Dhikr(
    'protection',
    'بسم الله الذي لا يضر',
    'بسم الله الذي لا يضر مع اسمه شيء في الأرض ولا في السماء وهو السميع العليم.',
    3,
    6093,
  ),
  _Dhikr('surahs', 'الإخلاص والمعوّذتان', [112, 113, 114], 3, 6082),
];

const _freePhrases = [
  _Dhikr('subhan', 'سبحان الله', 'سبحان الله', 0, 5477),
  _Dhikr('hamd', 'الحمد لله', 'الحمد لله', 0, 5477),
  _Dhikr('akbar', 'الله أكبر', 'الله أكبر', 0, 5477),
  _Dhikr('tahlil', 'لا إله إلا الله', 'لا إله إلا الله', 0, 5477),
  _Dhikr('praise', 'سبحان الله وبحمده', 'سبحان الله وبحمده', 100, 5516),
  _Dhikr('istighfar', 'أستغفر الله', 'أستغفر الله', 0, 10947),
];

const _dhikrGroups = <String, (String, List<_Dhikr>)>{
  'morning': (
    'الصباح',
    [
      _Dhikr(
        'morning',
        'اللهم بك أصبحنا',
        'اللهم بك أصبحنا، وبك أمسينا، وبك نحيا، وبك نموت، وإليك النشور.',
        1,
        5490,
      ),
      ..._commonAdhkar,
    ],
  ),
  'evening': (
    'المساء',
    [
      _Dhikr(
        'evening',
        'اللهم بك أمسينا',
        'اللهم بك أمسينا، وبك أصبحنا، وبك نحيا، وبك نموت، وإليك المصير.',
        1,
        5490,
      ),
      ..._commonAdhkar,
      _Dhikr(
        'shelter',
        'الاستعاذة بكلمات الله',
        'أعوذ بكلمات الله التامات من شر ما خلق.',
        3,
        66086,
      ),
    ],
  ),
  'prayer': (
    'بعد الصلاة',
    [
      _Dhikr('forgive', 'الاستغفار', 'أستغفر الله', 3, 10947),
      _Dhikr(
        'peace',
        'اللهم أنت السلام',
        'اللهم أنت السلام، ومنك السلام، تباركت ذا الجلال والإكرام.',
        1,
        10947,
      ),
      _Dhikr('subhan', 'سبحان الله', 'سبحان الله', 33, 10948),
      _Dhikr('hamd', 'الحمد لله', 'الحمد لله', 33, 10948),
      _Dhikr('akbar', 'الله أكبر', 'الله أكبر', 33, 10948),
      _Dhikr(
        'finish',
        'تمام المائة',
        'لا إله إلا الله وحده لا شريك له، له الملك وله الحمد وهو على كل شيء قدير.',
        1,
        10948,
      ),
    ],
  ),
  'sleep': (
    'قبل النوم',
    [
      _Dhikr('surahs', 'الإخلاص والمعوّذتان', [112, 113, 114], 3, 5879),
    ],
  ),
  'other': (
    'أدعية يومية',
    [
      _Dhikr(
        'leaving',
        'الخروج من المنزل',
        'بسم الله، توكلت على الله، ولا حول ولا قوة إلا بالله.',
        1,
        3504,
      ),
      _Dhikr('mosque', 'دخول المسجد', 'اللهم افتح لي أبواب رحمتك.', 1, 65092),
      _Dhikr(
        'mosque-out',
        'الخروج من المسجد',
        'اللهم إني أسألك من فضلك.',
        1,
        65092,
      ),
      _Dhikr(
        'azan',
        'بعد سماع الأذان',
        'اللهم رب هذه الدعوة التامة، والصلاة القائمة، آت محمدًا الوسيلة والفضيلة، وابعثه مقامًا محمودًا الذي وعدته.',
        1,
        10635,
      ),
      _Dhikr(
        'washroom',
        'دخول الخلاء',
        'اللهم إني أعوذ بك من الخبث والخبائث.',
        1,
        3150,
      ),
      _Dhikr(
        'healing',
        'الدعاء للمريض',
        'أذهب الباس، رب الناس، واشف أنت الشافي، لا شفاء إلا شفاؤك، شفاء لا يغادر سقمًا.',
        1,
        5542,
      ),
    ],
  ),
  'free': ('السبحة الحرة', _freePhrases),
};

class AdhkarScreen extends StatefulWidget {
  const AdhkarScreen({super.key, required this.openHadith});

  final void Function(int) openHadith;

  @override
  State<AdhkarScreen> createState() => _AdhkarScreenState();
}

class _AdhkarScreenState extends State<AdhkarScreen> {
  static const _storageKey = 'dhikr-counts';
  static final _labels = {
    for (final group in _dhikrGroups.entries) group.key: group.value.$1,
  };

  TaqwaStore? _store;
  late Map<String, dynamic> _counts;
  String _group = 'morning';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = TaqwaScope.of(context).store;
    if (!identical(_store, store)) {
      _store = store;
      _counts = Map<String, dynamic>.of(
        store.get<Map<String, dynamic>>(_storageKey, const {}),
      );
    }
  }

  String _bucket(DateTime date) =>
      _group == 'free' ? _group : '$_group-${_dateKey(date)}';

  static String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  Map<String, dynamic> _dailyCounts(String bucket) {
    final daily = _counts[bucket];
    return daily is Map<String, dynamic> ? daily : const {};
  }

  void _saveCounts(DateTime date, String bucket, Map<String, dynamic> counts) {
    final cutoff = _dateKey(DateTime.utc(date.year, date.month, date.day - 30));
    setState(() {
      _counts = {
        for (final entry in _counts.entries)
          if (entry.key == 'free' ||
              (entry.key.length >= 10 &&
                  entry.key
                          .substring(entry.key.length - 10)
                          .compareTo(cutoff) >=
                      0))
            entry.key: entry.value,
        bucket: counts,
      };
    });
    unawaited(_store!.put(_storageKey, _counts));
  }

  void _updateCount(_Dhikr dhikr, {bool reset = false}) {
    final date = localCivilDate(_store!);
    final bucket = _bucket(date);
    final counts = Map<String, dynamic>.of(_dailyCounts(bucket));
    final current = counts[dhikr.key] as int? ?? 0;
    if (reset) {
      counts.remove(dhikr.key);
    } else if (dhikr.target == 0 || current < dhikr.target) {
      counts[dhikr.key] = current + 1;
    }
    _saveCounts(date, bucket, counts);
  }

  @override
  Widget build(BuildContext context) {
    final date = localCivilDate(_store!);
    final bucket = _bucket(date);
    final counts = _dailyCounts(bucket);
    final chapters = TaqwaScope.of(context).data.chapters;

    return ListView(
      padding: _screenPadding,
      children: [
        const _ScreenHeading(
          title: 'الأذكار والسبحة',
          subtitle: 'اضغط على الخرزة بعد كل تسبيحة.',
        ),
        _CategoryTabs(
          labels: _labels,
          selected: _group,
          onSelected: (group) => setState(() => _group = group),
        ),
        const SizedBox(height: 12),
        if (_group == 'prayer') ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: () {
                final today = localCivilDate(_store!);
                _saveCounts(today, _bucket(today), const {});
              },
              child: const Text('بدء جلسة جديدة'),
            ),
          ),
          const SizedBox(height: 10),
        ],
        for (final dhikr in _dhikrGroups[_group]!.$2)
          Padding(
            key: ValueKey('$bucket-${dhikr.key}'),
            padding: const EdgeInsets.only(bottom: 9),
            child: _DhikrCard(
              dhikr: dhikr,
              chapters: chapters,
              count: counts[dhikr.key] as int? ?? 0,
              increment: () => _updateCount(dhikr),
              reset: () => _updateCount(dhikr, reset: true),
              openHadith: () => widget.openHadith(dhikr.hadith),
            ),
          ),
      ],
    );
  }
}

class _DhikrCard extends StatelessWidget {
  const _DhikrCard({
    required this.dhikr,
    required this.chapters,
    required this.count,
    required this.increment,
    required this.reset,
    required this.openHadith,
  });

  final _Dhikr dhikr;
  final List<dynamic> chapters;
  final int count;
  final VoidCallback increment;
  final VoidCallback reset;
  final VoidCallback openHadith;

  @override
  Widget build(BuildContext context) {
    final text = dhikr.text;
    final target = dhikr.target;
    final complete = target > 0 && count >= target;

    return _Panel(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(dhikr.label, style: _headingStyle(context, 29)),
            if (text is List<int>)
              _Disclosure(
                label: 'عرض السور',
                children: [
                  for (final surah in text)
                    _Surah(chapter: chapters[surah - 1]),
                ],
              )
            else if (text != dhikr.label)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: SelectableText(text as String, style: _recitalStyle),
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 7,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _DhikrBead(
                  value: target == 0
                      ? ar(count)
                      : '${ar(count)} / ${ar(target)}',
                  label: dhikr.label,
                  onTap: complete ? null : increment,
                ),
                OutlinedButton(
                  onPressed: count == 0 ? null : reset,
                  child: const Text('تصفير'),
                ),
                OutlinedButton(
                  onPressed: openHadith,
                  child: const Text('الحديث وشرحه'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Text(
                complete
                    ? 'اكتمل الذكر'
                    : target == 0
                    ? 'عدّ مفتوح'
                    : 'اضغط للعد حتى ${ar(target)}',
                style: _mutedStyle(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Surah extends StatelessWidget {
  const _Surah({required this.chapter});

  final Map<String, dynamic> chapter;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            chapter['name'] as String,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          SelectableText(
            (chapter['verses'] as List<dynamic>).join(' ۝ '),
            style: _recitalStyle,
          ),
        ],
      ),
    );
  }
}

class _DhikrBead extends StatefulWidget {
  const _DhikrBead({
    required this.value,
    required this.label,
    required this.onTap,
  });

  final String value;
  final String label;
  final VoidCallback? onTap;

  @override
  State<_DhikrBead> createState() => _DhikrBeadState();
}

class _DhikrBeadState extends State<_DhikrBead>
    with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  void _tap() {
    widget.onTap?.call();
    if (!MediaQuery.disableAnimationsOf(context)) _spin.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      label: widget.label,
      hint: enabled ? 'اضغط للعد' : 'اكتمل الذكر',
      value: widget.value,
      button: true,
      enabled: enabled,
      onTap: enabled ? _tap : null,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: 88,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Opacity(
              opacity: enabled ? 1 : 0.7,
              child: AnimatedBuilder(
                animation: _spin,
                child: const _BeadSurface(),
                builder: (context, surface) {
                  final progress = Curves.easeOut.transform(_spin.value);
                  final bounce = math.sin(progress * math.pi);
                  return Transform.translate(
                    offset: Offset(0, -5 * bounce),
                    child: Transform.rotate(
                      angle: 2 * math.pi * progress,
                      child: Transform.scale(
                        scale: 1 - .06 * bounce,
                        child: surface,
                      ),
                    ),
                  );
                },
              ),
            ),
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: enabled ? _tap : null,
                child: SizedBox.expand(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        widget.value,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          shadows: [
                            Shadow(blurRadius: 2, color: Color(0xff102d26)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BeadSurface extends StatelessWidget {
  const _BeadSurface();

  static const _base = Color(0xff1b5247);
  static const _groove = Color(0xff226453);
  static const _grooveColors = [
    _base,
    _groove,
    _base,
    _groove,
    _base,
    _groove,
    _base,
    _groove,
    _base,
    _groove,
    _base,
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 82,
      height: 82,
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xff174c3b)),
        gradient: const SweepGradient(colors: _grooveColors),
        boxShadow: const [
          BoxShadow(
            blurRadius: 5,
            offset: Offset(0, 3),
            color: Color(0x3814392f),
          ),
        ],
      ),
      foregroundDecoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: Alignment(-.4, -.54),
          radius: .52,
          colors: [Color(0x8070a486), Colors.transparent],
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0x57b6d8c2)),
        ),
      ),
    );
  }
}
