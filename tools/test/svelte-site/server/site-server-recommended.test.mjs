// tools/test/svelte-site/server/site-server-recommended.test.mjs

/**
 * ==============================================================================
 * MODULE: Recommended Settings Behavior
 * DESCRIPTION:
 * Runs lib/server/recommended.server.js over settings files written here: the
 * double-role keys, the navigation layer, the gestures and the refusals.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

/** The layer of one system: its digits and wheel, then what else it holds. */
const digits = (value) =>
	Object.fromEntries(Array.from({ length: 10 }, (_, i) => [`Digit${(i + 1) % 10}`, value(i + 1)]));
const wheel = { WheelUp: 'vol_up', WheelDown: 'vol_down' };
const layer = () => ({
	windows: { ...digits((n) => `repeat_count:${n}`), ...wheel },
	linux: { ...digits((n) => `repeat_count:${n}`), ...wheel },
	macos: { ...digits((n) => `keystroke:F${n}`), ...wheel },
	all: { KeyA: 'copy', KeyB: 'keystroke:F13', KeyC: 'go', KeyD: 'sign' }
});

const settings = (nav = layer()) => ({
	'/repo/tap_hold/data/defaults.toml': {
		tap_hold: {
			catalog: {
				keys: [
					{ linux: 'caps', hs: 'mcaps' },
					{ linux: 'alt', hs: 'malt' },
					{ linux: 'gone', hs: 'mgone' },
					{ linux: 'shift', hs: 'mshift' }
				]
			},
			keys: {
				caps: { tap_action: 'enter', tap_action_2: 'lock', hold_layer: 'nav' },
				alt: { hold_modifier: 'ctrl' },
				shift: { tap_action: 'tab', hold_modifier: 'shift', hold_layer: 'sym' }
			}
		},
		hs_tap_hold: {
			mcaps: { tap: 'escape', tap_action_2: 'word', hold: 'cmd' },
			malt: { tap: 'none', hold: 'none' },
			mshift: { tap: 'none', hold: 'fn' },
			mgone: undefined
		}
	},
	'/repo/layouts/data/layers.recommended.toml': { layers: { nav } },
	'/repo/layouts/data/layer_actions.toml': { actions: { copy: {}, go: {}, sign: { sign: 'S!' } } },
	'/repo/catalog/settings/manifest.toml': {
		features: {
			gestures: [
				{ id: 'tap3', type: 'action', recommended_per_platform: { ahk: 'copy', hs: 'go' } },
				{ id: 'swipe_horiz', type: 'action', recommended_per_platform: { ahk: 'copy' } },
				{ id: 'swipe_horiz_back', type: 'action', recommended_per_platform: { linux: 'go' } },
				{ id: 'toggle', type: 'switch', recommended_per_platform: { ahk: 'copy' } },
				{ id: 'idle', type: 'action', recommended_per_platform: { ahk: 'none' } },
				{ id: 'bare', type: 'action' },
				{ id: 'mac_only', type: 'action', recommended_per_platform: { hs: 'go' } }
			]
		}
	}
});

const WORDS = {
	'sg_actions.copy': "📋 ⌘ Copy d'ici",
	'layer_short.copy': 'copy',
	'layer_actions.go': '→ Go on',
	'layer_short.go': 'go',
	'sg_actions.go': undefined,
	'sg_actions.sign': 'x Signed',
	'layer_short.sign': 'sg'
};

const boards = [];
const load = (files = settings(), words = WORDS) =>
	loadServerModule('recommended.server.js', {
		'node:fs': {
			readFileSync: (path, encoding) => `${encoding === 'utf8' ? '' : 'bytes:'}${path}`
		},
		'node:path': { resolve: (...parts) => parts.join('/') },
		'smol-toml': { parse: (path) => files[path] },
		'../i18n/index.js': { translator: (language) => ({ t: (key) => `${language}:${key}` }) },
		'./driver-files.server.js': {
			readLocale: (language) => (['en', 'fr'].includes(language) ? words : {}),
			repoPaths: {
				abs: (key, file) =>
					key === 'ergoptia.shared' ? '/repo' : `/repo/${key.split('.').pop()}/${file}`
			}
		},
		'./layouts.server.js': {
			actionBoard: (language, id, actions) => {
				boards.push({ language, id, actions });
				return { svg: '<svg/>', layout: 'azerty', letters: { KeyA: 'Q', KeyB: '' } };
			}
		}
	});

test('the double-role keys, Windows and Linux then the Mac, in the menu’s order', async () => {
	const { tapHolds } = await load();
	assert.deepEqual(tapHolds(), [
		{
			id: 'pc',
			rows: [
				{ key: 'caps', tap: 'enter', twice: 'lock', hold: 'nav' },
				{ key: 'alt', tap: 'none', twice: 'none', hold: 'ctrl' },
				{ key: 'shift', tap: 'tab', twice: 'none', hold: 'sym' }
			]
		},
		{
			id: 'mac',
			rows: [
				{ key: 'mcaps', tap: 'escape', twice: 'word', hold: 'cmd' },
				{ key: 'mshift', tap: 'none', twice: 'none', hold: 'fn' }
			]
		}
	]);
	const files = settings();
	files['/repo/tap_hold/data/defaults.toml'].hs_tap_hold.malt = { tap: 'a', hold: 'none' };
	assert.equal((await load(files)).tapHolds()[1].rows[1].key, 'malt');
});

test('the navigation layer names what each key runs', async () => {
	const { navigationLayer } = await load();
	assert.deepEqual(navigationLayer('fr'), {
		svg: '<svg/>',
		layout: 'azerty',
		rows: [
			{ key: 'Q', action: 'Copy d’ici' },
			{ key: 'KeyB', action: 'F13' }
		]
	});
	assert.deepEqual(boards.at(-1), {
		language: 'fr',
		id: 'navigation',
		actions: {
			KeyA: { sign: '📋⌘', words: 'copy', name: 'Copy d’ici' },
			KeyB: { sign: '⌨', words: 'F13', name: 'F13' },
			KeyC: { sign: '→', words: 'go', name: 'Go on' },
			KeyD: { sign: 'S!', words: 'sg', name: 'Signed' }
		}
	});
	navigationLayer();
	assert.equal(boards.at(-1).language, 'en');
});

test('an action of the layer without its two names stops the build', async () => {
	for (const missing of ['sg_actions.copy', 'layer_short.copy']) {
		const { navigationLayer } = await load(settings(), { ...WORDS, [missing]: undefined });
		assert.throws(
			() => navigationLayer('en'),
			new Error('recommended: no words for the action copy')
		);
	}
});

test('a keystroke is a function key alone', async () => {
	for (const value of ['keystroke:F1x', 'xkeystroke:F1', 'keystroke:F']) {
		const nav = layer();
		nav.all = { KeyA: value };
		const { navigationLayer } = await load(settings(nav));
		assert.throws(
			() => navigationLayer('en'),
			new Error(`recommended: no words for the action ${value}`)
		);
	}
});

test('the build stops when the digits or the wheel change', async () => {
	const changes = [
		(nav) => (nav.windows.Digit3 = 'repeat_count:4'),
		(nav) => (nav.linux.Digit0 = 'repeat_count:0'),
		(nav) => (nav.macos.Digit9 = 'keystroke:F8'),
		(nav) => (nav.windows.WheelUp = 'vol_down'),
		(nav) => (nav.linux.WheelDown = 'vol_up'),
		(nav) => (nav.macos.WheelUp = 'x'),
		(nav) => (nav.macos.WheelDown = 'x')
	];
	for (const change of changes) {
		const nav = layer();
		change(nav);
		const { navigationLayer } = await load(settings(nav));
		assert.throws(
			() => navigationLayer('en'),
			new Error('recommended: the digits or the wheel of the layer changed'),
			String(change)
		);
	}
});

test('the gestures with an action of their own, by system', async () => {
	const { recommendedGestures } = await load();
	const gesture = (id, windows, macos, linux) => ({
		id,
		name: `fr:keys.gestures.names.${id}`,
		windows,
		macos,
		linux
	});
	const words = { ...WORDS, 'sg_actions.go': '→ Go on' };
	const listed = (await load(settings(), words)).recommendedGestures('fr');
	assert.deepEqual(listed, [
		gesture('tap3', 'Copy d’ici', 'Go on', null),
		gesture('swipe_horiz_back', null, null, 'Go on'),
		gesture('mac_only', null, 'Go on', null)
	]);
	assert.throws(() => recommendedGestures('fr'), new Error('recommended: no name for go'));
	const all = await load(settings(), words);
	assert.equal(all.recommendedGestures()[0].name, 'en:keys.gestures.names.tap3');
});
