// tools/test/mutation/tools/mutation-lanes/stryker-configs.test.js

/**
 * ==============================================================================
 * MODULE: What Each Stryker Configuration Runs
 * DESCRIPTION:
 * A configuration that mutates no file, runs no test or accepts a lower score says
 * nothing: each is loaded as Stryker loads it, and what it asks for is compared with
 * what its lot needs and with the files of the repository.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';

import paths from '../../../../lib/paths.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { configOf, mutatedFiles, scriptsOf, workers } from './lib/stryker-config.js';

const { rel } = repoPaths;
const MODULES = `${rel('tools')}/mutation/modules`;
const TESTS = rel('tools.test');
const FULL = { break: 100, low: 100, high: 100 };
const COMMAND = { testRunner: 'command', cleanTempDir: true };

/** A configuration, whose sources and scripts all exist. */
async function checked(name, variables, processors) {
	const config = await configOf(name, variables, processors);
	assert.ok(mutatedFiles(config).length > 0, `${name} mutates nothing`);
	assert.deepEqual(
		scriptsOf(config).filter((script) => script.startsWith('no ')),
		[]
	);
	return config;
}

test('the editor lot runs its package against its tests', async () => {
	assert.deepEqual(await checked('editor.stryker.mjs'), {
		...COMMAND,
		commandRunner: { command: `node ${TESTS}/test-editor-package.cjs` },
		mutate: [`${rel('editor')}/src/**/*.js`],
		coverageAnalysis: 'off',
		reporters: ['clear-text', 'progress', 'json'],
		thresholds: FULL,
		timeoutMS: 30000,
		concurrency: 8,
		tempDirName: '.stryker-tmp',
		symlinkNodeModules: true,
		ignorePatterns: ['reports', '.stryker-tmp', '.claude']
	});
	assert.deepEqual(await workers('editor.stryker.mjs', {}, 1, 2, 3), [1, 1, 2]);
});

test('the generator lot runs one source with its own tests, or all of them', async () => {
	const name = 'generator.stryker.cjs';
	const common = `${rel('generator')}/src/common`;
	const whole = {
		testRunner: 'command',
		commandRunner: { command: `node ${MODULES}/generator.harness.cjs` },
		mutate: [`${common}/**/*.cjs`, `${common}/**/*.js`],
		ignorePatterns: [
			'**',
			`!${rel('generator')}/**`,
			`!${MODULES}/**`,
			`!${rel('tools.lib')}/repo-paths.cjs`,
			'!manifest/paths.json',
			'!package.json'
		],
		reporters: ['clear-text', 'json'],
		jsonReporter: { fileName: 'reports/mutation/generator.json' },
		clearTextReporter: { allowColor: false, logTests: false },
		tempDirName: '.stryker-tmp/generator',
		concurrency: 8,
		timeoutMS: 20000,
		thresholds: FULL
	};
	const unset = { GENERATOR_SOURCE: undefined, MUTATION_CONCURRENCY: undefined };
	assert.deepEqual(await checked(name, unset), whole);
	assert.deepEqual(await checked(name, { ...unset, GENERATOR_SOURCE: 'klc.cjs' }), {
		...whole,
		commandRunner: { command: `node ${MODULES}/generator.harness.cjs klc.cjs` },
		mutate: [`${common}/**/klc.cjs`],
		jsonReporter: { fileName: 'reports/mutation/generator-klc.cjs.json' },
		tempDirName: '.stryker-tmp/generator-klc.cjs'
	});
	assert.deepEqual(await workers(name, unset, 1, 2, 3), [1, 1, 2]);
	assert.deepEqual(await workers(name, { ...unset, MUTATION_CONCURRENCY: '5' }, 1), [5]);
});

test('the optimizer lot mutates the packages, and leaves the verdict to its harness', async () => {
	assert.deepEqual(await checked('optimizer.stryker.mjs'), {
		...COMMAND,
		commandRunner: { command: `node ${MODULES}/optimizer.harness.cjs` },
		mutate: [
			`${rel('optimizer')}/src/common/*.js`,
			`${rel('optimizer')}/src/web/*.js`,
			`${rel('corpus')}/src/common/*.js`,
			`${rel('packages')}/features/emulator/src/web/*.js`
		],
		reporters: ['json', 'clear-text'],
		jsonReporter: { fileName: 'reports/mutation/optimizer.json' },
		clearTextReporter: { logTests: false, reportTests: false },
		thresholds: { ...FULL, break: null },
		timeoutMS: 3600000,
		concurrency: 9,
		tempDirName: '.stryker-tmp',
		ignorePatterns: [
			'node_modules',
			'reports',
			'.stryker-tmp',
			'.mutation-cache',
			'.claude',
			'.git'
		]
	});
});

test('the video lot runs the tests of the film, all of them or those asked for', async () => {
	const name = 'video.stryker.mjs';
	const command = (...tests) =>
		tests.map((one) => `node ${TESTS}/svelte-site/video/video-${one}.test.cjs`).join(' && ');
	const config = await checked(name, { VIDEO_TESTS: undefined });
	const plugins = [path.join(repoPaths.REPO_ROOT, MODULES, 'video-presentation-ignorer.mjs')];
	const sources = `${rel('video')}/src/{common,node}`;
	assert.deepEqual(config, {
		...COMMAND,
		commandRunner: {
			command: command(
				'lib',
				'components',
				'scenes-story',
				'scenes-keys',
				'scripts',
				'prepare',
				'audio',
				'driver-facts'
			)
		},
		mutate: [
			`${sources}/**/*.{ts,tsx,mjs}`,
			`!${sources}/**/*.d.ts`,
			`!${rel('video')}/src/common/styles.ts`
		],
		plugins,
		ignorers: ['video-presentation'],
		reporters: ['html', 'clear-text', 'progress', 'json'],
		htmlReporter: { fileName: 'reports/mutation/video.html' },
		thresholds: FULL,
		timeoutMS: 10000,
		concurrency: 8,
		tempDirName: '.stryker-tmp',
		ignorePatterns: ['_generated', 'node_modules', 'reports', '.stryker-tmp', '.claude', '.git']
	});
	const some = await checked(name, { VIDEO_TESTS: 'audio lib' });
	assert.equal(some.commandRunner.command, command('audio', 'lib'));
	assert.deepEqual(await workers(name, {}, 1, 2, 3), [1, 1, 2]);
});

test('the site lot runs its harness on every source the site loads', async () => {
	const name = 'svelte-site.stryker.mjs';
	const site = rel('site');
	const runner = `node ${MODULES}/svelte-site/run-tests.mjs`;
	assert.deepEqual(await checked(name, { SITE_MUTATION_TESTS: undefined }), {
		...COMMAND,
		commandRunner: { command: runner },
		mutate: [`${site}/**/*.js`, `${site}/**/*.svelte`, `!${site}/lib/icons/icomoon/demo-files/**`],
		reporters: ['html', 'json', 'clear-text', 'progress'],
		htmlReporter: { fileName: 'reports/mutation/svelte-site.html' },
		jsonReporter: { fileName: 'reports/mutation/svelte-site.json' },
		thresholds: FULL,
		timeoutMS: 15000,
		dryRunTimeoutMinutes: 60,
		concurrency: 4,
		tempDirName: '.stryker-tmp',
		disableTypeChecks: false,
		ignorePatterns: ['/reports', '.stryker-tmp', '.claude', '.git', '/build', '/.site-static']
	});
	const { Instrumenter } = await import(
		createRequire(
			createRequire(import.meta.url).resolve('@stryker-mutator/core/package.json')
		).resolve('@stryker-mutator/instrumenter')
	);
	const before = Instrumenter.prototype.instrument;
	const some = await configOf(name, { SITE_MUTATION_TESTS: 'try-link control-type' });
	assert.notEqual(Instrumenter.prototype.instrument, before, 'components are prepared for it');
	assert.equal(some.commandRunner.command, `${runner} try-link control-type`);
	assert.deepEqual(await workers(name, {}, 1, 3, 4), [1, 1, 2]);
});

const TARGETS = await configOf('analyzer-formats.targets.cjs');

test('the layout analysis lot mutates one script at a time, in files of its own', async () => {
	const name = 'analyzer-formats.stryker.mjs';
	const unset = { MUTATION_RUN: undefined, MUTATION_WORKERS: undefined };
	const reports = 'reports/mutation/analyzer-formats';
	const asked = { ...unset, MUTATION_TARGET: 'best_swaps' };
	const config = {
		...COMMAND,
		disableTypeChecks: false,
		commandRunner: {
			command: `node --max-old-space-size=1500 ${path.relative(process.cwd(), path.join(repoPaths.REPO_ROOT, MODULES, 'analyzer-formats.harness.cjs'))}`
		},
		mutate: [paths.sharedRel('ui/layout_analysis/board/best_swaps.js')],
		reporters: ['clear-text', 'json'],
		jsonReporter: { fileName: `${reports}/best_swaps.json` },
		thresholds: FULL,
		timeoutMS: 60000,
		concurrency: 8,
		tempDirName: '.stryker-tmp/best_swaps',
		incremental: true,
		incrementalFile: `${reports}/incremental/best_swaps.json`,
		ignorePatterns: ['node_modules', '/build', 'reports', '.stryker-tmp', '.claude', '.git']
	};
	assert.deepEqual(await configOf(name, asked), config);
	const half = await configOf(name, { ...asked, MUTATION_RUN: 'half', MUTATION_WORKERS: '3' });
	assert.deepEqual(half, {
		...config,
		jsonReporter: { fileName: `${reports}/best_swaps-half.json` },
		tempDirName: '.stryker-tmp/best_swaps-half',
		incrementalFile: `${reports}/incremental/best_swaps-half.json`,
		concurrency: 3
	});
	assert.deepEqual(await workers(name, asked, 1, 2, 3), [1, 1, 2]);
	await assert.rejects(configOf(name, { ...unset, MUTATION_TARGET: 'nothing' }), {
		message: `MUTATION_TARGET must be one of ${Object.keys(TARGETS).join(', ')}`
	});
	for (const target of Object.keys(TARGETS))
		assert.equal(mutatedFiles(await configOf(name, { MUTATION_TARGET: target })).length, 1);
});
