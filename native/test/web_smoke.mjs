// T04: Node smoke test for the wasm ES module build of the mecari C ABI
// (build/out/web/mecari_for_dart.{js,wasm}).
//
// Usage: node native/test/web_smoke.mjs <models_dir>
//        (models dir also read from the MECARI_MODELS_DIR env variable)
//
// This file is the reference implementation for the Dart (js_interop) side
// (T11): it documents the pointer/string marshalling for every C ABI shape.
//  - JS string -> const char* : allocUtf8()  = _malloc + stringToUTF8
//    (NUL-terminated; release with _free)
//  - C string  -> JS string   : UTF8ToString(ptr), then mecari_string_free(ptr)
//    for strings owned by the C ABI (never for the static revision string)
//  - Uint8Array -> raw bytes  : allocBytes() = _malloc + HEAPU8.set
//  - out-params (char** / MecariAnalysis** / json_out): 4-byte slots in linear
//    memory (wasm32 pointers), read/written as little-endian uint32
//  - Memory may grow at any call (-sALLOW_MEMORY_GROWTH): HEAPU8 is rebind by
//    the runtime on growth (Module.HEAPU8 points at the live view), so always
//    re-fetch Module.HEAPU8 / re-create derived views after each C call.
//
// Covers checks 1-7 of the T03 smoke test (native/test/mecari_smoke.c); all
// models are loaded with the *bytes* API. On success the last line printed
// is "MECARI WEB SMOKE OK".

import { readFile } from 'node:fs/promises';
import { join } from 'node:path';

import createMecariModule from '../../build/out/web/mecari_for_dart.js';

let failures = 0;
const check = (cond, msg) => {
  if (cond) {
    console.log(`ok: ${msg}`);
  } else {
    console.log(`FAIL: ${msg}`);
    failures++;
  }
};

const main = async () => {
  const modelsDir = process.argv[2] ?? process.env.MECARI_MODELS_DIR;
  if (!modelsDir) {
    console.error(
        'usage: node native/test/web_smoke.mjs <models_dir> (or env MECARI_MODELS_DIR)');
    process.exit(2);
  }

  const mod = await createMecariModule();

  // --- marshalling helpers (the reference for T11) --------------------------

  // wasm32: pointers are 4 bytes; out-param slots hold a little-endian uint32.
  const heap = () => mod.HEAPU8; // re-fetched on every use (growth-safe)
  const readPtr = (slot) => new DataView(heap().buffer).getUint32(slot, true);
  const writePtr = (slot, value) =>
      new DataView(heap().buffer).setUint32(slot, value, true);

  // JS string -> NUL-terminated UTF-8 in linear memory (caller frees with
  // _free). _malloc may grow memory, so HEAPU8 is re-fetched after it.
  const allocUtf8 = (s) => {
    const size = mod.lengthBytesUTF8(s) + 1;
    const ptr = mod._malloc(size);
    mod.stringToUTF8(s, ptr, size);
    return ptr;
  };

  // Uint8Array -> raw bytes in linear memory (caller frees with _free).
  const allocBytes = (bytes) => {
    const ptr = mod._malloc(bytes.length);
    heap().set(bytes, ptr);
    return ptr;
  };

  // 4-byte out-param slot pre-set to NULL (for char** / MecariAnalysis**).
  const allocSlot = () => {
    const ptr = mod._malloc(4);
    writePtr(ptr, 0);
    return ptr;
  };

  // Reads *error_out after a failed call, frees the message, re-zeros the
  // slot. Returns null when the slot is still NULL.
  const errSlot = allocSlot();
  const takeErr = () => {
    const p = readPtr(errSlot);
    if (p === 0) return null;
    const s = mod.UTF8ToString(p);
    mod._mecari_string_free(p);
    writePtr(errSlot, 0);
    return s;
  };

  // Reads and frees a malloc'd C string owned by the C ABI.
  const takeString = (ptr) => {
    const s = mod.UTF8ToString(ptr);
    mod._mecari_string_free(ptr);
    return s;
  };

  // --- checks (mirrors native/test/mecari_smoke.c 1-7) ---------------------

  /* 1. API version + upstream revision + idempotent initialization. */
  mod._mecari_init();
  mod._mecari_init();
  check(true, 'mecari_init can be called repeatedly');
  check(mod._mecari_api_version() === 1, 'mecari_api_version() == 1');
  const rev = mod.UTF8ToString(mod._mecari_upstream_revision()); // static, do not free
  check(rev.startsWith('994d38ee'), 'mecari_upstream_revision() starts with 994d38ee');

  const engine = mod._mecari_engine_new();
  const analysisSlot = allocSlot();

  /* 2. Analyze without a loaded model fails. */
  {
    const idPtr = allocUtf8('mecari_readings');
    const textPtr = allocUtf8('東京'); // 6 UTF-8 bytes
    const code = mod._mecari_engine_analyze(
        engine, idPtr, textPtr, 6, analysisSlot, errSlot);
    check(code !== 0, 'analyze without a model returns non-zero');
    check(readPtr(analysisSlot) === 0, 'analysis_out is NULL on failure');
    check((takeErr() ?? '').includes('Model is not loaded'),
          "error message contains 'Model is not loaded'");
    mod._free(textPtr);
    mod._free(idPtr);
  }

  /* 3. Load readings and prons (all via the bytes API). */
  const loadBytes = async (name, id, fn) => {
    const bytes = await readFile(join(modelsDir, name));
    const t0 = performance.now();
    const dataPtr = allocBytes(bytes);
    const idPtr = allocUtf8(id);
    const code = fn(dataPtr, bytes.length, idPtr);
    const ms = performance.now() - t0;
    if (code !== 0) console.log(`${fn.name} failed: ${takeErr()}`);
    mod._free(idPtr);
    mod._free(dataPtr);
    return {code, ms};
  };

  let r = await loadBytes('mecari_readings.bin.xz', 'mecari_readings', (data, size, id) =>
      mod._mecari_engine_load_model(engine, id, data, size, errSlot));
  check(r.code === 0, 'load_model(mecari_readings bytes) succeeds');
  console.log(`timing: load mecari_readings.bin.xz (bytes API): ${r.ms.toFixed(1)} ms`);

  r = await loadBytes('mecari_prons.bin.xz', 'mecari_prons', (data, size, id) =>
      mod._mecari_engine_load_model(engine, id, data, size, errSlot));
  check(r.code === 0, 'load_model(mecari_prons bytes) succeeds');
  console.log(`timing: load mecari_prons.bin.xz (bytes API): ${r.ms.toFixed(1)} ms`);

  {
    const readingsId = allocUtf8('mecari_readings');
    const bogusId = allocUtf8('no_such_model');
    check(mod._mecari_engine_has_model(engine, readingsId) === 1,
          'has_model(mecari_readings) is true');
    check(mod._mecari_engine_has_model(engine, bogusId) === 0,
          'has_model(unknown id) is false');
    mod._free(bogusId);
    mod._free(readingsId);
  }

  /* 4. Analyze 東京へ行く with the readings model. */
  const input = '東京へ行く';
  const inputBytes = mod.lengthBytesUTF8(input);
  const analyze = (id) => {
    const idPtr = allocUtf8(id);
    const textPtr = allocUtf8(input);
    const t0 = performance.now();
    const code = mod._mecari_engine_analyze(
        engine, idPtr, textPtr, inputBytes, analysisSlot, errSlot);
    const ms = performance.now() - t0;
    mod._free(textPtr);
    mod._free(idPtr);
    if (code !== 0) console.log(`analyze(${id}) failed: ${takeErr()}`);
    return {code, ms, analysis: readPtr(analysisSlot)};
  };

  // leadingWhitespace + surface of every token plus trailingWhitespace
  // reconstructs the original input (same check as the C smoke test).
  const reconstructsInput = (json) => {
    const a = JSON.parse(json);
    let joined = '';
    for (const t of a.tokens) {
      joined += (t.leadingWhitespace ?? '') + t.surface;
    }
    joined += a.trailingWhitespace ?? '';
    return joined === input;
  };

  r = analyze('mecari_readings');
  check(r.code === 0 && r.analysis !== 0, 'analyze 東京へ行く (readings) succeeds');
  console.log(`timing: analyze 東京へ行く (readings, short sentence): ${r.ms.toFixed(2)} ms`);
  let analysis = r.analysis;
  let json = analysis !== 0 ?
      takeString(mod._mecari_analysis_to_json(analysis)) : null;
  check(json !== null, 'analysis_to_json returns JSON');
  if (json !== null) {
    console.log(`readings JSON: ${json}`);
    check(json.includes('"とうきょう"'), 'contains とうきょう');
    check(json.includes('"pronunciation":"へ"'), 'readings: へ token pron is へ');
    check(reconstructsInput(json), 'readings: token surfaces reconstruct the input');
  }

  /* 4b. align_all requires the aligner, then matches align_token(NULL). */
  const alignJsonSlot = allocSlot();
  if (analysis !== 0) {
    const code = mod._mecari_analysis_align_all(
        engine, analysis, /* strict */ 0, /* fine-grained */ 1 << 4,
        alignJsonSlot, errSlot);
    check(code !== 0, 'align_all without aligner returns non-zero');
    check(readPtr(alignJsonSlot) === 0,
          'align_all without aligner leaves json_out NULL');
    check((takeErr() ?? '').includes('PronAlignerData is not loaded'),
          'align_all without aligner returns the aligner error');
  }

  r = await loadBytes('mecari_pron_aligner.bin', '', (data, size) =>
      mod._mecari_engine_load_pron_aligner(engine, data, size, errSlot));
  check(r.code === 0, 'load_pron_aligner(mecari_pron_aligner.bin bytes) succeeds');
  console.log(`timing: load mecari_pron_aligner.bin (bytes API): ${r.ms.toFixed(1)} ms`);
  check(mod._mecari_engine_has_pron_aligner(engine) === 1, 'has_pron_aligner is true');

  if (json !== null && analysis !== 0) {
    const code = mod._mecari_analysis_align_all(
        engine, analysis, /* strict */ 0, /* fine-grained */ 1 << 4,
        alignJsonSlot, errSlot);
    const allJson = readPtr(alignJsonSlot) !== 0 ?
        takeString(readPtr(alignJsonSlot)) : null;
    check(code === 0 && allJson !== null, 'align_all(東京へ行く) succeeds');
    if (code !== 0) takeErr();
    if (allJson !== null) {
      const tokens = JSON.parse(json).tokens;
      const allItems = JSON.parse(allJson);
      check(allItems.length === tokens.length,
            'align_all array length equals the token count');
      let allMatch = true;
      for (let i = 0; i < tokens.length; i++) {
        const itemCode = mod._mecari_analysis_align_token(
            engine, analysis, i, 0, /* strict */ 0,
            /* fine-grained */ 1 << 4, alignJsonSlot, errSlot);
        const itemJson = readPtr(alignJsonSlot) !== 0 ?
            takeString(readPtr(alignJsonSlot)) : null;
        if (itemCode !== 0 || itemJson === null ||
            (allItems[i] !== null && JSON.stringify(allItems[i]) !== itemJson)) {
          allMatch = false;
        }
        if (itemCode !== 0) takeErr();
      }
      check(allMatch, 'every non-null align_all item byte-matches align_token(NULL)');
    }
  }
  mod._free(alignJsonSlot);

  /* 5. Same input with the prons model. */
  r = analyze('mecari_prons');
  check(r.code === 0 && r.analysis !== 0, 'analyze 東京へ行く (prons) succeeds');
  console.log(`timing: analyze 東京へ行く (prons, short sentence): ${r.ms.toFixed(2)} ms`);
  const pronsJson = r.analysis !== 0 ?
      takeString(mod._mecari_analysis_to_json(r.analysis)) : null;
  if (pronsJson !== null) {
    check(pronsJson.includes('"とーきょー"'), 'contains とーきょー');
    check(pronsJson.includes('"pronunciation":"え"'), 'prons: へ token pron is え');
    check(reconstructsInput(pronsJson), 'prons: token surfaces reconstruct the input');
  }
  mod._mecari_analysis_free(r.analysis);

  /* 6. align_token on the 東京 token (STRICT + FINE_GRAINED). */
  if (json !== null && analysis !== 0) {
    const tokens = JSON.parse(json).tokens;
    const tokyoIndex = tokens.findIndex((t) => t.surface === '東京');
    check(tokyoIndex >= 0, '東京 is a single token');
    if (tokyoIndex >= 0) {
      const jsonSlot = allocSlot();
      const pronPtr = allocUtf8('とうきょう');
      const code = mod._mecari_analysis_align_token(
          engine, analysis, tokyoIndex, pronPtr,
          /* mode: MECARI_PRON_COMPARE_STRICT */ 0,
          /* flags: MECARI_ALIGN_FINE_GRAINED */ 1 << 4,
          jsonSlot, errSlot);
      if (code !== 0) console.log(`align_token failed: ${takeErr()}`);
      const alignJson = readPtr(jsonSlot) !== 0 ? takeString(readPtr(jsonSlot)) : null;
      check(code === 0 && alignJson !== null, 'align_token(東京) succeeds');
      check(alignJson !== null && alignJson.length > 2,
            'align_token(東京) returns a non-empty JSON array');
      if (alignJson !== null) console.log(`align JSON: ${alignJson}`);
      mod._free(pronPtr);
      mod._free(jsonSlot);
    }
  }
  mod._mecari_analysis_free(analysis);
  analysis = 0;

  /* 6b. Single-model unload (T30). */
  {
    const idPtr = allocUtf8('mecari_readings');
    check(mod._mecari_engine_unload_model(engine, idPtr) === 1,
          'unload_model(mecari_readings) returns true');
    check(mod._mecari_engine_has_model(engine, idPtr) === 0,
          'has_model(mecari_readings) is false after unload');
    check(mod._mecari_engine_unload_model(engine, idPtr) === 0,
          'unload_model(mecari_readings) again returns false');
    mod._free(idPtr);
  }
  {
    const bogusPtr = allocUtf8('no_such_model');
    check(mod._mecari_engine_unload_model(engine, bogusPtr) === 0,
          'unload_model(unknown id) returns false');
    mod._free(bogusPtr);
  }
  {
    const idPtr = allocUtf8('mecari_readings');
    const textPtr = allocUtf8(input);
    const code = mod._mecari_engine_analyze(
        engine, idPtr, textPtr, inputBytes, analysisSlot, errSlot);
    check(code !== 0, 'analyze after unload returns non-zero');
    check(readPtr(analysisSlot) === 0, 'analysis_out is NULL after unload failure');
    check((takeErr() ?? '').includes('Model is not loaded'),
          "analyze after unload error contains 'Model is not loaded'");
    mod._free(textPtr);
    mod._free(idPtr);
  }
  r = await loadBytes('mecari_readings.bin.xz', 'mecari_readings', (data, size, id) =>
      mod._mecari_engine_load_model(engine, id, data, size, errSlot));
  check(r.code === 0, 'reload_model(mecari_readings bytes) succeeds');
  {
    const idPtr = allocUtf8('mecari_readings');
    check(mod._mecari_engine_has_model(engine, idPtr) === 1,
          'has_model(mecari_readings) is true after reload');
    mod._free(idPtr);
  }
  r = analyze('mecari_readings');
  check(r.code === 0 && r.analysis !== 0,
        'analyze 東京へ行く after reload succeeds');
  if (r.analysis !== 0) {
    const reloadJson = takeString(mod._mecari_analysis_to_json(r.analysis));
    if (reloadJson !== null) {
      check(reloadJson.includes('"とうきょう"'),
            'after reload: contains とうきょう');
      check(reloadJson.includes('"pronunciation":"へ"'),
            'after reload: へ token pron is へ');
      check(reconstructsInput(reloadJson),
            'after reload: token surfaces reconstruct the input');
    }
    mod._mecari_analysis_free(r.analysis);
  }

  /* 7. Static utilities. */
  {
    const p = allocUtf8('しぇいく');
    check(takeString(mod._mecari_to_katakana(p)) === 'シェイク',
          'to_katakana(しぇいく) == シェイク');
    mod._free(p);
  }
  {
    const p = allocUtf8('きょうと');
    check(takeString(mod._mecari_split_moras_json(p)) === '["きょ","う","と"]',
          'split_moras_json(きょうと) == ["きょ","う","と"]');
    check(mod._mecari_count_moras(p) === 3, 'count_moras(きょうと) == 3');
    mod._free(p);
  }
  {
    const p = allocUtf8('sil-s');
    check(mod._mecari_is_special_pronunciation(p) === 1,
          'is_special_pronunciation(sil-s) is true');
    mod._free(p);
  }

  /* Release everything. */
  mod._mecari_engine_free(engine);
  mod._free(analysisSlot);
  mod._free(errSlot);

  if (failures > 0) {
    console.log(`${failures} check(s) FAILED`);
    process.exitCode = 1;
    return;
  }
  console.log('MECARI WEB SMOKE OK');
};

main().catch((e) => {
  console.error(e);
  process.exitCode = 1;
});
