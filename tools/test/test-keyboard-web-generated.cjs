// tools/test/test-keyboard-web-generated.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Web Projection Drift Gate
 * DESCRIPTION:
 * Holds @ergopti/keyboard-web's generated files to their sources:
 *   1. each file equals what its generator builds now (no hand edit, no stale
 *      projection after a source change);
 *   2. nav_layers.js equals, key for key, what {tools.lib}/layouts/keymap-layers.cjs
 *      returns for layers.recommended.toml on each OS;
 *   3. every action label key equals the layer editor's (layer_data.js);
 *   4. text_rules.js holds the analyzer's two functions verbatim and they
 *      answer as the analyzer does.
 *
 * WHY:
 * The browser reads a projection instead of the TOML, Lua and classic scripts
 * the drivers and the Studio read. A projection that drifts would show the
 * visitor a layer, a delimiter or a magic key no driver has.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { pathToFileURL } = require('node:url');
const { test } = require('node:test');
const repoPaths = require('../lib/repo-paths.cjs');
const Layers = require('../lib/layouts/keymap-layers.cjs');
const rulesGenerator = require('../build/site/gen-keyboard-web-rules.cjs');
const layersGenerator = require('../build/site/gen-keyboard-web-layers.cjs');

// ============================
// ======= 1/ Fixtures ========
// ============================

const LAYER_DATA = repoPaths.abs('editor', '_generated', 'layer_editor', 'layer_data.js');
const TYPING = repoPaths.abs('analyzer', 'src', 'common', 'shortcut_typing', 'shortcut_typing.js');

// ============================
// ======= 2/ Checks ==========
// ============================

test('each generated file equals its generator output', () => {
	for (const generator of [rulesGenerator, layersGenerator])
		for (const [out, text] of Object.entries(generator.build()))
			assert.equal(fs.readFileSync(out, 'utf8'), text, `${out} is stale: run its generator`);
});

test('the navigation projection is the reference loader result on every OS', async () => {
	const { NAV_LAYERS } = await import(pathToFileURL(layersGenerator.OUT).href);
	const ctx = Layers.loadContext();
	const text = fs.readFileSync(Layers.RECOMMENDED_PATH, 'utf8');
	assert.deepEqual(NAV_LAYERS.platforms, ctx.platforms);
	for (const os of ctx.platforms) {
		const result = Layers.loadLayers(text, os, ctx);
		assert.equal(result.ok, true, os);
		assert.deepEqual(Object.keys(NAV_LAYERS.layers[os]).sort(), Object.keys(result.layers).sort());
		for (const [layerId, bindings] of Object.entries(result.layers)) {
			const projected = NAV_LAYERS.layers[os][layerId];
			assert.deepEqual(Object.keys(projected).sort(), Object.keys(bindings).sort(), os);
			for (const [code, resolution] of Object.entries(bindings)) {
				const { canonical, ...rest } = projected[code];
				assert.deepEqual(rest, resolution, `${os} ${code}`);
				assert.equal(canonical, Layers.formatResolution(resolution), `${os} ${code}`);
			}
		}
	}
});

test('every action label key is the layer editor one', async () => {
	const { NAV_LAYERS } = await import(pathToFileURL(layersGenerator.OUT).href);
	const context = vm.createContext({});
	vm.runInContext(
		`${fs.readFileSync(LAYER_DATA, 'utf8')}\nthis.data = LAYER_EDITOR_DATA;`,
		context
	);
	const editor = context.data.actions;
	assert.deepEqual(Object.keys(NAV_LAYERS.actions).sort(), Object.keys(editor).sort());
	for (const [id, action] of Object.entries(NAV_LAYERS.actions)) {
		assert.equal(action.label_key, editor[id].label_key, id);
		assert.equal(action.repeatable, editor[id].repeatable, id);
	}
});

test('the text rules are the analyzer functions and answer as it does', async () => {
	const typing = require(TYPING);
	const rules = await import(pathToFileURL(rulesGenerator.OUT_RULES).href);
	const flat = (fn) => fn.toString().replace(/\s+/g, ' ');
	assert.equal(flat(rules.isHotstringWordChar), flat(typing.isWordChar));
	assert.equal(flat(rules.layoutMagicChar), flat(typing.layoutMagicChar));
	for (const c of [
		'a',
		'Z',
		'0',
		'_',
		'@',
		'é',
		'★',
		'’',
		' ',
		'\n',
		'-',
		"'",
		'(',
		'',
		'ab',
		...typing.QUOTE_WORD_BOUNDARIES
	])
		assert.equal(rules.isHotstringWordChar(c), typing.isWordChar(c), JSON.stringify(c));
});
