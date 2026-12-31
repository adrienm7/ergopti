// tools/test/tools-codegen/m-s/phone-parity.test.cjs

/**
 * ==============================================================================
 * MODULE: Phone Parity Table, Its Rules And Its Command
 * DESCRIPTION:
 * Builds the table from a few computer rows and planted rules: each way a rule can
 * say something without proof, the text of the table, and what the command writes
 * or refuses.
 *
 * ROOT CAUSE ENCODED:
 * The table tells what a phone still lacks. A cell with a misspelled status, or a
 * proof nothing reads, would count as an answer and hide the gap.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const test = require('node:test');

const repoPaths = require('#paths');
const { ROOT, load } = require('../helpers/memory-sandbox.cjs');

const SCRIPT = path.join('settings', 'codegen-phone-parity.cjs');
const RULES = repoPaths.abs('ergoptia.shared', 'settings/data/features/phone_parity.toml');
const TABLE = repoPaths.abs('ergoptia.docs', '_generated/phone-parity-table.md');
const SELF = repoPaths.rel('tools.codegen', 'settings/codegen-phone-parity.cjs');
const { build, render } = require(repoPaths.abs('tools.codegen', SCRIPT));

const row = (kind, rowPath, more = {}) => ({
	kind,
	path: rowPath,
	cells: { linux: { status: 'supported' } },
	...more
});
const cannot = { status: 'cannot', reason: 'A computer idea.' };
const PHONE = repoPaths.rel('ergoptia.android', 'src');
const have = (evidence) => ({ status: 'have', evidence });
/** What the builder says of one Android cell. */
const said = (android) =>
	build({
		rows: [row('feature', 'alpha')],
		rules: { sources: { phone: PHONE }, rules: { alpha: { android, ios: cannot } } }
	}).errors;

test('a cell says one known status, with the proof that status asks for', () => {
	const where = 'rule alpha (android)';
	const form = `${where}: evidence must be « source/file#text » with a source of [sources]`;
	for (const [cell, errors] of [
		[{ status: 'maybe' }, [`${where}: unknown status "maybe"`]],
		[have(undefined), [form]],
		[have('phone/File.java'), [form]],
		[have('desk/File.java#text'), [form]],
		[{ ...cannot, reason: ' ' }, [`${where}: a cannot cell needs a reason`]],
		[{ ...cannot, evidence: 'phone/a#b' }, [`${where}: a cannot cell takes no evidence`]],
		[
			{ status: 'partial', evidence: 'phone/None.java#text' },
			[
				`${where}: a partial cell needs a reason`,
				`${where}: evidence file ${PHONE}/None.java does not exist`
			]
		]
	])
		assert.deepEqual(said(cell), errors);
});

test('a rule or a feature with a word nobody reads is refused', () => {
	const cells = { android: cannot, ios: cannot };
	const everywhere = { ...cells, windows: cannot, macos: cannot, linux: cannot };
	const { errors } = build({
		rows: [row('feature', 'alpha')],
		rules: {
			rules: { alpha: { ...cells, note: 'why', androd: cannot } },
			phone_features: { swipe: { ...everywhere, title: ' ', window: cannot, note: 'why' } }
		}
	});
	assert.deepEqual(errors, [
		'rule alpha: unknown key androd',
		'phone feature swipe: unknown key window',
		'phone feature swipe: needs a title'
	]);
	assert.deepEqual(
		build({ rows: [row('feature', 'alpha')], rules: {} }).errors.length,
		2,
		'without a rule, each phone lacks its answer'
	);
});

test('the table shows the name of each row, its mark, its proof and its reason', () => {
	const phones = (android, ios) => ({ phones: { android, ios } });
	const proof = { status: 'partial', file: `${PHONE}/Keys.java`, reason: 'Two | at most.' };
	const cells = { android: proof, ios: cannot, windows: cannot, macos: cannot, linux: cannot };
	const link = path.posix.relative(repoPaths.rel('ergoptia.docs', '_generated'), proof.file);
	const text = render(
		[
			row('feature', 'a.one', { label_key: 'one', ...phones(proof, cannot) }),
			row('feature', 'a.two', { label_key: 'none', id: 'two', ...phones(cannot, cannot) }),
			row('layer', 'a.three', phones(cannot, { status: 'could', reason: 'Later.' }))
		],
		{ one: 'The first' },
		[{ id: 'swipe', title: 'Swipe', ...cells }]
	);
	const lines = text.split('\n');
	const shown = `\u25d0 [Keys.java](${link}) Two \\| at most.`;
	const never = '\u2014 A computer idea.';
	for (const line of [
		'| Android | 0 | 1 | 0 | 2 |',
		'| iOS | 0 | 0 | 1 | 2 |',
		'## Features and settings (2)',
		`| \`a.one\` | The first | ${shown} | ${never} |`,
		`| \`a.two\` | two | ${never} | ${never} |`,
		'## Bindable actions (0)',
		'## Navigation layer entries (1)',
		`| \`a.three\` | a.three | ${never} | \u25cb Later. |`,
		'## Phone features on the computers (1)',
		`| \`swipe\` | Swipe | ${[shown, never, never, never, never].join(' | ')} |`
	])
		assert.ok(lines.includes(line), `${line}\nis not in\n${text}`);
});

/** Runs the script on one computer row, with these rules and this table on the disk. */
function command({ rules = '', table, errors = [], ...options }) {
	const platform = {
		build: () => ({
			table: [row('feature', 'alpha', { label_key: 'name' })],
			errors,
			locales: { en: { name: 'The alpha' } }
		}),
		format: (text) => `${text}formatted\n`
	};
	return load(SCRIPT, {
		main: true,
		modules: { './codegen-platform-parity.cjs': platform },
		roots: [TABLE],
		files: { [RULES]: rules, ...(table === undefined ? {} : { [TABLE]: table }) },
		...options
	});
}
const ANSWERED = ['android', 'ios']
	.map((phone) => `[rules.alpha.${phone}]\nstatus = "cannot"\nreason = "No key."\n`)
	.join('');

test('the command writes the formatted table, which the check then accepts', () => {
	const { writes } = command({ rules: ANSWERED });
	assert.deepEqual([...writes.keys()], [TABLE]);
	const table = writes.get(TABLE);
	assert.match(table, /\| `alpha` \| The alpha \| \u2014 No key\. \| \u2014 No key\. \|/);
	assert.ok(table.endsWith('formatted\n'));
	assert.equal(command({ rules: ANSWERED, table, argv: ['--check'] }).writes.size, 0);
});

test('the check refuses another table, and none at all', () => {
	const message = `${path.relative(ROOT, TABLE).split(path.sep).join('/')} is stale; run node ${SELF}`;
	for (const table of ['# Phone parity table\n', undefined])
		assert.throws(() => command({ rules: ANSWERED, table, argv: ['--check'] }), { message });
});

test('broken rules, those of the phones or of the computers, stop the command', () => {
	const file = path.relative(ROOT, RULES).split(path.sep).join('/');
	assert.throws(() => command({}), {
		message: `Phone parity rules broken:\n${['Android', 'iOS']
			.map((phone) => `  - alpha: no rule of ${file} says what ${phone} does`)
			.join('\n')}`
	});
	assert.throws(() => command({ rules: ANSWERED, errors: ['one', 'two'] }), {
		message: 'Platform parity rules broken:\n  - one\n  - two'
	});
});
