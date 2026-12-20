/* جزيرة - offline cache. CACHE must be bumped whenever the build changes. */
var CACHE = 'island-2205';
var SHELL = ['./', './index.html', './index.js', './index.icon.png',
             './index.apple-touch-icon.png', './index.audio.worklet.js',
             './index.audio.position.worklet.js', './manifest.json',
             './island-boot.js'];

self.addEventListener('install', function (e) {
  e.waitUntil((async function () {
    var c = await caches.open(CACHE);
    await Promise.all(SHELL.map(function (u) {
      return c.add(new Request(u, { cache: 'reload' })).catch(function () {});
    }));
    await self.skipWaiting();
  })());
});

self.addEventListener('activate', function (e) {
  e.waitUntil((async function () {
    var keys = await caches.keys();
    await Promise.all(keys.filter(function (k) { return k !== CACHE; })
                          .map(function (k) { return caches.delete(k); }));
    await self.clients.claim();
  })());
});

self.addEventListener('fetch', function (e) {
  var req = e.request;
  if (req.method !== 'GET') { return; }
  var u = new URL(req.url);
  if (u.origin !== self.location.origin) { return; }
  e.respondWith((async function () {
    var c = await caches.open(CACHE);
    var hit = await c.match(req, { ignoreSearch: true });
    if (hit) { return hit; }
    try {
      /* revalidate with the server: GitHub serves these with a 10 min max-age,
         and a plain fetch here can store a stale pack */
      var res = await fetch(req, { cache: 'no-cache' });
      /* only whole, same-origin 200s are safe to store (never a 206 range reply) */
      if (res && res.status === 200 && res.type === 'basic' && !req.headers.get('range')) {
        c.put(req, res.clone()).catch(function () {});
      }
      return res;
    } catch (err) {
      var fb = await c.match('./index.html');
      if (fb) { return fb; }
      throw err;
    }
  })());
});
