import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taqwa_flutter/daily_model.dart';
import 'package:taqwa_flutter/foundation.dart';
import 'package:taqwa_flutter/main.dart';
import 'package:taqwa_flutter/quran_screens.dart';
import 'package:timezone/data/latest_all.dart' as tz;

final _mushafPage = find.byKey(const ValueKey('mushaf-page-text'));

Iterable<RichText> _mushafSections(WidgetTester tester) =>
    tester.widgetList<RichText>(
      find.descendant(
        of: _mushafPage,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is RichText && widget.text.style?.fontFamily == 'Mushaf',
        ),
      ),
    );

String _mushafText(WidgetTester tester) => _mushafSections(tester)
    .map((section) => section.text.toPlainText(includeSemanticsLabels: false))
    .join(' ')
    .replaceAll(RegExp(r'[ \n]+'), ' ')
    .trim();

// Justified rows insert tatweel (kashida) to reach the page edge, so text
// comparisons strip it from both sides.
String _withoutKashida(String text) => text.replaceAll('\u0640', '');

String _plainMushafText(WidgetTester tester) =>
    _mushafText(tester).replaceAll('ـ', '');

void main() {
  late TaqwaData data;
  late TaqwaStore store;
  setUpAll(() async {
    tz.initializeTimeZones();
    final fontBytes = File(
      'assets/fonts/AmiriQuran-Regular.ttf',
    ).readAsBytesSync();
    final font = FontLoader('Mushaf')
      ..addFont(Future.value(ByteData.sublistView(fontBytes)));
    await font.load();
    final quran =
        jsonDecode(File('assets/data/quran.json').readAsStringSync())
            as Map<String, dynamic>;
    final months =
        jsonDecode(File('assets/data/hijri-months.json').readAsStringSync())
            as List<dynamic>;
    data = TaqwaData(quran, months);
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = TaqwaStore(await SharedPreferences.getInstance());
  });

  testWidgets('opening surah footers stay below the verses', (tester) async {
    tester.view.physicalSize = const Size(432, 864);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      TaqwaScope(
        data: data,
        store: store,
        child: const MaterialApp(home: QuranReaderScreen(surah: 1, verse: 1)),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> expectFooterBelowVerses(int surah, String caption) async {
      final footer = find.byKey(ValueKey('mushaf-footer-$surah'));
      expect(footer, findsOneWidget);
      expect(find.text(caption), findsOneWidget);
      final finalVerse = _mushafSections(tester).last;
      expect(
        tester.getRect(find.byWidget(finalVerse)).bottom,
        lessThanOrEqualTo(tester.getRect(footer).top),
      );
    }

    await expectFooterBelowVerses(1, 'وآياتها سبع');
    await tester.dragFrom(const Offset(90, 320), const Offset(190, 0));
    await tester.pumpAndSettle();
    await expectFooterBelowVerses(2, 'وآياتها مائتان وست وثمانون');
  });

  test('Offline sources contain all chapters and canonical pages', () {
    expect(data.chapters.length, 114);
    expect(data.pages.length, 604);
    expect(
      data.chapters.fold<int>(
        0,
        (count, surah) => count + (surah['verses'] as List).length,
      ),
      6236,
    );
  });

  testWidgets(
    'Reader preserves page text when its tools open',
    (tester) async {
      tester.view.physicalSize = const Size(420, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(TaqwaApp(data: data, store: store));
      await tester.pumpAndSettle();
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      await store.put('reading', [1, 2]);
      await tester.pumpAndSettle();
      expect(
        identical(tester.widget<MaterialApp>(find.byType(MaterialApp)), app),
        isTrue,
      );
      await tester.tap(find.text('تابع القراءة'));
      await tester.pumpAndSettle();
      final first = tester.widget<Column>(_mushafPage);
      final firstText = _plainMushafText(tester);
      final fatihaRows = _mushafSections(tester).toList();
      expect(fatihaRows.length, greaterThanOrEqualTo(7));
      final openingSize = fatihaRows.last.text.style!.fontSize!;
      final lineHeight = fatihaRows.last.text.style!.height;
      expect(
        fatihaRows.map((line) => line.text.style?.height),
        everyElement(lineHeight),
      );
      expect(
        find.descendant(
          of: _mushafPage,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Transform && widget.transform.entry(0, 0) != 1,
          ),
        ),
        findsNothing,
      );
      expect(openingSize, greaterThan(0));
      expect(
        fatihaRows.map((line) => line.text.style?.fontSize),
        everyElement(isNotNull),
      );
      expect(tester.getSize(_mushafPage).height, greaterThan(250));
      expect(_mushafSections(tester).first.textAlign, TextAlign.center);
      expect(_mushafSections(tester).last.textAlign, TextAlign.start);
      expect(
        fatihaRows.first.text
            .toPlainText(includeSemanticsLabels: false)
            .replaceAll('ـ', ''),
        "${(data.chapters[0]['verses'][0] as String).replaceAll('ـ', '')}\u00a0﴿١﴾",
      );
      await tester.tap(find.text('سورة الفاتحة').first);
      await tester.pumpAndSettle();
      expect(find.text('التفسير'), findsOneWidget);
      expect(tester.widget<Column>(_mushafPage).key, first.key);
      expect(_plainMushafText(tester), firstText);
      await tester.dragFrom(const Offset(90, 320), const Offset(190, 0));
      await tester.pumpAndSettle();
      final baqaraHeading = find.byKey(const ValueKey('mushaf-heading-2'));
      expect(baqaraHeading, findsOneWidget);
      expect(tester.widget<Column>(_mushafPage), isNot(same(first)));
      final openingSections = _mushafSections(tester).toList();
      expect(openingSections.length, greaterThanOrEqualTo(7));
      expect(
        openingSections.first.text.toPlainText(),
        data.chapters[0]['verses'][0],
      );
      expect(openingSections.first.textAlign, TextAlign.center);
      expect(openingSections.last.textAlign, TextAlign.start);
      expect(
        openingSections
            .skip(1)
            .take(openingSections.length - 2)
            .map((section) => section.textAlign),
        everyElement(TextAlign.start),
      );
      final baqaraSize = openingSections.last.text.style!.fontSize!;
      final baqaraLineHeight = openingSections.last.text.style!.height;
      expect(baqaraSize, greaterThan(0));
      expect(
        openingSections.map((section) => section.text.style?.height),
        everyElement(baqaraLineHeight),
      );
      expect(tester.getSize(_mushafPage).height, greaterThan(250));
      expect(
        openingSections.map((section) => section.text.style?.fontSize),
        everyElement(isNotNull),
      );
      final lastRow = tester.renderObject<RenderParagraph>(
        find.byWidget(openingSections.last),
      );
      final lastLineBoxes = lastRow.getBoxesForSelection(
        TextSelection(
          baseOffset: 0,
          extentOffset: openingSections.last.text
              .toPlainText(includeSemanticsLabels: false)
              .length,
        ),
      );
      final rightEdge = lastLineBoxes
          .map((box) => box.right)
          .reduce((left, right) => left > right ? left : right);
      expect(rightEdge, closeTo(tester.getSize(find.byWidget(openingSections.last)).width, 1));
      final thirdRow = find.byWidget(openingSections[2]);
      expect(
        tester.getRect(thirdRow).width,
        closeTo(tester.getRect(_mushafPage).width - 30, 2),
      );
      expect(
        _plainMushafText(tester),
        contains((data.chapters[1]['verses'][0] as String).replaceAll('ـ', '')),
      );

      await tester.dragFrom(const Offset(90, 320), const Offset(190, 0));
      await tester.pumpAndSettle();
      expect(baqaraHeading, findsNothing);
      expect(tester.getTopLeft(_mushafPage).dy, lessThan(32));
      expect(
        _plainMushafText(tester),
        startsWith(
          (data.chapters[1]['verses'][5] as String).replaceAll('ـ', ''),
        ),
      );
      expect(_mushafSections(tester).first.textAlign, TextAlign.start);
      expect(_mushafSections(tester).last.textAlign, TextAlign.start);
      final continuationSizes = _mushafSections(
        tester,
      ).map((section) => section.text.style?.fontSize);
      expect(continuationSizes, everyElement(continuationSizes.first));
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets(
    'Al-Fath keeps natural spacing and reader tools show the current verse',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        TaqwaScope(
          data: data,
          store: store,
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: QuranReaderScreen(surah: 48, verse: 1),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(_mushafSections(tester).first.textAlign, TextAlign.center);
      expect(
        _withoutKashida(_mushafText(tester)),
        contains(_withoutKashida(data.chapters[47]['verses'][0] as String)),
      );
      await tester.tap(find.text('سورة الفتح'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('المزيد'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check), findsOneWidget);
      expect(find.text('استمع إلى الآية ١'), findsOneWidget);
      await tester.tap(find.text('حفظ الآية ١'));
      await tester.pumpAndSettle();
      expect(store.get<List<dynamic>>('verses', []), ['48:1']);
      await tester.tap(find.text('المزيد'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check), findsNothing);
      expect(find.text('استمع إلى الآية ١'), findsNothing);
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets(
    'Reader choices sit inside their boxes and audio can move',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final messenger = tester.binding.defaultBinaryMessenger;
      const audio = MethodChannel('xyz.luan/audioplayers');
      MethodChannel? events;
      messenger.setMockMethodCallHandler(audio, (call) async {
        final playerId = call.arguments['playerId'];
        if (call.method == 'create') {
          final channel = MethodChannel(
            'xyz.luan/audioplayers/events/$playerId',
          );
          events = channel;
          messenger.setMockMethodCallHandler(channel, (call) async => null);
        }
        if (call.method == 'setSourceUrl') {
          throw PlatformException(code: 'offline_test');
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(audio, null);
        if (events case final channel?) {
          messenger.setMockMethodCallHandler(channel, null);
        }
      });
      await store.put('reciter', 'Minshawy_Murattal_128kbps');
      await store.put('size', 'largest');
      await tester.pumpWidget(
        TaqwaScope(
          data: data,
          store: store,
          child: const MaterialApp(home: QuranReaderScreen(surah: 1, verse: 3)),
        ),
      );
      await tester.pumpAndSettle();
      final sections = _mushafSections(tester).toList();
      final size = sections.last.text.style!.fontSize!;
      expect(
        sections.skip(1).map((section) => section.text.style?.fontSize),
        everyElement(size),
      );
      expect(size, greaterThanOrEqualTo(30));
      expect(
        sections.first.text.style?.fontSize,
        inInclusiveRange(24, size * 1.08),
      );
      expect(sections.first.textAlign, TextAlign.center);
      expect(sections.last.textAlign, TextAlign.start);
      final verses = (data.chapters[0]['verses'] as List).cast<String>();
      expect(
        _withoutKashida(
          sections.first.text.toPlainText(includeSemanticsLabels: false),
        ),
        _withoutKashida('${verses[0]}\u00a0﴿١﴾'),
      );
      expect(
        _withoutKashida(_mushafText(tester)),
        _withoutKashida(
          verses.indexed
              .map((verse) => '${verse.$2}\u00a0﴿${ar(verse.$1 + 1)}﴾')
              .join(' '),
        ),
      );
      await tester.tap(find.text('سورة الفاتحة'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('المزيد'));
      await tester.pumpAndSettle();
      for (final (label, value) in [
        ('القارئ', 'محمد صديق المنشاوي'),
        ('حجم الخط', 'كبير جدًا'),
      ]) {
        final box = find.byKey(ValueKey(label));
        expect(tester.widget<Material>(box).color, Colors.white);
        final rect = tester.getRect(box);
        for (final line in [label, value]) {
          final text = find.descendant(of: box, matching: find.text(line));
          expect(text, findsOneWidget);
          final bounds = tester.getRect(text);
          expect(bounds.top, greaterThan(rect.top));
          expect(bounds.bottom, lessThan(rect.bottom));
        }
      }
      await tester.tap(find.text('استمع إلى الآية ٣'));
      await tester.pumpAndSettle();
      final handle = find.byIcon(Icons.drag_indicator);
      final before = tester.getCenter(handle);
      await tester.drag(handle, const Offset(-30, 125));
      await tester.pumpAndSettle();
      expect(tester.getCenter(handle).dy, greaterThan(before.dy + 80));
      await tester.tap(find.byTooltip('تصغير مشغّل التلاوة'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('تكبير مشغّل التلاوة'), findsOneWidget);
      final smallPlayer = find.ancestor(
        of: handle,
        matching: find.byType(Card),
      );
      expect(tester.getSize(smallPlayer).width, lessThan(190));
      await tester.tap(find.byTooltip('إغلاق مشغّل التلاوة'));
      await tester.pumpAndSettle();
      expect(handle, findsNothing);
      await tester.tap(find.text('سورة الفاتحة').first);
      await tester.pumpAndSettle();
      expect(find.text('المزيد'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets(
    'Reader shortcuts open tabs, jump to a searched verse, and share it',
    (tester) async {
      tester.view.physicalSize = const Size(420, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const channel = MethodChannel('org.taqwa.app/share');
      String? shared;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'shareText');
        shared = call.arguments as String;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        TaqwaScope(
          data: data,
          store: store,
          child: const MaterialApp(home: QuranReaderScreen(surah: 1, verse: 1)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('سورة الفاتحة'));
      await tester.pumpAndSettle();
      for (final (shortcut, tab) in [
        ('الفهرس', 'السور'),
        ('الأجزاء', 'الأجزاء'),
        ('الصفحات', 'الصفحات'),
      ]) {
        await tester.tap(find.text(shortcut));
        await tester.pumpAndSettle();
        final chip = find.widgetWithText(ChoiceChip, tab);
        expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('بحث'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'نعبد');
      await tester.pumpAndSettle();
      expect(find.text('الفاتحة • آية ٥'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '٢:٢٥٥');
      await tester.pumpAndSettle();
      await tester.tap(find.text('البقرة • آية ٢٥٥'));
      await tester.pumpAndSettle();
      expect(find.text('سورة البقرة'), findsNothing);
      await tester.tapAt(const Offset(20, 200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('مشاركة'));
      await tester.pumpAndSettle();
      expect(shared, startsWith(data.chapters[1]['verses'][254] as String));
      expect(shared, endsWith('سورة البقرة • آية ٢٥٥'));
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets(
    'Short surahs keep the same selected font size',
    (tester) async {
      tester.view.physicalSize = const Size(393, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final (surah, name) in [(108, 'الكوثر'), (114, 'الناس')]) {
        await tester.pumpWidget(
          TaqwaScope(
            data: data,
            store: store,
            child: MaterialApp(
              home: QuranReaderScreen(
                key: ValueKey(surah),
                surah: surah,
                verse: 1,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('سورة $name'), findsOneWidget);
        final sizes = _mushafSections(
          tester,
        ).map((section) => section.text.style!.fontSize!).toList();
        final bodySize = sizes.skip(1).first;
        expect(bodySize, inInclusiveRange(16, 31));
        for (final size in sizes) {
          expect(
            size,
            anyOf(closeTo(bodySize, .05), closeTo(bodySize * 1.08, .05)),
          );
        }
        final source = (data.chapters[surah - 1]['verses'] as List).indexed
            .map((verse) => '${verse.$2}\u00a0﴿${ar(verse.$1 + 1)}﴾')
            .join(' ');
        expect(
          _withoutKashida(_mushafText(tester)),
          contains(_withoutKashida(source)),
        );
      }
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets(
    'Canonical pages keep every verse in order, including shared surah boundaries',
    (tester) async {
      tester.view.physicalSize = const Size(393, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final chapters = data.chapters;
      final offsets = <int>[0];
      final verses = <String>[];
      for (final chapter in chapters) {
        final text = chapter['verses'] as List;
        verses.addAll(
          text.indexed.map((entry) => '${entry.$2}\u00a0﴿${ar(entry.$1 + 1)}﴾'),
        );
        offsets.add(verses.length);
      }
      final starts = [
        for (final page in data.pages)
          offsets[(page[0] as int) - 1] + (page[1] as int) - 1,
        verses.length,
      ];
      Size? bannerSize;
      for (var index = 0; index < data.pages.length; index++) {
        final page = data.pages[index] as List;
        await tester.pumpWidget(
          TaqwaScope(
            data: data,
            store: store,
            child: MaterialApp(
              home: QuranReaderScreen(
                key: ValueKey(index),
                surah: page[0] as int,
                verse: page[1] as int,
              ),
            ),
          ),
        );
        await tester.pump();
        final expected = verses
            .sublist(starts[index], starts[index + 1])
            .join(' ')
            .replaceAll(RegExp(r'[ \n]+'), ' ')
            .trim();
        expect(
          _withoutKashida(_mushafText(tester)),
          _withoutKashida(expected),
          reason: 'Page ${index + 1}',
        );
        expect(
          _mushafSections(tester).last.textAlign,
          TextAlign.start,
          reason: 'Last line on page ${index + 1}',
        );
        final headingKeys = [
          for (var chapter = 0; chapter < chapters.length; chapter++)
            if (offsets[chapter] >= starts[index] &&
                offsets[chapter] < starts[index + 1])
              ValueKey('mushaf-heading-${chapter + 1}'),
        ];
        final headings = find.byWidgetPredicate(
          (widget) =>
              widget.key is ValueKey<String> &&
              (widget.key as ValueKey<String>).value.startsWith(
                'mushaf-heading-',
              ),
        );
        expect(
          tester.widgetList(headings).map((heading) => heading.key),
          headingKeys,
          reason: 'Surah headings on page ${index + 1}',
        );
        for (final heading in tester.widgetList(headings)) {
          final rect = tester.getRect(find.byKey(heading.key!));
          bannerSize ??= rect.size;
          expect(
            rect.size.width,
            closeTo(bannerSize.width, .5),
            reason: 'Surah banner width on page ${index + 1}',
          );
          expect(
            rect.size.height,
            closeTo(bannerSize.height, .5),
            reason: 'Surah banner height on page ${index + 1}',
          );
        }
        final sizes = _mushafSections(
          tester,
        ).map((section) => section.text.style!.fontSize!).toList();
        final smallest = sizes.reduce(math.min);
        final largest = sizes.reduce(math.max);
        expect(
          smallest,
          inInclusiveRange(16, 43),
          reason: 'Page ${index + 1} keeps readable body text',
        );
        expect(
          largest,
          lessThanOrEqualTo(smallest * 1.081),
          reason:
              'Page ${index + 1} keeps one body size and a modest basmala increase',
        );
        if (index == 254) {
          expect(find.text('سورة الرعد'), findsNothing);
          expect(find.text('سورة ${chapters[13]['name']}'), findsOneWidget);
        }
        if (index == 603) {
          expect(find.text('سورة الإخلاص'), findsOneWidget);
          expect(find.text('سورة الفلق'), findsOneWidget);
          expect(find.text('سورة الناس'), findsOneWidget);
        }
      }
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets(
    'An opening verse marker can still be tapped with natural line widths',
    (tester) async {
      tester.view.physicalSize = const Size(393, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        TaqwaScope(
          data: data,
          store: store,
          child: const MaterialApp(home: QuranReaderScreen(surah: 1, verse: 1)),
        ),
      );
      await tester.pumpAndSettle();
      final row = _mushafSections(tester).firstWhere(
        (line) => line.text
            .toPlainText(includeSemanticsLabels: false)
            .contains('﴿٤﴾'),
      );
      final text = row.text.toPlainText(includeSemanticsLabels: false);
      final offset = text.indexOf('﴿٤﴾');
      final paragraph = tester.renderObject<RenderParagraph>(
        find.byWidget(row),
      );
      final box = paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: offset, extentOffset: offset + 3),
          )
          .first;
      await tester.tapAt(paragraph.localToGlobal(box.toRect().center));
      await tester.pumpAndSettle();
      expect(find.text('استمع إلى الآية ٤'), findsOneWidget);
      expect(store.get<List<dynamic>>('reading', []), [1, 4]);
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets(
    'Reader tools reveal the current surah, juz and hizb on continuation pages',
    (tester) async {
      tester.view.physicalSize = const Size(393, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        TaqwaScope(
          data: data,
          store: store,
          child: const MaterialApp(
            home: QuranReaderScreen(surah: 2, verse: 75),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final status = find.byKey(const ValueKey('mushaf-reading-status'));
      expect(status, findsNothing);
      expect(find.text('سورة البقرة'), findsNothing);
      // Tap the page margin: inside the page's tap area but clear of any
      // verse or marker, so the tools open for the current verse.
      await tester.tap(_mushafPage);
      await tester.pumpAndSettle();
      expect(status, findsOneWidget);
      expect(find.text('سورة البقرة'), findsOneWidget);
      expect(find.text('الجزء ١'), findsOneWidget);
      expect(find.text('الحزب ٢'), findsOneWidget);
      expect(find.text('المزيد'), findsOneWidget);
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  test('Cairo prayer calculations follow its local time and qibla', () {
    final place = dailyPlace(store);
    final winter = dailyPrayerTimes(DateTime.utc(2026, 12, 4), place);
    expect(winter.every((value) => value != null), isTrue);
    expect(dailyQibla(place), closeTo(136.1, 1));
    final zone = dailyPlaceZone(place);
    expect(
      zone.timeZone(DateTime.utc(2026, 2, 1).millisecondsSinceEpoch).offset,
      2 * 3600000,
    );
    expect(
      zone.timeZone(DateTime.utc(2026, 7, 1).millisecondsSinceEpoch).offset,
      3 * 3600000,
    );
  });

  testWidgets(
    'Baqara keeps the same font size and natural spacing through verse 40',
    (tester) async {
      tester.view.physicalSize = const Size(393, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        TaqwaScope(
          data: data,
          store: store,
          child: const MaterialApp(
            home: QuranReaderScreen(surah: 2, verse: 38),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final sections = _mushafSections(tester).toList();
      expect(sections.first.textAlign, TextAlign.start);
      expect(sections.last.textAlign, TextAlign.start);
      void checkTypography(TextSpan span) {
        final bodySize = sections.last.text.style!.fontSize!;
        expect(
          span.style?.fontSize,
          anyOf(isNull, closeTo(bodySize, .01), closeTo(bodySize * .70, .01)),
        );
        expect(span.style?.wordSpacing ?? 0, inInclusiveRange(-1, 6));
        span.children?.whereType<TextSpan>().forEach(checkTypography);
      }

      for (final section in sections) {
        checkTypography(section.text as TextSpan);
      }
      expect(
        sections
            .map((section) => (section.text as TextSpan).style?.wordSpacing)
            .whereType<double>()
            .any((spacing) => spacing > 0),
        isTrue,
      );
      final expected = (data.chapters[1]['verses'] as List)
          .skip(37)
          .take(11)
          .indexed
          .map((item) => '${item.$2}\u00a0﴿${ar(38 + item.$1)}﴾')
          .join(' ');
      expect(_withoutKashida(_mushafText(tester)), _withoutKashida(expected));
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets(
    'Calendar opens and closes from either control',
    (tester) async {
      await tester.pumpWidget(TaqwaApp(data: data, store: store));
      await tester.pumpAndSettle();
      expect(find.text('تابع القراءة'), findsOneWidget);
      await tester.tap(find.byTooltip('التقويم الهجري'));
      await tester.pumpAndSettle();
      expect(find.text('التقويم الهجري'), findsOneWidget);
      final close = find.byTooltip('إغلاق التقويم الهجري');
      expect(close, findsNWidgets(2));
      await tester.tap(close.last);
      await tester.pumpAndSettle();
      expect(find.text('تابع القراءة'), findsOneWidget);
      await tester.tap(find.byTooltip('التقويم الهجري'));
      await tester.pumpAndSettle();
      await tester.tap(close.first);
      await tester.pumpAndSettle();
      expect(find.text('التقويم الهجري'), findsNothing);
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );
}
