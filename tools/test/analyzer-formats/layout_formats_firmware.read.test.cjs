// tools/test/analyzer-formats/layout_formats_firmware.read.test.cjs

/**
 * ==============================================================================
 * MODULE: Layouts Kept In A Keyboard Or A Remapper
 * DESCRIPTION:
 * Reads the letters of a sample of QMK, ZMK and Kanata: the tap of a key with
 * two roles, the shapes of the keyboards, and the layers left aside.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { keys, losses, readers } = require('./own_samples.cjs');

const { F, read } = readers('readers/layout_formats_firmware.js');

const TOP = 'KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP';
const HOME = 'KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon';
const BOTTOM = 'KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash';

module.exports = async () => {
	const qmk = read('sample.qmk.json');
	assert.equal(qmk.layout.name, 'ferris/sweep sample');
	assert.deepStrictEqual(keys(qmk, TOP), ['bB', 'wW', 'pP', '.>', '\'"', 'jJ', '!', '', '{', '']);
	assert.deepStrictEqual(keys(qmk, HOME), [
		'aA',
		'oO',
		'eE',
		'uU',
		'iI',
		'dD',
		'hH',
		'tT',
		'nN',
		'sS'
	]);
	assert.deepStrictEqual(keys(qmk, BOTTOM), [';:', 'qQ', '', '', 'xX', '', 'mM', ',<', 'vV', 'zZ']);
	assert.deepStrictEqual(losses(qmk), ['special TD(3)', 'special FR_A', 'key r', 'layer 1']);

	const source = read('sample.qmk.c');
	assert.equal(source.format, 'qmk');
	assert.deepStrictEqual(
		keys(source, `${TOP} BracketLeft`).join(' '),
		'bB wW fF pP gG jJ lL uU yY ;: '
	);
	assert.deepStrictEqual(
		keys(source, `${HOME} Quote`).join(' '),
		'aA rR sS tT dD hH nN eE iI oO \'"'
	);
	assert.deepStrictEqual(keys(source, BOTTOM).join(' '), 'zZ xX cC vV bB kK mM ,< .> /?');
	assert.deepStrictEqual(losses(source), ['layer _LOWER']);

	const zmk = read('sample.keymap');
	assert.equal(zmk.format, 'zmk');
	assert.deepStrictEqual(keys(zmk, TOP), ['bB', 'wW', 'pP', '.>', '\'"', 'jJ', '!', '', '[{', '']);
	assert.deepStrictEqual(keys(zmk, BOTTOM), [';:', 'qQ', '', '', 'xX', '', 'mM', ',<', 'vV', 'zZ']);
	assert.deepStrictEqual(losses(zmk), ['special &kp J2', 'special &bt BT_SEL 0', 'layer numbers']);

	const kanata = read('sample.kbd');
	assert.equal(kanata.format, 'kanata');
	assert.deepStrictEqual(keys(kanata, 'Digit1 KeyQ KeyW KeyE KeyR KeyT KeyY KeyU'), [
		'1!',
		'bB',
		'!',
		'eE',
		'',
		'A',
		'(',
		'é'
	]);
	assert.deepStrictEqual(keys(kanata, 'KeyA KeyS KeyD Semicolon Quote Backslash'), [
		'aA',
		'',
		'',
		'oO',
		'\'"',
		'"'
	]);
	assert.deepStrictEqual(keys(kanata, 'IntlBackslash KeyZ Comma'), ['<>', 'yY', 'kK']);
	assert.deepStrictEqual(losses(kanata), ['special @nav', 'special @round', 'layer arrows']);

	// A keyboard whose shape is unknown is refused with its count, never read askew.
	const odd = JSON.stringify({ layers: [['KC_A', 'KC_B', 'KC_C']] });
	assert.throws(() => F.read('odd.json', odd, {}), {
		code: 'format_unsupported_board',
		detail: '3'
	});
	assert.throws(() => F.read('a.kbd', '(defsrc a b) (deflayer one a)', {}), {
		code: 'format_invalid'
	});
	assert.throws(() => F.read('a.kbd', '(defsrc a) (deflayer one a', {}), {
		code: 'format_invalid'
	});
	// An Oxeylyzer DOF has layers too, and stays one.
	assert.equal(F.detect('{"name":"x","board":"ortho","layers":{"main":["q w"]}}'), 'dof');
};
