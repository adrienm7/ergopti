// tools/test/mutation/tools/maintainer-live/checks-hotstrings.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, Delays, Families And Delimiters
 * DESCRIPTION:
 * The hotstring delays, the autocorrection families and the handwritten
 * delimiters, against a scripted driver that keeps them as the real one should.
 * ==============================================================================
 */

import fs from 'node:fs';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { assertPass, assertVerdict } from './lib/expect.cjs';

const ROW = 'Hotstrings > Delays > Autocorrection delay: 500 ms (default)';
function delayWorld(o = {}) {
	return {
		script: {
			run: {
				rows: (args) => (args[0].startsWith('^') ? 'Enable [checked]' : (o.rows ?? ROW)),
				hotstring_delay: () => o.delay ?? 'delay=0.5 override=0'
			},
			errors: o.errors
		}
	};
}
const FAMILIES = ['brands_consumer', 'acronyms_tech', 'data_science'];
const DELAYS_PASS = `${FAMILIES.join(', ')}: the declared 0.5 s, no override, after Restore, Clear and a restart`;

test('hotstring delays pass when every family keeps the declared delay', async () => {
	await assertPass('hotstring-delays-recommended-cleared', delayWorld(), DELAYS_PASS);
});

for (const [name, answer, shown] of [
	['another delay', 'delay=0.75 override=0', '{"delay":"0.75","override":"0"}'],
	['an override', 'delay=0.5 override=1', '{"delay":"0.5","override":"1"}']
])
	test(`hotstring delays fail on ${name}`, async () => {
		const detail = ['after Restore', 'after Clear', 'after Clear and a restart']
			.flatMap((label) =>
				FAMILIES.map((family) => `${label}: ${family} reads ${shown}, 0.5 s expected`)
			)
			.join('; ');
		await assertVerdict(
			'hotstring-delays-recommended-cleared',
			delayWorld({ delay: answer }),
			'FAIL',
			detail
		);
	});

test('hotstring delays fail on a row that does not say the default', async () => {
	const rows = 'Hotstrings > Delays > Autocorrection delay: 750 ms';
	await assertVerdict(
		'hotstring-delays-recommended-cleared',
		delayWorld({ rows }),
		'FAIL',
		`after Clear the row reads: ${rows}; expected "Autocorrection delay: 500 ms (default)"`
	);
});

test('hotstring delays fail on a logged error', async () => {
	await assertVerdict(
		'hotstring-delays-recommended-cleared',
		delayWorld({ errors: ['[ERROR] h'] }),
		'FAIL',
		'the log holds an error: [ERROR] h'
	);
});

const SAMPLES = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('ergoptia.shared', 'tests', 'corpus', 'hotstrings', 'family_samples.json'),
		'utf8'
	)
).samples.filter((sample) => sample.family === 'autocorrection');

/**
 * Each private driver expands its own family's word and no other; `o.expands`
 * overrides which samples expand under which family.
 * @param {object} [o] expands(alone, sample), errors.
 */
function familyWorld(o = {}) {
	const expands = o.expands ?? ((alone, sample) => alone === sample.section);
	return {
		script: (session) => {
			const alone = session.replace(/^family-/, '');
			let typed = '';
			return {
				errors: o.errors,
				type: (lines) => {
					typed = lines.find(([kind]) => kind === 'text')[1];
				},
				run: {
					hse_buffer: () => {
						const sample = SAMPLES.find((one) => one.buffer === typed);
						const held = expands(alone, sample) ? sample.expected.replacement : typed;
						return `buffer=${held} `;
					}
				}
			};
		}
	};
}

test('each autocorrection family expands its own sample alone', async () => {
	await assertPass(
		'autocorrection-family-alone',
		familyWorld(),
		`${SAMPLES.length} families each expand their own sample and refuse the others`
	);
});

test('a family that expands nothing, and one that expands another, are named', async () => {
	const [first, second] = SAMPLES;
	await assertVerdict(
		'autocorrection-family-alone',
		familyWorld({
			expands: (alone, sample) =>
				alone === sample.section ? sample !== first : alone === first.section && sample === second
		}),
		'FAIL',
		[
			`${first.section} alone, ${first.buffer}: the engine holds "${first.buffer} ", not expanded`,
			`${first.section} alone, ${second.buffer}: the engine holds "${second.expected.replacement} ", expanded`
		].join('; ')
	);
});

test('each family reports the error its driver logged', async () => {
	await assertVerdict(
		'autocorrection-family-alone',
		familyWorld({ errors: ['[ERROR] f'] }),
		'FAIL',
		SAMPLES.map((sample) => `${sample.section}: the log holds [ERROR] f`).join('; ')
	);
});

test('autocorrection families need another driver to be closed', async () => {
	await assertVerdict('autocorrection-family-alone', { skip: 'busy' }, 'NOT EXECUTED', 'busy');
});

const CUSTOM = { key: 'custom_cur', char: '¤', label: 'Currency', consume: true };
const ADDED = { key: 'custom_new', char: '§', label: 'x', consume: true };
const record = (entry) =>
	`[[hotstrings.terminators]]\n${Object.entries(entry)
		.map(([key, value]) => `${key} = ${JSON.stringify(value)}\n`)
		.join('')}`;

/**
 * The delimiters as the driver keeps them after each action; `o` bends one.
 * @param {object} [o] comment, added, off, deleted, last (after the last start),
 *     rows (answers of the four row reads), restartOff.
 */
function delimiterWorld(o = {}) {
	const comment = o.comment ?? '# my own delimiters\n';
	const off = '[hotstrings.terminator_states]\ncustom_cur = false\n';
	let restarts = 0;
	const rows = [...(o.rows ?? ['Currency  [checked]', 'Currency', 'Currency', 'Added §'])];
	const write = (session, records, state = '') =>
		session.write('autohotkey/config.toml', comment + state + records.map(record).join(''));
	return {
		script: {
			run: {
				rows: () => rows.shift(),
				add_delimiter: (args, session) => write(session, o.added ?? [CUSTOM, ADDED]),
				click: (args, session) => write(session, o.added ?? [CUSTOM, ADDED], o.off ?? off),
				click_confirming: (args, session) => write(session, o.deleted ?? [ADDED]),
				info: 'pid=300 x'
			},
			restart: (session) => {
				restarts += 1;
				if (restarts === 1 && o.restartOff !== undefined)
					write(session, [CUSTOM, ADDED], o.restartOff);
				if (restarts === 2 && o.last) write(session, o.last);
				return 200;
			},
			errors: o.errors
		}
	};
}
const DELIMITERS = 'handwritten-delimiters';

test('handwritten delimiters survive Add, toggle, Delete and two restarts', async () => {
	await assertPass(
		DELIMITERS,
		delimiterWorld(),
		'a handwritten record kept its comment through Add, toggle, Delete and two restarts'
	);
});

const json = JSON.stringify;
for (const [name, o, detail] of [
	['no row', { rows: ['x', 'y', 'y', 'z'] }, 'the handwritten record has no row'],
	['an Add that adds nothing', { added: [CUSTOM] }, `after Add: ${json([CUSTOM])}`],
	[
		'an added record that does not consume',
		{ added: [CUSTOM, { ...ADDED, consume: false }] },
		`after Add: ${json([CUSTOM, { ...ADDED, consume: false }])}`
	],
	[
		'an Add that replaced the handwritten one',
		{ added: [ADDED, ADDED] },
		'Add lost the handwritten record'
	],
	['a lost comment', { comment: '' }, 'Add lost the comment above the handwritten records'],
	[
		'no stored state',
		{ off: '', rows: ['Currency', 'Currency', 'n'] },
		'the toggle stored no state; a restart lost the toggle'
	],
	[
		'a row still ticked',
		{ rows: ['Currency', 'Currency  [checked]', 'Currency', 'n'] },
		'the row stays ticked after the toggle'
	],
	[
		'a tick back after a start',
		{ rows: ['Currency', 'Currency', 'Currency [checked]', 'n'] },
		'a restart lost the toggle'
	],
	[
		'a state lost at a start',
		{ restartOff: '', rows: ['Currency', 'Currency', 'n'] },
		'a restart lost the toggle'
	],
	[
		'a Delete of the wrong one',
		{ deleted: [CUSTOM], last: [ADDED] },
		`after Delete: ${json([CUSTOM])}`
	],
	[
		'two records left',
		{ deleted: [ADDED, CUSTOM], last: [ADDED] },
		`after Delete: ${json([ADDED, CUSTOM])}`
	],
	[
		'a row left',
		{ rows: ['Currency', 'Currency', 'Currency', 'Currency'] },
		'the deleted record still has a row'
	],
	['a record back', { last: [ADDED, CUSTOM] }, `after the last restart: ${json([ADDED, CUSTOM])}`],
	['another record back', { last: [CUSTOM] }, `after the last restart: ${json([CUSTOM])}`],
	['an error', { errors: ['[ERROR] m'] }, 'the log holds an error: [ERROR] m']
])
	test(`handwritten delimiters fail on ${name}`, async () => {
		await assertVerdict(DELIMITERS, delimiterWorld(o), 'FAIL', detail);
	});

test('no delimiter record at all is reported', async () => {
	await assertVerdict(
		DELIMITERS,
		delimiterWorld({ added: [] }),
		'FAIL',
		'after Add: []; Add lost the handwritten record'
	);
});
