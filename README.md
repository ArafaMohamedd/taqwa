# تقوى · Flutter

مشروع Flutter وDart بواجهة عربية لأندرويد وiOS. يضم قارئ المصحف والتفسير والتلاوات، والورد، ومكتبة الأحاديث والأذكار، والمواقيت والتقويم والقبلة. البيانات الأساسية متضمّنة في `assets/data` وتعمل محليًا. التلاوات تُبثّ من EveryAyah.

## التشغيل

```powershell
flutter pub get
flutter run
```

لبناء نسخة أندرويد تجريبية:

```powershell
flutter build apk --debug
```

نسخة iOS تُبنى على macOS باستخدام Xcode. يحدد `pubspec.yaml` الحزم والأصول والخطوط. الاختبارات تُشغّل بـ`flutter test`.

## الملفات

- `lib/main.dart` التطبيق والتنقل والوضع الليلي.
- `lib/quran_screens.dart` الفهرس والقارئ والتفسير والورد والعلامات.
- `lib/hadith_adhkar.dart` الأحاديث والأذكار والسبحة.
- `lib/daily_model.dart` الحساب حسب المنطقة الزمنية والتقويم والقبلة.
- `lib/daily_screens.dart` شاشة الصلاة والتنبيهات والتقويم والصيام والإعدادات.

تستخدم هذه النسخة معرّف التطبيق `org.taqwa.app` وتحتفظ بإعداداتها وموضع القراءة والعدادات محليًا. تُجدَّد التنبيهات عند فتح التطبيق. تحمل ملفات البيانات تفاصيل مصادرها، وتوجد تراخيص الخطوط والبيانات في `assets/licenses`.

## لقطات الشاشة

<p>
  <img src="screenshots/taqwa-prayer.jpg" width="200" alt="مواقيت الصلاة">
  <img src="screenshots/taqwa-adhkar.jpg" width="200" alt="الأذكار والسبحة">
  <img src="screenshots/taqwa-hadith.jpg" width="200" alt="مكتبة الأحاديث">
  <img src="screenshots/taqwa-mushaf_search.jpg" width="200" alt="المصحف والبحث في الآيات">
  <img src="screenshots/taqwa-fatiha.jpg" width="200" alt="صفحة المصحف، الفاتحة">
  <img src="screenshots/taqwa-baqara.jpg" width="200" alt="صفحة المصحف، البقرة">
</p>
