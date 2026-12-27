// tools/test/test-mutation-remap-kanata.cjs

/**
 * ==============================================================================
 * MODULE: Kanata and KMonad Remap Import Check
 * DESCRIPTION:
 * What a Kanata or KMonad configuration shows in the import: each tap-hold,
 * layer and remap of its first layer, the chords it cannot reproduce, and
 * nothing for a key left as it is.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Remap, catalog, plain, same, source } = require('./support/mutation-import-plan.cjs');

const read = (text, format = 'kanata') =>
	Remap.parse(source({ 'k.kbd': text }), catalog, format).items;

/** The items of a layer mapping the keys f1, f2… to the actions. */
const layerOf = (actions, extra = '') =>
	read(
		`${extra}(defsrc ${actions.map((_, index) => `f${index + 1}`).join(' ')})
(deflayer base ${actions.join(' ')})`
	);

const fields = (item) => plain([item.tap ?? null, item.hold ?? null, item.kind]);

// ====================================
// ======= 1/ Actions =================
// ====================================

{
	const items = layerOf(['XX', 'spc', 'z', '(layer-while-held nav)', '(layer-toggle sym)']);
	same(items.map(fields), [
		['none', null, 'remap'],
		['space', null, 'remap'],
		['z', null, 'remap'],
		[null, { layer: 'nav' }, 'tap_hold'],
		[null, { layer: 'sym' }, 'tap_hold']
	]);
	same(
		layerOf(['(chord a b)', '(defchords a)', '(macro a b)', '(multi a)']).map((item) => item.kind),
		['combo', 'combo', 'macro', 'macro']
	);
}
{
	// Every modifier name of a hold, alone or several at once.
	const modifiers = {
		lctl: 'ctrl',
		rctl: 'ctrl',
		lsft: 'shift',
		rsft: 'shift',
		lalt: 'alt',
		ralt: 'alt_gr',
		lmet: 'win',
		rmet: 'win',
		lsht: 'shift',
		lctrl: 'ctrl',
		lshift: 'shift',
		lmeta: 'win',
		lgui: 'win'
	};
	const items = layerOf(Object.keys(modifiers).map((name) => `(tap-hold 200 200 a ${name})`));
	same(
		items.map((item) => item.hold.modifiers),
		Object.values(modifiers).map((modifier) => [modifier])
	);
	const several = layerOf([
		'(tap-hold-press 200 200 esc (multi lctl lsft))',
		'(tap-hold-release 200 200 a (multi lctl x))',
		'(tap-hold 200 200 a hyper)',
		'(tap-hold 200 200 a (layer-switch nav))',
		'(tap-hold 200 200 (multi a) lctl)'
	]);
	same(several.slice(0, 4).map(fields), [
		['escape', { modifiers: ['ctrl', 'shift'] }, 'tap_hold'],
		['a', { modifiers: ['multi,lctl,x'] }, 'tap_hold'],
		['a', { modifiers: ['hyper'] }, 'tap_hold'],
		['a', { layer: 'nav' }, 'tap_hold']
	]);
	same(fields(several[4]), [null, null, 'macro']);
}
{
	// A key left as it is gives nothing: transparent, itself, or past the layer.
	same(layerOf(['_', 'f2']), []);
	same(
		read('(defsrc a b)(deflayer base spc)').map((item) => item.key),
		['a']
	);
}

// ====================================
// ======= 2/ Forms ===================
// ====================================

{
	// Aliases are followed; a name that merely contains one is not an alias.
	const items = layerOf(
		['@cap', 'esc', '@missing', '(tap-hold 200 200 @e @m)'],
		'(defalias cap spc sc XX e esc m lsft lonely)'
	);
	same(items.map(fields), [
		['space', null, 'remap'],
		['escape', null, 'remap'],
		['@missing', null, 'remap'],
		['escape', { modifiers: ['shift'] }, 'tap_hold']
	]);
}
{
	// Without both a source and a layer, the file holds no remap.
	same(read('(defsrc a)'), []);
	same(read('(deflayer base a)'), []);
	same(read('(defsrc a)(defchords c 50)'), []);
}
{
	const items = read(
		`(defsrc caps)(deflayer base XX)(defchords jk 50 (j k) esc)
(defchordsv2 v2 (a b) x)(defchordsv2-experimental)(deffakekeys f a)`
	);
	same(
		items.map((item) => [item.key, item.kind, item.where]),
		[
			['caps_lock', 'remap', 'k.kbd:caps'],
			['jk', 'combo', 'k.kbd:defchords'],
			['v2', 'combo', 'k.kbd:defchordsv2'],
			['', 'combo', 'k.kbd:defchordsv2-experimental']
		]
	);
}

// ====================================
// ======= 3/ Which tool ==============
// ====================================

{
	const score = (text) =>
		plain(Remap.detect(source({ 'k.kbd': text })).map((found) => [found.id, found.score]));
	same(score('(defsrc a) (deflayer b a)'), [['kanata', 0.9]]);
	same(score('(defcfg) ( defsrc a)'), [['kanata', 0.9]]);
	same(score('(defcfg input (device-file "/dev/x")) (defsrc a)'), [
		['kmonad', 0.97],
		['kanata', 0.9]
	]);
	for (const marker of ['low-level-hook', 'iokit-name'])
		assert.equal(score(`(defsrc a) ${marker}`)[0][0], 'kmonad', marker);
	same(score('(deflayer b a)'), []);
	same(score('(defsrc a)'), []);
	// KMonad writes one duration before the tap, Kanata two.
	const [item] = read('(defsrc a)(deflayer b (tap-hold-next-release 200 spc lctl))', 'kmonad');
	same(fields(item), ['space', { modifiers: ['ctrl'] }, 'tap_hold']);
}

console.log('remap import Kanata and KMonad: OK');
