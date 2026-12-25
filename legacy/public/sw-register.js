if ('serviceWorker' in navigator && (!window.__TAURI_INTERNALS__ || window.__TAURI_WEB_SHIM__)) {
  window.addEventListener('load', function () {
    navigator.serviceWorker.register('./sw.js').catch(function () {});
  });
}
