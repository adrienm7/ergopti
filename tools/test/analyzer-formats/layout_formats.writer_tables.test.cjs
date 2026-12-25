// tools/test/analyzer-formats/layout_formats.writer_tables.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Formats Board Tables Through The Writers
 * DESCRIPTION:
 * The boards, fingers and drawings of the formats written back: KLA's european
 * and ErgoDox boards, Kalamine's drawing, libdof's boards, special keys and
 * levels, and the fingers of genkey and cmini.
 *
 * FEATURES & RATIONALE:
 * 1. Each expected file is written out in full: a wrong index, finger or frame
 *    character makes a file another tool reads differently.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

const TAB = 'KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP BracketLeft BracketRight';
const HOME = 'KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon Quote';
const BOTTOM = 'KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash';

const F = load('layout_formats.js', 'LAYOUT_FORMATS');
const layout = (rows, extra = {}) =>
	Object.assign({ id: 'l', name: 'L', rows, dead: {}, command: {}, fingering: 'standard' }, extra);
const row = (a = null, b = null, c = null, d = null) => [a, b, c, d];
const number = `Backquote ${'1234567890'
	.split('')
	.map((d) => `Digit${d}`)
	.join(' ')} Minus Equal`;
const letters = [TAB, HOME + ' Backslash', BOTTOM].map((r) => r.split(' '));
const dofBoards = {
	iso: {
		anchor: [1, 1],
		rows: [
			[...number.split(' '), null],
			[null, ...letters[0], null],
			[null, ...letters[1]],
			[null, 'IntlBackslash', ...letters[2], null],
			[null, null, null, 'Space', null, null, null, null]
		]
	},
	ansi: {
		anchor: [1, 1],
		rows: [
			[...number.split(' '), null],
			[null, ...letters[0], 'Backslash'],
			[null, ...letters[1].slice(0, 11), null],
			[null, ...letters[2], null],
			[null, null, null, 'Space', null, null, null, null]
		]
	},
	ortho: {
		anchor: [0, 0],
		rows: [...letters.map((r) => r.slice(0, 10)), Array(6).fill(null)]
	}
};
const rowOf = (shape) => shape.map((r) => r.map(() => 'k').join(' '));

// ====================================
// ======= 1/ KLA european ============
// ====================================

/** Kla european. */
function klaEuropean() {
	const specials = {
		13: 8,
		14: 9,
		27: 13,
		28: 20,
		41: 16,
		53: -16,
		54: 17,
		55: -91,
		56: 18,
		58: -18,
		59: -91,
		60: -93,
		61: 17
	};
	const fingers = ['lp', 'lr', 'lm', 'li', 'lt', 'rt', 'ri', 'rm', 'rr', 'rp'];
	const tenCodes = 'KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP'.split(' ');
	const fingering = Object.fromEntries(tenCodes.map((code, i) => [code, fingers[i]]));
	const rows = Object.fromEntries(
		tenCodes.map((code, i) => [code, row(String.fromCharCode(97 + i), null, 'é', null)])
	);
	const kla = F.toKla(layout(rows, { name: '' }), fingering);
	const keys = Array.from({ length: 62 }, (_, id) => ({
		id,
		primary: specials[id] === undefined ? -1 : specials[id],
		shift: -1,
		altGr: -1,
		shiftAltGr: -1,
		finger: 1
	}));
	tenCodes.forEach((code, i) => {
		Object.assign(keys[15 + i], { primary: 97 + i, altGr: 233, finger: i + 1 });
	});
	assert.deepStrictEqual(kla, {
		label: 'l',
		author: '',
		fingerStart: { 1: 29, 2: 30, 3: 31, 4: 32, 5: 57, 6: 57, 7: 35, 8: 36, 9: 37, 10: 38 },
		keyboardType: 'european',
		keys
	});
}

// ====================================
// ======= 2/ KLA ErgoDox =============
// ====================================

/** Kla ergodox. */
function klaErgodox() {
	// The code written on each index, « index:code ».
	const ergodox = Object.fromEntries(
		`0:LeftOuterNumber 1:Digit1 2:Digit2 3:Digit3 4:Digit4 5:Digit5 6:Minus 7:Equal
		8:Digit6 9:Digit7 10:Digit8 11:Digit9 12:Digit0 13:RightOuterNumber 14:LeftOuterTop
		15:KeyQ 16:KeyW 17:KeyE 18:KeyR 19:KeyT 20:LeftInnerTop 21:RightInnerTop 22:KeyY
		23:KeyU 24:KeyI 25:KeyO 26:KeyP 27:Backslash 28:LeftOuterHome 29:KeyA 30:KeyS 31:KeyD
		32:KeyF 33:KeyG 34:KeyH 35:KeyJ 36:KeyK 37:KeyL 38:Semicolon 39:RightOuterHome
		40:LeftOuterBottom 41:KeyZ 42:KeyX 43:KeyC 44:KeyV 45:KeyB 46:LeftInnerBottom
		47:RightInnerBottom 48:KeyN 49:KeyM 50:Comma 51:Period 52:Slash 53:RightOuterBottom
		54:LeftLowerOuter 55:LeftLowerPinky 56:LeftLowerRing 57:LeftLowerMiddle 58:Backquote
		59:RightLowerIndex 60:BracketLeft 61:BracketRight 62:Quote 63:RightLowerOuter
		64:LeftThumbUpperOuter 65:LeftThumbUpperInner 66:Space 67:NonConvert 68:LeftThumbMiddle
		69:LeftThumbLower 70:RightThumbUpperInner 71:RightThumbUpperOuter 72:RightThumbMiddle
		73:KanaMode 74:Convert 75:RightThumbOuter`
			.trim()
			.split(/\s+/)
			.map((word) => word.split(':'))
			.map(([index, code]) => [code, Number(index)])
	);
	const ergodoxSpecials = {
		14: -95,
		28: 8,
		39: 13,
		40: 16,
		53: -16,
		54: -18,
		64: 20,
		67: 8,
		70: 18,
		71: 27,
		74: 9,
		75: 13
	};
	// The finger of each index, fourteen indexes a line.
	const ergodoxFingers = `1 1 2 3 4 4 4 7 7 7 8 9 10 10
		1 1 2 3 4 4 4 7 7 7 8 9 10 10
		1 1 2 3 4 4 7 7 8 9 10 10 1 1
		2 3 4 4 4 7 7 7 8 9 10 10 1 1
		2 3 4 7 8 9 10 10 5 5 5 5 5 5
		6 6 6 6 6 6`
		.split(/\s+/)
		.map(Number);
	const all = Object.keys(ergodox);
	const full = layout(
		Object.fromEntries(all.map((code, i) => [code, row(String.fromCodePoint(0x4e00 + i))]))
	);
	const written = F.toKla(full, {});
	assert.equal(written.keyboardType, 'ergodox');
	assert.equal(written.label, 'L');
	assert.equal(written.author, '');
	assert.deepStrictEqual(written.fingerStart, {
		1: 29,
		2: 30,
		3: 31,
		4: 32,
		5: 66,
		6: 74,
		7: 35,
		8: 36,
		9: 37,
		10: 38
	});
	const want = Array.from({ length: 76 }, (_, id) => ({
		id,
		primary: ergodoxSpecials[id] === undefined ? -1 : ergodoxSpecials[id],
		shift: -1,
		altGr: -1,
		shiftAltGr: -1,
		finger: ergodoxFingers[id]
	}));
	all.forEach((code, i) => {
		want[ergodox[code]].primary = 0x4e00 + i;
	});
	assert.deepStrictEqual(written.keys, want);
}

// ====================================
// ======= 3/ Kalamine drawing ========
// ====================================

/** Kalamine drawing. */
function kalamineDrawing() {
	const frame = [
		'┌─────┬─────┬─────┬─────┬─────┬─────┬─────┬─────┬─────┬─────┬─────┬─────┬─────┲━━━━━━━━━━┓',
		'│     │     │     │     │     │     │     │     │     │     │     │     │     ┃          ┃',
		'│     │     │     │     │     │     │     │     │     │     │     │     │     ┃ ⌫        ┃',
		'┢━━━━━┷━━┱──┴──┬──┴──┬──┴──┬──┴──┬──┴──┬──┴──┬──┴──┬──┴──┬──┴──┬──┴──┬──┴──┬──┺━━┳━━━━━━━┫',
		'┃        ┃     │     │     │     │     │     │     │     │     │     │     │     ┃       ┃',
		'┃ ↹      ┃     │     │     │     │     │     │     │     │     │     │     │     ┃       ┃',
		'┣━━━━━━━━┻┱────┴┬────┴┬────┴┬────┴┬────┴┬────┴┬────┴┬────┴┬────┴┬────┴┬────┴┬────┺┓  ⏎   ┃',
		'┃         ┃     │     │     │     │     │     │     │     │     │     │     │     ┃      ┃',
		'┃ ⇬       ┃     │     │     │     │     │     │     │     │     │     │     │     ┃      ┃',
		'┣━━━━━━┳━━┹──┬──┴──┬──┴──┬──┴──┬──┴──┬──┴──┬──┴──┬──┴──┬──┴──┬──┴──┬──┴──┲━━┷━━━━━┻━━━━━━┫',
		'┃      ┃     │     │     │     │     │     │     │     │     │     │     ┃               ┃',
		'┃ ⇧    ┃     │     │     │     │     │     │     │     │     │     │     ┃ ⇧             ┃',
		'┣━━━━━━┻┳━━━━┷━━┳━━┷━━━━┱┴─────┴─────┴─────┴─────┴─────┴─┲━━━┷━━━┳━┷━━━━━╋━━━━━━━┳━━━━━━━┫',
		'┃       ┃       ┃       ┃                                ┃       ┃       ┃       ┃       ┃',
		'┃ Ctrl  ┃ super ┃ Alt   ┃ ␣                              ┃ AltGr ┃ super ┃ menu  ┃ Ctrl  ┃',
		'┗━━━━━━━┻━━━━━━━┻━━━━━━━┹────────────────────────────────┺━━━━━━━┻━━━━━━━┻━━━━━━━┻━━━━━━━┛'
	];
	assert.deepStrictEqual(F.toKalamineToml(layout({})), {
		text: `name = "L"\ngeometry = "ISO"\n\nfull = '''\n${frame.join('\n')}\n'''\n`,
		unmapped: []
	});
}

// ====================================
// ======= 4/ DOF boards ==============
// ====================================

/** Dof board table. */
function dofBoardTable() {
	dofBoards.colstag = dofBoards.ortho;
	for (const [name, spec] of Object.entries(dofBoards)) {
		// Every position of the board types its own character, placed from [0, 0].
		let next = 0x4e00;
		const where = {};
		const main = spec.rows.map((r, y) =>
			r
				.map((code, x) => {
					const char = String.fromCodePoint(next++);
					where[`${y}:${x}`] = char;
					return char;
				})
				.join(' ')
		);
		const out = F.fromDof({ board: name, anchor: [0, 0], layers: { main } });
		const expected = {};
		const lost = [];
		spec.rows.forEach((r, y) =>
			r.forEach((code, x) => {
				if (code) expected[code] = where[`${y}:${x}`];
				else lost.push({ what: 'key', detail: `${y}:${x} (${where[`${y}:${x}`]})` });
			})
		);
		// The thumb row types a space only where the file leaves one.
		if (!expected.Space) expected.Space = ' ';
		assert.deepStrictEqual(
			Object.fromEntries(Object.entries(out.layout.rows).map(([code, r]) => [code, r[0]])),
			expected,
			name
		);
		assert.deepStrictEqual(out.unmapped, lost, `${name} without a key`);
		// Board names are not case sensitive, the default anchor is the board's.
		const [ax, ay] = spec.anchor;
		const top = F.fromDof({ board: name.toUpperCase(), layers: { main: ['x'] } });
		assert.equal(top.layout.rows[spec.rows[ay][ax]][0], 'x', `${name} anchor`);
	}
	// A custom board of the ANSI or ISO shape is that board, anchored top left.
	for (const name of ['ansi', 'iso']) {
		const out = F.fromDof({ board: rowOf(dofBoards[name].rows), layers: { main: ['x'] } });
		assert.equal(out.layout.rows.Backquote[0], 'x', name);
	}
	for (const board of [['k k k'], rowOf(dofBoards.ortho.rows)])
		assert.throws(() => F.fromDof({ board, layers: { main: [] } }), {
			code: 'format_unsupported_board',
			detail: 'custom'
		});
}

// ====================================
// ======= 5/ DOF keys ================
// ====================================

/** Dof keys. */
function dofKeys() {
	const oneKey = (token) => F.fromDof({ board: 'ortho', layers: { main: [token], shift: [] } });
	const specialNames =
		'esc repeat rpt tab tb enter return ret ent rt shift shft sft st caps cps cp ctrl ctl ct alt lalt ralt lt meta mta met mt super sup sp menu mnu mn fn backspace bksp bcsp bsp del';
	for (const name of specialNames.split(' '))
		for (const written of [name, name.toUpperCase()]) {
			const out = oneKey(written);
			assert.deepStrictEqual(
				out.unmapped,
				[{ what: 'special', detail: `KeyQ: ${written}` }],
				written
			);
			assert.equal(out.layout.rows.KeyQ, undefined, written);
		}
	for (const name of ['space', 'spc', 'SPC'])
		assert.deepStrictEqual(oneKey(name).layout.rows.KeyQ, row(' '), name);

	// Without a shift layer, libdof's Shift characters, else the upper case.
	const pairs = '`~ 1! 2@ 3# 4$ 5% 6^ 7* 88 9( 0) [{ ]} <> \'" ,< .> ;: /? =+ -_ \\| qQ éÉ';
	const made = pairs.split(' ').map((p) => Array.from(p));
	const shiftRows = [];
	for (let i = 0; i < made.length; i += 10)
		shiftRows.push(
			made
				.slice(i, i + 10)
				.map((p) => p[0])
				.join(' ')
		);
	const shifted = F.fromDof({ board: 'ortho', layers: { main: shiftRows } });
	made.forEach(([base, upper], i) => {
		const code = letters[Math.floor(i / 10)][i % 10];
		assert.deepStrictEqual(shifted.layout.rows[code], row(base, upper), `shift of ${base}`);
	});

	// The four levels, by their layer names.
	const levels = F.fromDof({
		board: 'ortho',
		layers: { main: ['a'], shift: ['b'], altgr: ['c'], shift_altgr: ['d'], fn: ['e'] }
	});
	assert.deepStrictEqual(levels.layout.rows.KeyQ, row('a', 'b', 'c', 'd'));
	assert.deepStrictEqual(levels.unmapped, [{ what: 'layer', detail: 'fn' }]);
}

// ====================================
// ======= 6/ genkey and cmini ========
// ====================================

/** Genkey and cmini. */
function genkeyAndCmini() {
	const letterRows = [TAB, HOME, BOTTOM].map((r) => r.split(' '));
	const chars = ['abcdefghijkl', 'mnopqrstuvw', 'xyz0123456'];
	const blockRows = {};
	letterRows.forEach((codes, y) =>
		codes.forEach((code, x) => {
			blockRows[code] = row(chars[y][x], chars[y][x].toUpperCase());
		})
	);
	const standard = ['0', '1', '2', '3', '3', '4', '4', '5', '6', '7', '7', '7'];
	const angled = ['1', '2', '3', '3', '3', '4', '4', '5', '6', '7'];
	const names = ['LP', 'LR', 'LM', 'LI', 'LI', 'RI', 'RI', 'RM', 'RR', 'RP', 'RP', 'RP'];
	const angledNames = ['LR', 'LM', 'LI', 'LI', 'LI', 'RI', 'RI', 'RM', 'RR', 'RP'];
	for (const fingeringName of ['standard', 'angle']) {
		const angle = fingeringName === 'angle';
		const bottomFingers = angle ? angled : standard.slice(0, 10);
		const source = layout(blockRows, { fingering: fingeringName });
		const genkey = F.toGenkey(source);
		assert.equal(
			genkey.text,
			[
				'L',
				...chars.map((c) => c.split('').join(' ')),
				standard.join(' '),
				standard.slice(0, 11).join(' '),
				bottomFingers.join(' '),
				''
			].join('\n'),
			fingeringName
		);
		const cmini = JSON.parse(F.toCmini(source).text);
		chars.forEach((text, y) =>
			text.split('').forEach((char, x) => {
				const finger = y === 2 && angle ? angledNames[x] : names[x];
				assert.deepStrictEqual(cmini.keys[char], { row: y, col: x, finger }, char);
			})
		);
	}
	// A bottom row typed 1 2 3 3 3 is the angle fingering.
	const genkeyText = (bottom) => ['n', 'a b', 'c d', 'e f', '0 1', '0 1', bottom].join('\n');
	assert.equal(F.fromGenkey(genkeyText('1 2 3 3 3')).layout.fingering, 'angle');
	for (const bottom of ['1 2 3 3', '1 2 3 3 4', '0 2 3 3 3', '1 1 3 3 3'])
		assert.equal(F.fromGenkey(genkeyText(bottom)).layout.fingering, 'standard', bottom);
}

module.exports = async () => {
	klaEuropean();
	klaErgodox();
	kalamineDrawing();
	dofBoardTable();
	dofKeys();
	genkeyAndCmini();
};
