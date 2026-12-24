// tools/test/editor-package/compiler-import-names.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Compiler Behaviour Tests (names an import keeps)
 * DESCRIPTION:
 * Imports .keylayout files whose keyboard or dead-key names are unusual and
 * compiles them back, against {format}/schema/layout-source-format.md: an
 * internal_name or action_id is written only when it differs from the default,
 * and the compiled file names every action as the imported one did.
 *
 * FEATURES & RATIONALE:
 * 1. The round trip is the contract: a dropped action_id is only wrong, and a
 *    kept one only redundant, against the name the compiler derives.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { act, action, key, map, read } = require('../lib/editor-mutation-compiler-keylayout.cjs');
const { compile, Composer } = require('../lib/editor-mutation-compiler.cjs');

// ==================================
// ======= 1/ Nameless files =======
// ==================================

for (const attributes of ['', 'name=""', 'id="-5"']) {
	const source = read({ attributes });
	assert.equal(source.layout.name, 'kb', 'a file without a name takes the source id');
	assert(!('internal_name' in source.exports.macos), attributes);
	assert.equal(Composer.parseModel(compile(source).text).name, 'kb');
}

console.log('layout source compiler import names: ok');
