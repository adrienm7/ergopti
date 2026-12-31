// tools/test/ui-pages/scripts/value-check-pages.test.cjs

/**
 * ==============================================================================
 * MODULE: Value Check of the Pages
 * DESCRIPTION:
 * Replays the shared vectors through the script the pages load, with the
 * settings it carries, and pins what it does at the edges of a declaration.
 *
 * ROOT CAUSE ENCODED:
 * The script is generated from the canonical check. A page that ran a different
 * one would accept a value its driver then refuses.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { shared } = require('../../../lib/paths.cjs');
const { loadWindowScript } = require('../support/mutation-ui-script.cjs');
const { createSuite } = require('../support/mutation-suite.cjs');

const { test, run } = createSuite('value-check-pages');
const check = loadWindowScript('_generated/value_check.js').ErgoptiValueCheck;
const vectors = JSON.parse(
	fs.readFileSync(shared('settings', 'data', 'value_schema', 'value_check_vectors.json'), 'utf8')
);
/** The numbers JSON cannot spell, for the declarations that take a number. */
const NUMBERS = { nan: NaN, inf: Infinity, '-inf': -Infinity };
const NUMERIC = ['integer', 'decimal'];
/** An answer of the page's realm as one of this realm. */
const plain = (value) => JSON.parse(JSON.stringify(value));

test('a stored value is admitted or refused as every driver does', () => {
	assert.ok(vectors.stored.length > 0);
	for (const { id, declaration, value, ok, reason } of vectors.stored) {
		const entry = vectors.declarations[declaration];
		const given = NUMERIC.includes(entry.type) ? (NUMBERS[value] ?? value) : value;
		const result = check.checkValue(entry, given);
		assert.deepEqual([result.ok, result.reason], [ok, reason], id);
	}
});

test('a typed value is read as every driver reads it', () => {
	assert.ok(vectors.entry.length > 0);
	for (const row of vectors.entry) {
		const fallback = row.override ? check.INHERIT : row.default;
		const result = check.parseEntry(vectors.declarations[row.declaration], row.text, fallback);
		assert.deepEqual(
			[result.ok, result.reason, result.value, result.reset, result.inherit],
			[row.ok, row.reason, row.value, row.reset, row.inherit],
			row.id
		);
		if (row.min !== undefined)
			assert.deepEqual([result.min, result.max], [row.min, row.max], row.id);
	}
});

test('a refusal is told in the words and the unit of the drivers', () => {
	assert.ok(vectors.messages.length > 0);
	for (const { id, declaration, text, parts } of vectors.messages) {
		const entry = vectors.declarations[declaration];
		assert.deepEqual(plain(check.messageParts(entry, check.parseEntry(entry, text))), parts, id);
	}
	const { trigger, short_url: address, level } = vectors.declarations;
	for (const [entry, text, key, args] of [
		[trigger, 'ab', 'too_long', [1]],
		[trigger, '', 'empty', []],
		[address, 'x', 'not_url', []],
		[level, 'x', 'not_allowed', []]
	])
		assert.deepEqual(plain(check.messageParts(entry, check.parseEntry(entry, text))), [
			{ key: `dialog.value_check.${key}`, args }
		]);
});

test('a message is translated, and its numbers written without rounding noise', () => {
	const words = { range: 'From {1} to {2} {3}, {4}', unit: 'ms' };
	const parts = [{ key: 'range', args: [2, 0.1 + 0.2, { key: 'unit' }] }];
	const translate = (key) => words[key];
	assert.equal(check.renderMessage(parts, translate), 'From 2 to 0.3 ms, {4}');
	const [part] = parts;
	assert.equal(
		check.renderMessage(
			[
				{ ...part, args: ['a', null, 'b'] },
				{ key: 'unit', args: [] }
			],
			translate
		),
		'From a to null b, {4} ms'
	);
	assert.throws(() => check.renderMessage([{ key: 'none', args: [] }], translate), {
		message: 'value check: no text for none'
	});
});

test('the literal declaration wins over a pattern, and an unknown setting is refused', () => {
	const any = { type: 'boolean' };
	const own = { type: 'path' };
	const settings = { 'a.*': any, '*.b': { type: 'url' }, 'a.b': own, 'a.b.c': any };
	assert.equal(check.entryFor({ settings }, 'a.b'), own);
	assert.equal(check.entryFor({ settings }, 'a.z'), any);
	delete settings['a.b'];
	assert.equal(check.entryFor({ settings }, 'a.b'), any, 'the first pattern answers');
	for (const key of ['z', 'z.z', 'a.b.d'])
		assert.throws(() => check.entryFor({ settings }, key), {
			message: `value schema declares no setting ${key}`
		});
	for (const schema of [undefined, {}, { settings: 'a' }])
		assert.throws(() => check.entryFor(schema, 'a'), { message: 'value schema has no settings' });
});

test('a declaration without a known type is a mistake, a switch is true or false', () => {
	for (const entry of [undefined, {}, { type: 'color' }])
		assert.throws(() => check.checkValue(entry, 1), {
			message: 'value check needs a declared type'
		});
	const refused = { ok: false, reason: 'wrong_type' };
	for (const [text, answer] of [
		[' true ', { ok: true, value: true }],
		['false', { ok: true, value: false }],
		['oui', refused],
		[1, refused]
	])
		assert.deepEqual(plain(check.parseEntry({ type: 'boolean' }, text)), answer, String(text));
});

test('each name of a setting has its declaration, which guards what the pages keep', () => {
	for (const [name, key] of Object.entries(check.KEY))
		assert.equal(check.entryFor(check.SCHEMA, key), check.SCHEMA.settings[key], name);
	const key = check.KEY.TAP_HOLDS_STICKY_TIMEOUT_MS;
	const { min, max } = check.SCHEMA.settings[key];
	assert.equal(check.requireValue(check.SCHEMA, key, max), max);
	assert.throws(() => check.requireValue(check.SCHEMA, key, min - 1), {
		name: 'RangeError',
		message: `${key} refused (below_minimum): ${min - 1}`
	});
});

run();
