/* Bump PACK_VERSION with every build. GitHub serves the game pack with a long
   cache and Chrome keeps it, so a phone could run yesterday's pack against
   today's page. Appending the build to the pack request makes every deploy
   reach the device on the next load. */
var PACK_VERSION = '2375';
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

    /* ---- start over: wipe the local save and open at the wreck ----
       The game keeps its world in IndexedDB (Godot's user://), so a save from
       an earlier session quietly restores the old inland spot and the beach
       opening never shows. This clears it and reloads into the opening. */
    var reset = document.createElement('button');
    reset.id = 'island-reset'; reset.type = 'button';
    reset.textContent = '\u0645\u0646 \u062c\u062f\u064a\u062f';  /* من جديد */
    reset.style.cssText = 'position:fixed;top:8px;left:8px;z-index:2147483000;' +
      'padding:8px 14px;border:0;border-radius:10px;background:rgba(18,22,28,.82);' +
      'color:#fff;font:600 15px system-ui,sans-serif;direction:rtl;cursor:pointer';
    reset.addEventListener('click', function () {
      if (reset.disabled) { return; }
      reset.disabled = true; reset.textContent = '...';
      var done = function () {
        try { localStorage.clear(); } catch (e) {}
        var u = location.pathname + '?play=1&v=' + PACK_VERSION + '&r=' + Date.now();
        location.replace(u);
      };
      var del = function () {
        if (!window.indexedDB || !indexedDB.databases) { done(); return; }
        indexedDB.databases().then(function (ds) {
          var left = ds.length;
          if (!left) { done(); return; }
          ds.forEach(function (d) {
            var q = indexedDB.deleteDatabase(d.name);
            var fin = function () { left -= 1; if (left <= 0) { done(); } };
            q.onsuccess = fin; q.onerror = fin; q.onblocked = fin;
          });
          setTimeout(function () { if (left > 0) { done(); } }, 2500);
        }).catch(done);
      };
      del();
    });
    document.body.appendChild(reset);
    if (location.search.indexOf('play=1') >= 0) { reset.style.display = 'none'; }

    /* ---- stuck-boot guard ----
       Sometimes the engine never gets going: the page sits on the splash for
       ever and the only way out is clearing site data by hand. If the game has
       not reported itself running after a while, put the way out on screen. */
    var guardShown = false;
    function esc(s) { return s; }
    function showGuard() {
      if (guardShown || window.__build) { return; }
      guardShown = true;
      var box = document.createElement('div');
      box.style.cssText = 'position:fixed;inset:0;z-index:2147483200;display:flex;' +
        'flex-direction:column;align-items:center;justify-content:center;gap:16px;' +
        'background:rgba(9,13,19,.95);color:#fff;direction:rtl;text-align:center;' +
        'font:600 18px system-ui,sans-serif;padding:26px';
      var t = document.createElement('div');
      t.textContent = '\u0627\u0644\u0644\u0639\u0628\u0629 \u0644\u0633\u0647 \u0628\u062a\u0641\u062a\u062d';
      var s = document.createElement('div');
      s.style.cssText = 'font:400 15px system-ui,sans-serif;opacity:.82;max-width:440px;line-height:1.6';
      s.textContent = '\u0644\u0648 \u0641\u0636\u0644\u062a \u0632\u064a \u0645\u0627 \u0647\u064a \u0643\u062f\u0647\u060c \u062d\u0645\u0651\u0644 \u0627\u0644\u0635\u0641\u062d\u0629 \u062a\u0627\u0646\u064a. \u062d\u0641\u0638\u0643 \u0632\u064a \u0645\u0627 \u0647\u0648.';
      var recentFail = false;
      try {
        var sf = parseInt(localStorage.getItem('island-savefail') || '0', 10);
        recentFail = sf > 0 && (Date.now() - sf) < 600000;
      } catch (e) {}
      if (window.__savefail || recentFail) {
        s.textContent = '\u0627\u0644\u062d\u0641\u0638 \u0645\u0627\u062a\u0642\u0631\u0627\u0634. \u062c\u0631\u0651\u0628 \u062a\u062d\u0645\u0651\u0644 \u0627\u0644\u0635\u0641\u062d\u0629 \u062a\u0627\u0646\u064a \u0627\u0644\u0623\u0648\u0644\u060c \u0648\u0627\u0644\u0645\u0633\u062d \u0628\u0639\u062f\u0647\u0627 \u0644\u0648 \u0641\u0636\u0644\u062a \u0648\u0627\u0642\u0641\u0629.';
      }
      /* reload first and obvious: the wipe is the last resort, and it says what
         it costs before it does it */
      var again = document.createElement('button');
      again.type = 'button';
      again.textContent = '\u062d\u0645\u0651\u0644 \u0627\u0644\u0635\u0641\u062d\u0629 \u062a\u0627\u0646\u064a';
      again.style.cssText = 'padding:14px 30px;border:0;border-radius:14px;background:#2f7dc8;color:#fff;' +
        'font:700 19px system-ui,sans-serif;cursor:pointer';
      again.addEventListener('click', function () { location.reload(); });
      var wipe = document.createElement('button');
      wipe.type = 'button';
      wipe.textContent = '\u0627\u0645\u0633\u062d \u0627\u0644\u062d\u0641\u0638 \u0648\u0627\u0628\u062f\u0623 \u0645\u0646 \u0627\u0644\u0623\u0648\u0644';
      wipe.style.cssText = 'margin-top:18px;padding:8px 14px;border:1px solid rgba(200,69,47,.55);border-radius:10px;' +
        'background:transparent;color:rgba(255,150,130,.95);font:600 13px system-ui,sans-serif;cursor:pointer';
      var warn = document.createElement('div');
      warn.style.cssText = 'font:400 12px system-ui,sans-serif;opacity:.6;max-width:380px;line-height:1.5';
      warn.textContent = '\u062f\u0647 \u0628\u064a\u0645\u0633\u062d \u062c\u0632\u064a\u0631\u062a\u0643 \u0648\u0645\u0634 \u0645\u0645\u0643\u0646 \u062a\u0631\u062c\u0639\u0647\u0627. \u0627\u0636\u063a\u0637 \u0645\u0631\u0629 \u062a\u0627\u0646\u064a\u0629 \u0644\u0644\u062a\u0623\u0643\u064a\u062f.';
      warn.style.display = 'none';
      var armed = false;
      wipe.addEventListener('click', function () {
        if (!armed) {
          armed = true;
          warn.style.display = 'block';
          wipe.textContent = '\u0623\u0643\u062f \u0627\u0644\u0645\u0633\u062d';
          wipe.style.color = '#ff8f7a';
          return;
        }
        wipe.disabled = true; wipe.textContent = '...';
        var done = function () {
          try { localStorage.clear(); } catch (e) {}
          location.replace(location.pathname + '?play=1&v=' + PACK_VERSION + '&r=' + Date.now());
        };
        if (!window.indexedDB || !indexedDB.databases) { done(); return; }
        indexedDB.databases().then(function (ds) {
          var left = ds.length;
          if (!left) { done(); return; }
          ds.forEach(function (d) {
            var q = indexedDB.deleteDatabase(d.name);
            var fin = function () { left -= 1; if (left <= 0) { done(); } };
            q.onsuccess = fin; q.onerror = fin; q.onblocked = fin;
          });
          setTimeout(function () { if (left > 0) { done(); } }, 2500);
        }).catch(done);
      });
      box.appendChild(t); box.appendChild(s); box.appendChild(again); box.appendChild(wipe); box.appendChild(warn);
      document.body.appendChild(box);
      /* The game may simply be slow to boot (a phone can take 90-120 s). The
         moment it reports in, get out of the way: a panel over a live game is
         worse than no panel at all. */
      var watch = setInterval(function () {
        if (window.__build) {
          clearInterval(watch);
          if (box.parentNode) { box.parentNode.removeChild(box); }
          guardShown = false;
        }
      }, 1000);
    }
    setTimeout(showGuard, 75000);
    setTimeout(showGuard, 150000);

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

/* ---- co-op transport: WebRTC data channel, signalled over the free HiveMQ
   public MQTT broker on WebSocket. mqtt.js does the packet writing; we only
   move an offer, an answer and ICE candidates over a topic named after the
   room code. No server of ours, no key, nothing to pay for. ---- */
window.islandNet = (function () {
  var BROKER = 'wss://broker.hivemq.com:8884/mqtt';
  var MQTT_SRC = 'https://unpkg.com/mqtt@5.10.1/dist/mqtt.min.js';
  var client = null, pc = null, dc = null, room = null, role = null, mpc2 = null;
  var ICE = { iceServers: [{ urls: 'stun:stun.l.google.com:19302' }, { urls: 'stun:stun1.l.google.com:19302' }] };
  var onStatus = null, onMsg = null;

  function say(s) { if (onStatus) { try { onStatus(String(s)); } catch (e) {} } }
  function topic() { return 'island/v2/' + roomKey; }
  /* room id: 16 random chars from an alphabet without look-alikes, so nobody
     can find a room by guessing. The code he sends is the room id itself,
     grouped for reading - no short code that maps to it. */
  var ROOM_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  var roomKey = null, myId = null, lastPeer = 0, watchTimer = null, lastSaid = '', everPeer = false, reconnects = 0;
  function randRoom() {
    var b = new Uint8Array(16), out = '';
    window.crypto.getRandomValues(b);
    for (var i = 0; i < b.length; i++) { out += ROOM_ALPHABET.charAt(b[i] % ROOM_ALPHABET.length); }
    return out;
  }
  function group(code) {
    var c = String(code).replace(/[^A-Z0-9]/gi, '').toUpperCase();
    return (c.match(/.{1,4}/g) || []).join('-');
  }
  function quietSay(s) { if (s !== lastSaid) { lastSaid = s; say(s); } }

  function loadLib(cb) {
    if (window.mqtt) { cb(); return; }
    var s = document.createElement('script');
    s.src = MQTT_SRC;
    s.onload = function () { cb(); };
    s.onerror = function () { say('تعذر تحميل الشبكة'); };
    document.head.appendChild(s);
  }

  function connect(cb) {
    loadLib(function () { attempt(cb, 0); });
  }
  /* The free public broker sometimes answers nothing at all (connack timeout)
     for one attempt and then works on the next, so one try is not a verdict:
     four tries, 1.5 s apart, and the screen says which state it is in. */
  function attempt(cb, n) {
    myId = 'p' + Math.random().toString(16).slice(2, 10) + Date.now().toString(36);
    var c;
    try {
      c = window.mqtt.connect(BROKER, {
        clientId: 'island_' + myId,
        keepalive: 30,
        clean: true,
        reconnectPeriod: 0,
        connectTimeout: 8000,
        protocolVersion: 4
      });
    } catch (e) { quietSay('الشبكة غير متاحة'); return; }
    var settled = false;
    c.on('connect', function () {
      settled = true;
      reconnects = 0;
      client = c;
      c.subscribe(topic(), { qos: 0 });
      c.on('message', onPacket);
      /* The free broker drops sessions without warning, and a host that dies
         silently leaves the guest waiting forever. Come back by ourselves. */
      var back = function () {
        if (client !== c) { return; }
        client = null;
        if (everPeer) { quietSay('انقطع الاتصال'); }
        if (reconnects >= 5) { quietSay('تعذر الاتصال بالشبكة'); return; }
        reconnects += 1;
        setTimeout(function () { attempt(cb, 0); }, 2000);
      };
      c.on('close', back);
      c.on('offline', back);
      if (cb) { cb(); }
    });
    c.on('error', function () {
      if (settled) { return; }
      settled = true;
      try { c.end(true); } catch (e) {}
      if (n < 3) {
        quietSay('الشبكة مشغولة، بحاول');
        setTimeout(function () { attempt(cb, n + 1); }, 1500);
      } else {
        quietSay('تعذر الاتصال بالشبكة');
      }
    });
  }

  function onPacket(t, payload) {
    var m;
    try { m = JSON.parse(String(payload)); } catch (e) { return; }
    if (m.from && m.from === myId) { return; }
    if (m.k === 'hi' || m.k === 'bye' || m.k === 'p' || m.k === 'm') { relayIn(m); return; }
    handle(m);
  }

  function send(obj, retain) {
    if (!client || !client.connected) { return; }
    obj.from = myId;
    client.publish(topic(), JSON.stringify(obj), { qos: 0, retain: !!retain });
  }

  function handle(m) {
    if (m.from === role) { return; }
    if (m.k === 'o' && role === 'guest') { acceptOffer(m.sdp); }
    else if (m.k === 'a' && role === 'host') { if (pc) { pc.setRemoteDescription({ type: 'answer', sdp: m.sdp }).catch(function () {}); } }
    else if (m.k === 'c' && pc) { pc.addIceCandidate(m.c).catch(function () {}); }
  }

  function newPc() {
    pc = new RTCPeerConnection({
      iceServers: [
        { urls: 'stun:stun.l.google.com:19302' },
        { urls: 'stun:stun1.l.google.com:19302' }
      ]
    });
    pc.onicecandidate = function (e) { if (e.candidate) { send({ k: 'c', from: role, c: e.candidate }); } };
    pc.ondatachannel = function (e) { wireDc(e.channel); };
    pc.onconnectionstatechange = function () { if (pc.connectionState === 'failed') { say('تعذر الاتصال المباشر'); } };
    return pc;
  }

  function wireDc(ch) {
    dc = ch;
    ch.onopen = function () { say('متصل'); };
    ch.onmessage = function (e) { if (onMsg) { try { onMsg(String(e.data)); } catch (err) {} } };
    ch.onclose = function () { say('انقطع الاتصال'); };
  }

  function acceptOffer(sdp) {
    if (pc) { return; }
    newPc();
    pc.setRemoteDescription({ type: 'offer', sdp: sdp })
      .then(function () { return pc.createAnswer(); })
      .then(function (a) { return pc.setLocalDescription(a); })
      .then(function () { send({ k: 'a', from: role, sdp: pc.localDescription.sdp }); })
      .catch(function () { say('تعذر الاتصال'); });
  }

  /* relay path: every packet goes through the broker, nothing is peer to peer.
     Presence is a 2.5 s tick; if the friend has been quiet for 7 s the screen
     says so instead of freezing on a stale character. */
  function relayIn(m) {
    lastPeer = Date.now(); everPeer = true;
    if (role === 'guest' && m.seed && window.__islandSeed && String(m.seed) !== String(window.__islandSeed)) {
      quietSay('بنتقل لجزيرة صاحبك');
      var uu = location.pathname + '?play=1&seed=' + m.seed + '&join=' + encodeURIComponent(room) + '&v=' + PACK_VERSION;
      setTimeout(function () { location.replace(uu); }, 1200);
      return;
    }
    if (m.k === 'hi') {
      everPeer = true;
      /* the host's island seed: a guest on another island reloads onto his, once,
         instead of walking around a landscape the host cannot see */
      if (role === 'guest' && m.seed && window.__islandSeed && String(m.seed) !== String(window.__islandSeed)) {
        quietSay('بنتقل لجزيرة صاحبك');
        var u = location.pathname + '?play=1&seed=' + m.seed + '&join=' + encodeURIComponent(room) + '&v=' + PACK_VERSION;
        setTimeout(function () { location.replace(u); }, 1200);
        return;
      }
      quietSay('متصل');
      send({ k: 'p', seed: window.__islandSeed || 0 });
      return;
    }
    if (m.k === 'bye') { lastPeer = 0; quietSay('انقطع الاتصال'); return; }
    if (m.k === 'm' && onMsg) { try { onMsg(String(m.t)); } catch (e) {} }
  }
  function watch() {
    if (watchTimer) { clearInterval(watchTimer); }
    lastPeer = 0;
    watchTimer = setInterval(function () {
      if (!client || !client.connected) { quietSay('انقطع الاتصال'); return; }
      var age = lastPeer ? (Date.now() - lastPeer) : 999999;
      if (age > 7000) {
        /* the host must keep the code on screen: he has to read it out to
           his friend, and it used to be replaced by "waiting" after 2 s */
        quietSay(role === 'host' ? ('الرمز: ' + room) : 'بانتظار الغرفة');
        return;
      }
      /* a player standing still still exists: one tiny packet every 2.5 s keeps
         both screens on "connected" instead of dropping to "waiting" */
      quietSay('متصل');
      send({ k: 'p' });
    }, 2500);
  }

  return {
    setStatusCallback: function (f) { onStatus = f; },
    setMessageCallback: function (f) { onMsg = f; },
    createRoom: function () {
      role = 'host';
      roomKey = randRoom();
      room = group(roomKey);
      quietSay('جاري التحضير');
      connect(function () {
        quietSay('الرمز: ' + room);
        send({ k: 'hi', seed: window.__islandSeed || 0 });
        watch();
      });
    },
    joinRoom: function (code) {
      role = 'guest';
      roomKey = String(code || '').replace(/[^A-Z0-9]/gi, '').toUpperCase();
      if (roomKey.length < 12) { quietSay('الرمز ناقص'); return; }
      room = group(roomKey);
      quietSay('جاري الاتصال');
      connect(function () { send({ k: 'hi', seed: window.__islandSeed || 0 }); watch(); });
    },
    sendText: function (t) { send({ k: 'm', t: String(t) }); },
    leaveRoom: function () { send({ k: 'bye' }); if (watchTimer) { clearInterval(watchTimer); watchTimer = null; } },

    /* ---- manual exchange: no broker at all, two short codes and a messenger.
       Kept on its own connection objects so nothing here can disturb the
       broker path, and every failure reports itself on screen. ---- */
    offerCode: function (cb) {
      window.__trace = [];
      function tr(m) { window.__trace.push(String(m)); }
      tr('start');
      var mpc = new RTCPeerConnection(ICE);
      mpc2 = mpc;
      var mdc = mpc.createDataChannel('island', { ordered: true });
      mdc.onopen = function () { say('متصل'); };
      mdc.onmessage = function (e) { if (onMsg) { try { onMsg(String(e.data)); } catch (err) {} } };
      dc = mdc;
      mpc.createOffer()
        .then(function (o) { tr('offer'); return mpc.setLocalDescription(o); })
        .then(function () { tr('local'); return iceDone(mpc); })
        .then(function () { tr('ice'); return pack(mpc.localDescription.sdp); })
        .then(function (code) { tr('packed:' + code.length); if (cb) { cb(code); } })
        .catch(function (e) { tr('err:' + (e && e.message ? e.message : '?')); say('خطأ: ' + (e && e.message ? e.message : '?')); if (cb) { cb(''); } });
    },
    answerCode: function (code, cb) {
      window.__trace = [];
      function tr(m) { window.__trace.push(String(m)); }
      tr('start len=' + String(code || '').length);
      var mpc = null;
      unpack(code).then(function (sdp) {
        tr('unpacked:' + sdp.length);
        mpc = new RTCPeerConnection(ICE);
        mpc.ondatachannel = function (e) {
          var ch = e.channel;
          dc = ch;
          ch.onopen = function () { say('متصل'); };
          ch.onmessage = function (ev) { if (onMsg) { try { onMsg(String(ev.data)); } catch (err) {} } };
        };
        return mpc.setRemoteDescription({ type: 'offer', sdp: sdp });
      }).then(function () { tr('remote'); return mpc.createAnswer(); })
        .then(function (a) { tr('answer'); return mpc.setLocalDescription(a); })
        .then(function () { tr('local'); return iceDone(mpc); })
        .then(function () { tr('ice'); return pack(mpc.localDescription.sdp); })
        .then(function (out) { tr('packed:' + out.length); if (cb) { cb(out); } })
        .catch(function (e) { tr('err:' + (e && e.message ? e.message : '?')); say('خطأ: ' + (e && e.message ? e.message : '?')); if (cb) { cb(''); } });
    },
    finishCode: function (code, cb) {
      unpack(code).then(function (sdp) {
        return mpc2.setRemoteDescription({ type: 'answer', sdp: sdp });
      }).then(function () { if (cb) { cb(true); } })
        .catch(function (e) { say('خطأ: ' + (e && e.message ? e.message : '?')); if (cb) { cb(false); } });
    },
    setFinishConn: function (c) { mpc2 = c; }
  };

  /* a code carries the candidates too, so wait for gathering to finish */
  function iceDone(conn) {
    return new Promise(function (res) {
      if (conn.iceGatheringState === 'complete') { res(); return; }
      var t = setTimeout(res, 3000);
      conn.addEventListener('icegatheringstatechange', function () {
        if (conn.iceGatheringState === 'complete') { clearTimeout(t); res(); }
      });
    });
  }

  /* codes: gzip the SDP, then base64url. short enough to paste into a chat. */
  function toB64(bytes) {
    var s = '';
    for (var i = 0; i < bytes.length; i++) { s += String.fromCharCode(bytes[i]); }
    return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  }
  function fromB64(str) {
    var s = String(str).replace(/-/g, '+').replace(/_/g, '/');
    while (s.length % 4) { s += '='; }
    var bin = atob(s), out = new Uint8Array(bin.length);
    for (var i = 0; i < bin.length; i++) { out[i] = bin.charCodeAt(i); }
    return out;
  }
  /* plain base64url: no compression streams, nothing that can stall */
  function pack(sdp) {
    return Promise.resolve('0' + toB64(new TextEncoder().encode(sdp)));
  }
  function unpack(code) {
    var str = String(code || '').trim();
    if (str.charAt(0) === '1') { str = str.slice(1); } else if (str.charAt(0) === '0') { str = str.slice(1); }
    return Promise.resolve(new TextDecoder().decode(fromB64(str)));
  }
})();
