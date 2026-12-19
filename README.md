# Stickify

تطبيق iOS لصنع حزم ستيكرات واتساب (ثابتة ومتحركة) بشكل محلي بالكامل، بدون حساب وبدون إنترنت.

An iOS app for creating WhatsApp sticker packs (static and animated), fully local, no account, no internet.

## المزايا | Features

- حزم صور وحزم متحركة من فيديو أو GIF | Image packs and animated packs from video or GIF
- قص (مربع، 4:3، 3:4، 16:9، 9:16، أو مخصص) وتكبير وتحريك وإضافة نص | Crop (square, 4:3, 3:4, 16:9, 9:16, or freehand), zoom, move and add text
- حذف تلقائي للخلفية | Auto background removal
- معاينة حية للفيديو بصوته، وشريط تحديد المقطع (حتى 10 ثواني) مع تنقل فريم بفريم وتكبير الشريط | Live video preview with sound, and a trim bar (up to 10 s) with frame-by-frame stepping and timeline zoom
- صوت للستيكرات المتحركة: صوت المقطع المقصوص افتراضياً، أو ملف صوتي، أو تسجيل من المايك (Opus، حتى 10 ثواني) | Sound for animated stickers: the trimmed clip's audio by default, an audio file, or a mic recording (Opus, up to 10 s)
- معاينة الستيكر والصوت متزامنين بزر تشغيل وإعادة | Sticker and sound preview in sync, with play and replay
- زوايا دائرية بنصف قطر 15% وزر حذف الخلفية بدوكات أيقونات | 15% rounded corners and background removal as icon docks
- ضغط تلقائي ليناسب حدود واتساب (512×512، 15 فريم/ث، 100KB ثابت، 500KB متحرك) | Automatic compression to fit WhatsApp limits (512×512, 15 fps, 100 KB static, 500 KB animated)
- إيموجي واحد لكل ستيكر مع مجموعة أكبر | One emoji per sticker, with a larger set
- نسخة احتياطية واسترجاع لكل الحزم بملف ZIP | Backup and restore all packs as a ZIP file
- إعادة إضافة الحزمة إلى واتساب تحدّثها بدل إنشاء حزمة جديدة | Adding a pack again updates it instead of creating a new one
- عربي وإنجليزي، ومظهر فاتح وداكن وألوان، وإعدادات ببطاقات موحدة | Arabic and English, light and dark themes, accent colors, card-style settings

## البناء | Build

لا يحتاج Xcode محلياً. البناء يتم على GitHub Actions.

No local Xcode needed. The build runs on GitHub Actions.

1. ارفع المشروع على فرع `main` | Push the project to the `main` branch
2. افتح **Actions** ثم **Build IPA** واضغط **Run workflow**، وانتظر انتهاءه | Open **Actions**, choose **Build IPA**, press **Run workflow** and wait for it to finish
3. نزّل `Stickify.ipa` من **Releases** | Download `Stickify.ipa` from **Releases**
4. ثبّته عبر AltStore أو SideStore | Install it with AltStore or SideStore

البناء يدوي فقط ولا يبدأ عند كل رفع. لحذف الإصدارات القديمة وإبقاء الأحدث شغّل **Delete old releases**. وعند فشل البناء تظهر أسطر الخطأ في صفحة Summary.

الملف غير موقّع، والتوقيع يتم وقت التثبيت.

Builds are manual and do not start on every push. Run **Delete old releases** to remove old releases and keep the newest. If a build fails, the error lines appear on the Summary page.

The IPA is unsigned; signing happens at install time.

## التخصيص | Customization

- `Sources/stickify.icon`: أيقونة التطبيق (Icon Composer) | the app icon (Icon Composer)
- `Sources/Assets.xcassets/XLogo.imageset`: لوغو X | X logo

## البنية | Structure

```
.github/workflows/build.yml              خطوات البناء | build steps
.github/workflows/cleanup-releases.yml   حذف الإصدارات القديمة | delete old releases
project.yml                              إعدادات المشروع | project config
Sources/                                 كود التطبيق | app source
```

## المتطلبات | Requirements

iOS 16 أو أحدث | iOS 16 or later. واتساب مثبت لإضافة الحزم | WhatsApp installed to add packs.

صوت الستيكرات يحتاج واتساب iOS إصدار 2.26.48.23 أو أحدث | Sticker sound needs WhatsApp for iOS 2.26.48.23 or later.
