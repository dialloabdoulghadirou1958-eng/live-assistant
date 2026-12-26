{{flutter_js}}
{{flutter_build_config}}

(function () {
  window._flutter = window._flutter || {};
  window._flutter.buildConfig = window._flutter.buildConfig || {};
  // Force local CanvasKit/Skwasm assets so the iframe preview never depends on gstatic.com.
  window._flutter.buildConfig.useLocalCanvasKit = true;

  var baseConfig = {
    canvasKitBaseUrl: 'canvaskit/',
    forceSingleThreadedSkwasm: true,
    suppressMultithreadingWarning: true,
  };

  // Bust any previously cached unhashed main.dart.js in the user's browser.
  if (Array.isArray(window._flutter.buildConfig.builds)) {
    var cacheBust = 'v=' + Date.now();
    window._flutter.buildConfig.builds = window._flutter.buildConfig.builds.map(function (b) {
      if (b && b.mainJsPath && b.mainJsPath.indexOf('?') === -1) {
        return Object.assign({}, b, { mainJsPath: b.mainJsPath + '?' + cacheBust });
      }
      return b;
    });
  }

  function getDart2JsBuilds(builds) {
    if (!Array.isArray(builds)) return [];
    return builds.filter(function (b) {
      return b && b.compileTarget === 'dart2js' && b.renderer === 'canvaskit';
    });
  }

  function hasWasmBuild(builds) {
    if (!Array.isArray(builds)) return false;
    return builds.some(function (b) {
      return b && b.compileTarget === 'dart2wasm';
    });
  }

  function bootWithConfig(config) {
    return new Promise(function (resolve, reject) {
      try {
        var maybePromise = _flutter.loader.load({
          config: config,
          onEntrypointLoaded: async function (engineInitializer) {
            try {
              var appRunner = await engineInitializer.initializeEngine(config);
              await appRunner.runApp();
              try {
                window.dispatchEvent(new CustomEvent('flutter-app-started'));
              } catch (_) {}
              resolve();
            } catch (err) {
              reject(err);
            }
          },
        });
        if (maybePromise && typeof maybePromise.catch === 'function') {
          maybePromise.catch(reject);
        }
      } catch (err) {
        reject(err);
      }
    });
  }

  function showFatalError(err) {
    console.error('[flutter_bootstrap] Failed to start Flutter app:', err);
    var statusEl = document.getElementById('loading-status');
    if (statusEl) {
      statusEl.innerHTML = 'Erreur au démarrage. <button onclick="location.reload()" style="margin-top:8px;padding:6px 14px;background:#2DD4BF;color:#090A0C;border:none;border-radius:99px;cursor:pointer;font-weight:600">Recharger</button>';
    }
  }

  var originalBuilds = window._flutter.buildConfig.builds;
  var fallbackBuilds = getDart2JsBuilds(originalBuilds);

  // If a wasm build is present, try it first (mono-thread skwasm) and fall back
  // automatically to dart2js + canvaskit on any error (e.g. iframe restrictions).
  bootWithConfig(baseConfig).catch(function (err) {
    if (hasWasmBuild(originalBuilds) && fallbackBuilds.length > 0) {
      console.warn('[flutter_bootstrap] Skwasm failed, falling back to dart2js + canvaskit:', err);
      window._flutter.buildConfig.builds = fallbackBuilds;
      bootWithConfig({
        canvasKitBaseUrl: 'canvaskit/',
        renderer: 'canvaskit',
        suppressMultithreadingWarning: true,
      }).catch(showFatalError);
    } else {
      showFatalError(err);
    }
  });
})();
