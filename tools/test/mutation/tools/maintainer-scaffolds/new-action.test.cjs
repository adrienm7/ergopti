// tools/test/mutation/tools/maintainer-scaffolds/new-action.test.cjs

/**
 * ==============================================================================
 * MODULE: Keystroke Action Scaffold Mutation Suite
 * DESCRIPTION:
 * On a small catalogue held in memory, with the generator watched: the row,
 * picker place, labels and macOS projection the scaffold writes, and what it
 * refuses.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const repoPaths = require('../../../../lib/repo-paths.cjs');
const lib = require('../../../../maintainer/scaffold-lib.cjs');
const action = require('../../../../maintainer/new-action.cjs');
const { load } = require('../lib/load.cjs');
const { ROOT, scaffold } = require('./scaffold-harness.cjs');

const GENERATOR = '../codegen/actions/codegen-action-catalogue.cjs';
const CATALOGUE = action.CATALOGUE_REL;
const PROJECTION = action.PROJECTION_REL;
const locale = (code) => `${lib.LOCALES_REL}/${code}.json`;
const json = (value) => `${JSON.stringify(value, null, '\t')}\n`;
const PLACEHOLDER = '[sg_actions._modifier_chords_placeholder]';

const SOURCE = `[sg_actions.copy]
[ax_actions.scroll]
${PLACEHOLDER}

[sg_order]
items = [
    "#top",
    "##edition",
    "copy",
    "paste",
    "--sep",
    "##other",
    "cut",
]
`;

const ENGLISH = { 'platform_reason.none': 'no', 'sg_actions.copy': 'Copy', 'x.y': 'y' };
const projected = (first, label) => ({
	rows: [
		['head', 'Head', 'title'],
		[first, label, 'action'],
		['mid', 'Mid', 'action'],
		['end', 'End', 'action']
	]
});
const projection = () => ({
	entries_per_locale: 2,
	locales: { en: projected('copy', 'Copy'), fr: projected('paste', 'Coller') }
});
const tree = (source = SOURCE) => ({
	[CATALOGUE]: source,
	[PROJECTION]: JSON.stringify(projection()),
	[lib.ORDER_REL]: JSON.stringify({ order: ['en', 'fr'] }),
	[locale('en')]: json(ENGLISH),
	[locale('fr')]: json(ENGLISH),
	[lib.ALLOWLIST_REL]: json({ entries: {} })
});

const request = {
	id: 'zz_1',
	group: 'edition',
	en: 'Zed',
	fr: 'Zède',
	ahk: 'ctrl+shift+k',
	hs: 'f9',
	linux: 'ctrl+k'
};

/**
 * Loads the scaffold with the catalogue generator watched.
 * @param {Function} [generate] What the generator does with the planned text.
 * @returns {{plan: Function, judged: string[]}}
 */
function planner(generate = () => {}) {
	const judged = [];
	const { exports } = load('maintainer/new-action.cjs', {
		stubs: {
			[GENERATOR]: {
				CATALOGUE: path.join(repoPaths.REPO_ROOT, CATALOGUE),
				generate: (text) => {
					judged.push(text);
					generate(text);
				}
			}
		}
	});
	return { plan: exports.plan, judged };
}

const rows = (source, id) => source.split(`[sg_actions.${id}]\n`)[1].split('\n\n')[0].split('\n');

test('the files it edits are the catalogue, the macOS projection and the locales', () => {
	assert.match(CATALOGUE, /^[^\\]+\/[^\\]+\.toml$/);
	assert.ok(fs.existsSync(path.join(ROOT, CATALOGUE)));
	assert.match(PROJECTION, /script_action_original_catalogue_projection\.json$/);
	const inputs = action.inputs(ROOT);
	assert.deepEqual(inputs.slice(0, 2), [CATALOGUE, PROJECTION]);
	assert.deepEqual(inputs.slice(2), lib.localeInputs(ROOT));
});

test('a keystroke is modifiers then a key', () => {
	assert.deepEqual(action.splitCombo('ctrl+shift+k'), { key: 'k', mods: ['ctrl', 'shift'] });
	assert.deepEqual(action.splitCombo('F9'), { key: 'F9', mods: [] });
	for (const combo of ['', 'ctrl+', '+k', 'ctrl++k'])
		assert.throws(() => action.splitCombo(combo), {
			message: `keystroke « ${combo} »: write mods+key, such as ctrl+shift+k`
		});
});

test('an action for the three OSes gets one emit row each', () => {
	const { plan, judged } = planner();
	const files = plan(tree(), request);
	const source = files[CATALOGUE];
	assert.deepEqual(rows(source, 'zz_1'), [
		'platform = "all"',
		'emit_ahk_key = "k"',
		'emit_ahk_mods = ["ctrl","shift"]',
		'emit_hs_key = "f9"',
		'emit_hs_mods = []',
		'emit_linux = "ctrl+k"'
	]);
	assert.equal(
		source,
		SOURCE.replace(
			PLACEHOLDER,
			`[sg_actions.zz_1]\n${rows(source, 'zz_1').join('\n')}\n\n${PLACEHOLDER}`
		).replace('    "paste",\n', '    "paste",\n    "zz_1",\n')
	);
	assert.deepEqual(judged, [source]);
	assert.equal(JSON.parse(files[locale('fr')])['sg_actions.zz_1'], 'Zède');
	assert.equal(JSON.parse(files[locale('en')])['sg_actions.zz_1'], 'Zed');
});

test('the macOS projection places the action after the one it follows', () => {
	const files = planner().plan(tree(), request);
	const made = projection();
	made.locales.en.rows.splice(2, 0, ['zz_1', 'Zed', 'action']);
	made.locales.fr.rows.splice(2, 0, ['zz_1', 'Zède', 'action']);
	made.entries_per_locale = 3;
	assert.equal(files[PROJECTION], json(made));
	assert.equal(Object.keys(files).length, 5);
});

test('the last heading takes the action at its end', () => {
	const plan = planner().plan;
	const files = plan(tree(), {
		...request,
		group: 'other',
		hs: undefined,
		'reason-hs': 'platform_reason.none'
	});
	assert.ok(files[CATALOGUE].includes('    "cut",\n    "zz_1",\n]\n'));
});

test('an OS left out gives its reason and gets no emit row', () => {
	const { plan } = planner();
	const reason = 'platform_reason.none';
	const only = (driver) => {
		const made = { id: 'zz', group: 'edition', en: 'Z', fr: 'Y', [driver]: 'ctrl+k' };
		for (const other of ['ahk', 'hs', 'linux'])
			if (other !== driver) made[`reason-${other}`] = reason;
		return plan(tree(), made);
	};
	assert.deepEqual(rows(only('linux')[CATALOGUE], 'zz'), [
		'platform = "linux"',
		`reason_ahk = "${reason}"`,
		`reason_hs = "${reason}"`,
		'emit_linux = "ctrl+k"'
	]);
	assert.equal(only('linux')[PROJECTION], undefined);
	assert.deepEqual(rows(only('ahk')[CATALOGUE], 'zz'), [
		'platform = "ahk"',
		`reason_hs = "${reason}"`,
		`reason_linux = "${reason}"`,
		'emit_ahk_key = "k"',
		'emit_ahk_mods = ["ctrl"]'
	]);
	const two = plan(tree(), { ...request, linux: undefined, 'reason-linux': reason });
	assert.equal(rows(two[CATALOGUE], 'zz_1')[0], 'platform = "ahk,hs"');
});

test('a missing, unknown or foreign reason key is refused', () => {
	for (const reason of [undefined, true, 'platform_reason.unknown', 'sg_actions.copy'])
		assert.throws(
			() => planner().plan(tree(), { ...request, linux: undefined, 'reason-linux': reason }),
			{
				message: '--reason-linux: name the platform_reason.* key that says why linux has no zz_1'
			}
		);
});

test('a bad or taken id, no keystroke or a bad one is refused before the generator', () => {
	const { plan, judged } = planner();
	for (const id of ['Zz', '1z', '_z', 'z-z', ' z', 'z ', ''])
		assert.throws(() => plan(tree(), { ...request, id }), {
			message: `id « ${id} »: write lowercase snake_case`
		});
	for (const id of ['copy', 'scroll'])
		assert.throws(() => plan(tree(), { ...request, id }), {
			message: `action ${id} already exists`
		});
	assert.throws(() => plan(tree(), { id: 'zz', group: 'edition' }), {
		message: 'give the keystroke of at least one OS (--ahk, --hs or --linux)'
	});
	for (const driver of ['ahk', 'hs', 'linux'])
		assert.throws(() => plan(tree(), { ...request, [driver]: 'ctrl+' }), /mods\+key/);
	assert.throws(() => plan(tree(SOURCE.replace(PLACEHOLDER, '')), request), {
		message: `${CATALOGUE}: ${PLACEHOLDER} was not found`
	});
	assert.deepEqual(judged, []);
});

test('only a heading of the picker order is a group', () => {
	const { plan } = planner();
	for (const group of ['editio', 'dition', 'copy', 'sep', 'none'])
		assert.throws(() => plan(tree(), { ...request, group }), {
			message: `--group « ${group} »: not a heading of [sg_order]`
		});
	const decoy = SOURCE.replace('[sg_order]', '[x]\nitems = [\n    "##edition",\n]\n\n[sg_order]');
	const made = plan(tree(decoy), request)[CATALOGUE];
	assert.ok(made.includes('    "paste",\n    "zz_1",\n'));
	assert.ok(made.includes('[x]\nitems = [\n    "##edition",\n]\n'));
});

test('an empty group takes the action right under its heading', () => {
	const source = SOURCE.replace('    "##other",\n', '    "##empty",\n    "##other",\n');
	const made = planner().plan(tree(source), {
		...request,
		group: 'empty',
		hs: undefined,
		'reason-hs': 'platform_reason.none'
	});
	assert.ok(made[CATALOGUE].includes('    "##empty",\n    "zz_1",\n    "##other",\n'));
});

test('another list of the picker order is left alone', () => {
	const extra = '[sg_order]\nfirst = [\n    "##edition",\n]\n';
	const made = planner().plan(tree(SOURCE.replace('[sg_order]\n', extra)), request)[CATALOGUE];
	assert.ok(made.includes(extra));
	assert.ok(made.includes('    "paste",\n    "zz_1",\n'));
});

test('an action macOS has before the heading does not count for the group', () => {
	const source = SOURCE.replace(
		'    "##edition",\n    "copy",\n    "paste",\n',
		'    "copy",\n    "##edition",\n    "other_1",\n'
	);
	assert.throws(() => planner().plan(tree(source), request), /macOS has no action before zz_1/);
});

test('what the generator refuses, the scaffold refuses', () => {
	const { plan } = planner(() => {
		throw new Error('generator says no');
	});
	assert.throws(() => plan(tree(), request), { message: 'generator says no' });
});

test('a group macOS has no earlier action of is left to be added by hand', () => {
	const bare = SOURCE.replace('    "copy",\n    "paste",\n', '    "other_1",\n');
	assert.throws(() => planner().plan(tree(bare), request), {
		message: `${PROJECTION}: macOS has no action before zz_1 in its group; add it by hand`
	});
});

const command = [
	...['zz_1', '--group', 'edition', '--en', 'Zed', '--fr', 'Zède'],
	...['--ahk', 'ctrl+shift+k', '--hs', 'f9', '--linux', 'ctrl+k']
];
const generator = {
	CATALOGUE: path.join(repoPaths.REPO_ROOT, CATALOGUE),
	generate: () => {}
};

test('the command writes the planned files and says what comes next', async () => {
	const run = scaffold('new-action.cjs', {
		argv: command,
		texts: tree(),
		stubs: { [GENERATOR]: generator }
	});
	assert.deepEqual(
		run.runs.map((r) => r.label),
		['new:action']
	);
	await run.runs[0].main();
	const planned = planner().plan(tree(), request);
	assert.deepEqual(run.reads, [
		['locales', ROOT],
		[ROOT, [CATALOGUE, PROJECTION, 'locale-input']]
	]);
	assert.equal(run.written.length, 1);
	assert.equal(run.written[0][0], ROOT);
	assert.deepEqual({ ...run.written[0][1] }, { ...planned });
	assert.deepEqual(run.logs, [
		['added action zz_1 (5 files); run npm run gen to write the driver catalogues.']
	]);
});

test('a command without one id and a group says how to call it', async () => {
	for (const argv of [command.slice(1), ['a', ...command], ['zz', '--en', 'z']]) {
		const run = scaffold('new-action.cjs', {
			argv,
			texts: tree(),
			stubs: { [GENERATOR]: generator }
		});
		await assert.rejects(run.runs[0].main(), {
			message:
				'usage: npm run new:action -- <id> --group <heading> --en "<label>" --fr "<label>" [--ahk mods+key] [--hs mods+key] [--linux combo]'
		});
		assert.deepEqual([run.reads, run.written], [[], []]);
	}
	assert.deepEqual(scaffold('new-action.cjs', { isMain: false }).runs, []);
});
