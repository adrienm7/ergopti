// tools/test/test-mutation-remap-configs.cjs

/**
 * ==============================================================================
 * MODULE: keyd, PowerToys, xremap and AutoHotkey Remap Import Check
 * DESCRIPTION:
 * What a keyd or xremap configuration, a PowerToys export or an AutoHotkey
 * script shows in the import: each remap, shortcut and macro, the line it
 * comes from and nothing for comments or hotstrings.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Remap, catalog, plain, same, source } = require('./support/mutation-import-plan.cjs');

const read = (name, text, format) => Remap.parse(source({ [name]: text }), catalog, format).items;
const fields = (item) =>
	plain([item.key, item.tap ?? null, item.hold ?? null, item.kind, item.where]);
const score = (name, text) =>
	plain(Remap.detect(source({ [name]: text })).map((found) => [found.id, found.score]));

// ====================================
// ======= 1/ keyd ====================
// ====================================

{
	const items = read(
		'k.conf',
		[
			'stray = a',
			'[ids]',
			'0000:0001 = x',
			'[global]',
			'macro_timeout = 1',
			' [main] # the layer',
			'capslock = overload(control, esc) # nav',
			'a = overloadt(shift+alt, b, 200)',
			'c = overloadt2(meta, d, 200)',
			'e = lettermod(altgr, f, 1, 2)',
			'g = layer(nav)',
			'h = layer(shift+nav)',
			'i = oneshot(shift)',
			'j = oneshot(control)',
			'k = macro(a b)',
			'# l = m',
			'm+n = esc',
			'[nav:C]',
			'o = left',
			'not a pair',
			'capslock = x'
		].join('\r\n'),
		'keyd'
	);
	same(items.map(fields), [
		['stray', null, null, 'shortcut', 'k.conf:1'],
		['caps_lock', 'escape', { modifiers: ['ctrl'] }, 'tap_hold', 'k.conf:7'],
		['a', 'b', { modifiers: ['shift', 'alt'] }, 'tap_hold', 'k.conf:8'],
		['c', 'd', { modifiers: ['win'] }, 'tap_hold', 'k.conf:9'],
		['e', 'f', { modifiers: ['alt_gr'] }, 'tap_hold', 'k.conf:10'],
		['g', null, { layer: 'nav' }, 'tap_hold', 'k.conf:11'],
		['h', null, { layer: 'shift+nav' }, 'tap_hold', 'k.conf:12'],
		['i', 'one_shot_shift', null, 'remap', 'k.conf:13'],
		['j', null, null, 'macro', 'k.conf:14'],
		['k', null, null, 'macro', 'k.conf:15'],
		['m+n', null, null, 'combo', 'k.conf:17'],
		['o', null, null, 'shortcut', 'k.conf:19'],
		['caps_lock', null, null, 'shortcut', 'k.conf:21']
	]);
	assert.equal(items[0].label, '');
	assert.equal(items.at(-1).label, 'nav:C');
	same(score('k.conf', '  [ids]\n*\n [main]\n'), [['keyd', 0.97]]);
	same(score('k.conf', '[ids]'), []);
	same(score('k.conf', '[main]'), []);
}

// ====================================
// ======= 2/ PowerToys ===============
// ====================================

{
	const items = read(
		'p.json',
		JSON.stringify({
			remapKeys: {
				inProcess: [
					{ originalKeys: '20', newRemapKeys: '27' },
					{ originalKeys: '20', newRemapKeys: '0' },
					{ originalKeys: '20', newRemapKeys: '17;65' },
					{ originalKeys: '20', unicodeText: 'é' },
					{ originalKeys: '20' }
				]
			},
			remapShortcuts: {
				global: [{ originalKeys: '17;67', newRemapKeys: '86' }],
				appSpecific: [{ originalKeys: '18;9', targetApp: 'x.exe' }, {}]
			}
		}),
		'powertoys'
	);
	same(items.map(fields), [
		['caps_lock', 'escape', null, 'remap', 'p.json#remapKeys1'],
		['caps_lock', 'none', null, 'remap', 'p.json#remapKeys2'],
		['caps_lock', null, null, 'macro', 'p.json#remapKeys3'],
		['caps_lock', null, null, 'macro', 'p.json#remapKeys4'],
		['caps_lock', 'vk', null, 'remap', 'p.json#remapKeys5'],
		['left_ctrl+c', null, null, 'shortcut', 'p.json#remapShortcuts1'],
		['left_alt+tab', null, null, 'shortcut', 'p.json#remapShortcuts2'],
		['vk', null, null, 'shortcut', 'p.json#remapShortcuts3']
	]);
	same(
		items.slice(5, 7).map((item) => item.reason),
		['shortcut', 'app_specific']
	);
	same(read('p.json', '{}', 'powertoys'), []);
	const [broken] = read('p.json', 'nonsense', 'powertoys');
	same([broken.key, broken.reason, broken.where], [null, 'unreadable', 'p.json']);
	same(score('p.json', '{"remapKeys": {}, "remapShortcuts" : {}}'), [['powertoys', 0.99]]);
	same(score('p.json', '{"remapKeys": {}}'), []);
	same(score('p.json', '{"remapShortcuts": {}}'), []);
}

// ====================================
// ======= 3/ xremap ==================
// ====================================

{
	const items = read(
		'c.yml',
		`modmap:
  - remap:
      KEY_CAPSLOCK: KEY_ESC
      a: [KEY_B]
      c: { held: leftshift, alone: tab }
      d: { held: [leftctrl, leftalt], alone: [esc] }
      e: { held: [nav], alone: [a, b] }
      f: { held: [leftctrl, nav], alone: enter }
  - application: { only: Code }
    remap: { g: h }
  - window: { only: x }
    remap: { i: j }
  - {}
keymap:
  - remap: { C-a: home }
  - {}
`,
		'xremap'
	);
	same(items.map(fields), [
		['caps_lock', 'escape', null, 'remap', 'c.yml#modmap1:KEY_CAPSLOCK'],
		['a', 'b', null, 'remap', 'c.yml#modmap1:a'],
		['c', 'tab', { modifiers: ['shift'] }, 'tap_hold', 'c.yml#modmap1:c'],
		['d', 'escape', { modifiers: ['ctrl', 'alt'] }, 'tap_hold', 'c.yml#modmap1:d'],
		['e', 'macro', { layer: 'nav' }, 'tap_hold', 'c.yml#modmap1:e'],
		['f', 'enter', { layer: 'leftctrl+nav' }, 'tap_hold', 'c.yml#modmap1:f'],
		['g', null, null, 'tap_hold', 'c.yml#modmap2:g'],
		['i', null, null, 'tap_hold', 'c.yml#modmap3:i'],
		['C-a', null, null, 'shortcut', 'c.yml#keymap1:C-a']
	]);
	same(
		items.slice(6, 8).map((item) => item.reason),
		['app_specific', 'app_specific']
	);
	same(read('c.yml', '', 'xremap'), []);
	same(read('c.yml', 'modmap: []', 'xremap'), []);
	const [broken] = read('c.yml', 'a: [', 'xremap');
	same([broken.key, broken.reason, broken.where], [null, 'unreadable', 'c.yml']);
	same(score('c.yml', 'modmap:\n  - remap : {}'), [['xremap', 0.95]]);
	same(score('c.yml', 'keymap:\n  - remap: {}'), [['xremap', 0.95]]);
	same(score('c.yml', 'modmap: []'), []);
	same(score('c.yml', 'remap: {}'), []);
}

// ====================================
// ======= 4/ AutoHotkey ==============
// ====================================

{
	const items = read(
		'a.ahk',
		[
			':*:btw::by the way',
			'CapsLock::Esc ; comment',
			'<^a::b',
			'^!b::c',
			'~$*c up::d',
			'e::Send("x")',
			'f::',
			'; g::h'
		].join('\r\n'),
		'autohotkey_remaps'
	);
	same(items.map(fields), [
		['caps_lock', 'escape', null, 'remap', 'a.ahk:2'],
		['a', null, null, 'shortcut', 'a.ahk:3'],
		['b', null, null, 'shortcut', 'a.ahk:4'],
		['c', 'd', null, 'remap', 'a.ahk:5'],
		['e', null, null, 'macro', 'a.ahk:6'],
		['f', null, null, 'macro', 'a.ahk:7']
	]);
	same(score('a.ahk', 'x\n  ~^a::b'), [['autohotkey_remaps', 0.8]]);
	same(score('a.ah2', 'a::b'), [['autohotkey_remaps', 0.8]]);
	same(score('a.txt', 'a::b'), []);
	same(score('a.ahk', '::btw::x'), []);
}

console.log('remap import keyd, PowerToys, xremap and AutoHotkey: OK');
