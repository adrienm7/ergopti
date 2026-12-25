// tools/test/analyzer-formats/layout_formats.published_tables.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Formats Published Tables
 * DESCRIPTION:
 * Pins, value by value, the tables the module publishes to its pages: the XKB
 * key names, the KLA boards, the accents, the file types, the format names,
 * the refusal and loss codes and the link limits.
 *
 * FEATURES & RATIONALE:
 * 1. A wrong entry moves a character to another key or breaks a locale key, so
 *    each table is compared whole.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

/** « index:Code » words as an object. */
const board = (text) =>
	Object.fromEntries(
		text
			.trim()
			.split(/\s+/)
			.map((word) => word.split(':'))
	);

/** Consecutive indexes of « start: codes » runs. */
const runs = (...parts) => {
	const out = {};
	for (const [start, text] of parts)
		text.split(' ').forEach((code, i) => {
			out[start + i] = code;
		});
	return out;
};

const NUMBERS = 'Backquote Digit1 Digit2 Digit3 Digit4 Digit5 Digit6 Digit7 Digit8 Digit9 Digit0';
const TAB = 'KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP BracketLeft BracketRight';
const HOME = 'KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon Quote';
const BOTTOM = 'KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash';

const BOARDS = {
	standard: runs(
		[0, `${NUMBERS} Minus Equal`],
		[14, 'Tab'],
		[15, TAB],
		[27, 'Backslash CapsLock'],
		[29, HOME],
		[40, 'Enter'],
		[42, BOTTOM],
		[56, 'Space'],
		[60, 'ControlRight']
	),
	european: runs(
		[0, `${NUMBERS} Minus Equal`],
		[14, 'Tab'],
		[15, TAB],
		[27, 'Enter CapsLock'],
		[29, HOME],
		[40, 'Backslash'],
		[42, 'IntlBackslash'],
		[43, BOTTOM],
		[57, 'Space'],
		[61, 'ControlRight']
	),
	ergodox: board(`
		0:LeftOuterNumber 1:Digit1 2:Digit2 3:Digit3 4:Digit4 5:Digit5 6:Minus 7:Equal
		8:Digit6 9:Digit7 10:Digit8 11:Digit9 12:Digit0 13:RightOuterNumber
		14:LeftOuterTop 15:KeyQ 16:KeyW 17:KeyE 18:KeyR 19:KeyT 20:LeftInnerTop
		21:RightInnerTop 22:KeyY 23:KeyU 24:KeyI 25:KeyO 26:KeyP 27:Backslash
		28:LeftOuterHome 29:KeyA 30:KeyS 31:KeyD 32:KeyF 33:KeyG 34:KeyH 35:KeyJ
		36:KeyK 37:KeyL 38:Semicolon 39:RightOuterHome 40:LeftOuterBottom
		41:KeyZ 42:KeyX 43:KeyC 44:KeyV 45:KeyB 46:LeftInnerBottom 47:RightInnerBottom
		48:KeyN 49:KeyM 50:Comma 51:Period 52:Slash 53:RightOuterBottom
		54:LeftLowerOuter 55:LeftLowerPinky 56:LeftLowerRing 57:LeftLowerMiddle
		58:Backquote 59:RightLowerIndex 60:BracketLeft 61:BracketRight 62:Quote
		63:RightLowerOuter 66:Space 74:Space`),
	matrix: runs(
		[0, NUMBERS],
		[11, 'Backslash'],
		[13, 'KeyQ KeyW KeyE KeyR KeyT'],
		[18, 'KeyY KeyU KeyI KeyO KeyP'],
		[23, 'Equal'],
		[25, 'KeyA KeyS KeyD KeyF KeyG'],
		[30, 'KeyH KeyJ KeyK KeyL Semicolon Quote'],
		[37, 'KeyZ KeyX KeyC KeyV KeyB'],
		[44, 'KeyN KeyM Comma Period Slash'],
		[52, 'BracketLeft Minus BracketRight'],
		[56, 'Space']
	),
	janiso: runs(
		[
			1,
			'LeftOuterNumber Digit1 Digit2 Digit3 Digit4 Digit5 Digit6 Digit7 Digit8 Digit9 Digit0 Equal'
		],
		[15, 'BracketLeft KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP BracketRight'],
		[29, 'Backslash KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon Minus'],
		[43, `Backquote ${BOTTOM} Quote`],
		[61, 'Space']
	),
	ergolinear: runs(
		[1, 'KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP'],
		[13, HOME],
		[25, BOTTOM],
		[44, 'Space']
	)
};

const F = load('layout_formats.js', 'LAYOUT_FORMATS');

// ====================================
// ======= 1/ XKB key names ===========
// ====================================

/** Xkb key names. */
function xkbKeyNames() {
	const xkb = {
		TLDE: 'Backquote',
		BKSL: 'Backslash',
		LSGT: 'IntlBackslash',
		SPCE: 'Space',
		AE13: 'IntlYen',
		AB11: 'IntlRo',
		KPPT: 'NumpadComma',
		I129: 'NumpadComma'
	};
	const named = (prefix, codes) =>
		codes.split(' ').forEach((code, i) => {
			xkb[prefix + String(i + 1).padStart(2, '0')] = code;
		});
	named('AE', `${NUMBERS.replace('Backquote ', '')} Minus Equal`);
	named('AD', TAB);
	named('AC', `${HOME} Backslash`);
	named('AB', BOTTOM);
	assert.deepStrictEqual(F.XKB_KEYS, xkb);
}

// ====================================
// ======= 2/ KLA boards ==============
// ====================================

/** Kla boards. */
function klaBoards() {
	for (const [type, expected] of Object.entries(BOARDS))
		assert.deepStrictEqual(F.KLA_KEYS[type], expected, `KLA ${type} board`);
	assert.deepStrictEqual(Object.keys(F.KLA_KEYS).sort(), Object.keys(BOARDS).sort());

	// Action signs: arrows, technical signs and dingbats, one character alone.
	for (const sign of ['←', '⇿', '⌀', '⏿', '✀', '➿'])
		assert.ok(F.KLA_ACTION_SIGN.test(sign), `${sign} is an action sign`);
	for (const other of ['↏', '∀', '⋿', '␀', '⛿', '⟀', 'a', '←a', 'a←', '⌦⌦'])
		assert.ok(!F.KLA_ACTION_SIGN.test(other), `${other} is no action sign`);
}

// ====================================
// ======= 3/ Accents =================
// ====================================

/** Accents. */
function accents() {
	assert.deepStrictEqual(F.ACCENTS, {
		grave: '\u0300',
		acute: '\u0301',
		circumflex: '\u0302',
		tilde: '\u0303',
		macron: '\u0304',
		breve: '\u0306',
		abovedot: '\u0307',
		diaeresis: '\u0308',
		abovering: '\u030a',
		doubleacute: '\u030b',
		caron: '\u030c',
		doublegrave: '\u030f',
		invertedbreve: '\u0311',
		belowdot: '\u0323',
		belowcomma: '\u0326',
		cedilla: '\u0327',
		ogonek: '\u0328'
	});
}

// ====================================
// ======= 4/ Codes and limits ========
// ====================================

/** File types and formats. */
function fileTypesAndFormats() {
	assert.deepStrictEqual(F.EXTENSIONS, [
		'toml',
		'keylayout',
		'json',
		'klc',
		'kbe',
		'xkb',
		'xkb_symbols',
		'yaml',
		'dof',
		'txt',
		'kb'
	]);
	const formats = [
		'kla',
		'kalamine_json',
		'kalamine_toml',
		'xkb',
		'klc',
		'keylayout',
		'dof',
		'genkey',
		'cmini',
		'rows',
		'cyanophage',
		'kbe',
		'ergopti'
	];
	assert.deepStrictEqual(F.FORMAT_NAMES, formats);
	for (const format of formats)
		assert.equal(F.formatNameKey(format), `layout_analysis.formats.name.${format}`);
	assert.throws(() => F.formatNameKey('nope'), { code: 'format_name_unknown', detail: 'nope' });
}

/** Refusals and losses. */
function refusalsAndLosses() {
	assert.deepStrictEqual(F.KAWALYZER_REASONS, [
		'kawalyzer_not_magic',
		'kawalyzer_long_output',
		'kawalyzer_long_context',
		'kawalyzer_condition',
		'kawalyzer_duplicate'
	]);
	assert.equal(F.KAWALYZER_CONTEXT_MAX, 2);
	assert.equal(F.KAWALYZER_TYPES_MAX, 256);
	assert.equal(F.LINK_LONG, 8192);

	const refusals = [
		'format_unknown',
		'format_invalid',
		'format_unsupported_board',
		'format_kbe_encrypted',
		'format_syntax',
		'format_duplicate',
		'format_length',
		'format_unrecognised',
		'link_version',
		'link_damaged',
		'link_too_large',
		'link_invalid',
		'link_unsupported'
	];
	for (const code of refusals)
		assert.deepStrictEqual(F.refusalMessage({ code, detail: 'd' }), {
			key: `layout_analysis.formats.refused.${code}`,
			values: { detail: 'd' }
		});

	const losses = [
		'key',
		'keysym',
		'include',
		'ligature',
		'dead_key_rules',
		'dead_key',
		'multi_character',
		'layer',
		'level_as_altgr',
		'level_keys',
		'rule',
		'special',
		'character'
	];
	for (const what of losses)
		assert.deepStrictEqual(F.lossMessage({ what, detail: 'd' }), {
			key: `layout_analysis.formats.loss.${what}`,
			values: { detail: 'd' }
		});
	assert.throws(() => F.lossMessage({ what: '', detail: 'd' }), { code: 'format_loss_unknown' });
}

module.exports = async () => {
	xkbKeyNames();
	klaBoards();
	accents();
	fileTypesAndFormats();
	refusalsAndLosses();
};
