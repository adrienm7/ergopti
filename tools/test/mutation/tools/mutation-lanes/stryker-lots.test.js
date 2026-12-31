// tools/test/mutation/tools/mutation-lanes/stryker-lots.test.js

/**
 * ==============================================================================
 * MODULE: The Parts A Stryker Lot Is Cut In
 * DESCRIPTION:
 * A lot too large for one run is judged area by area, group by group or script by
 * script: each part has to name sources that exist, the tests that see them first,
 * and nothing of another part.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import paths from '../../../../lib/paths.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import behaviour from '../../../test-analyzer-formats-behaviour.cjs';
import { inFolder, writeFiles } from '../mutation-ahk/lib/suite.js';
import { configOf, loadModule, mutatedFiles, scriptsOf, workers } from './lib/stryker-config.js';

const TESTS = repoPaths.rel('tools.test');
const FULL = { break: 100, low: 100, high: 100 };
const isFile = (file) => fs.statSync(path.join(repoPaths.REPO_ROOT, file)).isFile();

test('each layout analysis target has a script, and tests that load it', async () => {
	const targets = await configOf('analyzer-formats.targets.cjs');
	const folder = paths.sharedRel('ui/layout_analysis');
	for (const [name, { script, tests, existing }] of Object.entries(targets)) {
		assert.equal(path.basename(script), `${name}.js`);
		assert.ok(isFile(`${folder}/${script}`), script);
		assert.deepEqual(tests, [`${name}.`]);
		assert.ok(behaviour.testFiles(tests).length + existing.length > 0, `${name} has no test`);
		assert.deepEqual(
			existing.filter((file) => !isFile(`${TESTS}/${file}`)),
			[]
		);
	}
	const existing = Object.entries(targets).map(([name, target]) => [name, target.existing.length]);
	assert.deepEqual(Object.fromEntries(existing.filter(([, count]) => count > 0)), {
		layout_formats: 6,
		layout_us_keys: 1,
		layout_text_levels: 1,
		pdf_text: 1,
		corpus_files: 2,
		analysis_panel: 3,
		fingering_editor: 3,
		info_popover: 3
	});
});

const COMPARER = 'analyzer-comparer.stryker.cjs';
const COMPARER_TESTS = `${TESTS}/analyzer-comparer`;
const PAGE_FOLDER = paths.sharedRel('ui/layout_analysis');
const PAGE = `${PAGE_FOLDER}/comparer_page.js`;
// Each area of the page: the function it starts at, and the tests that see it first.
const AREAS = {
	state: [null, 'state-'],
	analysis: ['analysisOptions', 'analysis-'],
	pareto: ['paretoName', 'pareto-'],
	trace: ['traceInput', 'trace-'],
	tabs: ['showTab', 'pareto-', 'trace-'],
	duel: ['frameDiffRows', 'duel-', 'bug-store-'],
	table: ['renderNgrams', 'table-', 'bug-csv-'],
	details: ['renderHands', 'details-'],
	heatmap: ['drawBoard', 'heatmap-', 'bug-board-'],
	movement: ['movementOf', 'movement'],
	layouts: ['shareLink', 'layouts-', 'bug-corpus-'],
	settings: ['configStatus', 'settings-'],
	host: ['visibleLayoutIds', 'host-', 'bug-store-']
};

/** Runs some work from the root of a small repository: the lot reads its page from there. */
const from = (files, work) =>
	inFolder(async (folder) => {
		const before = process.cwd();
		writeFiles(folder, files);
		process.chdir(folder);
		try {
			return await work();
		} finally {
			process.chdir(before);
		}
	});

/** A page whose areas have two lines each, the first one starting the file. */
const pageText = Object.values(AREAS)
	.flatMap(([start], index) => [
		start === null ? '(() => {' : `\t\t${index % 2 ? 'async ' : ''}function ${start}() {`,
		'\t\t}'
	])
	.join('\n');

test('each area of the comparer page is its own lines, its tests first', () => {
	const own = Object.values(AREAS).flatMap(([, ...prefixes]) => prefixes);
	const names = [...new Set(own), 'analysers-', 'answers-', 'bug-answers-', 'aa', 'zz'].map(
		(prefix) => `${prefix}x.test.cjs`
	);
	const files = Object.fromEntries(names.map((name) => [`${COMPARER_TESTS}/${name}`, '']));
	files[`${COMPARER_TESTS}/analysis-helpers.cjs`] = '';
	return from({ ...files, [PAGE]: pageText }, async () => {
		const order = (first) => [
			...names.filter((name) => first.some((prefix) => name.startsWith(prefix))).sort(),
			...names.filter((name) => !first.some((prefix) => name.startsWith(prefix))).sort()
		];
		const command = (first) =>
			order(first)
				.map((name) => `node ${COMPARER_TESTS}/${name}`)
				.join(' && ');
		const load = (area, JOBS) => configOf(COMPARER, { AREA: area, JOBS });
		for (const [index, [area, [, ...prefixes]]] of Object.entries(AREAS).entries()) {
			const { mutate, commandRunner } = await load(area);
			assert.deepEqual(mutate, [`${PAGE}:${index * 2 + 1}-${index * 2 + 2}`], area);
			assert.equal(commandRunner.command, command(prefixes), area);
		}
		const ofFiles = async (area, prefixes, ...scripts) => {
			const { mutate, commandRunner } = await load(area);
			assert.deepEqual(
				mutate,
				scripts.map((script) => `${PAGE_FOLDER}/comparer/${script}.js`)
			);
			assert.equal(commandRunner.command, command(prefixes));
		};
		await ofFiles(
			'analysers',
			['analysers-'],
			'analyser_tab',
			'shared_view',
			'tabs_markup',
			'markup',
			'views_markup',
			'sheets_markup'
		);
		await ofFiles('answers', ['answers-', 'bug-answers-'], 'answers');
		const { mutate, commandRunner, ...rest } = await load('duel');
		assert.deepEqual(rest, {
			testRunner: 'command',
			reporters: ['json', 'clear-text', 'progress'],
			clearTextReporter: { allowColor: false, logTests: false, maxTestsToLog: 0 },
			jsonReporter: { fileName: 'reports/analyzer-comparer-duel.json' },
			thresholds: FULL,
			timeoutMS: 60000,
			concurrency: 4,
			tempDirName: '.stryker-tmp/duel',
			cleanTempDir: true,
			ignorePatterns: ['reports', '.stryker-tmp', '.claude', '.git', 'docs', 'build']
		});
		assert.equal((await load('duel', '7')).concurrency, 7);
		await assert.rejects(load('nothing'), {
			message: 'analyzer-comparer: set AREA to one of the areas, not nothing'
		});
	});
});

test('an area may start on the first line of the page', () =>
	from(
		{
			[`${COMPARER_TESTS}/pareto-x.test.cjs`]: '',
			[PAGE]: pageText.split('\n').slice(4).join('\n')
		},
		async () => {
			const { mutate } = await configOf(COMPARER, { AREA: 'pareto' });
			assert.deepEqual(mutate, [`${PAGE}:1-2`]);
		}
	));

test('an area whose function or tests are gone is refused', async () => {
	const load = () => configOf(COMPARER, { AREA: 'duel', JOBS: undefined });
	const some = { [`${COMPARER_TESTS}/duel-x.test.cjs`]: '' };
	const renamed = pageText.replace('frameDiffRows', 'newName');
	await assert.rejects(from({ ...some, [PAGE]: renamed }, load), {
		message: 'analyzer-comparer: comparer_page.js has no function frameDiffRows'
	});
	await assert.rejects(from({ [`${COMPARER_TESTS}/a.test.cjs`]: '', [PAGE]: pageText }, load), {
		message: 'analyzer-comparer: the area duel has no test'
	});
});

test('the real comparer page is cut in areas without a gap, each with its tests', async () => {
	const before = process.cwd();
	process.chdir(repoPaths.REPO_ROOT);
	try {
		let next = 1;
		for (const area of Object.keys(AREAS)) {
			const config = await configOf(COMPARER, { AREA: area });
			const [, first, last] = /:(\d+)-(\d+)$/.exec(config.mutate[0]).map(Number);
			assert.equal(first, next, area);
			next = last + 1;
			assert.equal(mutatedFiles(config).length, 1);
		}
		assert.equal(next - 1, fs.readFileSync(PAGE, 'utf8').split('\n').length);
		for (const area of ['analysers', 'answers'])
			assert.ok(mutatedFiles(await configOf(COMPARER, { AREA: area })).length > 0);
	} finally {
		process.chdir(before);
	}
});

test('each group of pages has its sources and the tests that must kill them', async () => {
	const name = 'ui-pages.stryker.mjs';
	const { GROUPS } = await loadModule(name, { MUTATION_GROUP: 'markdown' });
	const ran = new Set();
	for (const group of Object.keys(GROUPS)) {
		const config = await configOf(name, { MUTATION_GROUP: group });
		assert.ok(mutatedFiles(config).every(isFile), group);
		const scripts = scriptsOf(config);
		assert.deepEqual(scripts, [...scripts].sort());
		for (const script of scripts) {
			assert.match(script, new RegExp(`^${TESTS}/ui-pages/.*\\.test\\.[cm]js$`));
			ran.add(script);
		}
	}
	assert.ok(ran.size > Object.keys(GROUPS).length);
	const sources = async (group) => (await configOf(name, { MUTATION_GROUP: group })).mutate;
	const page = (file) => paths.sharedRel(`ui/${file}`);
	assert.deepEqual(await sources('download_window'), [
		page('download_window/script.js'),
		page('download_window/network_failure.js')
	]);
	assert.deepEqual(await sources('keyboards_editor'), [
		page('keyboards_editor/script.js'),
		page('keyboards_editor/keys.js')
	]);
	const { mutate, commandRunner, ...rest } = await configOf(name, { MUTATION_GROUP: 'redact' });
	assert.deepEqual(mutate, [page('redact.js')]);
	assert.match(commandRunner.command, /^node \S+redact-\S+( && node \S+redact-\S+)*$/);
	assert.deepEqual(rest, {
		testRunner: 'command',
		reporters: ['clear-text', 'json'],
		jsonReporter: { fileName: 'reports/mutation/ui-pages/redact.json' },
		thresholds: FULL,
		timeoutMS: 10000,
		concurrency: 8,
		tempDirName: '.stryker-tmp/redact',
		cleanTempDir: true,
		ignorePatterns: ['node_modules', 'reports', '.stryker-tmp', '.claude', '.git', 'static']
	});
	assert.deepEqual(await workers(name, { MUTATION_GROUP: 'redact' }, 1, 2, 3), [1, 1, 2]);
	const { readdirSync } = fs;
	fs.readdirSync = () => ['other.test.cjs'];
	try {
		await assert.rejects(configOf(name, { MUTATION_GROUP: 'redact' }), {
			message: 'no test for the group redact'
		});
	} finally {
		fs.readdirSync = readdirSync;
	}
	for (const wrong of [undefined, 'toString'])
		await assert.rejects(configOf(name, { MUTATION_GROUP: wrong }), {
			message: `MUTATION_GROUP must be one of ${Object.keys(GROUPS).join(', ')}`
		});
});
