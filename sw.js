// Network first for this site, its fonts and the wombat photos, the cached
// copy when the network is gone or slow, so the home-screen app opens offline.
// Supabase and Open-Meteo calls are not touched.
const CACHE = "mt-shell-v1";

self.addEventListener("install", e => e.waitUntil(
  caches.open(CACHE)
    .then(c => c.addAll(["./", "manifest.webmanifest", "icon-180.png", "icon-192.png"]))
    .catch(() => {})
    .then(() => self.skipWaiting())
));
self.addEventListener("activate", e => e.waitUntil(self.clients.claim()));

self.addEventListener("fetch", e => {
  const req = e.request;
  if(req.method !== "GET") return;
  const url = new URL(req.url);
  const mine = url.origin === self.location.origin;
  const font = url.hostname === "fonts.googleapis.com" || url.hostname === "fonts.gstatic.com";
  const pic = url.hostname === "upload.wikimedia.org";
  if(!mine && !font && !pic) return;
  e.respondWith((async () => {
    const cache = await caches.open(CACHE);
    const net = fetch(req).then(res => {
      if(res.ok || res.type === "opaque") cache.put(req, res.clone());
      return res;
    });
    net.catch(() => {});
    try{
      return await Promise.race([net, new Promise((_, no) => setTimeout(() => no(new Error("slow")), 5000))]);
    }catch{
      const hit = await cache.match(req, { ignoreSearch:true })
        || (req.mode === "navigate" ? await cache.match(new URL("./", self.registration.scope).href) : undefined);
      return hit || net;
    }
  })());
});
