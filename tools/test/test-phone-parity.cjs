// tools/test/test-phone-parity.cjs

/**
 * ============================================================================
 * MODULE: Phone Parity Table Tests
 * DESCRIPTION:
 * Gates {ergoptia.docs}/_generated/phone-parity-table.md and its rules
 * (phone_parity.toml): the committed table is fresh, and the builder refuses a
 * computer row without a rule, a rule that owns no row, a cell without its
 * reason and evidence that no production file spells. Root cause: the phones
 * fell behind the computers feature by feature because nothing named a new
 * computer feature to them; this check makes each one need a phone answer.
 * ============================================================================
 */

'use strict';

const assert = require('assert');
const fs = require('fs');
const path = require('path');
const repoPaths = require('../lib/repo-paths.cjs');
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

// A phone feature answers every system with proof, and agrees with the rule of its computer row.
const phoneCell = { status: 'have', evidence: 'android/Clavier.java#class Clavier' };
const featureRules = (feature) => ({
	...rules(),
	phone_features: { 'clipboard.history': feature }
});
const fullFeature = {
	title: 'Clipboard history',
	android: phoneCell,
	ios: cannot,
	windows: cannot,
	macos: cannot,
	linux: cannot
};
assert.deepStrictEqual(
	phoneParity.build({ rows: [row('alpha.one')], rules: featureRules(fullFeature) }).errors,
	[]
);
const partialFeature = phoneParity.build({
	rows: [row('alpha.one')],
	rules: featureRules({ ...fullFeature, linux: undefined, computer_path: 'alpha.one' })
}).errors;
assert.ok(
	partialFeature.includes('phone feature clipboard.history: says nothing of Linux'),
	partialFeature.join('\n')
);
assert.ok(
	partialFeature.some((error) => error.includes('Android is have here, cannot in rule alpha')),
	partialFeature.join('\n')
);
const lostPath = phoneParity.build({
	rows: [row('alpha.one')],
	rules: featureRules({ ...fullFeature, android: cannot, computer_path: 'omega.gone' })
}).errors;
assert.ok(
	lostPath.some((error) => error.includes('is no row')),
	lostPath.join('\n')
);

// The phones' dates (touch-keyboard dates.json) are the computers' date rules.
// The one Lua file of the hotstrings package that registers the date rules every driver shares.
const owners = fs
	.readdirSync(repoPaths.abs('hotstrings'), { recursive: true })
	.filter((file) => file.endsWith('.lua') && !file.split(path.sep).includes('tests'))
	.map((file) => fs.readFileSync(path.join(repoPaths.abs('hotstrings'), file), 'utf8'))
	.filter((text) => text.includes('function M.register_date_rules('));
assert.strictEqual(owners.length, 1, 'one file must register the date rules');
const core = owners[0];
const phoneDates = JSON.parse(
	fs.readFileSync(
		path.join(
			repoPaths.findRepoRoot(__dirname),
			repoPaths.expand('{packages}/features/touch-keyboard/catalog/common/dates.json')
		),
		'utf8'
	)
);
const luaList = (name) =>
	[...new RegExp(`local ${name} = \\{([^}]+)\\}`).exec(core)[1].matchAll(/"([^"]+)"/g)].map(
		(m) => m[1]
	);
const TOKEN = {
	'day.year': 'YYYY',
	'day.month': 'MM',
	'day.day': 'D',
	'days[day.wday]': 'dddd',
	'months[day.month]': 'MMMM'
};
/** The format of dates.json a Lua date expression writes. */
function luaFormat(expression) {
	const printf = /^string\.format\("([^"]+)", (.+)\)$/.exec(expression);
	if (printf) {
		const args = printf[2].split(', ');
		return printf[1].replace(/%0(\d)d/g, (_, width) => {
			const token = TOKEN[args.shift()];
			return width === '2' && token === 'D' ? 'DD' : token;
		});
	}
	return expression
		.split(' .. ')
		.map((part) => (part === '" "' ? ' ' : TOKEN[part]))
		.join('');
}
const formats = Object.fromEntries(
	[...core.matchAll(/^\t\t(\w+) = (.+),$/gm)].map((m) => [m[1], luaFormat(m[2])])
);
const luaRules = [
	...core.matchAll(
		/M\.add_rule\("(\w+)", "\w+", function\(\) return date_strings\(today\(\)\)\.(\w+) end/g
	)
].map((m) => ({ trigger: m[1], format: formats[m[2]] }));
assert.strictEqual(luaRules.length, 3, 'the date rules of the computers were not found');
assert.deepStrictEqual(phoneDates.rules, luaRules);
assert.deepStrictEqual(phoneDates.weekdays, luaList('days'));
assert.deepStrictEqual(phoneDates.months, luaList('months'));

// The real rules cover every computer row with proof, and the table is fresh.
phoneParity.check();
console.log('phone parity table: fresh, every computer row answered for Android and iOS');
