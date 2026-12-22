// packages/features/emulator/tests/web/integration/emulator.test.js

/**
 * ==============================================================================
 * MODULE: Emulator Integration
 * DESCRIPTION:
 * Wires every real web adapter into the emulator (the registry's plus
 * layout, the shipped tap-hold preset, the recommended navigation layer,
 * CapsWord, the repeat key, the shipped hotstring catalogue through
 * @ergopti/hotstrings-web, the metrics recorder) and types through it as a
 * visitor would: physical key codes and times only. Each adapter holds its
 * own parity with the drivers; this pins the routing between them.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { registerHooks } from 'node:module';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { pathToFileURL } from 'node:url';
import { CATALOGUE, compileLayout, createTypist } from '@ergopti/layouts';
import {
	TAP_HOLD_DATA,
	createKeyNames,
	createOneShotResult,
	createTapHoldEngine,
	recommendedBindings
} from '@ergopti/tap-hold';
import {
	CAPS_WORD_DEFAULTS,
	DEFAULT_MAGIC_KEY,
	compilePolicy,
	createCapsWord,
	createNavLayer,
	defaultDelimiterChars,
	layerIds,
	repeatKey
} from '@ergopti/keyboard-web';
import { OPS, applyOps, createEmulator, textPlanner } from '../../../src/web/index.js';
import demoServer from '../../../vite.config.js';

// ============================
// ======= 1/ Fixtures ========
// ============================

// The shipped files, where the demo page's own server resolves them.
const { alias } = demoServer.resolve;
const DEMO = JSON.parse(
	fs.readFileSync(path.join(alias['#emulator-languages'], 'english', 'demo.json'), 'utf8')
);

/** The value a classic script of the page defines. */
function classicGlobal(file, name) {
	const context = vm.createContext({});
	vm.runInContext(fs.readFileSync(file, 'utf8'), context);
	return vm.runInContext(name, context);
}

const { product_names: productNames } = classicGlobal(
	path.join(alias['#shared-ui'], '_generated', 'identifiers.js'),
	'ERGOPTI_IDENTIFIERS'
);
// The layout the demo opens on.
const entry = CATALOGUE.find((layout) => layout.name === productNames.layout_plus);
assert.ok(entry, `the registry holds ${productNames.layout_plus}`);
const model = compileLayout(
	fs.readFileSync(path.join(alias['#layouts-registry'], entry.file), 'utf8'),
	entry.keycode_convention
);
const names = createKeyNames(TAP_HOLD_DATA);
const plan = textPlanner(model, (code) => code);

// The package's modules import each other by their compiled names (.js), as its
// bundler resolves them; Node reads the TypeScript sources.
registerHooks({
	resolve(specifier, context, next) {
		const source = /^\.\/.*\.js$/.test(specifier) && context.parentURL?.endsWith('.ts');
		return next(source ? specifier.replace(/\.js$/, '.ts') : specifier, context);
	}
});
const hotstringsWeb = (name) =>
	import(
		pathToFileURL(path.join(path.dirname(alias['@ergopti/hotstrings-web']), `${name}.ts`)).href
	);
const { HotstringMatcher } = await hotstringsWeb('matcher');
const { ExpansionUndo } = await hotstringsWeb('undo');
const { TypographyEngine } = await hotstringsWeb('typography');
const TYPOGRAPHY_DATA = JSON.parse(
	fs.readFileSync(path.join(alias['#hotstrings-data'], 'typography.json'), 'utf8')
);
const hotstringsAdapter = await import('@ergopti/hotstrings/web');
const catalogueDir = alias['#hotstrings-catalogue'];
const index = JSON.parse(fs.readFileSync(path.join(catalogueDir, 'index.json'), 'utf8'));

async function matcher() {
	const selection = hotstringsAdapter.defaultSelection(index, 'recommended');
	const list = await hotstringsAdapter.loadCatalogue(index, selection, async (file) =>
		JSON.parse(fs.readFileSync(path.join(catalogueDir, file), 'utf8'))
	);
	return { list, matcher: new HotstringMatcher(list, hotstringsAdapter.matcherOptions(index)) };
}

function recorder() {
	const wpmFile = path.join(alias['#metrics-web'], 'metrics_wpm.js');
	return { wpm: classicGlobal(wpmFile, 'METRICS_WPM') };
}

/** The typography part of an emulator, every kind on. */
function typography() {
	const on = { apostrophe: true, quotes: true, spaces: true, ellipsis: true, dashes: true };
	return {
		engine: new TypographyEngine(TYPOGRAPHY_DATA, { language: 'fr', ...on }),
		undo: new ExpansionUndo(500)
	};
}

/** A visitor at the keyboard: one key at a time, 160 ms apart. */
function visitor(emulator) {
	let now = 1000;
	let state = { value: '', start: 0, end: 0 };
	const log = [];
	const apply = (ops) => {
		log.push(...ops);
		state = applyOps(state, ops).state;
	};
	const tap = (code, held = {}) => {
		apply(emulator.keydown({ code, at: (now += 40), ...held }));
		// Longer than the shared minimum tap (tap_min_ms), as a real press.
		apply(emulator.keyup({ code, at: (now += 80) }));
		now += 40;
	};
	return {
		tap,
		type(text) {
			const steps = plan(text);
			assert.ok(steps, `the layout types ${text}`);
			for (const step of steps)
				tap(step.key, { shift: step.mods.includes('shift'), option: step.mods.includes('altgr') });
		},
		hold(code, under) {
			apply(emulator.keydown({ code, at: (now += 40) }));
			apply(emulator.tick((now += 400)));
			for (const key of under) tap(key);
			apply(emulator.keyup({ code, at: (now += 40) }));
		},
		get text() {
			return state.value;
		},
		get state() {
			return state;
		},
		log,
		get now() {
			return now;
		}
	};
}

const base = () => createTypist(model);

// ============================
// ======= 2/ Tests ===========
// ============================

test('a sample text of the locale data types as itself through the layout', () => {
	for (const sample of DEMO.samples) {
		const v = visitor(createEmulator({ typist: base() }));
		v.type(sample.text);
		assert.equal(v.text, sample.text, sample.id);
	}
});

test('a dead key of the plus layout composes before reaching the field', () => {
	const typist = base();
	const v = visitor(createEmulator({ typist }));
	// The circumflex dead key is a seed of the shared corpus for this layout (SC02B: Backslash).
	v.tap('Backslash');
	assert.equal(v.text, '', 'a dead key types nothing yet');
	assert.ok(typist.pending());
	v.type('e');
	assert.notEqual(v.text, 'e', 'the dead key changed the letter');
	assert.equal([...v.text].length, 1);
});

test('the repeat key doubles a letter mid-word', () => {
	const typist = base();
	const v = visitor(
		createEmulator({
			typist,
			repeat: {
				magicKey: DEFAULT_MAGIC_KEY,
				delimiterChars: defaultDelimiterChars(DEFAULT_MAGIC_KEY),
				resolve: repeatKey
			}
		})
	);
	v.type('po');
	v.type(DEFAULT_MAGIC_KEY);
	assert.equal(v.text, 'poo');
});

test('CapsWord capitalises a word and its delimiter ends it', () => {
	const policy = compilePolicy(CAPS_WORD_DEFAULTS);
	assert.ok(policy.ok);
	const capsWord = createCapsWord(policy.policy);
	const emulator = createEmulator({ typist: base(), capsWord });
	const v = visitor(emulator);
	emulator.toggleCapsWord(v.now);
	v.type('word next');
	assert.equal(v.text, 'WORD next');
	assert.equal(capsWord.active, false);
});

test('a shipped hotstring expands on its terminator and Backspace restores it', async () => {
	const { list, matcher: hs } = await matcher();
	const candidate = list.find(
		(h) =>
			(h.expand ?? 'terminator') === 'terminator' &&
			/^[a-z]{3,6}$/.test(h.trigger) &&
			!h.finalResult &&
			typeof h.output === 'string' &&
			!/[{}]/.test(h.output)
	);
	assert.ok(candidate, 'the catalogue holds a plain terminator hotstring');
	const undo = new ExpansionUndo(500);
	const v = visitor(createEmulator({ typist: base(), hotstrings: { matcher: hs, undo } }));
	v.type(`${candidate.trigger} `);
	assert.notEqual(v.text, `${candidate.trigger} `, `${candidate.trigger} expanded`);
	assert.ok(v.log.some((op) => op.op === OPS.DELETE));
});

test('typography corrects what no hotstring takes, and Backspace gives it back', async () => {
	const { matcher: hs } = await matcher();
	const hotstrings = { matcher: hs, undo: new ExpansionUndo(500) };
	const start = () =>
		visitor(createEmulator({ typist: base(), hotstrings, typography: typography() }));
	const written = start();
	written.type(`L'important, c'est le "détail"... Non ?`);
	assert.equal(
		written.text,
		'L\u2019important, c\u2019est le «\u00a0détail\u00a0»… Non\u202f?',
		'the French sentence is typographic'
	);
	const undone = start();
	undone.type(`le "`);
	undone.tap('Backspace');
	undone.type(`mot" et "a"`);
	assert.equal(undone.text, `le "mot" et "a"`, 'an undone quotation stays straight');
	const lines = start();
	lines.type('La liste:');
	lines.tap('Enter');
	lines.type(`"un"`);
	assert.equal(lines.text, 'La liste\u00a0:\n«\u00a0un\u00a0»', 'a new line starts a word');
	assert.throws(() => createEmulator({ typist: base(), typography: {} }), /typography/);
});

test('tap-hold: a tap of CapsLock is Enter, its hold is Ctrl, a hold of LAlt is the nav layer', () => {
	const os = 'linux';
	const nav = createNavLayer({ os, layer: layerIds(os)[0] });
	const engine = createTapHoldEngine({
		defaults: TAP_HOLD_DATA,
		bindings: recommendedBindings(),
		keyText: (key) => base().legend(names.codeOfKey(key)),
		planText: textPlanner(model, (code) => names.keyOfCode(code)),
		oneShotResult: createOneShotResult(TAP_HOLD_DATA, DEFAULT_MAGIC_KEY)
	});
	const emulator = createEmulator({ typist: base(), tapHold: { engine, names }, nav });
	const v = visitor(emulator);
	v.type('ab');
	v.tap('CapsLock');
	assert.equal(v.text, 'ab\n', 'the CapsLock tap typed Enter');
	v.hold('CapsLock', [plan('c')[0].key]);
	assert.ok(
		v.log.some((op) => op.op === OPS.SHORTCUT && op.mods.includes('ctrl')),
		'the CapsLock hold sent a Ctrl chord'
	);
	const caret = v.state.start;
	v.hold('AltLeft', ['KeyJ']);
	assert.ok(
		v.log.some((op) => op.op === OPS.LAYER && op.active),
		'the layer was entered'
	);
	assert.ok(
		v.log.some((op) => op.op === OPS.KEY && op.key === 'ArrowLeft' && op.mods.includes('ctrl'))
	);
	assert.ok(v.state.start < caret, 'the layer moved the caret a word left');
	assert.equal(emulator.layer, null, 'the layer is left with its key');
});

test('the recorder measures what the visitor typed', () => {
	const { wpm } = recorder();
	const records = [];
	const fake = { record: (event) => records.push(event), tick() {} };
	const v = visitor(createEmulator({ typist: base(), recorder: fake }));
	v.type(DEMO.samples[0].text);
	assert.equal(records.filter((r) => r.kind === 'char').length, [...DEMO.samples[0].text].length);
	assert.equal(typeof wpm.computeWpmFromEvents, 'function');
});

test('bad parts and clocks fail fast', () => {
	assert.throws(() => createEmulator({}), /typist/);
	assert.throws(() => createEmulator({ typist: base(), hotstrings: {} }), /matcher/);
	const emulator = createEmulator({ typist: base() });
	emulator.keydown({ code: 'KeyA', at: 10 });
	assert.throws(() => emulator.keydown({ code: 'KeyA', at: 5 }), /time went back/);
	assert.throws(() => emulator.toggleCapsWord(20), /CapsWord/);
});
