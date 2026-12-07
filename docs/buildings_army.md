# المباني والجيش

مركز القيادة، والمباني العامة (أولها الثكنة)، وتدريب القوات. المصادر بالمواصفات: الأقسام 4.1 و4.2 و6.1 و8.3.

## المبدأ: كل شي من الإعدادات
كل الأرقام والأسماء المعروضة تُقرأ من `config/game_core_config`:
- **مبنى جديد** = سطر جديد تحت `buildings`، بدون أي تعديل بالكود. يظهر بورقة "قاعدتي" تلقائياً.
- **وحدة جديدة** = سطر تحت `units`، وحقل `trainedIn` بيه معرّف المبنى اللي يدرّبها.
- إذا مفتاح إلزامي ناقص، السيرفر يرفض الطلب بـ`failed-precondition`، لأن ماكو قيم افتراضية بالكود.

## المفاتيح
| المفتاح | المعنى | القيمة الحالية |
|---|---|---|
| `hqUpgrade` | معادلة مركز القيادة: `baseCost` (كلفة الوصول للمستوى 2)، `baseTimeMinutes`، `costGrowth`، `timeGrowth`، `maxLevel` | 15 حديد + 4 ذهب، 20 دقيقة، ×1.6، ×1.5، 100 |
| `hqUpgradeCost.level<n>` / `hqUpgradeTimeMinutes.level<n>` | قيمة صريحة لمستوى معيّن تحل محل المعادلة | المستويات 2 إلى 5 |
| `buildingGrowth` | النمو العام للمباني: `costGrowth`، `timeGrowth`، `maxLevel` | ×1.6، ×1.5، 30 |
| `buildQueueSlots` | عدد عمليات البناء بنفس الوقت (مركز القيادة والمباني سوية) | 1 |
| `armyCapacity` | السعة = `base` + `perLevelSquared` × مستوى مركز القيادة² | 80، 15 |
| `trainingQueueMaxBatches` | أقصى عدد دفعات بطابور المبنى الواحد | 5 |
| `resourceDisplayName` | الأسماء المعروضة للموارد | — |

### سطر المبنى (`buildings.<id>`)
| الحقل | المعنى |
|---|---|
| `displayName`, `description` | الاسم والوصف المعروضين |
| `icon` | مفتاح الأيقونة بالواجهة (`buildingIcon` بـ`lib/features/base/base_ui.dart`) |
| `order` | ترتيب العرض |
| `unlockHqLevel` | مستوى مركز القيادة اللي يفتح المبنى |
| `baseCost`, `baseTimeMinutes` | كلفة ووقت المستوى 1 (البناء نفسه) |
| `costGrowth`, `timeGrowth`, `maxLevel` | اختيارية؛ تحل محل `buildingGrowth` لهذا المبنى. `maxLevel` ما يتجاوز السقف العام |
| `enabled` | `false` يخفي المبنى ويرفض بناءه |

كلفة المستوى n = `baseCost` × `costGrowth`^(n−1)، ووقته = `baseTimeMinutes` × `timeGrowth`^(n−1)، والنتيجة مقرّبة لأقرب عدد صحيح. أي مبنى ما يتجاوز مستوى مركز القيادة.

**الثكنة** (`barracks`): تفتح من المستوى 1، كلفتها 20 حديد + 5 ذهب، ووقتها 10 دقائق، و`maxLevel: 1` حالياً. السبب إن المواصفات ما تحدد شنو تفيد مستوياتها الأعلى.

### سطر الوحدة (`units.<id>`)
| الحقل | المعنى |
|---|---|
| `displayName`, `role` | الاسم والدور المعروضين |
| `trainedIn`, `requiresBuildingLevel` | المبنى المدرِّب وأقل مستوى له |
| `cost` | كلفة الوحدة الوحدة |
| `trainSeconds` | ثواني تدريب الوحدة الوحدة |
| `storage` | مساحتها من سعة الجيش |
| `frontMass`, `attack`, `defense`, `health`, `speedKmh`, `fuelPerKm` | أرقام القتال والحركة (المواصفات 6.1)، يستخدمها نظام القتال |
| `enabled`, `lockedReason` | `false` يقفل الوحدة، والسبب يظهر للاعب ويرجع من السيرفر |

- **مفتوحة حالياً:** الحارس (`rifleman`): 5 حديد + 2 ذهب، 30 ثانية.
- **مقفولة:** صائد الدروع يحتاج فولاذ، والرامي الشبح يحتاج فولاذ ورقائق دقيقة. هاي الموارد تنتج من مبانٍ ما انبنت بعد. أوقات تدريبهم (60 و90 ثانية) مؤقتة لحد ما تنفتح.

## البيانات
- **`playerBases/{uid}`** (يقراها الكل، ويكتبها السيرفر وحده):
  - `hqLevel`، و`hqUpgrade`.
  - `buildings.<id>.level`.
  - `buildingUpgrades.<id> = {targetLevel, startedAt, completeAt}`.
- **`armies/{uid}`** (يقراها صاحبها بس، ويكتبها السيرفر وحده):
  - `units.<unitId>` = العدد الجاهز.
  - `queues.<buildingId>` = قائمة دفعات `{unitId, count, startAt, secondsPerUnit}`.

## الاكتمال الكسول
ماكو cron.
- **بالسيرفر:** `settleBase` و`settleArmy` بـ`functions/game_rules.js` يحسبون اللي خلص وقته، ويثبّتوه بنفس المعاملة عند أول عملية لاحقة.
- **بالعميل:** يحسب نفس الشي للعرض.
  - مستوى المبنى عن طريق `PlayerBaseService.buildingLevel`.
  - الوحدات الجاهزة عن طريق `ArmyService.unitsAt`.

الدفعات بطابور المبنى الواحد تشتغل وحدة ورا الثانية، وكل دفعة تطلّع وحدة كل `secondsPerUnit`.

مركز القيادة يبقى يُستكمل بـ`completeHqUpgrade`، لأن مستواه يظهر للكل على الخريطة.

## الدوال
| الدالة | الملف | العمل |
|---|---|---|
| `startHqUpgrade` | `functions/base.js` | ترقية مركز القيادة؛ تحترم `buildQueueSlots` وحد الضيف |
| `completeHqUpgrade` | `functions/base.js` | تثبيت ترقية مركز القيادة المنتهية |
| `startBuildingUpgrade({buildingId})` | `functions/buildings.js` | بناء المبنى أو ترقيته للمستوى التالي |
| `trainUnits({unitId, count})` | `functions/army.js` | تدريب دفعة؛ تفحص المبنى والسعة (الجاهز + الطوابير) والموارد |

المعادلات المشتركة بـ`functions/game_rules.js`، ونظيرها بالعميل `lib/core/models/game_rules.dart`. أي تعديل بوحدة منهم لازم ينطبق على الثانية.

## الواجهة
- **"قاعدتي"** (`lib/features/base/my_base_sheet.dart`): تنفتح بالضغط على قاعدتك بالخريطة. بيها مركز القيادة، وكل المباني، وعدّاد عمّال البناء.
- **ورقة التدريب** (`lib/features/base/barracks_sheet.dart`): تنفتح من زر "التدريب" بأي مبنى يدرّب وحدات. بيها:
  - سعة الجيش.
  - الجيش الجاهز.
  - الطابور.
  - الوحدات، والمقفولة منها تظهر مع سببها.
