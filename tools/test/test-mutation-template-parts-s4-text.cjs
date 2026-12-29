// tools/test/test-mutation-template-parts-s4-text.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Template Text Functions, Short Texts and Decoder Failures
 * DESCRIPTION:
 * French typography curls an apostrophe that sits right before the last letter,
 * and Base64 decoding reports bad UTF-8 as bad input while any other failure of
 * the platform decoder reaches the caller.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const fs = require('node:fs');
const { shared } = require('../lib/paths.cjs');
const { loadScript } = require('./lib/mutation-template-parts-load.cjs');

const TEXT = loadScript('hotstring_template_text.js', 'HOTSTRING_TEMPLATE_TEXT');
const registry = JSON.parse(
	fs.readFileSync(shared('hotstrings/data/template_variables.json'), 'utf8')
);
const { filters } = TEXT.create(registry);

assert.strictEqual(filters.french_typography({}, "l'a"), 'l’a');

// The bytes FF are no UTF-8 text.
assert.deepStrictEqual(filters.base64_decode({}, '/w=='), { reason: 'bad_base64' });

const Decoder = globalThis.TextDecoder;
const failure = new RangeError('no memory for the text');
globalThis.TextDecoder = class {
	decode() {
		throw failure;
	}
};
try {
	assert.throws(
		() => filters.base64_decode({}, 'YQ=='),
		(thrown) => thrown === failure
	);
} finally {
	globalThis.TextDecoder = Decoder;
}

console.log('hotstring template text: short texts and decoder failures OK');
