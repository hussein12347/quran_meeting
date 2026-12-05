**العربية** | [English](README.md)

# qcf_quran_plus

باكدج Flutter للقرآن الكريم. يرسم المصحف المدني (604 صفحات) من ملفات متجهات بدل خطوط QCF، ويحافظ على أسماء `qcf_quran_plus` القديم (0.x): نفس الودجتس والموديلات والدوال والبارامترات.

**عن العمل بدون إنترنت.** صفحتا 1 و2 داخل الباكدج. افتراضيًا باقي الصفحات تُنزَّل أول مرة تُفتح وتُحفظ على الجهاز، أي أنها تحتاج إنترنت مرة واحدة. لتطبيق أوفلاين بالكامل ضمّ الصفحات الـ604 بأمر واحد (راجع [وضع الأوفلاين](#وضع-الأوفلاين-اختر)). النسخة 0.1.x كانت أوفلاين من أول لحظة، أما 1.x فتكون أوفلاين عندما تختار الوضع B.

## المميزات

**رسم المصحف**
- المصحف المدني مرسوم من خطوط خارجية متجهة (ملفات صفحات `QVP1` تُفك بـ Dart فقط على isolate في الخلفية). حاد في أي حجم، يدعم الوضع الداكن، ولا توجد خطوط لتحميلها.
- `QuranPageView`: صفحات بالسحب مع عرض صفحتين على الشاشات العريضة (`enableTwoPageLayout`)، و`topBar` و`bottomBar` و`pageHeaderBuilder` و`pageBackgroundColor` و`quranPagesCount` و`onPageChanged`.
- كل علامة مطبوعة تُرسم: ميداليات نهاية الآية، لافتات السور، البسملة، وردات الجزء والحزب والربع، علامات الوقف والقراءة، وعلامة السجدة (الخط العلوي مع رمز السجدة ۩) في آيات السجدة الخمس عشرة.
- لافتة السورة والبسملة مجموعة واحدة تتصغّر لتناسب أي شاشة. كل سورة تعرض البسملة المطبوعة في صفحة بدايتها (البقرة تحتفظ بالبسملة المختصرة). يمكن استبدالهما عبر `surahHeaderBuilder` و`basmallahBuilder`.
- `QuranSurahListView`: يقرأ سورة كاملة كنص متدفق (عرض المقطع) بنفس الرسم والتجويد والتظليل وعلامات نهاية الآية وعلامة السجدة. فيه `ayahBuilder` لتغليف كل آية بودجت من عندك (أزرار صوت، بطاقات تفسير)، و`itemScrollController` و`itemPositionsListener` و`initialScrollIndex` للتنقل إلى آية.
- مُصدَّر أيضًا لبناء واجهاتك: `QuranLine` و`AyahInkText` و`SurahHeaderWidget` و`BasmallahWidget` و`InkPage` و`PageInkStore`.

**التجويد**
- محرك تجويد بـ 23 حكمًا يلوّن كل حرف (الغنة، الإخفاء، الإقلاب، أنواع الإدغام، القلقلة، أنواع المد، التفخيم والترقيق، همزة الوصل، لام الشمسية، الحروف الصامتة وغيرها). الأحكام محسوبة مسبقًا لكل الآيات الـ6236 فيبقى التقليب سلسًا.
- تلوين دقيق على مستوى الحرف من طبقة الحروف لكل صفحة: اللون يقف حيث يقف الحرف.
- `TajweedSettings` (تلوين أو إخفاء أي حكم، المد الطبيعي، التفخيم)، و`TajweedLegend` و`TajweedAnnotator` و`getWordTajweedRules` و`getAyahTajweedRules` و`TajweedColoredWord`.

**التظليل واللمس**
- تظليل الآيات (`highlights: [HighlightVerse(...)]`): شريط ناعم متصل لكل آية.
- تظليل الكلمات (`wordHighlights`): خلية متصلة بلا فراغات خلف الكلمة.
- تظليل الحروف (`letterHighlights` و`LetterHighlight` و`LetterPart.all / body / marks`) و`onLetterTap`، و`LetterHighlightTheme` لأي جزء من الشجرة.
- اللمس والضغط المطوّل: `onWordTap` و`onVerseTap` و`onLongPress`، مع اختبار لمس يراعي الفراغات بين الكلمات.
- محرك أنماط بطبقات: الطبقة الأعلى تغلب، وإزالة تظليل تعيد ما تحته كما كان تمامًا.

**التخصيص**
- علامة نهاية الآية: `ayahMarkerColor` و`ayahMarkerDarkColor` و`ayahMarkerBuilder` و`AyahMarkerTheme` (انظر أدناه).
- الوضع الداكن (`isDarkMode`)، التجويد تشغيل أو إيقاف (`isTajweed`)، و`QuranTextStyles` لنصوصك أنت.

**البيانات والبحث والدوال المساعدة**
- نص 114 سورة و6236 آية، مع أسماء السور بالعربية والإنجليزية، ومكان النزول، وعدد الآيات، والجزء والأرباع وعناوين الأحزاب.
- الدوال: `getVerse` و`getVerseEndSymbol` و`getAyaNoQCF` (و`getaya_noQCF`) و`getPageNumber` و`getPageData` و`getJuzNumber` و`getQuarterNumber` و`getSurahName` و`getSurahNameArabic` و`getSurahNameEnglish` و`getPlaceOfRevelation` و`getVerseCount` و`getSurahCountByPage` و`getVerseCountByPage` و`getHizbTextByPage`، والقوائم `quran` و`pageData` و`surah` / `suwar` و`juz` و`quarters`.
- البحث: `searchWords` مع تطبيع للعربية يطابق قاعدة quran-engine (كتابتا «الرحمن» تصلان إلى نفس الآيات)، إضافة إلى `removeDiacritics` و`normalizeArabicText` و`normalise`.

**الأوفلاين والسرعة**
- وضعان للأوفلاين (A: عند الطلب، B: مضمّن بالكامل) مع `PageInkStore.downloadAll` و`cancelDownloadAll` و`availableOfflineCount` و`allowNetwork`.
- فك الترميز في isolate بالخلفية، وتحميل مسبق باتجاه القراءة، وذاكرة مؤقتة لـ32 صفحة مفكوكة، وتحميل متوازٍ وكسول عند البدء، وتخزين الصفحة كصورة جاهزة فيكتفي السحب بتحريكها.
- الويب مدعوم.

## الترقية من 0.1.x

```yaml
dependencies:
  qcf_quran_plus: ^1.0.0
```

الـ imports والكود القديم يعملان كما هما. اقرأ قسم «الفروق» أدناه (ثلاثة أشياء).

> **تنبيه:** النسخة 0.1.x كانت أوفلاين من أول لحظة. النسخة 1.x تنزّل الصفحات عند الطلب، إلا إذا شغّلت `dart run qcf_quran_plus:fetch_pages` وضبطت `PageInkStore.instance.allowNetwork = false` (راجع [وضع الأوفلاين](#وضع-الأوفلاين-اختر)).

## الاستخدام

```dart
import 'package:qcf_quran_plus/qcf_quran_plus.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Same call as before. It also loads the Quran data.
  await QcfFontLoader.setupFontsAtStartup(onProgress: (p) {});
  runApp(const MyApp());
}

QuranPageView(
  pageController: controller,
  isDarkMode: false,
  isTajweed: true,
  onPageChanged: (page) {},
  highlights: [HighlightVerse(surah: 2, verseNumber: 255, page: 42, color: Colors.amber)],
);
```

الدالة `QcfQuranPlus.init()` تفعل نفس الشيء في استدعاء واحد. الدوال مثل `getVerse` و`getPageNumber` و`getSurahName` و`searchWords` و`getAyaNoQCF` (والكتابة القديمة `getaya_noQCF`) لم تتغير.

## الفروق عن 0.1.x

1. **لا خطوط، وخيار الأوفلاين.** النسخة 0.1.x كانت أوفلاين دائمًا لأن الخطوط داخل الباكدج. الآن الأمر باختيارك (انظر أدناه): عند الطلب افتراضيًا، أو ضمّ كل الصفحات بأمر واحد.

   الخطوط: الصفحات تُرسم من ملفات متجهات، فلا تأثير لـ `ayahStyle` على الصفحات، و`QcfFontLoader.get*Family(page)` تعيد الأسماء القديمة لكن لا شيء يستخدمها. `QuranTextStyles` ما زال يعمل لنصوصك. الباكدج أخف بكثير (حوالي 4 ميجا على pub بدل حوالي 70 ميجا من الخطوط؛ اختر وضع الأوفلاين أدناه).
2. **التهيئة قبل قراءة البيانات.** في 0.1.x كانت دوال البيانات تعمل بلا تهيئة. الآن تحتاج `getVerse` و`getPageData` و`getJuzNumber` و`searchWords` وباقي الدوال أن تُحمَّل البيانات أولًا. استدعاء `QcfFontLoader.setupFontsAtStartup(...)` أو `QcfQuranPlus.init()` مرة عند البدء يكفي (ودجتس الصفحات تحمّلها أيضًا). قبل ذلك تُلقي الدوال `StateError` يوضح ما يجب استدعاؤه.
3. **ألوان التجويد** تأتي من محرك الـ23 حكمًا لكل حرف، وليست نفس درجات خطوط QCF v4 الملونة.

## التجويد والتظليل

```dart
TajweedSettings.instance
  ..setColor(TajweedRule.ikhfa, Colors.teal)
  ..setEnabled(TajweedRule.tafkhim, false)
  ..setIncludeNaturalMadd(true);

QuranPageView(
  pageController: controller,
  isTajweed: true,
  onWordTap: (surah, ayah, wordIndex, text) {},
  wordHighlights: [/* WordHighlight(...) */],
);
```

## تظليل حرف واحد

```dart
QuranPageView(
  ...,
  letterHighlights: const [
    LetterHighlight(
      surah: 1, ayah: 2, wordIndex: 0, letterIndex: 1,   // 0-based
      color: Color(0xFFD02020),                          // ink of the letter
      backgroundColor: Color(0x33FFC107),                // optional box behind it
      part: LetterPart.all,                              // or body / marks
    ),
  ],
  onLetterTap: (surah, ayah, wordIndex, letterIndex, letter) {
    // rebuild with a new letterHighlights list
  },
)
```

This is the engine's letter layer at work: the package bundles the letter layer
of every page, finds the outlines of the letter (cutting an outline that joins
several letters) and draws only those in your colour. `QuranSurahListView`
takes the same two parameters, and `LetterHighlightTheme(highlights: ..., onLetterTap: ..., child: ...)`
styles any subtree.

## تخصيص علامة نهاية الآية

```dart
// Recolour the printed medallion (light and dark can differ)
QuranPageView(
  ...,
  ayahMarkerColor: Colors.deepOrange,
  ayahMarkerDarkColor: Colors.orange.shade200,
)

// Or replace it with your own widget
QuranPageView(
  ...,
  ayahMarkerBuilder: (context, info) => Container(
    width: info.size.width,
    height: info.size.width,
    alignment: Alignment.center,
    decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.amber),
    child: Text('${info.ayah}'),
  ),
)
```

`QuranSurahListView` takes the same three parameters. To style a subtree (a
lone `QuranLine` or `AyahInkText`) wrap it in `AyahMarkerTheme(color: ..., darkColor: ..., builder: ..., child: ...)`.
`AyahMarkerInfo` carries `surah`, `ayah`, `size` (the medallion's on-screen
size), `isDark` and `color`. Your widget is centred where the medallion was.

## وضع الأوفلاين: اختر

الباكدج صغير (حوالي 4 ميجا على pub). صفحتا 1 و2 داخله، وللصفحات الـ602 الباقية تختار أحد وضعين. الكود عندك لا يتغير بين الوضعين.

**الوضع A: عند الطلب (الافتراضي، لا يلزم شيء).** كل صفحة تُنزَّل أول مرة تُفتح وتُحفظ على الجهاز. تطبيق صغير. يحتاج إنترنت للصفحات التي لم يفتحها المستخدم بعد.

```dart
// Optional: let the user fetch everything later for offline use (about 79 MB).
final store = PageInkStore.instance;
await store.downloadAll(onProgress: (done, total) {});   // store.cancelDownloadAll() to stop
final offline = await store.availableOfflineCount();     // pages that work without internet
```

**الوضع B: أوفلاين بالكامل، مضمّن في تطبيقك.** بلا شبكة أبدًا. يكبر تطبيقك حوالي 79 ميجا.

```bash
# 1. in your app folder
dart run qcf_quran_plus:fetch_pages        # copies the 604 files into assets/pages/
```
```yaml
# 2. pubspec.yaml of your app (once)
flutter:
  assets:
    - assets/pages/
```
```dart
// 3. optional: make sure nothing ever touches the network
PageInkStore.instance.allowNetwork = false;
```

ترتيب البحث عن الصفحة: الذاكرة، ثم assets التطبيق أو الباكدج، ثم كاش القرص، ثم الـ CDN (فقط عندما تكون `allowNetwork` مفعّلة، وهو الافتراضي). خيارات `fetch_pages`: `--out=DIR` و`--from=N --to=N` و`--parallel=N` و`--base=URL` (نسخة مرآة خاصة بك).

## كيف يرسم

كل صفحة من الـ604 ملف `QVP1` صغير (`NNN.qvp`) يُفك بـ Dart فقط على isolate في الخلفية. الكلمات والأسطر وعلامات الآيات وعناوين السور خطوط خارجية لكل منها دور، فاللون والوضع الداكن والتظليل واختبار اللمس كلها تأتي من جداول الصفحة.

## البيانات والترخيص

متجهات الصفحات من إصدار بيانات quran-engine (نص حفص المدني من KFGQPC عبر quran-svg-elements). شروطها في مستودع quran-engine (`LICENSE` و`docs/DATA.md`). البيانات المشتقة من KFGQPC قابلة لإعادة التوزيع، لكن ذلك لا يشمل الطباعة. أحكام التجويد من quran-ws/quran-tajweed (CC BY 4.0). كود الباكدج تحت `LICENSE` هذا المستودع (MIT).

## الاختبارات

`flutter test` يشغّل الـ decoder على صفحات حقيقية (اضبط `QVP_DIR` على مجلد فيه الـ604 ملف `NNN.qvp` لفحصها كلها)، واختبارات الودجتس والتجويد واختبارات البيانات الأصلية. `tool/gen_tajweed.dart` يعيد توليد ملف التجويد المحسوب مسبقًا، و`dart run qcf_quran_plus:fetch_pages` ينزّل ملفات الصفحات.
