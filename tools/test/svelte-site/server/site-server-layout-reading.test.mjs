// tools/test/svelte-site/server/site-server-layout-reading.test.mjs

/**
 * ==============================================================================
 * MODULE: Layout Keys Reading Behavior
 * DESCRIPTION:
 * Runs lib/server/layout-keys.server.js over layouts written here: the files it
 * reads, the letters and symbols it finds on their keys and where they are.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

const BOARD = [
	{ code: 'Digit1', y: 0, hand: 'left' },
	{ code: 'KeyQ', y: 1, hand: 'left' },
	{ code: 'KeyA', y: 2, hand: 'left' },
	{ code: 'KeyZ', y: 3, hand: 'right' },
	{ code: 'Space', y: 4, hand: 'right' }
];
const drawn = [];
const read = [];

const load = () =>
	loadServerModule('layout-keys.server.js', {
		'node:fs': {
			readFileSync: (path, encoding) => {
				read.push([path, encoding]);
				return `text of ${path}`;
			}
		},
		'@ergopti/keyviz': {
			getGeometry: (id) => ({ id, keys: BOARD }),
			parseKeylayout: (text, options) => ({ text, ...options }),
			buildViewModel: (model, geometry, layers) => ({ model, geometry: geometry.id, layers }),
			renderSvg: (view, options) => {
				drawn.push({ view, options });
				return '<svg role="x" width="1">';
			}
		},
		'../keyboard/referenceLayouts.js': {
			REFERENCE_CONVENTION: 'ansi',
			referenceFile: (id) => `${id}.ref`
		},
		'../keyboard/siteGeometry.js': { SITE_GEOMETRY: 'site' },
		'./driver-files.server.js': { repoPaths: { abs: (...parts) => parts.join('/') } }
	});

test('the keys, layers and symbols the pages count', async () => {
	const keys = await load();
	assert.deepEqual(keys.HOME_KEYS, [
		'KeyA',
		'KeyS',
		'KeyD',
		'KeyF',
		'KeyJ',
		'KeyK',
		'KeyL',
		'Semicolon'
	]);
	assert.deepEqual([...keys.LAYERS], ['base', 'shift', 'option']);
	assert.equal(keys.CODE_SYMBOLS.join(''), '{}[]()<>/\\|&*+-=_;:"\'#@$%^~!?`.,');
	assert.equal(keys.CODE_SYMBOLS.length, 32);
	assert.equal(keys.DIGITS, '0123456789');
});

test('a layout is read from the registry, a usual one from the generated files', async () => {
	const { registryLayout, referenceLayout } = await load();
	const file = 'layouts.registry/abc/abc.keylayout';
	assert.deepEqual(registryLayout('abc'), { text: `text of ${file}`, convention: 'iso' });
	assert.deepEqual(read.at(-1), [file, 'utf8']);
	assert.equal(registryLayout('abc', 'ansi').convention, 'ansi', 'as its registry declares it');
	const usual = 'layouts.reference/azerty.ref';
	assert.deepEqual(referenceLayout('azerty'), { text: `text of ${usual}`, convention: 'ansi' });
	assert.deepEqual(read.at(-1), [usual, 'utf8']);
});

test('measured keys make a model of one layer, dead keys included', async () => {
	const { modelOfKeys } = await load();
	assert.deepEqual(modelOfKeys('N', { KeyA: 'a', KeyB: { dead: '^' } }), {
		name: 'N',
		convention: 'iso',
		layers: ['base'],
		combinations: {},
		deadKeys: {},
		unmappedCodes: [],
		keys: {
			KeyA: { base: { kind: 'text', text: 'a' } },
			KeyB: { base: { kind: 'dead', state: 'dead', terminator: '^' } }
		}
	});
});

test('each letter is on the first key that types it alone', async () => {
	const { letterKeys, sharedLetters } = await load();
	const base = (text) => ({ base: { text } });
	const model = {
		keys: {
			K1: base('a'),
			K2: base('b'),
			K3: base('a'),
			K4: base('ab'),
			K5: base('é'),
			K6: base('1a'),
			K7: base('a1'),
			K8: base('C'),
			K9: {},
			K10: base(undefined),
			K11: { base: { kind: 'dead' } }
		}
	};
	const letters = letterKeys(model);
	assert.deepEqual(
		[...letters],
		[
			['a', 'K1'],
			['b', 'K2']
		]
	);
	const other = new Map([
		['a', 'K1'],
		['b', 'K3'],
		['c', 'K1']
	]);
	assert.deepEqual(sharedLetters(letters, other), ['a']);
});

test('a character is typed by the simplest layer that has it', async () => {
	const { wayToType } = await load();
	const model = {
		keys: {
			K1: { option: { text: 'x' }, base: { text: 'a' } },
			K2: { base: { text: 'x' }, shift: { text: 'y' } },
			K3: { option: { text: 'z' } },
			K4: {}
		}
	};
	assert.deepEqual(wayToType(model, 'x'), { layer: 'base', code: 'K2' });
	assert.deepEqual(wayToType(model, 'y'), { layer: 'shift', code: 'K2' });
	assert.deepEqual(wayToType(model, 'z'), { layer: 'option', code: 'K3' });
	assert.equal(wayToType(model, 'w'), null);
});

test('the hand and the rows of a drawn key', async () => {
	const { handOf, isOnLetterRows } = await load();
	assert.equal(handOf('KeyA'), 'left');
	assert.equal(handOf('KeyZ'), 'right');
	assert.throws(() => handOf('Nope'), new Error('layout keys: the drawn keyboard has no key Nope'));
	assert.deepEqual(
		BOARD.map(({ code }) => isOnLetterRows(code)),
		[false, true, true, true, false]
	);
});

test('a still drawing is drawn on the site’s keyboard, its keys as images', async () => {
	const { stillBoard } = await load();
	const svg = stillBoard('model', { single: 'base' }, 'mine');
	assert.equal(svg, '<svg aria-hidden="true" focusable="false" width="1">');
	assert.deepEqual(drawn.at(-1), {
		view: { model: 'model', geometry: 'site', layers: { single: 'base' } },
		options: { keyRole: 'img', id: 'mine' }
	});
});
