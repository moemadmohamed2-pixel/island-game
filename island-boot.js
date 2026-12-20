/* جزيرة - page boot: fullscreen, rotate prompt, offline cache, install button. */
(function () {
  var FS_LABEL = '\u0645\u0644\u0621 \u0627\u0644\u0634\u0627\u0634\u0629';   /* ملء الشاشة */
  var INSTALL_LABEL = '\u062a\u062b\u0628\u064a\u062a';                     /* تثبيت */
  var ROT_LABEL = '\u0623\u062f\u0631 \u0627\u0644\u0645\u0648\u0628\u0627\u064a\u0644 \u0628\u0627\u0644\u0639\u0631\u0636 \u0644\u0644\u0639\u0628';

  function ready(fn) {
    if (document.readyState !== 'loading') { fn(); }
    else { document.addEventListener('DOMContentLoaded', fn); }
  }
  function stopScroll(e) { if (e.cancelable) { e.preventDefault(); } }
  document.addEventListener('touchmove', stopScroll, { passive: false });
  document.addEventListener('gesturestart', stopScroll, { passive: false });
  document.addEventListener('dblclick', stopScroll, { passive: false });

  function standalone() {
    return (window.matchMedia && window.matchMedia('(display-mode: standalone)').matches) ||
           (window.matchMedia && window.matchMedia('(display-mode: fullscreen)').matches) ||
           window.navigator.standalone === true;
  }

  ready(function () {
    /* ---- fullscreen ---- */
    var fs = document.createElement('button');
    fs.id = 'island-fs'; fs.type = 'button'; fs.textContent = FS_LABEL;
    fs.addEventListener('click', function () {
      var el = document.documentElement;
      var p = el.requestFullscreen ? el.requestFullscreen()
            : (el.webkitRequestFullscreen ? el.webkitRequestFullscreen() : null);
      if (p && p.catch) { p.catch(function () {}); }
      try {
        if (screen.orientation && screen.orientation.lock) {
          screen.orientation.lock('landscape').catch(function () {});
        }
      } catch (err) {}
      setTimeout(function () { window.dispatchEvent(new Event('resize')); }, 600);
      fs.style.display = 'none';
    });
    document.body.appendChild(fs);
    if (standalone()) { fs.style.display = 'none'; }

    /* ---- rotate prompt ---- */
    var rot = document.createElement('div');
    rot.id = 'island-rot'; rot.textContent = ROT_LABEL;
    document.body.appendChild(rot);
    function orient() { rot.style.display = (window.innerHeight > window.innerWidth) ? 'flex' : 'none'; }
    window.addEventListener('resize', orient);
    window.addEventListener('orientationchange', function () { setTimeout(orient, 300); });
    orient();

    /* ---- install button (Chrome's own prompt) ---- */
    var deferred = null;
    var inst = document.createElement('button');
    inst.id = 'island-install'; inst.type = 'button'; inst.textContent = INSTALL_LABEL;
    inst.style.display = 'none';
    inst.addEventListener('click', function () {
      if (!deferred) { inst.style.display = 'none'; return; }
      var d = deferred; deferred = null;
      inst.style.display = 'none';
      d.prompt();
      if (d.userChoice && d.userChoice.then) { d.userChoice.then(function () {}); }
    });
    document.body.appendChild(inst);
    window.addEventListener('beforeinstallprompt', function (e) {
      e.preventDefault();
      deferred = e;
      if (!standalone()) { inst.style.display = 'block'; }
    });
    window.addEventListener('appinstalled', function () {
      deferred = null; inst.style.display = 'none';
    });

    /* ---- offline cache ---- */
    if ('serviceWorker' in navigator) {
      window.addEventListener('load', function () {
        navigator.serviceWorker.register('sw.js').catch(function () {});
      });
    }
  });
})();
