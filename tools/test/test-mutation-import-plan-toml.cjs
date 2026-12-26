// tools/test/test-mutation-import-plan-toml.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import TOML Writing Check
 * DESCRIPTION:
 * An imported hotstring is written as a TOML line: whatever its trigger and
 * text hold (quotes, backslashes, line breaks, tabs, control characters,
 * accents), reading the line back gives the same hotstring.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { shared } = require('../lib/paths.cjs');
const { loadCjsModule } = require('../lib/host/load-cjs-module.cjs');
const { Import, same } = require('./support/mutation-import-plan.cjs');

const TOML = loadCjsModule(shared('ui', 'vendor', 'smol-toml.js'));

/** The entry written and read back. */
function readBack(entry) {
	const table = TOML.parse(Import.renderEntry(entry));
	same(Object.keys(table), [entry.trigger]);
	return table[entry.trigger];
}

const PLAIN = {
	is_word: false,
	auto_expand: false,
	is_case_sensitive: false,
	final_result: false
};

// ====================================
// ======= 1/ Escapes =================
// ====================================

{
	// Every control character, the quote and the backslash survive a round trip.
	const controls = Array.from({ length: 32 }, (_, code) => String.fromCharCode(code))
		.filter((character) => !'\t\n\r'.includes(character))
		.join('');
	const value = `q"b\\c${controls}\u007fé€😀`;
	assert.equal(TOML.parse(`k = "${Import.tomlEscape(value)}"`).k, value);
	const raw = 'a\tb\nc\rd';
	assert.equal(TOML.parse(`k = "${Import.tomlEscape(raw)}"`).k, raw);
}
{
	// The short escapes the drivers' writer uses, and \uXXXX for the others.
	for (const [character, written] of [
		['\\', '\\\\'],
		['"', '\\"'],
		['\b', '\\b'],
		['\t', '\\t'],
		['\n', '\\n'],
		['\f', '\\f'],
		['\r', '\\r'],
		['\u0001', '\\u0001'],
		['\u001f', '\\u001F'],
		['\u007f', '\\u007F'],
		[' ', ' ']
	])
		assert.equal(Import.tomlEscape(character), written, JSON.stringify(character));
	assert.equal(Import.tomlEscape(12), '12');
}
{
	// In an output, line breaks and tabs become the key tokens of its form.
	const text = 'a\r\nb\rc\nd\te';
	assert.equal(Import.tomlEscape(text, true), 'a{Enter}b{Enter}c{Enter}d{Tab}e');
	assert.equal(Import.tomlEscape(text, true, true), 'a{enter}b{enter}c{enter}d{tab}e');
	assert.equal(Import.tomlEscape(text), 'a\\r\\nb\\rc\\nd\\te');
}

// ====================================
// ======= 2/ Entries =================
// ====================================

{
	const entry = { ...PLAIN, trigger: 'é"\\', output: 'line\none\ttwo "q"' };
	same(readBack(entry), { ...PLAIN, output: 'line{Enter}one{Tab}two "q"' });
}
{
	// Each flag is written as it is, and only the settings the entry has.
	for (const flag of Object.keys(PLAIN)) {
		const read = readBack({ ...PLAIN, [flag]: true, trigger: 't', output: 'o' });
		same(read, { ...PLAIN, [flag]: true, output: 'o' }, flag);
	}
	const full = readBack({
		...PLAIN,
		trigger: 't',
		output: 'a\nb',
		is_case_sensitive_strict: true,
		template: true,
		enabled: false,
		alternatives: ['c\nd', 'e"'],
		pick: 'random',
		priority: -3
	});
	same(full, {
		...PLAIN,
		output: 'a{enter}b',
		is_case_sensitive_strict: true,
		template: true,
		enabled: false,
		alternatives: ['c{enter}d', 'e"'],
		pick: 'random',
		priority: -3
	});
	const absent = readBack({
		...PLAIN,
		trigger: 't',
		output: 'a\nb',
		is_case_sensitive_strict: false,
		template: false,
		enabled: true,
		pick: '',
		priority: 1.5
	});
	same(absent, { ...PLAIN, output: 'a{Enter}b' });
}

console.log('hotstring import TOML writing: OK');
