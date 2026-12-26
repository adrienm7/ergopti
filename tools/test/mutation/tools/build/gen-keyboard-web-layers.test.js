// tools/test/mutation/tools/build/gen-keyboard-web-layers.test.js

/**
 * ==============================================================================
 * MODULE: Keyboard Web Navigation Layer Generator Tests
 * DESCRIPTION:
 * The generator over a fake layer loader: what it asks the loader for, the
 * module byte for byte with one binding per line, both refusals and the
 * command line's write.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const repoPaths = require('#paths');
const { load } = require('./lib/load-source.cjs');
const { fakeFs, fakeRepoPaths } = require('./lib/fake-tree.cjs');

const NAME = 'gen-keyboard-web-layers.cjs';
const DIR = '/repo/packages/features/keyboard-web/_generated/web';
const OUT = `${DIR}/nav_layers.js`;
const OUT_REL = repoPaths.rel('packages', 'features/keyboard-web/_generated/web/nav_layers.js');

const VOCABULARY = {
	editor: { groups: ['move', 'edit'] },
	actions: {
		left: { group: 'move', repeatable: true },
		copy: { group: 'edit', catalogue: true },
		cut: { group: 'edit', catalogue: 'yes', repeatable: 1 }
	}
};
const BINDINGS = {
	nav: { KeyA: { kind: 'action', id: 'left' }, KeyB: { kind: 'key', key: 'b' } },
	sym: { KeyC: { kind: 'text', text: 'c' } }
};

/**
 * Loads the generator with a fake loader.
 * @param {object} [over] vocabulary, layers(os), platforms.
 * @param {object} [options] Loader options.
 */
function generator(over = {}, options = {}) {
	const fs = fakeFs({ '/r/recommended.toml': 'RECOMMENDED' });
	const asked = [];
	const context = {
		platforms: over.platforms || ['windows', 'linux'],
		vocabulary: over.vocabulary || VOCABULARY
	};
	const Layers = {
		RECOMMENDED_PATH: '/r/recommended.toml',
		VOCABULARY_PATH: '/repo/data/vocabulary.toml',
		REGISTRY_PATH: '/repo/data/registry.json',
		loadContext: () => context,
		loadLayers: (text, os, ctx) => {
			asked.push([text, os, ctx === context]);
			return over.load
				? over.load(os)
				: { ok: true, layers: os === 'linux' ? { nav: {} } : BINDINGS };
		},
		errorSignature: (error) => `<${error}>`,
		formatResolution: (resolution) => `!${resolution.kind}`
	};
	const loaded = load(NAME, {
		...options,
		modules: {
			fs,
			'../../lib/repo-paths.cjs': fakeRepoPaths,
			'../../lib/layouts/keymap-layers.cjs': Layers
		}
	});
	return { ...loaded, fs, asked, api: loaded.exports };
}

const ACTIONS = {
	left: { group: 'move', label_key: 'layer_actions.left', repeatable: true },
	copy: { group: 'edit', label_key: 'sg_actions.copy', repeatable: false },
	cut: { group: 'edit', label_key: 'layer_actions.cut', repeatable: false }
};
const PROJECTION = {
	platforms: ['windows', 'linux'],
	groups: ['move', 'edit'],
	actions: ACTIONS,
	layers: {
		windows: {
			nav: {
				KeyA: { canonical: '!action', kind: 'action', id: 'left' },
				KeyB: { canonical: '!key', kind: 'key', key: 'b' }
			},
			sym: { KeyC: { canonical: '!text', kind: 'text', text: 'c' } }
		},
		linux: { nav: {} }
	}
};

const TEXT = [
	`// ${OUT_REL}`,
	'',
	'// ==========================================',
	'// AUTO-GENERATED — do not edit manually',
	'// Source: ../r/recommended.toml',
	'// Source: data/vocabulary.toml',
	'// Source: data/registry.json',
	`// Run: node tools.build/site/${NAME}`,
	'// ==========================================',
	'',
	'// The recommended layers per OS as tools.lib/layouts/keymap-layers.cjs resolves them:',
	'// layers.<os>.<layer>.<KeyboardEvent.code> = { canonical, kind, ... }.',
	'export const NAV_LAYERS = {',
	'\t"platforms": [\n\t\t"windows",\n\t\t"linux"\n\t],',
	'\t"groups": [\n\t\t"move",\n\t\t"edit"\n\t],',
	`\t"actions": ${JSON.stringify(ACTIONS, null, '\t').replace(/\n/g, '\n\t')},`,
	'\t"layers": {',
	'\t\t"windows": {',
	'\t\t\t"nav": {',
	'\t\t\t\t"KeyA": {"canonical":"!action","kind":"action","id":"left"},',
	'\t\t\t\t"KeyB": {"canonical":"!key","kind":"key","key":"b"}',
	'\t\t\t},',
	'\t\t\t"sym": {',
	'\t\t\t\t"KeyC": {"canonical":"!text","kind":"text","text":"c"}',
	'\t\t\t}',
	'\t\t},',
	'\t\t"linux": {',
	'\t\t\t"nav": {\n\n\t\t\t}',
	'\t\t}',
	'\t}',
	'};',
	''
].join('\n');

test('project resolves the recommended file once per platform', () => {
	const { api, asked } = generator();
	assert.deepEqual(api.project(), PROJECTION);
	assert.deepEqual(asked, [
		['RECOMMENDED', 'windows', true],
		['RECOMMENDED', 'linux', true]
	]);
});

test('build renders one binding per line', () => {
	const { api, fs } = generator();
	assert.equal(api.OUT, OUT);
	assert.deepEqual(api.build(), { [OUT]: TEXT });
	assert.deepEqual(fs.ops, []);
});

test('a layer file with errors stops the build, naming the OS and every error', () => {
	const { api } = generator({
		load: (os) => (os === 'linux' ? { ok: false, errors: ['a', 'b'] } : { ok: true, layers: {} })
	});
	assert.throws(() => api.project(), {
		message: 'layers.recommended.toml does not load on linux: <a>, <b>'
	});
});

test('an action of an undeclared group stops the build', () => {
	const vocabulary = { editor: { groups: ['move'] }, actions: { x: { group: 'gone' } } };
	assert.throws(() => generator({ vocabulary }).api.project(), {
		message: '[actions.x].group "gone" is not declared'
	});
});

test('the command line writes the module, loading alone does not', () => {
	assert.deepEqual(generator().fs.ops, []);
	const { fs, console } = generator({}, { main: true });
	assert.deepEqual(fs.ops, [
		['mkdir', DIR, { recursive: true }],
		['write', OUT, 'utf8']
	]);
	assert.equal(fs.files.get(OUT), TEXT);
	assert.deepEqual(console.logs, [`[gen] ${OUT_REL}`]);
});
