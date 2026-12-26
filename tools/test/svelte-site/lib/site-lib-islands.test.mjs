// tools/test/svelte-site/lib/site-lib-islands.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Library — Islands
 * DESCRIPTION:
 * The live parts of the static pages: what mounting the board and the
 * playground hands on, and what the playground's emulator is made of and does.
 * The packages are the real ones, their factories only observed.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { isDeepStrictEqual } from 'node:util';

import { ROOT, load, mockImport, run, test } from '../support/site-lib-loader.mjs';
import products from '../../../lib/product/products.cjs';
import repoPaths from '../../../lib/repo-paths.cjs';

const BOARD = '/islands/keyviz/index.js';
const PLAYGROUND = '/islands/playground/index.js';
const ENGINE = '/islands/playground/engine.js';
const calls = (globalThis.__calls = []);

mockImport(
	BOARD,
	'@ergopti/keyviz',
	`export const GEOMETRIES = { one: {}, two: {} };
	export const getGeometry = (id) => ({ geometry: id });
	export const parseKeylayout = (text, options) => ({ text, options });
	export const mountKeyviz = (...args) => globalThis.__calls.push(['keyviz', ...args]);`
);
mockImport(
	PLAYGROUND,
	'svelte',
	`export const mount = (...args) => globalThis.__calls.push(['mount', ...args]);`
);

/** Serves a package to engine.js with some factories recording their arguments. */
function observe(specifier, file, names) {
	const real = pathToFileURL(path.join(ROOT, file)).href;
	const spies = names.map(
		(name) =>
			`export const ${name} = (...args) => {
				globalThis.__calls.push(['${name}', ...args]);
				return real.${name}(...args);
			};`
	);
	mockImport(
		ENGINE,
		specifier,
		`export * from '${real}'; import * as real from '${real}';\n${spies.join('\n')}`
	);
}
observe('@ergopti/emulator', `${repoPaths.rel('packages')}/features/emulator/src/web/index.js`, [
	'createEmulator'
]);
const TAP_HOLD = `${repoPaths.rel('packages')}/features/tap-hold/src/web/index.js`;
observe('@ergopti/tap-hold', TAP_HOLD, ['createTapHoldEngine']);

const board = await load('islands/keyviz/index.js');
const playground = await load('islands/playground/index.js');
const engine = await load('islands/playground/engine.js');
const { SITE_GEOMETRY } = await load('keyboard/siteGeometry.js');
const layouts = await import('@ergopti/layouts');
const field = await import('@ergopti/emulator');
// The copy the engine is served, to compare identities: in a Stryker sandbox the
// package's name resolves through the linked node_modules to the original checkout.
const tapHoldPackage = await import(pathToFileURL(path.join(ROOT, TAP_HOLD)).href);
const keyboard = await import('@ergopti/keyboard-web');

/** A box of the page. */
function box(log) {
	return { replaceChildren: (...args) => log.push(['cleared', ...args]) };
}

test('the board is emptied, then drawn by the package in English', () => {
	calls.length = 0;
	const target = box(calls);
	board.start(target, 'Ergopti');
	const keylayout = fs.readFileSync(
		path.join(ROOT, repoPaths.rel('layouts.registry'), 'ergopti/ergopti.keylayout'),
		'utf8'
	);
	assert.equal(target.lang, 'en');
	assert.deepEqual(calls, [
		['cleared'],
		[
			'keyviz',
			target,
			{
				model: { text: keylayout, options: { convention: 'iso' } },
				geometry: { geometry: SITE_GEOMETRY },
				options: { name: 'Ergopti' },
				controls: { layers: true, geometries: ['one', 'two'] },
				exports: true,
				colorLegend: 'fingers'
			}
		]
	]);
});

test('the playground component is mounted in its emptied box with the props', () => {
	calls.length = 0;
	const target = box(calls);
	const props = { language: 'fr' };
	playground.start(target, props);
	assert.equal(calls.length, 2);
	assert.deepEqual(calls[0], ['cleared']);
	assert.equal(calls[1][0], 'mount');
	assert.deepEqual(calls[1][1], { component: 'Playground.svelte' });
	assert.equal(calls[1][2].target, target);
	assert.equal(calls[1][2].props, props);
});

const family = (id, language, sections) => ({ id, language, sections });

test('abbreviations: recommended shared ones, and every one of the language', async () => {
	const catalogue = path.join(ROOT, repoPaths.rel('hotstrings'), '_generated/web/catalogue');
	const read = async (file) => JSON.parse(fs.readFileSync(path.join(catalogue, file), 'utf8'));
	const index = await read('index.json');
	const hotstrings = await import('@ergopti/hotstrings/web');
	const recommended = hotstrings.defaultSelection(index, 'recommended');
	const anyLayout = index.families.filter((f) => /(?:autocorrection|magic_?key)$/.test(f.id));
	assert.ok(anyLayout.length < index.families.length, 'some families belong to one layout');
	for (const language of ['en', 'fr', 'de']) {
		const selection = anyLayout.flatMap((f) => {
			const sections = hotstrings.familySections(index, f.id);
			if (f.language === null) return sections.filter((id) => recommended.has(id));
			return f.language === language ? sections : [];
		});
		const asked = [];
		const result = await engine.loadAbbreviations(language, (file) => {
			asked.push(file);
			return read(file);
		});
		// Compared without a diff: printing one of the whole catalogue takes minutes.
		const expected = await hotstrings.loadCatalogue(index, selection, read);
		assert.ok(isDeepStrictEqual(result.index, index), `the catalogue of ${language}`);
		assert.ok(isDeepStrictEqual(result.list, expected), `the abbreviations of ${language}`);
		assert.equal(asked[0], 'index.json');
		assert.ok(result.list.length > 0 || selection.length === 0);
	}
});

test('only a family whose name ends in autocorrection or magic key suits any layout', async () => {
	const names = [
		'autocorrection',
		'english_magickey',
		'x_magic_key',
		'magickey_extra',
		'autocorrection_old',
		'distances_reduction'
	];
	mockImport(
		ENGINE,
		'@ergopti/hotstrings/web',
		`export const defaultSelection = (index, mode) => {
			globalThis.__calls.push(['default', mode]);
			return new Set(['autocorrection.a']);
		};
		export const familySections = (index, id) => [id + '.a', id + '.b'];
		export const loadCatalogue = async (index, selection) => selection;
		export const matcherOptions = () => ({});`
	);
	const fake = await load('islands/playground/engine.js', { fresh: true });
	const index = {
		families: names.map((id, i) => family(id, i === 0 ? null : i === 1 ? 'en' : 'fr'))
	};
	calls.length = 0;
	const { list } = await fake.loadAbbreviations('fr', async () => index);
	assert.deepEqual(calls, [['default', 'recommended']]);
	assert.deepEqual(list, ['autocorrection.a', 'x_magic_key.a', 'x_magic_key.b']);
});

const entry = layouts.catalogueEntry(`${products.name('layout', 'slug')}_plus`);
const text = fs.readFileSync(
	path.join(ROOT, repoPaths.rel('layouts.registry'), entry.file),
	'utf8'
);
const compiled = layouts.compileLayout(text, entry.keycode_convention);
const plan = field.textPlanner(compiled, (code) => code);
let shipped;

/** Opens the playground with some features; `parts` is what its emulator got. */
async function open(features) {
	const catalogue = path.join(ROOT, repoPaths.rel('hotstrings'), '_generated/web/catalogue');
	shipped ??= await engine.loadAbbreviations('en', async (file) =>
		JSON.parse(fs.readFileSync(path.join(catalogue, file), 'utf8'))
	);
	calls.length = 0;
	const made = engine.createPlayground({
		entry,
		text,
		features: new Set(features),
		hotstrings: shipped
	});
	const parts = calls.find(([name]) => name === 'createEmulator')[1];
	const tapHold = calls.find(([name]) => name === 'createTapHoldEngine')?.[1];
	let state = { value: '', start: 0, end: 0 };
	let now = 1000;
	const rest = [];
	const apply = (ops) => {
		const result = field.applyOps(state, ops);
		state = result.state;
		rest.push(...result.rest);
	};
	const down = (code, held = {}) =>
		apply(made.emulator.keydown({ code, at: (now += 60), repeat: false, ...held }));
	const up = (code) => apply(made.emulator.keyup({ code, at: (now += 80) }));
	const keys = {
		tap: (code) => (down(code), up(code)),
		hold(code, under) {
			down(code);
			apply(made.emulator.tick((now += 400)));
			under();
			up(code);
		},
		type(written) {
			for (const { key, mods } of plan(written)) {
				down(key, { shift: mods.includes('shift'), option: mods.includes('altgr') });
				up(key);
			}
		},
		rest,
		get text() {
			return state.value;
		}
	};
	return { ...made, parts, tapHold, keys };
}

test('the features a visitor can turn off, in order', () => {
	assert.deepEqual(engine.FEATURES, ['hotstrings', 'taphold', 'repeat']);
	assert.ok(Object.isFrozen(engine.FEATURES));
});

test('without features there is the layout and CapsWord only', async () => {
	const { parts, keys, model } = await open([]);
	assert.deepEqual(Object.keys(parts).sort(), ['capsWord', 'typist']);
	assert.deepEqual(
		model,
		(await import('@ergopti/keyviz')).parseKeylayout(text, {
			convention: entry.keycode_convention
		})
	);
	keys.type('cof★ asap★');
	assert.equal(keys.text, 'cof★ asap★');
});

test('the repeat key repeats the letter before it', async () => {
	const { parts, keys } = await open(['repeat']);
	assert.deepEqual(Object.keys(parts).sort(), ['capsWord', 'repeat', 'typist']);
	assert.equal(parts.repeat.magicKey, keyboard.DEFAULT_MAGIC_KEY);
	assert.equal(parts.repeat.resolve, keyboard.repeatKey);
	assert.deepEqual(
		parts.repeat.delimiterChars,
		keyboard.defaultDelimiterChars(keyboard.DEFAULT_MAGIC_KEY)
	);
	keys.type('cof★ee');
	assert.equal(keys.text, 'coffee');
});

test('tap-holds bring their engine and the Linux navigation layer', async () => {
	const { parts, tapHold, keys } = await open(['taphold']);
	assert.deepEqual(Object.keys(parts).sort(), ['capsWord', 'nav', 'tapHold', 'typist']);
	assert.equal(tapHold.defaults, tapHoldPackage.TAP_HOLD_DATA);
	assert.deepEqual(tapHold.bindings, tapHoldPackage.recommendedBindings());
	assert.equal(tapHold.keyText('e'), parts.typist.legend(parts.tapHold.names.codeOfKey('e')));
	const names = tapHoldPackage.createKeyNames(tapHoldPackage.TAP_HOLD_DATA);
	const planner = field.textPlanner(compiled, (code) => names.keyOfCode(code));
	assert.ok(planner('a'));
	assert.deepEqual(tapHold.planText('a'), planner('a'));
	const expected = keyboard.createNavLayer({ os: 'linux', layer: keyboard.layerIds('linux')[0] });
	assert.deepEqual(Object.keys(parts.nav), Object.keys(expected));
	parts.nav.enter();
	expected.enter();
	for (const code of ['KeyH', 'KeyJ', 'KeyK', 'KeyL', 'KeyS'])
		assert.deepEqual(parts.nav.press(code), expected.press(code), code);
	parts.nav.leave();
	keys.type('a');
	keys.tap('CapsLock');
	assert.equal(keys.text, 'a\n');
	keys.hold('CapsLock', () => keys.type('c'));
	assert.equal(keys.text, 'a\n');
	assert.ok(keys.rest.some((op) => op.op === field.OPS.SHORTCUT && op.mods.includes('ctrl')));
});

test('abbreviations expand, and Backspace gives back what was typed', async () => {
	const { parts, keys } = await open(['hotstrings']);
	assert.deepEqual(Object.keys(parts).sort(), ['capsWord', 'hotstrings', 'typist']);
	assert.deepEqual(parts.hotstrings.expand('plain'), { text: 'plain', cursor: null });
	keys.type('asap★');
	assert.equal(keys.text.trim(), 'as soon as possible');
	keys.tap('Backspace');
	assert.match(keys.text, /^asap/);
});

test('abbreviations asked for but not loaded are refused', () => {
	assert.throws(() => engine.createPlayground({ entry, text, features: new Set(['hotstrings']) }), {
		message: 'playground: the abbreviations are not loaded'
	});
});

test('refused CapsWord defaults stop the playground', async () => {
	mockImport(
		ENGINE,
		'@ergopti/keyboard-web',
		`export * from '${pathToFileURL(path.join(ROOT, repoPaths.rel('packages'), 'features/keyboard-web/src/web/index.js')).href}';
		export const compilePolicy = () => ({ ok: false, reason: 'no-reason' });`
	);
	const broken = await load('islands/playground/engine.js', { fresh: true });
	assert.throws(() => broken.createPlayground({ entry, text, features: new Set() }), {
		message: 'playground: CapsWord defaults refused (no-reason)'
	});
});

test('the browser keeps Tab, composition, unnamed keys and real chords', () => {
	const kept = (props, altGraph = false) =>
		engine.browserKeeps({
			code: 'KeyA',
			isComposing: false,
			ctrlKey: false,
			metaKey: false,
			getModifierState: (name) => altGraph && name === 'AltGraph',
			...props
		});
	assert.equal(kept({}), false);
	assert.equal(kept({ isComposing: true }), true);
	assert.equal(kept({ code: '' }), true);
	assert.equal(kept({ code: 'Tab' }), true);
	assert.equal(kept({ ctrlKey: true }), true);
	assert.equal(kept({ metaKey: true }), true);
	assert.equal(kept({ ctrlKey: true }, true), false);
	assert.equal(kept({ metaKey: true }, true), false);
});

await run('site-lib-islands');
