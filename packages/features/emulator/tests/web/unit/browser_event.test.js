// packages/features/emulator/tests/web/unit/browser_event.test.js

/**
 * ==============================================================================
 * MODULE: Emulator Browser Helpers Tests
 * DESCRIPTION:
 * What a page takes from the package beside the emulator: its event of a
 * browser's KeyboardEvent, the planner that says how a layout types a text,
 * and the vocabularies it reads (operations, browser limits).
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { CATALOGUE, compileLayout, createTypist } from '@ergopti/layouts';
import { BROWSER_LIMITS, OPS, fromKeyboardEvent, textPlanner } from '../../../src/web/index.js';
import demoServer from '../../../vite.config.js';

// ============================
// ======= 1/ Events ==========
// ============================

/** A KeyboardEvent as a browser gives it, with the lock and AltGr states asked for. */
const browserEvent = (fields, states = []) => ({
	code: 'KeyE',
	key: 'e',
	timeStamp: 12.5,
	repeat: false,
	shiftKey: false,
	ctrlKey: false,
	altKey: false,
	metaKey: false,
	getModifierState: (name) => states.includes(name),
	...fields
});
const EVENT = {
	code: 'KeyE',
	key: 'e',
	at: 12.5,
	repeat: false,
	shift: false,
	caps: false,
	option: false,
	ctrl: false,
	alt: false,
	win: false
};

test('a browser event keeps its key, its time and its modifiers', () => {
	assert.deepEqual(fromKeyboardEvent(browserEvent({})), EVENT);
	const held = { shiftKey: true, ctrlKey: true, altKey: true, metaKey: true, repeat: true };
	assert.deepEqual(fromKeyboardEvent(browserEvent(held, ['CapsLock'])), {
		...EVENT,
		shift: true,
		ctrl: true,
		alt: true,
		win: true,
		repeat: true,
		caps: true
	});
});

test('AltGr is not the Ctrl+Alt Windows sends with it', () => {
	const event = browserEvent({ ctrlKey: true, altKey: true }, ['AltGraph']);
	assert.deepEqual(fromKeyboardEvent(event), { ...EVENT, option: true });
});

// ============================
// ======= 2/ Planner =========
// ============================

/** A layout of the registry, compiled. */
function layout(file) {
	const entry = CATALOGUE.find((item) => item.file === file);
	const xml = fs.readFileSync(
		path.join(demoServer.resolve.alias['#layouts-registry'], file),
		'utf8'
	);
	return compileLayout(xml, entry.keycode_convention);
}

test('a planned key types its character, on the first level that has it', () => {
	const model = layout(CATALOGUE[0].file);
	const plan = textPlanner(model, (code) => code);
	const press = (code, mods) => {
		const typist = createTypist(model);
		const held = { shift: mods.includes('shift'), option: mods.includes('altgr') };
		const { decision, text } = typist.press(code, held);
		return decision === 'type' && !typist.pending() ? text : null;
	};
	const LEVELS = [[], ['shift'], ['altgr'], ['shift', 'altgr']];
	const levelsUsed = new Set();
	const codes = [...model.macCodes.keys()];
	for (const [rank, mods] of LEVELS.entries())
		for (const code of codes) {
			const text = press(code, mods);
			if (text === null || Array.from(text).length !== 1) continue;
			const [step] = plan(text);
			assert.equal(press(step.key, step.mods), text);
			const used = LEVELS.findIndex((level) => level.join() === step.mods.join());
			assert.ok(used >= 0 && used <= rank, `${text} is planned on level ${used}, not ${rank}`);
			levelsUsed.add(used);
		}
	assert.deepEqual([...levelsUsed].sort(), [0, 1, 2, 3], 'the layout types on every level');
});

test('a text is planned key by key with the engine’s names, or not at all', () => {
	const model = layout(CATALOGUE[0].file);
	const plan = textPlanner(model, (code) => `key ${code}`);
	const steps = plan('a A');
	assert.equal(steps.length, 3);
	assert.deepEqual(steps[1], { key: 'key Space', mods: [] });
	assert.deepEqual(
		steps.map(({ mods }) => mods),
		[[], [], ['shift']]
	);
	assert.equal(steps[0].key, steps[2].key);
	assert.equal(plan('a\u{1F600}'), null);
	assert.deepEqual(plan(''), []);
});

// ============================
// ======= 3/ Vocabularies ====
// ============================

test('the operations keep the names pages read, and cannot be changed', () => {
	assert.deepEqual(OPS, {
		INSERT: 'insert',
		DELETE: 'delete',
		PASS: 'pass',
		KEY: 'key',
		SHORTCUT: 'shortcut',
		ACTION: 'action',
		LAYER: 'layer',
		CAPS_WORD: 'caps_word'
	});
	assert.ok(Object.isFrozen(OPS));
});

test('each browser limit names its module and how a page shows it', () => {
	assert.deepEqual(
		BROWSER_LIMITS.map(({ id, module, simulation }) => `${module}: ${id} as ${simulation}`),
		[
			'layouts: os_shortcuts as chord',
			'layouts: system_layout_install as note',
			'tap-hold: reserved_browser_keys as note',
			'tap-hold: tap_actions_copy_paste_alt_tab as toast',
			'tap-hold: os_key_repeat as note',
			'tap-hold: macos_karabiner_semantics as note',
			'keyboard-web: window_media_system_layer_actions as toast',
			'keyboard-web: layer_call_handlers as toast',
			'keyboard-web: caps_lock_lock as note',
			'hotstrings: dynamic_hotstrings as example',
			'hotstrings: selection_clipboard_llm as example',
			'hotstrings: final_result_and_cascade_limit as note',
			'metrics: app_use_and_persistence as note'
		]
	);
	assert.ok(Object.isFrozen(BROWSER_LIMITS));
});
