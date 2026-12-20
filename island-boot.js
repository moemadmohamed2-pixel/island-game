/* Bump PACK_VERSION with every build. GitHub serves the game pack with a long
   cache and Chrome keeps it, so a phone could run yesterday's pack against
   today's page. Appending the build to the pack request makes every deploy
   reach the device on the next load. */
var PACK_VERSION = '2222';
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
  function topic() { return 'island/' + room; }

  function loadLib(cb) {
    if (window.mqtt) { cb(); return; }
    var s = document.createElement('script');
    s.src = MQTT_SRC;
    s.onload = function () { cb(); };
    s.onerror = function () { say('تعذر تحميل الشبكة'); };
    document.head.appendChild(s);
  }

  function connect(cb) {
    loadLib(function () {
      try {
        client = window.mqtt.connect(BROKER, {
          clientId: 'island_' + Math.random().toString(16).slice(2, 10),
          keepalive: 30,
          clean: true,
          reconnectPeriod: 0,
          connectTimeout: 12000,
          protocolVersion: 4
        });
      } catch (e) { say('الشبكة غير متاحة'); return; }
      client.on('connect', function () {
        client.subscribe(topic(), { qos: 0 });
        if (cb) { cb(); }
      });
      client.on('message', function (t, payload) {
        var m;
        try { m = JSON.parse(String(payload)); } catch (e) { return; }
        handle(m);
      });
      client.on('error', function () { say('خطأ في الشبكة'); });
    });
  }

  function send(obj, retain) {
    if (!client || !client.connected) { return; }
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

  return {
    setStatusCallback: function (f) { onStatus = f; },
    setMessageCallback: function (f) { onMsg = f; },
    createRoom: function () {
      role = 'host';
      room = String(Math.floor(1000 + Math.random() * 9000));
      say('جاري التحضير');
      connect(function () {
        say('الرمز: ' + room);
        newPc();
        wireDc(pc.createDataChannel('island', { ordered: true }));
        pc.createOffer()
          .then(function (o) { return pc.setLocalDescription(o); })
          .then(function () { send({ k: 'o', from: role, sdp: pc.localDescription.sdp }, true); })
          .catch(function () { say('تعذر بدء الغرفة'); });
      });
    },
    joinRoom: function (code) {
      role = 'guest';
      room = String(code || '').replace(/\D/g, '');
      if (room.length < 4) { say('أدخل رمزاً من أربعة أرقام'); return; }
      say('جاري الاتصال');
      connect(function () { say('بانتظار الغرفة'); });
      setTimeout(function () {
        if (!dc || !dc.open) { say('لم يرد الصديق - تأكد من الرمز'); }
      }, 15000);
    },
    sendText: function (t) { if (dc && dc.readyState === 'open') { try { dc.send(String(t)); } catch (e) {} } },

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
