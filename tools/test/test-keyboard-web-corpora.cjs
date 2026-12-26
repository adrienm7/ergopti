// tools/test/test-keyboard-web-corpora.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Web Corpus Replay
 * DESCRIPTION:
 * Replays the drivers' shared corpora through @ergopti/keyboard-web, so the
 * browser answers what the Lua and AutoHotkey suites assert:
 *   caps_word/auto_off_vectors.json      every section, in full;
 *   hotstrings/repeat_key_vectors.json   every vector;
 *   hotstrings/magic_key_vectors.json    every layout_default vector;
 *   keymap_layers/vectors.json           the recommended-file vectors, through
 *                                        the package's navigation layer.
 * It also holds the CapsWord delay check to the canonical value_check.js.
 *
 * WHY:
 * The browser port is a fourth implementation of rules the drivers share; a
 * corpus it does not replay would let the site show a behaviour no driver has.
 * Expectations are read from the corpus files, never copied here.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { test } = require('node:test');
const repoPaths = require('../lib/repo-paths.cjs');
const { shared } = require('../lib/paths.cjs');
const { RECOMMENDED_PATH } = require('../lib/layouts/keymap-layers.cjs');

// ============================
// ======= 1/ Fixtures ========
// ============================

const ENTRY = repoPaths.abs('packages', 'features', 'keyboard-web', 'src', 'web', 'index.js');
const VALUE_CHECK = shared('settings', 'data', 'value_schema', 'value_check.js');
const VALUE_SCHEMA = shared('settings', 'data', 'value_schema', 'value_schema.json');
const corpus = (...segments) =>
	JSON.parse(fs.readFileSync(shared('tests', 'corpus', ...segments), 'utf8'));

const capsWord = corpus('caps_word', 'auto_off_vectors.json');
const repeat = corpus('hotstrings', 'repeat_key_vectors.json');
const magic = corpus('hotstrings', 'magic_key_vectors.json');
const layers = corpus('keymap_layers', 'vectors.json');

const load = () => import(pathToFileURL(ENTRY).href);

/** Compiles a corpus row's settings with the corpus's own pointer kinds. */
function compileRow(api, idle, terminators, pointerSet, keyKinds = capsWord.key_kinds) {
	return api.compilePolicy(
		{
			idle_timeout_seconds: idle,
			terminators,
			pointer: capsWord.pointer_sets[pointerSet],
			key_kinds: keyKinds
		},
		capsWord.pointer_kinds
	);
}

// ==============================
// ======= 2/ CapsWord ==========
// ==============================

test('the corpus pointer kinds are the declared ones', async () => {
	const api = await load();
	assert.deepEqual([...api.POINTER_KINDS], capsWord.pointer_kinds);
});

test('compile: valid settings and each refusal by name', async () => {
	const api = await load();
	assert.ok(capsWord.compile.length > 0);
	for (const row of capsWord.compile) {
		const result = compileRow(api, row.idle, row.terminators, row.pointer);
		if (row.valid) {
			assert.equal(result.ok, true, row.name);
			assert.equal(api.idleDelayMs(result.policy), row.idle_ms > 0 ? row.idle_ms : null, row.name);
		} else assert.deepEqual(result, { ok: false, reason: row.reason }, row.name);
	}
	const none = api.compilePolicy(
		{ idle_timeout_seconds: 0, terminators: [], pointer: capsWord.pointer_sets.all_true },
		[]
	);
	assert.equal(none.ok, false, 'no declared pointer kind');
	assert.equal(api.compilePolicy(null).ok, false, 'no settings');
});

test('text: a typed payload ends CapsWord only through a checked delimiter', async () => {
	const api = await load();
	assert.ok(capsWord.text.length > 0);
	for (const row of capsWord.text) {
		const { policy } = compileRow(api, 0, row.terminators, 'all_true');
		assert.equal(api.endsOnText(policy, row.text), row.expected, JSON.stringify(row));
	}
});

test('keys: delimiter keys answer by key, unknown keys throw', async () => {
	const api = await load();
	for (const row of capsWord.keys) {
		const { policy } = compileRow(api, 0, row.terminators, 'all_true');
		assert.equal(api.endsOnKey(policy, row.key), row.expected, JSON.stringify(row));
	}
	const { policy } = compileRow(api, 0, ['space'], 'all_true');
	for (const key of capsWord.unknown_keys) assert.throws(() => api.endsOnKey(policy, key), key);
});

test('events: every key, chord, text and pointer event follows its checkbox', async () => {
	const api = await load();
	assert.deepEqual([...api.KEY_KINDS], Object.keys(capsWord.key_kinds));
	const ends = {
		text: (policy, row) => api.endsOnText(policy, row.text),
		key: (policy, row) => api.endsOnKeystroke(policy, row.key, row.mods),
		chord: (policy, row) => api.endsOnChord(policy, row.mods),
		pointer: (policy, row) => api.endsOnPointer(policy, row.kind)
	};
	let replayed = 0;
	for (const row of capsWord.events) {
		// A page has no tap-hold action of its own to judge.
		if (row.type === 'action') continue;
		const kinds = { ...capsWord.key_kinds };
		for (const kind of row.on || []) kinds[kind] = true;
		for (const kind of row.off || []) kinds[kind] = false;
		const terminators = row.terminators || api.CAPS_WORD_DEFAULTS.terminators;
		const { policy } = compileRow(api, 0, terminators, 'all_true', kinds);
		assert.equal(ends[row.type](policy, row), row.ends, row.name);
		replayed += 1;
	}
	assert.ok(replayed > 80, `${replayed} events replayed`);
	for (const [bad, reason] of [
		[null, 'invalid_key_kinds'],
		[{}, 'invalid_key_kinds'],
		[{ ...capsWord.key_kinds, surprise: true }, 'unknown_key_kind']
	])
		assert.deepEqual(compileRow(api, 0, [], 'all_true', bad), { ok: false, reason });
	const { policy } = compileRow(api, 0, [], 'all_true');
	assert.throws(() => api.endsOnKeystroke(policy, '', []));
	assert.throws(() => api.endsOnChord(policy, ['cmd']), /unknown modifier/);
});

test('pointer: declared kinds answer, undeclared ones throw', async () => {
	const api = await load();
	for (const row of capsWord.pointer) {
		const { policy } = compileRow(api, 0, [], row.pointer);
		assert.equal(api.endsOnPointer(policy, row.kind), row.expected, JSON.stringify(row));
	}
	const { policy } = compileRow(api, 0, [], 'all_true');
	for (const kind of capsWord.unknown_kinds) assert.throws(() => api.endsOnPointer(policy, kind));
});

test('idle: expires only after the whole delay, never at 0, in the policy and the session', async () => {
	const api = await load();
	for (const row of capsWord.idle) {
		const { policy } = compileRow(api, row.idle, [], 'all_true');
		assert.equal(api.idleExpired(policy, row.last, row.now), row.expected, JSON.stringify(row));
		const session = api.createCapsWord(policy);
		session.activate(row.last);
		assert.equal(session.tick(row.now).ended, row.expected, `session ${JSON.stringify(row)}`);
	}
});

test('menu: checkbox changes keep catalogue order, rows follow the catalogue', async () => {
	const api = await load();
	for (const row of capsWord.with_terminator)
		assert.deepEqual(api.withTerminator(row.list, row.key, row.checked), {
			ok: true,
			list: row.expected
		});
	for (const row of capsWord.with_terminator_refusals)
		assert.deepEqual(api.withTerminator(row.list, row.key, row.checked), {
			ok: false,
			reason: row.reason
		});
	const drawn = api.terminatorRows().map((row) => (row.separator ? '-' : row.key));
	assert.deepEqual(drawn, capsWord.terminator_rows);
	for (const row of api.terminatorRows())
		if (!row.separator) assert.equal(row.labelKey, `terminators.label_${row.key}`);
});

test('the delay check agrees with the canonical value_check.js', async () => {
	const api = await load();
	const valueCheck = await import(pathToFileURL(VALUE_CHECK).href);
	const schema = JSON.parse(fs.readFileSync(VALUE_SCHEMA, 'utf8'));
	const entry = valueCheck.entryFor(schema, 'shortcuts.caps_word.idle_timeout_seconds');
	const samples = [
		...capsWord.compile.map((row) => row.idle),
		0,
		1,
		3600,
		3600.5,
		-0.1,
		Number.NaN,
		Infinity,
		true,
		null
	];
	for (const value of samples) {
		const canonical = valueCheck.checkValue(entry, value).ok;
		const rounding = typeof value === 'number' && value > 0 && value * 1000 < 0.5;
		assert.equal(api.validateIdleTimeout(value).ok, canonical && !rounding, String(value));
	}
});

// ==================================
// ======= 3/ Repeat and magic ======
// ==================================

test('repeat key: every shared vector', async () => {
	const api = await load();
	assert.ok(repeat.vectors.length > 0);
	for (const v of repeat.vectors) {
		const options = { delimiterChars: api.defaultDelimiterChars(v.magic_key) };
		if (v.start_is_word_boundary !== undefined)
			options.startIsWordBoundary = v.start_is_word_boundary;
		const out = api.repeatKey(v.buffer, v.magic_key, options);
		assert.equal(out.fires, v.fires, v.id);
		if (v.fires) assert.equal(out.replacement, v.replacement, v.id);
	}
});

test('magic key: every layout default, the manifest default as fallback', async () => {
	const api = await load();
	assert.equal(api.DEFAULT_MAGIC_KEY, magic.fallback);
	assert.ok(magic.layout_default.length > 0);
	for (const v of magic.layout_default) {
		const base = (code) => (Object.hasOwn(v.base, code) ? v.base[code] : null);
		assert.equal(api.layoutMagicKey(base), v.expected, v.id);
	}
});

// ==================================
// ======= 4/ Navigation layer ======
// ==================================

test('nav layer: the recommended-file vectors through the package', async () => {
	const api = await load();
	const fileVectors = layers.vectors.filter((v) => v.file === path.basename(RECOMMENDED_PATH));
	assert.ok(fileVectors.length >= api.NAV_PLATFORMS.length, 'one recommended vector per OS');
	for (const v of fileVectors) {
		for (const [layerId, expected] of Object.entries(v.expected.layers)) {
			const layer = api.createNavLayer({ os: v.os, layer: layerId });
			layer.enter();
			for (const [code, canonical] of Object.entries(expected)) {
				assert.equal(api.navBinding(v.os, layerId, code).canonical, canonical, `${v.id} ${code}`);
				assert.equal(layer.press(code).canonical, canonical, `${v.id} press ${code}`);
			}
			assert.deepEqual(api.layerIds(v.os).sort(), Object.keys(v.expected.layers).sort(), v.id);
		}
	}
});
