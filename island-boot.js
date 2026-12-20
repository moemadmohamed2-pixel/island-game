/* Bump PACK_VERSION with every build. GitHub serves the game pack with a long
   cache and Chrome keeps it, so a phone could run yesterday's pack against
   today's page. Appending the build to the pack request makes every deploy
   reach the device on the next load. */
var PACK_VERSION = '2218';
(function () {
  var orig = window.fetch;
  window.fetch = function (input, init) {
    try {
      var url = (typeof input === 'string') ? input : (input && input.url);
      if (url && url.indexOf('index.pck') >= 0 && url.indexOf('pv=') < 0) {
        url = url + (url.indexOf('?') >= 0 ? '&' : '?') + 'pv=' + PACK_VERSION;
        return orig.call(window, url, init);
      }
    } catch (e) {}
    return orig.call(window, input, init);
  };
})();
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

    /* ---- no service worker for now: a cached bundle pinned an old build on
       his phone and we need every open to be the build that is live ---- */
    if ('serviceWorker' in navigator) {
      navigator.serviceWorker.getRegistrations().then(function (rs) {
        rs.forEach(function (r) { r.unregister(); });
      }).catch(function () {});
      if (window.caches && caches.keys) {
        caches.keys().then(function (ks) {
          ks.forEach(function (k) { caches.delete(k); });
        }).catch(function () {});
      }
    }
    /* a resize after a mode change, or the canvas keeps the old size */
    ['fullscreenchange', 'webkitfullscreenchange', 'orientationchange'].forEach(function (ev) {
      document.addEventListener(ev, function () {
        setTimeout(function () { window.dispatchEvent(new Event('resize')); }, 250);
      });
    });
  });
})();

/* ---- co-op transport (WebRTC through the free PeerJS broker) ---- */
window.islandNet = (function () {
  var peer = null, conn = null, onStatus = null, onMsg = null;
  function say(s) { if (onStatus) { try { onStatus(String(s)); } catch (e) {} } }
  function loadPeer(cb) {
    if (window.Peer) { cb(); return; }
    var s = document.createElement('script');
    s.src = 'https://unpkg.com/peerjs@1.5.4/dist/peerjs.min.js';
    s.onload = function () { cb(); };
    s.onerror = function () { say('\u062a\u0639\u0630\u0631 \u062a\u062d\u0645\u064a\u0644 \u0627\u0644\u0634\u0628\u0643\u0629'); };
    document.head.appendChild(s);
  }
  function idFor(code) { return 'island-game-' + code; }
  function wire(c) {
    conn = c;
    c.on('open', function () { say('\u0645\u062a\u0635\u0644'); });
    c.on('data', function (d) { if (onMsg) { try { onMsg(typeof d === 'string' ? d : JSON.stringify(d)); } catch (e) {} } });
    c.on('close', function () { say('\u0627\u0646\u0642\u0637\u0639 \u0627\u0644\u0627\u062a\u0635\u0627\u0644'); });
    c.on('error', function () { say('\u062e\u0637\u0623 \u0641\u064a \u0627\u0644\u0627\u062a\u0635\u0627\u0644'); });
  }
  return {
    setStatusCallback: function (f) { onStatus = f; },
    setMessageCallback: function (f) { onMsg = f; },
    createRoom: function () {
      say('\u062c\u0627\u0631\u064a \u0627\u0644\u062a\u062d\u0636\u064a\u0631');
      loadPeer(function () {
        var code = String(Math.floor(1000 + Math.random() * 9000));
        try { peer = new Peer(idFor(code), { debug: 0 }); }
        catch (e) { say('\u062a\u0639\u0630\u0631 \u0628\u062f\u0621 \u0627\u0644\u063a\u0631\u0641\u0629'); return; }
        if (peer.open) { say('\u0627\u0644\u0631\u0645\u0632: ' + code); }
        else { peer.on('open', function () { say('\u0627\u0644\u0631\u0645\u0632: ' + code); }); }
        peer.on('connection', function (c) { wire(c); });
        peer.on('error', function (e) { say('\u062e\u0637\u0623: ' + (e && e.type ? e.type : '\u0634\u0628\u0643\u0629')); });
      });
    },
    joinRoom: function (code) {
      code = String(code || '').replace(/\D/g, '');
      if (code.length < 4) { say('\u0623\u062f\u062e\u0644 \u0631\u0645\u0632\u0627\u064b \u0645\u0646 \u0623\u0631\u0628\u0639\u0629 \u0623\u0631\u0642\u0627\u0645'); return; }
      say('\u062c\u0627\u0631\u064a \u0627\u0644\u0627\u062a\u0635\u0627\u0644');
      loadPeer(function () {
        try { peer = new Peer({ debug: 0 }); } catch (e) { say('\u062a\u0639\u0630\u0631 \u0627\u0644\u0627\u062a\u0635\u0627\u0644'); return; }
        var go = function () {
          try { wire(peer.connect(idFor(code), { reliable: true })); }
          catch (e) { say('\u0641\u0634\u0644 \u0627\u0644\u0627\u062a\u0635\u0627\u0644'); }
        };
        // the open event can land before the handler is attached on a warm socket
        if (peer.open) { go(); } else { peer.on('open', go); }
        peer.on('error', function (e) { say('\u0641\u0634\u0644 \u0627\u0644\u0627\u062a\u0635\u0627\u0644: ' + (e && e.type ? e.type : '\u0634\u0628\u0643\u0629')); });
        setTimeout(function () {
          if (!conn || !conn.open) { say('\u0644\u0645 \u064a\u0631\u062f \u0627\u0644\u0635\u062f\u064a\u0642 - \u062a\u0623\u0643\u062f \u0645\u0646 \u0627\u0644\u0631\u0645\u0632'); }
        }, 12000);
      });
    },
    sendText: function (t) { if (conn && conn.open) { try { conn.send(String(t)); } catch (e) {} } }
  };
})();
