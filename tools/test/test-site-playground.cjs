// tools/test/test-site-playground.cjs

/**
 * ==============================================================================
 * MODULE: Site Playground Gate
 * DESCRIPTION:
 * Types through the playground's own assembly (engine.js) with the shipped
 * layouts and abbreviations, resolved as the site's build resolves them. Each
 * thing the page tells a visitor to try is typed here, so its text cannot
 * promise what the live part does not do. The adapters hold their own parity
 * with the app.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');
const { aliases } = require('../build/site/build-site-islands.cjs');

/** The layout the page starts with. */
const START = `${products.name('layout', 'slug')}_plus`;
const LAYOUTS = repoPaths.abs('layouts.registry');
const CATALOGUE = repoPaths.abs('hotstrings', '_generated', 'web', 'catalogue');
const readJson = (file) => JSON.parse(fs.readFileSync(path.join(CATALOGUE, file), 'utf8'));

/** A visitor at the keyboard: physical keys and times only. */
function visitor({ applyOps }, emulator, plan) {
	let now = 1000;
	let state = { value: '', start: 0, end: 0 };
	const rest = [];
	const apply = (ops) => {
		const result = applyOps(state, ops);
		state = result.state;
		rest.push(...result.rest);
	};
	const down = (code, held = {}) =>
		apply(emulator.keydown({ code, at: (now += 60), repeat: false, ...held }));
	const up = (code) => apply(emulator.keyup({ code, at: (now += 80) }));
	return {
		tap: (code) => (down(code), up(code)),
		hold(code, under) {
			down(code);
			apply(emulator.tick((now += 400)));
			under();
			up(code);
		},
		type(text) {
			const steps = plan(text);
			assert.ok(steps, `the layout types ${text}`);
			for (const { key, mods } of steps) {
				down(key, { shift: mods.includes('shift'), option: mods.includes('altgr') });
				up(key);
			}
		},
		get text() {
			return state.value;
		},
		rest
	};
}

/** What the page says to try, on the layout it starts with. */
function tryWhatThePageSays(open, OPS) {
	let { visitor: v, model } = open(START);
	assert.ok(model.keys.KeyA.base.text, 'the board has the layout to draw');
	v.type('asap★');
	assert.equal(v.text.trim(), 'as soon as possible', 'an abbreviation expands');
	v.tap('Backspace');
	assert.match(v.text, /^asap/, 'Backspace right after gives back what was typed');
	({ visitor: v } = open(START));
	v.type('cof★ee');
	assert.equal(v.text, 'coffee', 'the ★ key repeats a letter inside a word');
	({ visitor: v } = open(START));
	v.type('a');
	v.tap('CapsLock');
	assert.equal(v.text, 'a\n', 'Caps Lock tapped is Enter');
	v.hold('CapsLock', () => v.type('c'));
	assert.equal(v.text, 'a\n', 'Caps Lock held types nothing');
	assert.ok(
		v.rest.some((op) => op.op === OPS.SHORTCUT && op.mods.includes('ctrl')),
		'Caps Lock held is Ctrl'
	);
}

/** Turned off, a feature is not there, and every layout of the registry opens. */
function turnFeaturesOff(open, engine, layouts) {
	const { visitor: v } = open(START, []);
	v.type('asap★');
	assert.equal(v.text, 'asap★');
	assert.throws(
		() =>
			engine.createPlayground({
				entry: layouts.catalogueEntry(START),
				text: fs.readFileSync(path.join(LAYOUTS, layouts.catalogueEntry(START).file), 'utf8'),
				features: new Set(['hotstrings'])
			}),
		/not loaded/
	);
	for (const { id } of layouts.CATALOGUE) open(id);
}

/** Tab always leaves the field; a real chord is the browser's, AltGr is the layout's. */
function keepKeysForTheBrowser({ browserKeeps }) {
	const event = (props, altgr = false) => ({
		code: 'KeyA',
		ctrlKey: false,
		metaKey: false,
		getModifierState: () => altgr,
		...props
	});
	assert.equal(browserKeeps(event({ code: 'Tab' })), true);
	assert.equal(browserKeeps(event({ ctrlKey: true })), true);
	assert.equal(browserKeeps(event({ ctrlKey: true }, true)), false);
	assert.equal(browserKeeps(event({})), false);
}

async function main() {
	const { createServer } = await import('vite');
	const server = await createServer({
		configFile: false,
		root: repoPaths.REPO_ROOT,
		logLevel: 'error',
		appType: 'custom',
		optimizeDeps: { noDiscovery: true },
		server: { middlewareMode: true, hmr: false, ws: false, watch: null },
		resolve: { alias: aliases() }
	});
	try {
		const engine = await server.ssrLoadModule(
			repoPaths.abs('site', 'lib', 'islands', 'playground', 'engine.js')
		);
		const layouts = await server.ssrLoadModule('@ergopti/layouts');
		const field = await server.ssrLoadModule('@ergopti/emulator');
		const hotstrings = await engine.loadAbbreviations('en', async (file) => readJson(file));
		const open = (id, features = engine.FEATURES) => {
			const entry = layouts.catalogueEntry(id);
			const text = fs.readFileSync(path.join(LAYOUTS, entry.file), 'utf8');
			const { emulator, model } = engine.createPlayground({
				entry,
				text,
				features: new Set(features),
				hotstrings
			});
			const plan = field.textPlanner(
				layouts.compileLayout(text, entry.keycode_convention),
				(code) => code
			);
			return { visitor: visitor(field, emulator, plan), model };
		};

		tryWhatThePageSays(open, field.OPS);
		turnFeaturesOff(open, engine, layouts);
		keepKeysForTheBrowser(engine);
	} finally {
		await server.close();
	}
	console.log('test-site-playground: OK');
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
