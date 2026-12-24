// tools/test/test-editor-mutation-toml.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor TOML Prelude Behaviour Tests
 * DESCRIPTION:
 * The prelude exists so the vendored smol-toml build can publish its codec on a
 * page: the two scripts run in order and the codec reads and writes TOML.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { runScript, scriptPath } = require('./lib/layout-editor-package.cjs');

// ================================
// ======= 1/ Page order ==========
// ================================

runScript(scriptPath(['src', 'common', 'layout_editor', 'toml_prelude.js']));
const exportsObject = vm.runInThisContext('exports');
assert.deepEqual(Object.keys(exportsObject), [], 'the prelude starts empty');
runScript(scriptPath('ui:vendor/smol-toml.js'));
const codec = vm.runInThisContext('exports');
assert.equal(codec, exportsObject, 'the vendored file wrote into the object of the prelude');
const plain = (value) => JSON.parse(JSON.stringify(value));
assert.deepEqual(plain(codec.parse('a = 1\n[t]\nb = "é"\n')), { a: 1, t: { b: 'é' } });
assert.deepEqual(plain(codec.parse(codec.stringify({ list: [1, 2] }))), { list: [1, 2] });

console.log('[OK] editor mutation: TOML prelude');
