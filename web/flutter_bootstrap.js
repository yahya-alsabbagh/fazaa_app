{{flutter_js}}
{{flutter_build_config}}

// إن لم تبدأ اللعبة خلال 25 ثانية (شبكة بطيئة أو ملف لم يصل) يظهر زر
// إعادة المحاولة تحت شريط التحميل، ويستمر التحميل في الخلفية.
var fazaaStarted = false;
function fazaaShowRetry(text) {
  var box = document.getElementById('loading-retry');
  if (!box) return;
  if (text) document.getElementById('loading-retry-text').textContent = text;
  box.classList.add('show');
}
setTimeout(function () {
  if (!fazaaStarted) fazaaShowRetry('الاتصال بطيء. انتظر قليلاً أو أعد المحاولة.');
}, 25000);

function fazaaHideLoading() {
  var ls = document.getElementById('loading-screen');
  if (!ls) return;
  ls.classList.add('fade-out');
  setTimeout(function () { ls.remove(); }, 600);
}

_flutter.loader.load({
  onEntrypointLoaded: async function (engineInitializer) {
    try {
      const appRunner = await engineInitializer.initializeEngine();
      await appRunner.runApp();
      fazaaStarted = true;
      fazaaHideLoading();
    } catch (e) {
      console.error('[Fazaa] Flutter engine error:', e);
      fazaaShowRetry('تعذّر تشغيل اللعبة.');
    }
  }
}).catch(function (e) {
  console.error('[Fazaa] Failed to load the game:', e);
  fazaaShowRetry('تعذّر تحميل اللعبة. تأكد من الاتصال.');
});
