{{flutter_js}}
{{flutter_build_config}}

// Voice Lab's web version is built with dart2wasm, which needs WebAssembly
// garbage collection (Chrome and Edge 119+, Firefox 120+, Safari 18.2+). It
// never falls back to the JavaScript build, whose numbers are 53-bit.
const supportsWasmGC = (() => {
  try {
    return WebAssembly.validate(
      new Uint8Array([0, 97, 115, 109, 1, 0, 0, 0, 1, 5, 1, 95, 1, 120, 0]),
    );
  } catch (_) {
    return false;
  }
})();

if (supportsWasmGC) {
  _flutter.loader.load();
} else {
  document.body.innerHTML =
    '<main style="font-family: system-ui, sans-serif; max-width: 30rem; ' +
    'margin: 20vh auto; padding: 0 1.5rem; text-align: center">' +
    '<h1 style="font-size: 1.4rem">This browser is too old for Voice Lab</h1>' +
    '<p>Please update it, or open Voice Lab in a current version of Chrome, ' +
    'Edge, Firefox or Safari.</p></main>';
}
