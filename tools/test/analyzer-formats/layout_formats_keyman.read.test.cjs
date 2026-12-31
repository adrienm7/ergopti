// tools/test/analyzer-formats/layout_formats_keyman.read.test.cjs

/**
 * ==============================================================================
 * MODULE: Reading a Keyman Keyboard
 * DESCRIPTION:
 * Reads a sample of Keyman, whose layout is written as rules rather than as a
 * table: its keys, its dead keys, and the rules left aside.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { losses, readers } = require('./own_samples.cjs');

const { F, read } = readers('readers/layout_formats_keyman.js');

module.exports = async () => {
	const { layout, unmapped, format } = read('sample.kmn');
	const { rows, dead } = layout;
	assert.equal(format, 'keyman');
	assert.equal(layout.name, 'Sample of Keyman');
	assert.deepStrictEqual(rows.KeyQ, ['b', 'B', '|', '¦']);
	// The first rule of a key wins; what no rule says stays that of a US keyboard.
	assert.deepStrictEqual(rows.KeyW, ['é', 'W', null, null]);
	assert.deepStrictEqual(rows.KeyE, ['e', 'E', null, null]);
	assert.deepStrictEqual(rows.IntlBackslash, ['ê', null, null, null]);
	assert.deepStrictEqual([rows.KeyJ[0], rows.KeyK[0], rows.KeyL[0]], ['x', 'y', 'z']);
	assert.equal(rows.BracketRight[0], 'ç');
	// A dead key that shows its sign, and one that shows nothing.
	assert.deepStrictEqual(rows.BracketLeft[0], { dead: 'keyman_hat' });
	assert.deepStrictEqual(dead.keyman_hat, { ' ': '^', a: 'â', e: 'ê' });
	assert.deepStrictEqual(rows.Quote[0], { dead: "keyman_1_'" });
	const acute = dead["keyman_1_'"];
	assert.equal(acute[' '], "'");
	assert.deepStrictEqual([acute.a, acute.u, acute.A, acute.U], ['á', 'ú', 'Á', 'Ú']);
	assert.equal(acute.b, 'ɓ', 'a key named by its place is what this layout types on it');
	assert.deepStrictEqual([dead['keyman_1_`'].o, dead['keyman_1_`'].E], ['ò', 'È']);
	assert.deepStrictEqual(losses({ unmapped }), [
		"rule + [CTRL K_S] > 'never'",
		"rule 'a' + 'e' > 'æ'"
	]);
	assert.throws(() => F.read('a.kmn', "begin Unicode > use(main)\n+ [K_A > 'a'", {}), {
		code: 'format_invalid'
	});
};
