// packages/layout/layouts/tests/web/unit/keylayout_emulation.test.js

/**
 * ==============================================================================
 * MODULE: Web Keylayout Emulation Parity
 * DESCRIPTION:
 * Replays the cross-OS keystroke corpus against the browser emulation, the
 * same files the Lua contract (_shared/tests/lua/layouts/
 * keylayout_emulation_contract.lua, macOS and Linux) and the Windows
 * emulation replay: keylayout_vectors.json (what every level types) and
 * emulation_vectors.json (the [layout] options around it). A difference
 * between the site and a driver fails here.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import {
	CATALOGUE,
	LAYOUT_DEFAULTS,
	PASS,
	TYPE,
	SHORTCUT,
	catalogueEntry,
	compileLayout,
	createTypist,
	emulation
} from '../../../src/web/index.js';

// A file every checkout holds: walking up to it finds the root at any depth.
const MARKER = path.join('manifest', 'paths.json');
let root = path.dirname(fileURLToPath(import.meta.url));
while (!fs.existsSync(path.join(root, MARKER))) {
	const parent = path.dirname(root);
	if (parent === root) throw new Error('no repository above this test');
	root = parent;
}
// Anchored at the root package.json, so its `#` imports name the resolvers.
const requireRoot = createRequire(path.join(root, 'package.json'));
const repoPaths = requireRoot('#paths');
const products = requireRoot('#products');

const SHARED = repoPaths.abs('ergoptia.shared');
const REGISTRY = repoPaths.abs('layouts.registry');
const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));
const corpus = (name) => readJson(path.join(SHARED, 'tests/corpus/layouts', name));

// The vectors name keys by AutoHotkey scan code; the registry maps them to codes.
const physical = readJson(path.join(SHARED, 'layouts/data/keycodes/physical_keys.json'));
const byScan = new Map(
	Object.entries(physical.keys)
		.filter(([, key]) => typeof key.ahk === 'string')
		.map(([code, key]) => [key.ahk, code])
);

const models = new Map();
function model(id) {
	if (!models.has(id)) {
		const entry = catalogueEntry(id);
		const text = fs.readFileSync(path.join(REGISTRY, entry.file), 'utf8');
		models.set(id, compileLayout(text, entry.keycode_convention));
	}
	return models.get(id);
}

/** A typist with the manifest defaults and a vector's overrides. */
function typist(id, overrides = {}) {
	const layout = {};
	const settings = {};
	for (const [key, value] of Object.entries(overrides))
		if (key.startsWith('emulate_')) layout[key] = value;
		else settings[key] = value;
	return createTypist(model(id), { ...settings, layout });
}

/** Decides one press written "mod mod SCnnn [native=text]". */
function press(live, text) {
	const held = {};
	let scan = null;
	let native;
	for (const word of text.split(/\s+/).filter(Boolean)) {
		if (word.startsWith('native=')) native = word.slice('native='.length);
		else if (/^SC[0-9A-F]{3}$/.test(word)) scan = word;
		else held[word === 'altgr' ? 'option' : word] = true;
	}
	const code = byScan.get(scan);
	if (code === undefined) throw new Error(`Unknown scan code in a vector: ${scan}`);
	return live.press(code, held, native);
}

test('the manifest defaults are the ones the Lua contract configures', () => {
	assert.deepEqual(LAYOUT_DEFAULTS, {
		base: true,
		alt_gr: true,
		number_row: 'native',
		edges: false,
		layout: {
			emulate_number_row: true,
			emulate_top_row: true,
			emulate_home_row: true,
			emulate_bottom_row: true
		}
	});
	assert.ok(CATALOGUE.length >= 6, 'the registry layouts are listed');
});

test('types every shared keystroke vector as the drivers do', () => {
	const { vectors } = corpus('keylayout_vectors.json');
	const layouts = new Set();
	let replayed = 0;
	for (const vector of vectors) {
		const live = typist(vector.layout);
		layouts.add(vector.layout);
		if (vector.press) {
			let typed = '';
			for (const step of vector.press) {
				const { decision, text } = press(live, step);
				assert.equal(decision, TYPE, `${vector.id}: ${step} is emulated`);
				typed += text;
			}
			assert.equal(typed, vector.types, vector.id);
		} else {
			const { decision, text } = press(live, `ctrl ${vector.shortcut}`);
			assert.equal(decision === SHORTCUT ? text : '', vector.sends, vector.id);
		}
		replayed += 1;
	}
	assert.equal(replayed, vectors.length);
	assert.ok(replayed >= 30, `only ${replayed} vectors replayed`);
	const plusName = products.name('layout', 'display_plus');
	const plus = CATALOGUE.find((entry) => entry.name === plusName);
	assert.ok(plus, `the registry holds ${plusName}`);
	for (const id of ['ergol', 'ergopti', plus.id]) assert.ok(layouts.has(id), id);
});

test('starts a dead key on every shared reset seed and Backspace drops it', () => {
	const seeds = corpus('keylayout_vectors.json').dead_reset_seeds;
	assert.ok(seeds.length >= 5);
	for (const seed of seeds) {
		const live = typist(seed.layout);
		const { decision, text } = press(live, seed.press);
		assert.equal(decision, TYPE, seed.press);
		assert.equal(text, '', `${seed.layout} ${seed.press} types nothing yet`);
		assert.ok(live.pending(), `${seed.press} leaves a dead key pending`);
		assert.notEqual(live.pendingText(), null);
		assert.equal(press(live, 'SC00E').decision, PASS, 'Backspace passes');
		assert.ok(!live.pending(), 'Backspace drops the dead key');
	}
});

test('applies the [layout] options as the drivers do', () => {
	const { vectors } = corpus('emulation_vectors.json');
	assert.ok(vectors.length >= 12);
	for (const vector of vectors) {
		const live = typist(vector.layout, vector.settings);
		vector.steps.forEach((step, position) => {
			const label = `${vector.id} #${position + 1} (${step.press})`;
			const { decision, text } = press(live, step.press);
			assert.equal(decision, step.decides, label);
			if (step.text !== undefined && step.text !== null) assert.equal(text, step.text, label);
		});
	}
});

test('a legend is what the key types unshifted from rest', () => {
	const rows = emulation.rowMap(physical);
	let checked = 0;
	for (const [id, settings] of [
		['ergopti', {}],
		['ergol', {}],
		['ergopti', { number_row: 'digits' }],
		['ergopti', { emulate_top_row: false }]
	])
		for (const code of rows.keys()) {
			const live = typist(id, settings);
			const shown = live.legend(code);
			assert.ok(!live.pending(), `${code}: a legend leaves no dead key`);
			const { decision, text } = live.press(code, {});
			if (decision === PASS) assert.equal(shown, '', `${id} ${code} is the system layout's`);
			else if (text !== '') {
				assert.equal(shown, text, `${id} ${code}`);
				checked += 1;
			} else
				assert.ok(live.pending() && shown !== '', `${id} ${code}: a dead key shows its terminator`);
		}
	assert.ok(checked >= 100, `only ${checked} legends compared`);
	assert.equal(typist('ergopti', { emulate_top_row: false }).legend('KeyQ'), '');
	assert.notEqual(typist('ergopti').legend('KeyQ'), '');
});

test('a dead key is completed by the main key rule, never the keypad one', () => {
	const { layout, refused, convention, vectors } = corpus('keypad_composition_vectors.json');
	const settings = { layout: { emulate_number_row: false } };
	const live = createTypist(compileLayout(layout, convention), settings);
	assert.ok(vectors.length >= 3, 'the corpus holds its vectors');
	for (const { id, native, text } of vectors) {
		assert.equal(live.press(byScan.get('SC01A')).text, '', id);
		assert.deepEqual(live.press(byScan.get('SC002'), {}, native), { decision: TYPE, text }, id);
	}
	assert.throws(() => compileLayout(refused, convention), /ambiguous native composition of '1'/);
});

test('every registry layout compiles, and bad input fails fast', () => {
	for (const entry of CATALOGUE) assert.ok(model(entry.id).levels.command !== undefined, entry.id);
	assert.throws(() => emulation.macCodes({ conventions: ['iso'], keys: [] }, 'jis'), /convention/);
	assert.throws(() => emulation.newSession({}, new Map()), /compiled layout/);
	const bare = emulation.newSession(model('ergol'), emulation.rowMap(physical));
	assert.throws(() => emulation.decide(bare, 'KeyQ', {}), /not configured/);
	assert.throws(() => catalogueEntry('qwerty_unknown'), /no layout/);
	assert.throws(() => typist('ergol', { emulate_top_row: 'yes' }), /not a boolean/);
});
