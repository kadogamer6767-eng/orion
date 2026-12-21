// Orion telefon uygulaması: internet yokken de açılsın diye sadece açılış sayfasını saklar. Sohbet ve link saklanmaz.
const AD='orion-1', DOSYA=['./','manifest.json','ikon-192.png','ikon-maske.png'];
addEventListener('install',e=>{skipWaiting();e.waitUntil(caches.open(AD).then(c=>c.addAll(DOSYA)))});
addEventListener('activate',e=>e.waitUntil(caches.keys().then(l=>Promise.all(l.filter(a=>a.startsWith('orion-')&&a!==AD).map(a=>caches.delete(a)))).then(()=>clients.claim())));
addEventListener('fetch',e=>{
  const u=new URL(e.request.url);
  if(e.request.method!=='GET'||u.origin!==location.origin||u.pathname.endsWith('link.json')) return;
  e.respondWith(fetch(e.request).then(r=>{ if(r.ok&&e.request.mode==='navigate'){const k=r.clone();e.waitUntil(caches.open(AD).then(c=>c.put('./',k)))} return r })
    .catch(()=>caches.match(e.request.mode==='navigate'?'./':e.request).then(r=>r||Response.error())));
});
