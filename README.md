# فزعة

لعبة استراتيجية جماعية مبنية على الموقع الحقيقي، لكل العراق. Flutter Web (PWA) + Firebase.

- **المصدر الوحيد للحقيقة**: [fazaa_spec_v2_final_1.md](fazaa_spec_v2_final_1.md) (ابدأ بالقسم 0.1) و[CLAUDE.md](CLAUDE.md).
- **توثيق الأنظمة**: مجلد [docs/](docs/).

## التشغيل محلياً
```
flutter pub get
flutter run -d chrome
```
أو بناء نسخة الويب وتشغيلها بسيرفر محلي بلا كاش (http://localhost:8082):
```
flutter build web --release
python tools/serve_web.py
```

## النشر
- **الموقع**: `tools\deploy_web.bat` (يبني ويرفع لـ Firebase Hosting). قبل الرفع يفحص `tools/prepare_web_deploy.js` البناء ويوقفه إن كان ناقصاً. التفاصيل في `docs/web_startup.md`.
- **دوال السيرفر**: `firebase deploy --only functions` (المكتبات تُنصَّب من `functions/package.json`، المجلد `functions/node_modules` غير مرفوع للريبو — للتشغيل المحلي: `cd functions && npm install`).
- **قواعد Firestore**: `firebase deploy --only firestore:rules`.

## المجلدات
| المجلد | المحتوى |
|---|---|
| `lib/` | تطبيق Flutter |
| `functions/` | دوال Firebase (Node 22) |
| `docs/` | توثيق الأنظمة الحالية |
| `tools/` | سكربتات مساعدة للتطوير والنشر |
