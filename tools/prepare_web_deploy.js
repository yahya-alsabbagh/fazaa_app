// يُشغَّل تلقائياً قبل نشر الاستضافة (firebase.json: hosting.predeploy).
// 1. يرفض النشر إن كان بناء الويب ناقصاً (مجلد الأصول فارغ مثلاً)، فلا يصل
//    للاعبين موقع بلا صور ولا خطوط.
// 2. يضع بصمة المحتوى في اسم ملف اللعبة (main.<hash>.dart.js)، فيحفظه المتصفح
//    سنة كاملة ولا يُنزَّل إلا إذا تغيّر.
// آمن للتكرار: إن كان الملف مبصوماً من قبل لا يفعل شيئاً.
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");

const web = path.join(__dirname, "..", "build", "web");
const fail = (msg) => {
  console.error(`\n✖ النشر أوقف: ${msg}\n  أعد البناء: flutter build web --release\n`);
  process.exit(1);
};
const exists = (rel) => fs.existsSync(path.join(web, rel));

const required = [
  "index.html",
  "flutter_bootstrap.js",
  "assets/AssetManifest.bin.json",
  "assets/FontManifest.json",
  "assets/js/h3-js.min.js",
  "assets/assets/google_fonts/Cairo-Regular.ttf",
  "assets/assets/images/base/base_256.png",
];
for (const rel of required) {
  if (!exists(rel)) fail(`الملف ${rel} غير موجود في build/web.`);
}

const bootPath = path.join(web, "flutter_bootstrap.js");
let boot = fs.readFileSync(bootPath, "utf8");
const m = boot.match(/"mainJsPath":"([^"]+)"/);
if (!m) fail("لم يُعثر على mainJsPath في flutter_bootstrap.js.");
const current = m[1];

if (current === "main.dart.js") {
  if (!exists("main.dart.js")) fail("main.dart.js غير موجود.");
  const src = path.join(web, "main.dart.js");
  const hash = crypto.createHash("sha256").update(fs.readFileSync(src)).digest("hex").slice(0, 12);
  const name = `main.${hash}.dart.js`;
  fs.renameSync(src, path.join(web, name));
  boot = boot.replace('"mainJsPath":"main.dart.js"', `"mainJsPath":"${name}"`);
  fs.writeFileSync(bootPath, boot);
  console.log(`✔ ملف اللعبة: ${name}`);
} else {
  if (!exists(current)) fail(`${current} المذكور في flutter_bootstrap.js غير موجود.`);
  console.log(`✔ ملف اللعبة مبصوم من قبل: ${current}`);
}
console.log("✔ بناء الويب مكتمل وجاهز للنشر.");
