// Compiles a dart2wasm-generated main module from `source` which can then
// be instantiated via the `instantiate` method.
//
// `source` needs to be a `Response` object (or promise thereof) e.g. created
// via the `fetch()` JS API.
export async function compileStreaming(source) {
  const builtins = {builtins: ['js-string'], importedStringConstants: ''};
  return new CompiledApp(
      await _compileStreaming(source, builtins), builtins);
}

// Compiles a dart2wasm-generated wasm module from `bytes` which is then
// instantiable via the `instantiate` method.
export async function compile(bytes) {
  const builtins = {builtins: ['js-string'], importedStringConstants: ''};
  return new CompiledApp(await WebAssembly.compile(bytes, builtins), builtins);
}

let _isCompileStreamingSupported;
async function _compileStreaming(source, builtins) {
  _isCompileStreamingSupported ??= WebAssembly.compileStreaming(
    new Response(
      new Uint8Array([0,97,115,109,1,0,0,0,1,4,1,96,0,0,2,23,1,14,119,97,115,109,58,106,115,45,115,116,114,105,110,103,4,99,97,115,116,0,0]),
      {headers: {'Content-Type': 'application/wasm'}},
    ),
    builtins,
  ).then(() => false, (e) => e instanceof WebAssembly.CompileError);
  if (await _isCompileStreamingSupported) {
    return WebAssembly.compileStreaming(source, builtins);
  }
  return WebAssembly.compile(await (await source).arrayBuffer(), builtins);
}

class CompiledApp {
  constructor(module, builtins) {
    this.module = module;
    this.builtins = builtins;
  }

  // The second argument is an options object containing:
  // `loadDeferredModules` is a JS function that takes an array of module names
  //   matching wasm files produced by the dart2wasm compiler. It also takes a
  //   callback that should be invoked for each loaded module with 2 arguments:
  //   (1) the module name, (2) the loaded module in a format supported by
  //   `WebAssembly.compile` or `WebAssembly.compileStreaming`. The callback
  //   returns a Promise that resolves when the module is instantiated.
  //   loadDeferredModules should return a Promise that resolves when all the
  //   modules have been loaded and the callback promises have resolved.
  // `loadDeferredId` is a JS function that takes load ID produced by the
  //   compiler when the `use-load-ids` option is passed. Each load ID maps to
  //   one or more wasm files as specified in the emitted JSON file. It also
  //   takes a callback that should be invoked for each loaded module with 2
  //   arguments: (1) the module name, (2) the loaded module in a format
  //   supported by `WebAssembly.compile` or `WebAssembly.compileStreaming`.
  //   The callback returns a Promise that resolves when the module is
  //   instantiated.
  //   loadDeferredId should return a Promise that resolves when all the
  //   modules have been loaded and the callback promises have resolved.
  async instantiate(additionalImports, {loadDeferredModules, loadDeferredId} = {}) {
    let dartInstance;

    // Prints to the console
    function printToConsole(value) {
      if (typeof dartPrint == "function") {
        dartPrint(value);
        return;
      }
      if (typeof console == "object" && typeof console.log != "undefined") {
        console.log(value);
        return;
      }
      if (typeof print == "function") {
        print(value);
        return;
      }

      throw "Unable to print message: " + value;
    }

    // A special symbol attached to functions that wrap Dart functions.
    const jsWrappedDartFunctionSymbol = Symbol("JSWrappedDartFunction");

    function finalizeWrapper(dartFunction, wrapped) {
      wrapped.dartFunction = dartFunction;
      wrapped[jsWrappedDartFunctionSymbol] = true;
      return wrapped;
    }

    // Imports
    const dart2wasm = {
            AB: x0 => new Int16Array(x0),
      AC: (o, start, length) => new Uint8ClampedArray(o.buffer, o.byteOffset + start, length),
      AD: x0 => x0.clientX,
      AE: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      AF: x0 => x0.touches,
      AG: (x0,x1) => x0.get(x1),
      AH: x0 => x0.data,
      AI: x0 => x0.document,
      AJ: (x0,x1) => { x0.onabort = x1 },
      AK: x0 => x0.preventDefault(),
      AL: (x0,x1) => { x0.max = x1 },
      AM: x0 => globalThis.Wakelock.toggle(x0),
      AN: (x0,x1) => x0.get(x1),
      AO: (x0,x1) => { x0.draggable = x1 },
      B: s => printToConsole(s),
      BB: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const getValue = dartInstance.exports.$wasmI16ArrayGet;
        for (let i = 0; i < length; i++) {
          jsArray[jsArrayOffset + i] = getValue(wasmArray, wasmArrayOffset + i);
        }
      },
      BC: (o, start, length) => new Uint8Array(o.buffer, o.byteOffset + start, length),
      BD: (x0,x1,x2) => x0.addEventListener(x1,x2),
      BE: (p, s, f) => p.then(s, (e) => f(e, e === undefined)),
      BF: x0 => x0.pressure,
      BG: (x0,x1) => x0.delete(x1),
      BH: (x0,x1) => x0.removeAttribute(x1),
      BI: x0 => new Uint8Array(x0),
      BJ: x0 => x0.message,
      BK: x0 => x0.createRange(),
      BL: (x0,x1) => { x0.disabled = x1 },
      BM: (x0,x1) => x0.appendChild(x1),
      BN: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2) { return wasmFunction(f,arguments.length,x0,x1,x2) }),
      BO: (x0,x1) => { x0.type = x1 },
      C: Function.prototype.call.bind(Number.prototype.toString),
      CB: x0 => new Uint16Array(x0),
      CC: (o, start, length) => new Int8Array(o.buffer, o.byteOffset + start, length),
      CD: (x0,x1,x2) => x0.setAttribute(x1,x2),
      CE: (o, i) => o[i],
      CF: x0 => x0.tiltY,
      CG: (x0,x1,x2,x3) => x0.replaceState(x1,x2,x3),
      CH: (x0,x1) => { x0.value = x1 },
      CI: (x0,x1,x2) => x0.slice(x1,x2),
      CJ: x0 => x0.error,
      CK: (x0,x1) => x0.selectNode(x1),
      CL: (x0,x1) => { x0.scrollLeft = x1 },
      CM: x0 => x0.id,
      CN: (x0,x1) => x0.forEach(x1),
      CO: (x0,x1) => { x0.download = x1 },
      D: Function.prototype.call.bind(BigInt.prototype.toString),
      DB: x0 => new Int32Array(x0),
      DC: (x0,x1) => x0.querySelector(x1),
      DD: (x0,x1) => x0.closest(x1),
      DE: o => o.length,
      DF: x0 => x0.tiltX,
      DG: x0 => x0.hash,
      DH: (x0,x1) => { x0.value = x1 },
      DI: (x0,x1) => x0.decode(x1),
      DJ: (x0,x1) => { x0.onerror = x1 },
      DK: x0 => x0.getSelection(),
      DL: (x0,x1) => { x0.spellcheck = x1 },
      DM: (x0,x1) => x0.createElement(x1),
      DN: x0 => x0.name,
      DO: (x0,x1) => { x0.target = x1 },
      E: (exn) => {
        let stackString = exn.toString();
        let frames = stackString.split('\n');
        let drop = 4;
        if (frames[0].startsWith('Error')) {
            drop += 1;
        }
        return frames.slice(drop).join('\n');
      },
      EB: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const getValue = dartInstance.exports.$wasmI32ArrayGet;
        for (let i = 0; i < length; i++) {
          jsArray[jsArrayOffset + i] = getValue(wasmArray, wasmArrayOffset + i);
        }
      },
      EC: (x0,x1) => x0.item(x1),
      ED: (ms, c) =>
      setTimeout(() => dartInstance.exports.$invokeCallback(c),ms),
      EE: o => {
        if (o === undefined) return 1;
        var type = typeof o;
        if (type === 'boolean') return 2;
        if (type === 'number') return 3;
        if (type === 'string') return 4;
        if (o instanceof Array) return 5;
        if (ArrayBuffer.isView(o)) {
          if (o instanceof Int8Array) return 6;
          if (o instanceof Uint8Array) return 7;
          if (o instanceof Uint8ClampedArray) return 8;
          if (o instanceof Int16Array) return 9;
          if (o instanceof Uint16Array) return 10;
          if (o instanceof Int32Array) return 11;
          if (o instanceof Uint32Array) return 12;
          if (o instanceof Float32Array) return 13;
          if (o instanceof Float64Array) return 14;
          if (o instanceof DataView) return 15;
        }
        if (o instanceof ArrayBuffer) return 16;
        // Feature check for `SharedArrayBuffer` before doing a type-check.
        if (globalThis.SharedArrayBuffer !== undefined &&
            o instanceof SharedArrayBuffer) {
            return 17;
        }
        if (o instanceof Promise) return 18;
        return 19;
      },
      EF: x0 => x0.pointerType,
      EG: x0 => x0.pathname,
      EH: x0 => x0.value,
      EI: (x0,x1) => x0.adoptText(x1),
      EJ: (x0,x1) => { x0.oncomplete = x1 },
      EK: x0 => x0.removeAllRanges(),
      EL: (x0,x1) => { x0.disabled = x1 },
      EM: (x0,x1) => { x0.id = x1 },
      EN: x0 => x0.statusText,
      EO: (x0,x1) => { x0.href = x1 },
      F: () => new Error().stack,
      FB: x0 => new Uint32Array(x0),
      FC: x0 => x0.length,
      FD: (handle) => clearTimeout(handle),
      FE: x0 => x0.language,
      FF: x0 => x0.pointerId,
      FG: x0 => x0.state,
      FH: x0 => x0.selectionDirection,
      FI: x0 => x0.first(),
      FJ: x0 => globalThis.BigInt(x0),
      FK: (x0,x1) => x0.addRange(x1),
      FL: x0 => globalThis.WebAssembly.compile(x0),
      FM: (x0,x1) => { x0.src = x1 },
      FN: x0 => x0.url,
      FO: x0 => x0.remove(),
      G: s => JSON.stringify(s),
      GB: x0 => new Float32Array(x0),
      GC: (x0,x1) => x0.querySelectorAll(x1),
      GD: x0 => x0.maxTouchPoints,
      GE: (x0,x1,x2,x3) => x0.register(x1,x2,x3),
      GF: x0 => x0.getCoalescedEvents(),
      GG: x0 => x0.history,
      GH: x0 => x0.selectionStart,
      GI: x0 => x0.next(),
      GJ: (x0,x1) => x0.unregister(x1),
      GK: () => globalThis.window,
      GL: x0 => ({ifAvailable: x0}),
      GM: (x0,x1) => { x0.async = x1 },
      GN: x0 => x0.status,
      GO: (x0,x1) => { x0.src = x1 },
      H: Function.prototype.call.bind(Number.prototype.toString),
      HB: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const getValue = dartInstance.exports.$wasmF32ArrayGet;
        for (let i = 0; i < length; i++) {
          jsArray[jsArrayOffset + i] = getValue(wasmArray, wasmArrayOffset + i);
        }
      },
      HC: (x0,x1) => x0.getAttribute(x1),
      HD: x0 => x0.platform,
      HE: () => globalThis.window.FinalizationRegistry,
      HF: s => s.trimLeft(),
      HG: x0 => x0.search,
      HH: x0 => x0.selectionEnd,
      HI: x0 => x0.current(),
      HJ: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      HK: (x0,x1) => { x0.innerText = x1 },
      HL: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      HM: (x0,x1) => { x0.charset = x1 },
      HN: x0 => x0.getReader(),
      HO: x0 => x0.pause(),
      I: Function.prototype.call.bind(String.prototype.indexOf),
      IB: x0 => new Float64Array(x0),
      IC: x0 => x0.remove(),
      ID: s => new Date(s * 1000).getTimezoneOffset() * 60,
      IE: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      IF: s => s.toUpperCase(),
      IG: x0 => x0.location,
      IH: x0 => x0.value,
      II: (x0,x1) => new Intl.v8BreakIterator(x0,x1),
      IJ: x0 => new FinalizationRegistry(x0),
      IK: x0 => x0.offsetY,
      IL: (x0,x1,x2,x3) => x0.request(x1,x2,x3),
      IM: (x0,x1) => { x0.type = x1 },
      IN: x0 => x0.read(),
      IO: x0 => x0.currentTime,
      J: (s, p, i) => s.lastIndexOf(p, i),
      JB: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const getValue = dartInstance.exports.$wasmF64ArrayGet;
        for (let i = 0; i < length; i++) {
          jsArray[jsArrayOffset + i] = getValue(wasmArray, wasmArrayOffset + i);
        }
      },
      JC: (x0,x1) => x0.appendChild(x1),
      JD: Date.now,
      JE: x0 => new window.FinalizationRegistry(x0),
      JF: (x0,x1) => x0[x1],
      JG: (x0,x1) => ({action: x0,title: x1}),
      JH: x0 => x0.selectionDirection,
      JI: x0 => x0.v8BreakIterator,
      JJ: () => globalThis.FinalizationRegistry,
      JK: x0 => x0.offsetX,
      JL: (x0,x1,x2) => x0.open(x1,x2),
      JM: (x0,x1) => x0.querySelector(x1),
      JN: x0 => x0.value,
      JO: (x0,x1) => { x0.currentTime = x1 },
      K: (exn) => {
        if (exn instanceof Error) {
          return exn.stack;
        } else {
          return null;
        }
      },
      KB: x0 => new ArrayBuffer(x0),
      KC: (x0,x1) => x0.append(x1),
      KD: (x0,x1) => x0.contains(x1),
      KE: (x0,x1) => x0.unregister(x1),
      KF: x0 => x0.length,
      KG: (x0,x1,x2,x3,x4) => ({body: x0,tag: x1,icon: x2,data: x3,actions: x4}),
      KH: x0 => x0.selectionStart,
      KI: () => globalThis.Intl,
      KJ: Function.prototype.call.bind(DataView.prototype.setBigUint64),
      KK: x0 => x0.button,
      KL: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      KM: x0 => x0.head,
      KN: x0 => x0.done,
      KO: (x0,x1) => { x0.value = x1 },
      L: o => o === undefined,
      LB: (x0,x1,x2) => new Uint8Array(x0,x1,x2),
      LC: (x0,x1,x2,x3) => x0.setProperty(x1,x2,x3),
      LD: (decoder, codeUnits) => decoder.decode(codeUnits),
      LE: x0 => x0.preventDefault(),
      LF: (x0,x1) => x0.exec(x1),
      LG: (x0,x1,x2) => x0.showNotification(x1,x2),
      LH: x0 => x0.selectionEnd,
      LI: (x0,x1) => x0.segment(x1),
      LJ: (x0,x1,x2,x3) => x0.register(x1,x2,x3),
      LK: x0 => x0.classList,
      LL: x0 => x0.getAllKeys(),
      LM: (x0,x1,x2,x3) => x0.open(x1,x2,x3),
      LN: x0 => x0.cancel(),
      LO: x0 => x0.gain,
      M: o => String(o),
      MB: (x0,x1,x2) => new DataView(x0,x1,x2),
      MC: x0 => x0.style,
      MD: () => new TextDecoder("utf-8", {fatal: true}),
      ME: x0 => x0.parent,
      MF: x0 => x0.index,
      MG: (x0,x1,x2) => ({body: x0,tag: x1,icon: x2}),
      MH: (x0,x1) => { x0.name = x1 },
      MI: x0 => x0.index,
      MJ: x0 => new WebAssembly.Module(x0),
      MK: (x0,x1) => { x0.height = x1 },
      ML: x0 => x0.getAll(),
      MM: x0 => ({name: x0}),
      MN: x0 => x0.body,
      MO: (x0,x1) => { x0.loop = x1 },
      N: (c) =>
      queueMicrotask(() => dartInstance.exports.$invokeCallback(c)),
      NB: (o, p) => o[p],
      NC: x0 => x0.debugShowSemanticsNodes,
      ND: () => new TextDecoder("utf-8", {fatal: false}),
      NE: x0 => x0.timeStamp,
      NF: x0 => x0.flags,
      NG: (x0,x1) => new Notification(x0,x1),
      NH: (x0,x1) => { x0.placeholder = x1 },
      NI: x0 => x0.next(),
      NJ: (x0,x1) => new WebAssembly.Instance(x0,x1),
      NK: (x0,x1) => { x0.width = x1 },
      NL: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      NM: (x0,x1) => x0.query(x1),
      NN: x0 => x0.headers,
      NO: x0 => x0.resume(),
      O: (x0,x1) => x0.didCreateEngineInitializer(x1),
      OB: (o) => new DataView(o.buffer, o.byteOffset, o.byteLength),
      OC: o => o,
      OD: (a, i, v) => a[i] = v,
      OE: (x0,x1) => x0.hasAttribute(x1),
      OF: (a, s) => a.join(s),
      OG: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      OH: (x0,x1) => { x0.autocomplete = x1 },
      OI: x0 => x0.value,
      OJ: x0 => x0.exports,
      OK: x0 => x0.style,
      OL: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      OM: x0 => ({audio: x0}),
      ON: x0 => x0.signal,
      OO: x0 => x0.play(),
      P: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      PB: Function.prototype.call.bind(Object.getOwnPropertyDescriptor(DataView.prototype, 'byteLength').get),
      PC: o => {
        if (o === undefined || o === null) return 0;
        if (typeof o === 'boolean') return 1;
        return 2;
      },
      PD: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const setValue = dartInstance.exports.$wasmI8ArraySet;
        for (let i = 0; i < length; i++) {
          setValue(wasmArray, wasmArrayOffset + i, jsArray[jsArrayOffset + i]);
        }
      },
      PE: x0 => x0.type,
      PF: (x0,x1) => x0.error(x1),
      PG: (x0,x1) => { x0.onclick = x1 },
      PH: (x0,x1) => { x0.type = x1 },
      PI: x0 => x0.done,
      PJ: (o, p, v) => o[p] = v,
      PK: x0 => x0.sheet,
      PL: x0 => x0.visibilityState,
      PM: (x0,x1) => x0.getUserMedia(x1),
      PN: x0 => globalThis.Intl.supportedValuesOf(x0),
      PO: (x0,x1) => x0.createMediaElementSource(x1),
      Q: (wasmFunction,f) => finalizeWrapper(f, function() { return wasmFunction(f,arguments.length) }),
      QB: o => o.byteOffset,
      QC: (x0,x1) => x0.warn(x1),
      QD: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const setValue = dartInstance.exports.$wasmI16ArraySet;
        for (let i = 0; i < length; i++) {
          setValue(wasmArray, wasmArrayOffset + i, jsArray[jsArrayOffset + i]);
        }
      },
      QE: (x0,x1) => x0.getModifierState(x1),
      QF: () => globalThis.console,
      QG: x0 => x0.focus(),
      QH: (x0,x1) => { x0.name = x1 },
      QI: (o, m, a) => o[m].apply(o, a),
      QJ: () => globalThis.Math,
      QK: x0 => x0.head,
      QL: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      QM: x0 => x0.getAudioTracks(),
      QN: () => globalThis.Intl.DateTimeFormat(),
      QO: x0 => x0.createGain(),
      R: (x0,x1) => ({initializeEngine: x0,autoStart: x1}),
      RB: o => o.buffer,
      RC: x0 => x0.console,
      RD: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const setValue = dartInstance.exports.$wasmI32ArraySet;
        for (let i = 0; i < length; i++) {
          setValue(wasmArray, wasmArrayOffset + i, jsArray[jsArrayOffset + i]);
        }
      },
      RE: x0 => x0.buttons,
      RF: s => s.trimRight(),
      RG: x0 => x0.close(),
      RH: (x0,x1) => { x0.placeholder = x1 },
      RI: x0 => x0.iterator,
      RJ: (x0,x1) => x0.getRandomValues(x1),
      RK: () => globalThis.document,
      RL: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      RM: x0 => x0.stop(),
      RN: x0 => x0.resolvedOptions(),
      RO: x0 => x0.createStereoPanner(),
      S: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      SB: Function.prototype.call.bind(DataView.prototype.getUint8),
      SC: () => globalThis.window,
      SD: (s) => +s,
      SE: x0 => x0.ctrlKey,
      SF: x0 => x0.blur(),
      SG: () => globalThis.Notification.permission,
      SH: (x0,x1) => { x0.scrollTop = x1 },
      SI: () => globalThis.Symbol,
      SJ: () => globalThis.crypto,
      SK: x0 => x0.close(),
      SL: (x0,x1) => { x0.onerror = x1 },
      SM: x0 => x0.mediaDevices,
      SN: x0 => x0.timeZone,
      SO: x0 => x0.load(),
      T: x0 => new Promise(x0),
      TB: (b, o) => new DataView(b, o),
      TC: (o, c) => o instanceof c,
      TD: s => {
        if (!/^\s*[+-]?(?:Infinity|NaN|(?:\.\d+|\d+(?:\.\d*)?)(?:[eE][+-]?\d+)?)\s*$/.test(s)) {
          return NaN;
        }
        return parseFloat(s);
      },
      TE: x0 => x0.getBoundingClientRect(),
      TF: x0 => x0.button,
      TG: () => globalThis.document,
      TH: (x0,x1,x2) => x0.setSelectionRange(x1,x2),
      TI: (x0,x1) => new Intl.Segmenter(x0,x1),
      TJ: l => new DataView(new ArrayBuffer(l)),
      TK: x0 => x0.height,
      TL: x0 => x0.error,
      TM: x0 => x0.state,
      TN: (x0,x1,x2,x3) => x0.decrypt(x1,x2,x3),
      TO: x0 => x0.code,
      U: (x0,x1,x2) => x0.call(x1,x2),
      UB: (b, o, l) => new DataView(b, o, l),
      UC: (string, token) => string.split(token),
      UD: s => s.trim(),
      UE: x0 => x0.y,
      UF: (x0,x1) => x0.prepend(x1),
      UG: (handle) => clearInterval(handle),
      UH: (x0,x1,x2) => x0.setSelectionRange(x1,x2),
      UI: x0 => x0.Segmenter,
      UJ: () => {
        return typeof process != "undefined" &&
               Object.prototype.toString.call(process) == "[object process]" &&
               process.platform == "win32"
      },
      UK: x0 => x0.width,
      UL: (x0,x1) => { x0.onsuccess = x1 },
      UM: x0 => x0.permissions,
      UN: x0 => x0.subtle,
      UO: x0 => x0.message,
      V: (constructor, args) => {
        const factoryFunction = constructor.bind.apply(
            constructor, [null, ...args]);
        return new factoryFunction();
      },
      VB: Function.prototype.call.bind(DataView.prototype.getFloat64),
      VC: o => o instanceof Array,
      VD: x0 => x0.classList,
      VE: x0 => x0.x,
      VF: x0 => x0.parentElement,
      VG: (ms, c) =>
      setInterval(() => dartInstance.exports.$invokeCallback(c), ms),
      VH: s => {
        if (/[[\]{}()*+?.\\^$|]/.test(s)) {
            s = s.replace(/[[\]{}()*+?.\\^$|]/g, '\\$&');
        }
        return s;
      },
      VI: x0 => x0.buffer,
      VJ: Function.prototype.call.bind(DataView.prototype.getBigUint64),
      VK: (x0,x1,x2,x3,x4,x5) => x0.createImageBitmap(x1,x2,x3,x4,x5),
      VL: x0 => x0.result,
      VM: (x0,x1) => x0.createMediaStreamSource(x1),
      VN: x0 => x0.crypto,
      VO: x0 => x0.error,
      W: x0 => new Array(x0),
      WB: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof Float64Array) return 1;
        return 2;
      },
      WC: (a, i) => a[i],
      WD: x0 => x0.relatedTarget,
      WE: x0 => x0.top,
      WF: x0 => x0.innerHeight,
      WG: () => Date.now(),
      WH: x0 => x0.keyCode,
      WI: x0 => x0.wasmMemory,
      WJ: (x0,x1,x2) => x0.setItem(x1,x2),
      WK: (x0,x1) => x0.createImageBitmap(x1),
      WL: (x0,x1) => { x0.onupgradeneeded = x1 },
      WM: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      WN: x0 => x0.isSecureContext,
      WO: x0 => x0.duration,
      X: o => [o],
      XB: Function.prototype.call.bind(DataView.prototype.setFloat64),
      XC: a => a.length,
      XD: x0 => x0.hasFocus(),
      XE: x0 => x0.left,
      XF: x0 => x0.innerWidth,
      XG: x0 => ({scope: x0}),
      XH: (x0,x1) => x0.scrollIntoView(x1),
      XI: () => globalThis.window._flutter_skwasmInstance,
      XJ: x0 => ({type: x0}),
      XK: x0 => new Blob(x0),
      XL: (x0,x1) => x0.contains(x1),
      XM: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      XN: (x0,x1,x2,x3,x4,x5,x6,x7) => x0.unwrapKey(x1,x2,x3,x4,x5,x6,x7),
      XO: (x0,x1) => { x0.playbackRate = x1 },
      Y: (o0, o1) => [o0, o1],
      YB: (t, s) => t.set(s),
      YC: (x0,x1) => x0.test(x1),
      YD: x0 => x0.shiftKey,
      YE: x0 => x0.scrollTop,
      YF: x0 => x0.height,
      YG: (x0,x1,x2) => x0.register(x1,x2),
      YH: x0 => x0.multiViewEnabled,
      YI: () => new TextDecoder(),
      YJ: (x0,x1) => new Blob(x0,x1),
      YK: x0 => x0.close(),
      YL: (x0,x1) => x0.createObjectStore(x1),
      YM: x0 => x0.disconnect(),
      YN: (x0,x1,x2,x3,x4,x5) => x0.importKey(x1,x2,x3,x4,x5),
      YO: (x0,x1) => { x0.crossOrigin = x1 },
      Z: (o0, o1, o2) => [o0, o1, o2],
      ZB: Function.prototype.call.bind(DataView.prototype.setFloat32),
      ZC: x0 => x0.userAgent,
      ZD: x0 => x0.body,
      ZE: x0 => x0.offsetTop,
      ZF: x0 => x0.width,
      ZG: o => {
        const proto = Object.getPrototypeOf(o);
        return proto === Object.prototype || proto === null;
      },
      ZH: (x0,x1) => x0.replaceWith(x1),
      ZI: (map, o, v) => map.set(o, v),
      ZJ: x0 => globalThis.URL.createObjectURL(x0),
      ZK: x0 => x0.naturalHeight,
      ZL: x0 => x0.objectStoreNames,
      ZM: (x0,x1) => x0.removeTrack(x1),
      ZN: (x0,x1,x2,x3) => x0.generateKey(x1,x2,x3),
      ZO: (x0,x1) => { x0.preload = x1 },
      a: (o0, o1, o2, o3) => [o0, o1, o2, o3],
      aB: Function.prototype.call.bind(DataView.prototype.getFloat32),
      aC: x0 => x0.navigator,
      aD: x0 => x0.visibilityState,
      aE: x0 => x0.scrollLeft,
      aF: x0 => x0.clientHeight,
      aG: o => Object.keys(o),
      aH: (x0,x1) => { x0.className = x1 },
      aI: (map, o) => map.get(o),
      aJ: x0 => globalThis.URL.revokeObjectURL(x0),
      aK: x0 => x0.naturalWidth,
      aL: x0 => x0.indexedDB,
      aM: x0 => x0.close(),
      aN: (x0,x1,x2,x3,x4) => x0.wrapKey(x1,x2,x3,x4),
      aO: x0 => x0.extraAssets,
      b: (x0,x1,x2) => { x0[x1] = x2 },
      bB: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof Float32Array) return 1;
        return 2;
      },
      bC: Function.prototype.call.bind(String.prototype.toLowerCase),
      bD: (x0,x1,x2) => x0.removeEventListener(x1,x2),
      bE: x0 => x0.offsetLeft,
      bF: x0 => x0.clientWidth,
      bG: x0 => x0.data,
      bH: (x0,x1) => { x0.tabIndex = x1 },
      bI: () => new WeakMap(),
      bJ: () => new FileReader(),
      bK: (x0,x1) => { x0.src = x1 },
      bL: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      bM: (x0,x1) => x0.warn(x1),
      bN: (x0,x1,x2) => x0.exportKey(x1,x2),
      bO: x0 => x0.fontManifest,
      c: o => o,
      cB: Function.prototype.call.bind(DataView.prototype.getUint32),
      cC: Object.is,
      cD: x0 => x0.disconnect(),
      cE: x0 => x0.offsetParent,
      cF: x0 => x0.isConnected,
      cG: x0 => x0.serviceWorker,
      cH: (x0,x1) => { x0.action = x1 },
      cI: Function.prototype.call.bind(DataView.prototype.getBigInt64),
      cJ: (x0,x1) => x0.readAsArrayBuffer(x1),
      cK: x0 => x0.displayHeight,
      cL: (o,s,v) => o[s] = v,
      cM: x0 => x0.state,
      cN: x0 => x0.sessionStorage,
      cO: x0 => x0.assetManifest,
      d: (o, p) => o[p],
      dB: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof Uint32Array) return 1;
        return 2;
      },
      dC: x0 => x0.vendor,
      dD: x0 => new Intl.Locale(x0),
      dE: x0 => x0.offsetY,
      dF: x0 => x0.head,
      dG: x0 => x0.navigator,
      dH: (x0,x1) => { x0.method = x1 },
      dI: Function.prototype.call.bind(DataView.prototype.setBigInt64),
      dJ: x0 => x0.result,
      dK: x0 => x0.displayWidth,
      dL: () => Symbol("jsBoxedDartObjectProperty"),
      dM: (x0,x1) => { x0.onended = x1 },
      dN: (x0,x1) => x0.getRandomValues(x1),
      dO: x0 => x0.buildConfig,
      e: () => globalThis,
      eB: Function.prototype.call.bind(DataView.prototype.getInt32),
      eC: (x0,x1) => x0.createTextNode(x1),
      eD: x0 => x0.region,
      eE: x0 => x0.offsetX,
      eF: (x0,x1) => { x0.content = x1 },
      eG: (x0,x1,x2,x3) => x0.pushState(x1,x2,x3),
      eH: (x0,x1) => { x0.noValidate = x1 },
      eI: (o, start, length) => new BigInt64Array(o.buffer, o.byteOffset + start, length),
      eJ: (x0,x1,x2,x3) => x0.addEventListener(x1,x2,x3),
      eK: x0 => x0.duration,
      eL: x0 => x0.locks,
      eM: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      eN: (x0,x1,x2,x3) => x0.encrypt(x1,x2,x3),
      eO: x0 => x0.length,
      f: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      fB: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof Int32Array) return 1;
        return 2;
      },
      fC: (x0,x1) => { x0.id = x1 },
      fD: x0 => x0.script,
      fE: (o, p, r) => o.replace(p, () => r),
      fF: (x0,x1) => { x0.name = x1 },
      fG: x0 => x0.history,
      fH: x0 => x0.click(),
      fI: (a, i) => a.splice(i, 1),
      fJ: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      fK: (x0,x1) => ({frameIndex: x0,completeFramesOnly: x1}),
      fL: (x0,x1,x2,x3,x4,x5,x6,x7,x8,x9) => x0.drawImage(x1,x2,x3,x4,x5,x6,x7,x8,x9),
      fM: x0 => x0.suspend(),
      fN: (x0,x1) => x0.querySelector(x1),
      fO: x0 => x0.getReader(),
      g: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      gB: o => o instanceof Uint16Array,
      gC: (x0,x1) => { x0.nonce = x1 },
      gD: x0 => x0.language,
      gE: (x0,x1) => { x0.lastIndex = x1 },
      gF: (x0,x1) => x0.removeChild(x1),
      gG: x0 => x0.search,
      gH: (x0,x1) => x0.getElementsByClassName(x1),
      gI: a => a.pop(),
      gJ: (x0,x1,x2,x3) => x0.removeEventListener(x1,x2,x3),
      gK: (x0,x1) => x0.decode(x1),
      gL: (x0,x1) => x0.getContext(x1),
      gM: (x0,x1) => x0.connect(x1),
      gN: x0 => x0.body,
      gO: x0 => x0.value,
      h: (x0,x1) => ({addView: x0,removeView: x1}),
      hB: Function.prototype.call.bind(DataView.prototype.getUint16),
      hC: x0 => x0.nonce,
      hD: x0 => x0.languages,
      hE: (s, m) => {
        try {
          return new RegExp(s, m);
        } catch (e) {
          return String(e);
        }
      },
      hF: x0 => x0.firstChild,
      hG: x0 => x0.location,
      hH: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const setValue = dartInstance.exports.$wasmF32ArraySet;
        for (let i = 0; i < length; i++) {
          setValue(wasmArray, wasmArrayOffset + i, jsArray[jsArrayOffset + i]);
        }
      },
      hI: x0 => x0.debugSkipFontRetryDelay,
      hJ: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      hK: x0 => x0.image,
      hL: (x0,x1) => { x0.height = x1 },
      hM: x0 => x0.destination,
      hN: x0 => x0.click(),
      hO: x0 => x0.done,
      i: (l, r) => l === r,
      iB: o => o instanceof Int16Array,
      iC: () => globalThis.window.flutterConfiguration,
      iD: (x0,x1) => x0.observe(x1),
      iE: o => o instanceof RegExp,
      iF: x0 => x0.viewConstraints,
      iG: x0 => x0.pathname,
      iH: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const setValue = dartInstance.exports.$wasmF64ArraySet;
        for (let i = 0; i < length; i++) {
          setValue(wasmArray, wasmArrayOffset + i, jsArray[jsArrayOffset + i]);
        }
      },
      iI: (x0,x1,x2) => x0.set(x1,x2),
      iJ: () => new XMLHttpRequest(),
      iK: x0 => x0.close(),
      iL: (x0,x1) => { x0.width = x1 },
      iM: (x0,x1) => { x0.onmessage = x1 },
      iN: (x0,x1) => x0.removeChild(x1),
      iO: x0 => x0.read(),
      j: x0 => x0.random(),
      jB: Function.prototype.call.bind(DataView.prototype.getInt16),
      jC: (x0,x1) => x0.attachShadow(x1),
      jD: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      jE: x0 => x0.dotAll,
      jF: x0 => x0.hostElement,
      jG: (x0,x1,x2,x3) => x0.replaceState(x1,x2,x3),
      jH: (x0,x1) => x0.dispatchEvent(x1),
      jI: x0 => x0.fontFallbackBaseUrl,
      jJ: (x0,x1,x2,x3) => x0.open(x1,x2,x3),
      jK: (x0,x1,x2,x3,x4) => ({type: x0,data: x1,premultiplyAlpha: x2,colorSpaceConversion: x3,preferAnimation: x4}),
      jL: (x0,x1) => x0.transferFromImageBitmap(x1),
      jM: x0 => x0.port,
      jN: x0 => x0.firstChild,
      jO: x0 => x0.body,
      k: o => o,
      kB: o => o instanceof Uint8ClampedArray,
      kC: (x0,x1) => x0.createElement(x1),
      kD: x0 => new ResizeObserver(x0),
      kE: x0 => x0.unicode,
      kF: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      kG: x0 => x0.state,
      kH: (x0,x1) => x0.createEvent(x1),
      kI: x0 => new WeakRef(x0),
      kJ: x0 => x0.send(),
      kK: x0 => new window.ImageDecoder(x0),
      kL: x0 => x0.rasterEndMilliseconds,
      kM: (x0,x1) => x0.addModule(x1),
      kN: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      kO: (x0,x1) => new OffscreenCanvas(x0,x1),
      l: o => {
        if (o === undefined || o === null) return 0;
        if (typeof o === 'number') return 1;
        return 2;
      },
      lB: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof Uint8Array) return 1;
        return 2;
      },
      lC: x0 => x0.scale,
      lD: (x0,x1) => x0.getPropertyValue(x1),
      lE: x0 => x0.ignoreCase,
      lF: x0 => ({runApp: x0}),
      lG: x0 => x0.hash,
      lH: (x0,x1,x2,x3) => x0.initEvent(x1,x2,x3),
      lI: x0 => x0.deref(),
      lJ: x0 => x0.type,
      lK: x0 => x0.name,
      lL: x0 => x0.rasterStartMilliseconds,
      lM: x0 => ({parameterData: x0}),
      lN: (x0,x1) => x0.item(x1),
      lO: x0 => x0.assetBase,
      m: () => globalThis.Math,
      mB: Function.prototype.call.bind(DataView.prototype.setInt32),
      mC: x0 => x0.visualViewport,
      mD: x0 => globalThis.parseFloat(x0),
      mE: x0 => x0.multiline,
      mF: () => Date.now(),
      mG: x0 => x0.state,
      mH: x0 => x0.readText(),
      mI: () => globalThis.WeakRef,
      mJ: x0 => x0.response,
      mK: x0 => x0.repetitionCount,
      mL: x0 => x0.imageBitmaps,
      mM: (x0,x1,x2) => new AudioWorkletNode(x0,x1,x2),
      mN: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      mO: x0 => x0.loader,
      n: (x0,x1,x2,x3) => x0.addEventListener(x1,x2,x3),
      nB: Function.prototype.call.bind(DataView.prototype.setUint32),
      nC: x0 => x0.devicePixelRatio,
      nD: (x0,x1) => x0.getComputedStyle(x1),
      nE: (o, p, r) => o.replaceAll(p, () => r),
      nF: () => typeof dartUseDateNowForTicks !== "undefined",
      nG: (x0,x1) => x0.go(x1),
      nH: x0 => x0.clipboard,
      nI: (o, offsetInBytes, lengthInBytes) => {
        var dst = new ArrayBuffer(lengthInBytes);
        new Uint8Array(dst).set(new Uint8Array(o, offsetInBytes, lengthInBytes));
        return new DataView(dst);
      },
      nJ: (x0,x1) => { x0.responseType = x1 },
      nK: x0 => x0.frameCount,
      nL: x0 => x0.canvasKitMaximumSurfaces,
      nM: x0 => x0.audioWorklet,
      nN: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      nO: () => globalThis._flutter,
      o: b => !!b,
      oB: Function.prototype.call.bind(DataView.prototype.setInt16),
      oC: x0 => x0.height,
      oD: x0 => x0.documentElement,
      oE: x0 => x0.deltaMode,
      oF: () => 1000 * performance.now(),
      oG: (x0,x1) => x0.querySelectorAll(x1),
      oH: (x0,x1) => x0.writeText(x1),
      oI: (a, s, e) => a.slice(s, e),
      oJ: x0 => x0.vendor,
      oK: x0 => x0.selectedTrack,
      oL: x0 => x0.nextSibling,
      oM: x0 => x0.channelCount,
      oN: x0 => x0.name,
      p: () => globalThis.document,
      pB: Function.prototype.call.bind(DataView.prototype.setUint16),
      pC: x0 => x0.width,
      pD: x0 => x0.computedStyleMap(),
      pE: x0 => x0.deltaY,
      pF: x0 => x0.pop(),
      pG: (x0,x1) => x0.requestAnimationFrame(x1),
      pH: x0 => x0.unlock(),
      pI: () => {
        // On browsers return `globalThis.location.href`
        if (globalThis.location != null) {
          return globalThis.location.href;
        }
        return null;
      },
      pJ: x0 => new Blob(x0),
      pK: x0 => x0.completed,
      pL: (x0,x1) => x0.debug(x1),
      pM: x0 => ({sampleRate: x0}),
      pN: x0 => x0.size,
      q: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      qB: Function.prototype.call.bind(DataView.prototype.setUint8),
      qC: x0 => x0.screen,
      qD: (x0,x1) => x0.get(x1),
      qE: x0 => x0.deltaX,
      qF: (x0,x1) => x0.getItem(x1),
      qG: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      qH: (x0,x1) => x0.lock(x1),
      qI: (x0,x1) => x0.error(x1),
      qJ: x0 => globalThis.fetch(x0),
      qK: x0 => x0.ready,
      qL: x0 => x0.hostElement,
      qM: x0 => new AudioContext(x0),
      qN: x0 => x0.parentNode,
      r: (x0,x1) => x0.focus(x1),
      rB: Function.prototype.call.bind(DataView.prototype.setInt8),
      rC: (string, times) => string.repeat(times),
      rD: (o, p) => p in o,
      rE: x0 => x0.wheelDeltaY,
      rF: x0 => x0.localStorage,
      rG: x0 => x0.now(),
      rH: x0 => x0.orientation,
      rI: () => globalThis.console,
      rJ: x0 => x0.arrayBuffer(),
      rK: x0 => x0.tracks,
      rL: x0 => x0.location,
      rM: () => new AudioContext(),
      rN: x0 => x0.length,
      s: () => ({}),
      sB: Function.prototype.call.bind(DataView.prototype.getInt8),
      sC: o => {
        if (o === null || o === undefined) return 0;
        if (typeof(o) === 'string') return 1;
        return 2;
      },
      sD: (x0,x1) => { x0.textContent = x1 },
      sE: x0 => x0.wheelDeltaX,
      sF: () => globalThis.window,
      sG: x0 => x0.performance,
      sH: (x0,x1) => x0.querySelector(x1),
      sI: (x0,x1,x2) => x0.transaction(x1,x2),
      sJ: x0 => x0.userAgent,
      sK: () => globalThis.window.ImageDecoder,
      sL: (x0,x1) => x0.getModifierState(x1),
      sM: x0 => x0.sampleRate,
      sN: x0 => x0.files,
      t: (o, p, v) => o[p] = v,
      tB: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof Int8Array) return 1;
        return 2;
      },
      tC: x0 => x0.tabIndex,
      tD: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      tE: x0 => x0.bottom,
      tF: (x0,x1) => x0.key(x1),
      tG: (d, digits) => d.toFixed(digits),
      tH: (x0,x1) => { x0.title = x1 },
      tI: (x0,x1) => x0.objectStore(x1),
      tJ: () => globalThis.Notification.requestPermission(),
      tK: (x0,x1,x2) => x0.insertBefore(x1,x2),
      tL: x0 => x0.metaKey,
      tM: x0 => x0.getSettings(),
      tN: (x0,x1,x2) => x0.removeEventListener(x1,x2),
      u: () => [],
      uB: (o, start, length) => new Float64Array(o.buffer, o.byteOffset + start, length),
      uC: (x0,x1) => x0.contains(x1),
      uD: x0 => x0.matches,
      uE: x0 => x0.right,
      uF: x0 => x0.length,
      uG: x0 => x0.maxHeight,
      uH: (x0,x1) => x0.vibrate(x1),
      uI: (x0,x1) => x0.delete(x1),
      uJ: (x0,x1) => x0.createElement(x1),
      uK: x0 => x0.id,
      uL: x0 => x0.altKey,
      uM: x0 => x0.baseURI,
      uN: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      v: (a, i) => a.push(i),
      vB: (o, start, length) => new Float32Array(o.buffer, o.byteOffset + start, length),
      vC: x0 => x0.activeElement,
      vD: (x0,x1) => x0.matchMedia(x1),
      vE: x0 => x0.clientY,
      vF: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      vG: x0 => x0.maxWidth,
      vH: x0 => x0.arrayBuffer(),
      vI: (x0,x1) => globalThis.IDBKeyRange.bound(x0,x1),
      vJ: (x0,x1) => x0.append(x1),
      vK: x0 => x0.offsetHeight,
      vL: x0 => x0.ctrlKey,
      vM: x0 => x0.document,
      vN: x0 => x0.target,
      w: x0 => new Int8Array(x0),
      wB: (o, start, length) => new Uint32Array(o.buffer, o.byteOffset + start, length),
      wC: x0 => x0.parentNode,
      wD: x0 => x0.matches,
      wE: x0 => x0.clientX,
      wF: (x0,x1,x2) => x0.addEventListener(x1,x2),
      wG: x0 => x0.minHeight,
      wH: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof ArrayBuffer) return 1;
        if (globalThis.SharedArrayBuffer !== undefined &&
            o instanceof SharedArrayBuffer) {
          return 2;
        }
        return 3;
      },
      wI: (x0,x1,x2) => x0.put(x1,x2),
      wJ: (x0,x1,x2) => x0.insertRule(x1,x2),
      wK: x0 => x0.offsetWidth,
      wL: x0 => x0.isComposing,
      wM: x0 => x0.abort(),
      wN: (x0,x1) => { x0.display = x1 },
      x: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const getValue = dartInstance.exports.$wasmI8ArrayGet;
        for (let i = 0; i < length; i++) {
          jsArray[jsArrayOffset + i] = getValue(wasmArray, wasmArrayOffset + i);
        }
      },
      xB: (o, start, length) => new Int32Array(o.buffer, o.byteOffset + start, length),
      xC: x0 => x0.tagName,
      xD: o => typeof o === 'function' && o[jsWrappedDartFunctionSymbol] === true,
      xE: x0 => x0.changedTouches,
      xF: x0 => x0.startMessages(),
      xG: x0 => x0.minWidth,
      xH: x0 => x0.status,
      xI: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      xJ: (x0,x1) => x0.add(x1),
      xK: x0 => x0.stopPropagation(),
      xL: x0 => x0.code,
      xM: () => new AbortController(),
      xN: x0 => x0.style,
      y: x0 => new Uint8Array(x0),
      yB: (o, start, length) => new Uint16Array(o.buffer, o.byteOffset + start, length),
      yC: x0 => x0.target,
      yD: f => f.dartFunction,
      yE: x0 => x0.key,
      yF: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      yG: (x0,x1) => x0.removeProperty(x1),
      yH: (x0,x1) => x0.fetch(x1),
      yI: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      yJ: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      yK: x0 => x0.disabled,
      yL: x0 => x0.repeat,
      yM: (x0,x1,x2,x3,x4,x5) => ({method: x0,headers: x1,body: x2,credentials: x3,redirect: x4,signal: x5}),
      yN: (x0,x1) => { x0.accept = x1 },
      z: x0 => new Uint8ClampedArray(x0),
      zB: (o, start, length) => new Int16Array(o.buffer, o.byteOffset + start, length),
      zC: x0 => x0.clientY,
      zD: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      zE: x0 => x0.identifier,
      zF: x0 => new URLSearchParams(x0),
      zG: (x0,x1) => x0.add(x1),
      zH: x0 => x0.content,
      zI: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      zJ: (x0,x1,x2) => x0.addEventListener(x1,x2),
      zK: (x0,x1) => { x0.min = x1 },
      zL: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      zM: (x0,x1) => globalThis.fetch(x0,x1),
      zN: (x0,x1) => { x0.multiple = x1 },

    };

    const baseImports = {
      _: dart2wasm,
      Math: Math,
      Date: Date,
      Object: Object,
      Array: Array,
      Reflect: Reflect,
      WebAssembly: {
        JSTag: WebAssembly.JSTag,
      },
      "": new Proxy({}, { get(_, prop) { return prop; } }),

    };

    

    dartInstance = await WebAssembly.instantiate(this.module, {
      ...baseImports,
      ...additionalImports,
      
    });

    return new InstantiatedApp(this, dartInstance);
  }
}

class InstantiatedApp {
  constructor(compiledApp, instantiatedModule) {
    this.compiledApp = compiledApp;
    this.instantiatedModule = instantiatedModule;
  }

  // Call the main function with the given arguments.
  invokeMain(...args) {
    this.instantiatedModule.exports.$invokeMain(args);
  }
}
