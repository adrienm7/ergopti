// tools/test/test-mutation-import-wizard-preview.cjs

/**
 * ==============================================================================
 * MODULE: Import Wizard Preview Test
 * DESCRIPTION:
 * What the dialog shows of a source before anything is written: its format and
 * counts, each row with its status, replacement, category and choices, the
 * notes on what is not imported or unreadable, and a structure report without
 * any value for a file nothing recognizes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadPage, file, text, run } = require('./support/mutation-import-wizard-page.cjs');

const APP = require('../lib/product/products.cjs').name('app', 'display');

const DATA = {
	sections: [
		{
			name: 'work',
			description: 'Travail',
			entries: [{ trigger: 'dup', output: 'same' }]
		},
		{ name: 'Bare', entries: [{ trigger: 'clash', output: 'mine' }] }
	]
};

const template = { template: true, alternatives: ['two {{}}', 'three'], pick: 'choose' };

const EXPORT = JSON.stringify({
	format: 'personal-hotstrings/1',
	sections: [
		{
			description: 'Travail',
			entries: [
				{ trigger: 'dup', output: 'same' },
				{ trigger: 'clash', output: 'x{{}y{}}z' },
				{ trigger: 'l80', output: 'a'.repeat(80) },
				{ trigger: 'l81', output: 'b'.repeat(81) },
				{ trigger: 'off', output: 'o', enabled: false },
				{ trigger: 'alt', output: 'one {{}}', ...template },
				{ trigger: 'act', output: '', action: 'run' }
			]
		},
		{ name: 'Bare', entries: [{ trigger: 'zq', output: 'B' }] },
		{ name: 'Fresh', entries: [{ trigger: 'nx', output: 'N' }, 5] }
	]
});

const NEW_CHOICES = ['add', 'off', 'leave'];
const TAKEN_CHOICES = ['keep', 'replace', 'rename'];

/** An opened page holding the export above. */
async function previewed() {
	const page = loadPage({ data: DATA });
	page.open();
	await page.files(file('e.json', EXPORT));
	return page;
}

/** The lines of one row, as the user reads it. */
function expectedRow({ index, status, trigger, output, category, resolution, extra = [] }) {
	const id = `import-resolution-0-${index}`;
	const choices = status === 'new' ? NEW_CHOICES : TAKEN_CHOICES;
	return [
		`      tr class="import-row ${status}" data-importRow="0:${index}"`,
		`        td | ${text('import.status.' + status)}`,
		'        th scope="row"',
		`          code | ${trigger}`,
		'        td',
		`          code | ${output}`,
		...extra,
		`        td | ${category}`,
		'        td',
		`          label for="${id}" class="import-resolution" | ${text('import.col.resolution')} `,
		`            span class="theme-sr-only" | ${trigger}`,
		`            select id="${id}"`,
		...choices.map(
			(value) =>
				`              option value="${value}"${value === resolution ? ' selected' : ''} | ${text('import.resolution.' + value)}`
		)
	];
}

const isNew = (index, trigger, output, category, more) => ({
	index,
	status: 'new',
	trigger,
	output,
	category,
	resolution: 'add',
	...more
});

const results = [
	`          ol start="2" aria-label="${text('editor.hotstrings.results.legend')}"`,
	'            li',
	'              code | two {{}}',
	'            li',
	'              code | three'
];

const ROWS = [
	{
		index: 0,
		status: 'duplicate',
		trigger: 'dup',
		output: 'same',
		category: 'Travail',
		resolution: 'keep'
	},
	{
		index: 1,
		status: 'conflict',
		trigger: 'clash',
		output: 'x{y}z',
		category: 'Travail',
		resolution: 'keep'
	},
	isNew(2, 'l80', 'a'.repeat(80), 'Travail'),
	isNew(3, 'l81', `${'b'.repeat(80)}…`, 'Travail'),
	isNew(4, 'off', 'o', 'Travail', {
		resolution: 'off',
		extra: ['          ul class="import-checks"', `            li | ${text('import.turned_off')}`]
	}),
	isNew(5, 'alt', 'one {{}}', 'Travail', { extra: results }),
	isNew(6, 'zq', 'B', 'Bare'),
	isNew(7, 'nx', 'N', text('import.category_new', { name: 'Fresh' }))
];

/** The table of a source is named, headed, and says of each row what will happen to it. */
async function checkRows() {
	const page = await previewed();
	const [wrap] = page.all('.import-table-wrap');
	assert.deepEqual(page.outline(wrap), [
		'div class="import-table-wrap" tabindex="0" role="group" aria-label="e.json"',
		'  table class="import-table"',
		'    thead',
		'      tr',
		...['status', 'trigger', 'output', 'category', 'resolution'].map(
			(column) => `        th scope="col" | ${text('import.col.' + column)}`
		),
		'    tbody',
		...ROWS.flatMap(expectedRow)
	]);
	assert.equal(page.$('import-confirm').textContent, text('import.confirm', { count: 6 }));
	assert.equal(page.$('import-confirm').disabled, false);
	assert.deepEqual(page.record.saves, []);
}

/** A source is headed by its name, format and counts; its notes are closed lists with a count. */
async function checkGroup() {
	const page = await previewed();
	const [group] = page.all('section', page.$('import-groups')).slice(-1);
	const lines = page.outline(group);
	const formats = page.context.HOTSTRING_IMPORT.formats;
	const options = lines.filter((line) => line.startsWith('      option'));
	assert.equal(options.length, formats.length + 1);
	assert.equal(options[0], `      option value | ${text('import.format_unknown')}`);
	assert.ok(options.includes('      option value="own_export" selected | ' + APP));
	assert.equal(options.filter((line) => line.includes(' selected')).length, 1);
	const table = lines.findIndex((line) => line.includes('import-table-wrap'));
	const head = lines.slice(0, table).filter((line) => !line.startsWith('      option'));
	assert.deepEqual(head, [
		'section class="import-group" aria-labelledby="import-title-0"',
		'  header class="import-group-head"',
		'    h3 id="import-title-0" | e.json',
		`    label for="import-format-0" | ${text('import.format_label')}`,
		'    select id="import-format-0"',
		`    button type="button" class="btn btn-sm btn-s" id="import-remove-0" aria-label="${text('import.remove_source')} e.json" | ${text('import.remove_source')}`,
		`  p | ${text('import.group_counts', { new: 6, duplicate: 1, conflict: 1, skipped: 1 })}`
	]);
	const notes = lines.slice(lines.findIndex((line) => line.startsWith('  details')));
	assert.deepEqual(notes, [
		'  details id="import-skipped-0"',
		`    summary | ${text('import.skipped_title')} (1)`,
		'    ul',
		`      li | act — ${text('import.skip.action')} (run)`,
		'  details id="import-warnings-0"',
		`    summary | ${text('import.warnings_title')} (1)`,
		'    ul',
		`      li | e.json#Fresh:2 — ${text('import.warn.unreadable_entry')}`
	]);
}

/** A note without a label names its place; a source without rows shows no table. */
async function checkNotesOnly() {
	const page = loadPage();
	page.open();
	await page.files(file('a.csv', 'trigger,replacement\n,empty\n'));
	assert.equal(page.all('table').length, 0);
	const items = page.all('li').filter((item) => item.textContent.startsWith('a.csv'));
	assert.deepEqual(
		items.map((item) => item.textContent),
		[`a.csv:2 — ${text('import.skip.no_trigger')}`]
	);
	assert.equal(page.all('details', page.$('import-groups')).length, 1);
	assert.equal(page.$('import-confirm').disabled, true);
	assert.equal(page.$('import-confirm').textContent, text('import.nothing'));
}

/** A conflict with another row of this import says so, and a translation to check is listed. */
async function checkWithinImport() {
	const page = loadPage();
	page.open();
	await page.files(file('a.csv', 'trigger,replacement\nzq,zed\nzq,zed\n'));
	assert.equal(
		page.rows()[1][0],
		`${text('import.status.duplicate')} (${text('import.against_import')})`
	);
	await page.files(
		file('m.yml', 'matches:\n  - trigger: ":zz"\n    replace: "zed"\n    propagate_case: true\n')
	);
	const checks = page.all('ul').filter((list) => list.className === 'import-checks');
	assert.deepEqual(checks.flatMap(page.outline), [
		'ul class="import-checks"',
		`  li | ${text('import.lookalike.case_propagation')}`
	]);
}

/** An unrecognized file shows its structure without its contents, to copy. */
async function checkDiagnostic() {
	const page = loadPage();
	page.open();
	await page.files(file('x.bin', 'secret\u0000\u0001'));
	const [group] = page.all('section', page.$('import-groups'));
	const [report] = page.all('pre', group);
	const shown = report.textContent;
	assert.equal(JSON.parse(shown).files[0].extension, 'bin');
	assert.equal(shown.includes('secret'), false);
	assert.equal(shown, JSON.stringify(JSON.parse(shown), null, 2));
	const lines = page.outline(group);
	const after = lines.slice(lines.findIndex((line) => line.startsWith('  p')));
	assert.equal(after[0], `  p | ${text('import.diagnostic_hint')}`);
	assert.equal(
		after[1],
		`  pre class="import-report" tabindex="0" aria-label="${text('import.diagnostic_title')}" | ${shown.split('\n')[0]}\n${shown.split('\n').slice(1).join('\n')}`
	);
	assert.equal(
		after[2],
		`  button type="button" class="btn btn-sm btn-s" | ${text('import.copy_report')}`
	);
	await page.press(text('import.copy_report'));
	assert.deepEqual(page.clipboard, [shown]);
	assert.equal(page.status(), text('import.copied'));
	assert.equal(page.$('import-confirm').disabled, true);
}

/** Changing the format reads the source again; « not recognized » goes back to detection. */
async function checkFormatChange() {
	const page = loadPage();
	page.open();
	await page.files(file('t.csv', 'zq,zed\n'));
	assert.equal(page.$('import-format-0').value, 'csv');
	await page.choose('import-format-0', 'atext');
	assert.equal(page.$('import-format-0').value, 'atext');
	await page.choose('import-format-0', '');
	assert.equal(page.$('import-format-0').value, 'csv');
	await page.choose('import-format-0', 'espanso');
	assert.equal(page.$('import-format-0').value, 'espanso');
	assert.equal(page.all('table').length, 0, 'the CSV rows are gone');
	assert.equal(page.$('import-confirm').disabled, true);
	assert.deepEqual(page.record.saves, []);
}

run('ok - import wizard preview: 6 checks', async () => {
	await checkRows();
	await checkGroup();
	await checkNotesOnly();
	await checkWithinImport();
	await checkDiagnostic();
	await checkFormatChange();
});
