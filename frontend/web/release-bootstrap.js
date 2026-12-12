// Retire Flutter's legacy offline worker without touching account credentials.
// The API is live and web drafts are memory-only; static app files must update
// together with the server rather than keeping an incompatible old UI running.
(async () => {
  try {
    if ('serviceWorker' in navigator) {
      const registrations = await navigator.serviceWorker.getRegistrations();
      let retired = false;
      for (const registration of registrations) {
        const worker = registration.active || registration.waiting || registration.installing;
        if (worker && new URL(worker.scriptURL).pathname === '/flutter_service_worker.js') {
          retired = (await registration.unregister()) || retired;
        }
      }
      if ('caches' in window) {
        await Promise.all(['flutter-app-cache', 'flutter-temp-cache', 'flutter-app-manifest'].map(name => caches.delete(name)));
      }
      if (retired && navigator.serviceWorker.controller && !sessionStorage.getItem('fittribe.static-migration-v1')) {
        sessionStorage.setItem('fittribe.static-migration-v1', 'done');
        window.location.reload();
        return;
      }
    }
  } catch (_) {
    // A browser may restrict Cache Storage. The live app can still start.
    console.warn('FitTribe could not retire a legacy static cache. Reload if the app is out of date.');
  }
  const script = document.createElement('script');
  script.src = 'flutter_bootstrap.js?release=fittribe-mvp-1';
  script.async = true;
  document.body.appendChild(script);
})();
