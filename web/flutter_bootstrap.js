{{flutter_js}}
{{flutter_build_config}}

// Flutter's own start-up, with one change: a character Roboto doesn't have
// (an arrow, an emoji, another script) gets its font from this site instead
// of Google's font server, so using Voice Lab never contacts Google.
_flutter.loader.load({
  config: {
    fontFallbackBaseUrl: 'fallback_fonts/',
  },
  serviceWorkerSettings: {
    serviceWorkerVersion: {{flutter_service_worker_version}},
  },
});
