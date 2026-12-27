// tools/test/test-phone-parity.cjs

/**
 * ============================================================================
 * MODULE: Phone Parity Table Tests
 * DESCRIPTION:
 * Gates {ergoptia.docs}/phone-parity-table.md and its rules
 * (phone_parity.toml): the committed table is fresh, and the builder refuses a
 * computer row without a rule, a rule that owns no row, a cell without its
 * reason and evidence that no production file spells. Root cause: the phones
 * fell behind the computers feature by feature because nothing named a new
 * computer feature to them; this check makes each one need a phone answer.
 * ============================================================================
 */

'use strict';

const assert = require('assert');
const phoneParity = require('../codegen/settings/codegen-phone-parity.cjs');

const supported = { status: 'supported' };
const row = (rowPath) => ({
	kind: 'feature',
	path: rowPath,
	id: rowPath,
	cells: { windows: supported, macos: { status: 'unavailable' }, linux: supported }
});
const sources = {
	android: '{ergoptia.android}/src/keyboard',
	ios: '{ergoptia.ios}/src'
};
const cannot = { status: 'cannot', reason: 'A computer idea.' };
const rules = (extra) => ({
	sources,
	rules: { alpha: { android: cannot, ios: cannot }, ...extra }
});

// The longest rule naming a phone owns that phone's cell; the other falls back.
assert.strictEqual(
	phoneParity.ownerRule(
		'alpha.beta.gamma',
		{ alpha: { ios: 1 }, 'alpha.beta': { android: 1 } },
		'ios'
	),
	'alpha'
);
assert.strictEqual(
	phoneParity.ownerRule(
		'alpha.beta.gamma',
		{ alpha: { ios: 1 }, 'alpha.beta': { android: 1 } },
		'android'
	),
	'alpha.beta'
);
assert.strictEqual(phoneParity.ownerRule('alphabet', { alpha: { ios: 1 } }, 'ios'), null);

// A clean fixture passes: one prefix rule covers every row of its section.
assert.deepStrictEqual(
	phoneParity.build({ rows: [row('alpha.one'), row('alpha.two')], rules: rules() }).errors,
	[]
);

// A new computer feature with no rule fails, naming the row and the phone.
const missing = phoneParity.build({
	rows: [row('alpha.one'), row('omega.new')],
	rules: rules()
}).errors;
assert.ok(
	missing.some((error) => error.startsWith('omega.new:') && error.includes('Android')),
	missing.join('\n')
);
assert.ok(
	missing.some((error) => error.startsWith('omega.new:') && error.includes('iOS')),
	missing.join('\n')
);

// A row that no computer has needs no rule.
const absent = { ...row('omega.none'), cells: { windows: { status: 'unavailable' } } };
assert.deepStrictEqual(
	phoneParity.build({ rows: [row('alpha.one'), absent], rules: rules() }).errors,
	[]
);

// A rule that owns no row is stale.
const stale = phoneParity.build({
	rows: [row('alpha.one')],
	rules: rules({ 'alpha.gone': { android: cannot } })
}).errors;
assert.ok(stale.includes('rule alpha.gone: owns no Android cell'), stale.join('\n'));

// Evidence must be spelled by the file it names, and a gap needs its reason.
const badCells = phoneParity.build({
	rows: [row('alpha.one'), row('alpha.two'), row('alpha.three')],
	rules: rules({
		'alpha.one': {
			android: { status: 'have', evidence: 'android/Clavier.java#a text no file spells ⟂' }
		},
		'alpha.two': { android: { status: 'have', evidence: 'android/Missing.java#x' } },
		'alpha.three': { android: { status: 'could' } }
	})
}).errors;
assert.ok(
	badCells.some((error) => error.includes('does not spell')),
	badCells.join('\n')
);
assert.ok(
	badCells.some((error) => error.includes('does not exist')),
	badCells.join('\n')
);
assert.ok(
	badCells.includes('rule alpha.three (android): a could cell needs a reason'),
	badCells.join('\n')
);

// The real rules cover every computer row with proof, and the table is fresh.
phoneParity.check();
console.log('phone parity table: fresh, every computer row answered for Android and iOS');
