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

/* ---- co-op transport: WebRTC data channel, signalled over a free public MQTT
   broker on WebSocket (HiveMQ, no key, no signup). The PeerJS cloud socket does
   not open from every network; this one does. Room code in, direct connection
   out, no server of ours and nothing to pay for. ---- */
window.islandNet = (function () {
  var BROKER = 'wss://broker.hivemq.com:8884/mqtt';
  var ws = null, pc = null, dc = null, room = null, role = null;
  var onStatus = null, onMsg = null, ready = false;

  function say(s) { if (onStatus) { try { onStatus(String(s)); } catch (e) {} } }
  function enc(s) { return new TextEncoder().encode(s); }
  function dec(b) { return new TextDecoder().decode(b); }

  function packet(type, body) {
    var len = body.length, hdr = [type], d;
    do { d = len % 128; len = Math.floor(len / 128); if (len > 0) { d |= 128; } hdr.push(d); } while (len > 0);
    var out = new Uint8Array(hdr.length + body.length);
    out.set(hdr, 0); out.set(body, hdr.length);
    return out;
  }
  function u16(n) { return [(n >> 8) & 255, n & 255]; }
  function topic() { return 'island/' + room; }

  function connect(cb) {
    // the broker only speaks MQTT if the socket asks for the mqtt subprotocol
    try { ws = new WebSocket(BROKER, ['mqtt']); } catch (e) { say('الشبكة غير متاحة'); return; }
    ws.binaryType = 'arraybuffer';
    ws.onopen = function () {
      var cid = enc('island' + Math.floor(Math.random() * 1e9));
      var body = new Uint8Array(10 + 2 + cid.length);
      body.set([0, 4, 77, 81, 84, 84, 4, 2, 0, 60], 0);   // MQTT 3.1.1, clean session, 60s keepalive
      body.set(u16(cid.length), 10);
      body.set(cid, 12);
      ws.send(packet(0x10, body));
      ready = true;
      if (cb) { cb(); }
    };
    ws.onmessage = function (ev) { onPacket(new Uint8Array(ev.data)); };
    ws.onerror = function () { say('خطأ في الشبكة'); };
    ws.onclose = function () { ready = false; };
  }

  function subscribe(t) {
    var tb = enc(t);
    var body = new Uint8Array(2 + 2 + tb.length + 1);
    body.set([0, 1], 0);
    body.set(u16(tb.length), 2);
    body.set(tb, 4);
    body[4 + tb.length] = 0;
    ws.send(packet(0x82, body));
  }

  function publish(msg, retain) {
    var tb = enc(topic()), mb = enc(msg);
    var body = new Uint8Array(2 + tb.length + mb.length);
    body.set(u16(tb.length), 0);
    body.set(tb, 2);
    body.set(mb, 2 + tb.length);
    ws.send(packet(retain ? 0x31 : 0x30, body));
  }

  function onPacket(bytes) {
    if (bytes.length < 2) { return; }
    var type = bytes[0] >> 4;
    var i = 1, len = 0, mul = 1, d;
    do { d = bytes[i++]; len += (d & 127) * mul; mul *= 128; } while (d & 128);
    if (type !== 3) { return; }                        // only PUBLISH matters here
    var tl = (bytes[i] << 8) | bytes[i + 1]; i += 2;
    i += tl;                                            // skip the topic, we know it
    var payload = dec(bytes.slice(i));
    var m;
    try { m = JSON.parse(payload); } catch (e) { return; }
    if (m.from === role) { return; }
    if (m.k === 'o' && role === 'guest') { acceptOffer(m.sdp); }
    else if (m.k === 'a' && role === 'host') { if (pc) { pc.setRemoteDescription({ type: 'answer', sdp: m.sdp }).catch(function () {}); } }
    else if (m.k === 'c') { if (pc) { pc.addIceCandidate(m.c).catch(function () {}); } }
  }

  function newPc() {
    pc = new RTCPeerConnection({
      iceServers: [
        { urls: 'stun:stun.l.google.com:19302' },
        { urls: 'stun:stun1.l.google.com:19302' }
      ]
    });
    pc.onicecandidate = function (e) {
      if (e.candidate) { publish(JSON.stringify({ k: 'c', from: role, c: e.candidate }), false); }
    };
    pc.ondatachannel = function (e) { wireDc(e.channel); };
    pc.onconnectionstatechange = function () {
      if (pc.connectionState === 'failed') { say('تعذر الاتصال المباشر'); }
    };
    return pc;
  }

  function wireDc(ch) {
    dc = ch;
    ch.onopen = function () { say('متصل'); };
    ch.onmessage = function (e) { if (onMsg) { try { onMsg(String(e.data)); } catch (err) {} } };
    ch.onclose = function () { say('انقطع الاتصال'); };
  }

  function acceptOffer(sdp) {
    newPc();
    pc.setRemoteDescription({ type: 'offer', sdp: sdp })
      .then(function () { return pc.createAnswer(); })
      .then(function (a) { return pc.setLocalDescription(a); })
      .then(function () { publish(JSON.stringify({ k: 'a', from: role, sdp: pc.localDescription.sdp }), false); })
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
        subscribe(topic());
        say('الرمز: ' + room);
        setTimeout(function () {
          newPc();
          wireDc(pc.createDataChannel('island', { ordered: true }));
          pc.createOffer()
            .then(function (o) { return pc.setLocalDescription(o); })
            .then(function () { publish(JSON.stringify({ k: 'o', from: role, sdp: pc.localDescription.sdp }), true); })
            .catch(function () { say('تعذر بدء الغرفة'); });
        }, 900);
      });
    },
    joinRoom: function (code) {
      role = 'guest';
      room = String(code || '').replace(/\D/g, '');
      if (room.length < 4) { say('أدخل رمزاً من أربعة أرقام'); return; }
      say('جاري الاتصال');
      connect(function () { subscribe(topic()); });
      setTimeout(function () {
        if (!dc || !dc.open) { say('لم يرد الصديق - تأكد من الرمز'); }
      }, 15000);
    },
    sendText: function (t) { if (dc && dc.readyState === 'open') { try { dc.send(String(t)); } catch (e) {} } }
  };
})();
