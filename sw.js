/* Excellent HR — service de mise en cache : l'application s'ouvre même sans connexion,
   les données restent toujours lues en direct sur le serveur (jamais mises en cache). */
const CACHE = "ehr-0712c";
const COQUE = ["./", "index.html", "style.css", "papier.css", "cv.css", "plus.css", "config.js", "sb.js", "app.js", "cv.js", "plus.js",
  "assets/logo.png", "assets/star.png", "assets/icone-192.png", "manifest.webmanifest"];
self.addEventListener("install", (e) => { e.waitUntil(caches.open(CACHE).then((c) => c.addAll(COQUE)).catch(() => { })); self.skipWaiting(); });
self.addEventListener("activate", (e) => {
  e.waitUntil(caches.keys().then((l) => Promise.all(l.filter((k) => k !== CACHE).map((k) => caches.delete(k)))).then(() => self.clients.claim()));
});
self.addEventListener("fetch", (e) => {
  const r = e.request, u = new URL(r.url);
  if (r.method !== "GET" || u.origin !== location.origin) return; // serveur Supabase, polices… : réseau direct
  // Réseau d'abord (toujours la dernière version), copie de secours pour le mode hors connexion
  e.respondWith(fetch(r).then((rep) => {
    if (rep.ok) { const copie = rep.clone(); caches.open(CACHE).then((c) => c.put(r, copie)); }
    return rep;
  }).catch(() => caches.match(r, { ignoreSearch: true }).then((m) => m || (r.mode === "navigate" ? caches.match("index.html") : Response.error()))));
});
