// tools/test/test-product-name-command.cjs

/**
 * ==============================================================================
 * MODULE: Product Name Inventory Command Test
 * DESCRIPTION:
 * Plants a checkout with its own rules file and states what each command line
 * of the inventory prints or writes on it.
 *
 * FEATURES & RATIONALE:
 * 1. Planted: the counts are chosen here, so the real tree decides nothing.
 * 2. The self-test is run against rules missing one class at a time: it must
 *    refuse each of them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const Inventory = require('../audit/product-name-occurrences.cjs');
const products = require('../lib/product/products.cjs');
const { rel } = require('../lib/repo-paths.cjs');
const { withScratchRepository } = require('./lib/scratch-repository.cjs');

const LAYOUT = products.name('layout', 'slug');
const APP = products.name('app', 'slug');
const RULES = rel('tools', 'audit', 'product-name-occurrences.rules.json');
const REPORT = rel('docs.audits', 'product-name-occurrences.json');

/** One rule per expectation of the self-test, in matching order. */
const PLANTED = [
	{ id: 'record', class: 'former_record', path: ['CHANGELOG.md'] },
	{ id: 'domain', class: 'domain', span: '//{layout.current.slug}\\.fr' },
	{ id: 'rdns', class: 'reverse_dns', span: '{rdns}' },
	{ id: 'repo', class: 'repo', span: 'adrienm7/{layout.current.slug}$' },
	{ id: 'exe', class: 'former_record', path: [`${rel('tools')}/**`], span: '\\.exe$' },
	{ id: 'word', class: 'app', step: 'one', near: 'quit ⟦' },
	{ id: 'app', class: 'app', step: 'one', segment: '{app.former.file_stem}' },
	{ id: 'later', class: 'app', defer: 'kept for now', segment: '_PLUS' },
	{ id: 'variant', class: 'layout', segment: '_base' },
	{ id: 'lab', class: 'lab', line: 'Lab editor' }
].map((rule) => ({ why: 'planted', ...rule }));

const rulesFile = (rules) =>
	JSON.stringify({
		schema: 1,
		exclude: ['skipped/**'],
		steps: [{ id: 'one', subject: 'refactor: one' }],
		areas: [{ id: 'docs', path: [`${rel('docs')}/**`, '*.md'] }],
		rules
	});

/** A checkout holding a few occurrences of each kind. */
function plant(repo, files = {}) {
	const former = products.manifest.products.app.former.find((entry) => !entry.folder_only);
	const all = {
		[RULES]: rulesFile(PLANTED),
		'CHANGELOG.md': `${former.file_stem}.exe\n`,
		[`${rel('docs')}/a.md`]: `the ${LAYOUT} Lab editor\n${LAYOUT}_base ${LAYOUT}_base\n`,
		'z.txt': `${former.file_stem} ${former.file_stem} ${former.file_stem}X\n${LAYOUT}_PLUS\n`,
		'b.txt': `   ${LAYOUT}_zz ${'w'.repeat(200)}\n${LAYOUT}_aa ${LAYOUT}_zz\n`,
		'skipped/s.txt': `${LAYOUT}\n`,
		'only-app.txt': `${APP}\n`,
		'binary.bin': `\u0000${LAYOUT}\n`,
		...files
	};
	for (const [file, text] of Object.entries(all)) repo.write(file, text);
	repo.write(`${rel('docs.audits')}/.keep`, '');
	repo.git('add', '-A');
	return former.file_stem;
}

/** What a command line prints. */
function run(repo, ...argv) {
	const chunks = [];
	const { log } = console;
	const { write } = process.stdout;
	console.log = (line) => chunks.push(`${line}\n`);
	process.stdout.write = (text) => chunks.push(text) > 0;
	try {
		Inventory.main(argv, { root: repo.root });
	} finally {
		console.log = log;
		process.stdout.write = write;
	}
	return chunks.join('');
}

/** The summary, and the report `--write` leaves. */
function summary(repo) {
	const former = plant(repo);
	const printed = [
		'11 occurrences in 4 files.',
		'  app: 3',
		'  app_deferred: 1',
		'  former_record: 1',
		'  lab: 1',
		'  layout: 2',
		'  unclassified: 3',
		''
	].join('\n');
	assert.equal(run(repo), printed);
	assert.equal(repo.has(REPORT), false, 'a summary writes nothing');
	assert.equal(run(repo, '--write'), `Wrote ${REPORT}.\n${printed}`);
	const text = repo.read(REPORT);
	assert.ok(text.endsWith('}\n') && text.includes('\n\t"total": 11,'));
	const report = JSON.parse(text);
	assert.match(report._comment, /^Written by \S+product-name-occurrences\.cjs --write from /);
	assert.deepEqual(
		{ ...report, _comment: undefined },
		{
			_comment: undefined,
			total: 11,
			files: 4,
			by_class: {
				app: 3,
				app_deferred: 1,
				former_record: 1,
				lab: 1,
				layout: 2,
				unclassified: 3
			},
			by_class_and_area: {
				app: { other: 3 },
				app_deferred: { other: 1 },
				former_record: { docs: 1 },
				lab: { docs: 1 },
				layout: { docs: 2 },
				unclassified: { other: 3 }
			},
			by_rule: { app: 3, lab: 1, later: 1, record: 1, variant: 2 },
			top_app_segments: { [former]: 2, [`${former}X`]: 1 },
			// The most frequent first, then by name.
			top_unclassified_segments: { [`${LAYOUT}_zz`]: 2, [`${LAYOUT}_aa`]: 1 }
		}
	);
	assert.deepEqual(Object.keys(report.by_class), [
		'app',
		'app_deferred',
		'former_record',
		'lab',
		'layout',
		'unclassified'
	]);
	assert.deepEqual(Object.keys(report.top_unclassified_segments)[0], `${LAYOUT}_zz`);
}

/** `--list` names each occurrence of a class, narrowed by rule and area. */
function listing(repo) {
	const former = plant(repo);
	assert.equal(
		run(repo, '--list', 'lab'),
		`${rel('docs')}/a.md:1:${LAYOUT}\tthe ${LAYOUT} Lab editor\n`
	);
	const unclassified = run(repo, '--list', 'unclassified').split('\n');
	assert.equal(
		unclassified[0],
		`b.txt:1:${LAYOUT}_zz\t${`${LAYOUT}_zz ${'w'.repeat(200)}`.slice(0, 160)}`
	);
	assert.equal(unclassified.length, 4);
	const app = [`z.txt:1:${former}`, `z.txt:1:${former}`, `z.txt:1:${former}X`];
	const heads = (...argv) =>
		run(repo, ...argv)
			.split('\n')
			.filter(Boolean)
			.map((line) => line.split('\t')[0]);
	assert.deepEqual(heads('--list', 'app'), app);
	// With a rule, `app` covers what that rule defers too.
	assert.deepEqual(heads('--list', 'app', '--rule', 'later'), [`z.txt:2:${LAYOUT}_PLUS`]);
	assert.deepEqual(heads('--list', 'app_deferred'), [`z.txt:2:${LAYOUT}_PLUS`]);
	assert.deepEqual(heads('--list', 'app', '--rule', 'app'), app);
	assert.deepEqual(heads('--list', 'layout', '--area', 'docs'), [
		`${rel('docs')}/a.md:2:${LAYOUT}_base`,
		`${rel('docs')}/a.md:2:${LAYOUT}_base`
	]);
	assert.equal(run(repo, '--list', 'layout', '--area', 'other'), '');
	assert.equal(run(repo, '--list', 'layout', '--rule', 'lab'), '');
	assert.equal(run(repo, '--list', 'unclassified', '--rule', 'lab'), '');
}

/** The sixty most frequent segments of each list are kept, ties by name. */
function top(repo) {
	const numbered = (stem) =>
		Array.from({ length: 61 }, (_, i) => `${stem}${String(i).padStart(2, '0')}`);
	const names = numbered(`${LAYOUT}_n`);
	const former = plant(repo);
	const apps = numbered(`${former}_`);
	repo.write('b.txt', `${[...names].reverse().join(' ')} ${names[60]}\n`);
	repo.write('z.txt', `${[...apps].reverse().join(' ')} ${apps[60]}\n`);
	repo.git('add', '-A');
	run(repo, '--write');
	const report = JSON.parse(repo.read(REPORT));
	for (const [list, all] of [
		[report.top_unclassified_segments, names],
		[report.top_app_segments, apps]
	])
		assert.deepEqual(Object.keys(list), [all[60], ...all.slice(0, 59)]);
}

/** The self-test passes on rules that keep its classes apart, and on no less. */
function selfTest(repo) {
	plant(repo);
	assert.equal(run(repo, '--self-test'), 'product-name occurrences self-test: OK\n');
	const needed = ['record', 'domain', 'rdns', 'repo', 'exe', 'word', 'variant', 'lab'];
	for (const id of needed) {
		repo.write(RULES, rulesFile(PLANTED.filter((rule) => rule.id !== id)));
		assert.throws(() => run(repo, '--self-test'), assert.AssertionError, id);
	}
}

for (const scenario of [summary, listing, top, selfTest]) withScratchRepository(scenario);

// The command reads this repository from any folder; loaded, it does nothing.
const script = require.resolve('../audit/product-name-occurrences.cjs');
const node = (args) => execFileSync(process.execPath, args, { encoding: 'utf8' });
assert.equal(node(['-e', `require(${JSON.stringify(script)})`]), '');
assert.match(node([script, '--self-test']), /self-test: OK/);
console.log('product-name inventory command: ok');
