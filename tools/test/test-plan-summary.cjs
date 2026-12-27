// tools/test/test-plan-summary.cjs

/**
 * ==============================================================================
 * MODULE: Change Impact Run Summary Tests
 * DESCRIPTION:
 * The run summary is where a developer reads what a push runs, what it leaves
 * out and why. These compare the whole page of a narrowed and of a complete run.
 *
 * ROOT CAUSE ENCODED:
 * The summary was only searched for a few words, so a lost row, a lost reason
 * or a check silently gone from the list of those left out passed every test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { summaryTable } = require('../ci/scope/plan-summary.cjs');

const lane = (runs, tail, reason, scope) => ({ runs, tail, reason, scope });
const full = { mode: 'full', rows: ['a', 'b'], whole: [], files: [] };

function narrowed() {
	const scoped = { mode: 'scoped', rows: ['a', 'b'], whole: ['b'], files: ['x', 'y'] };
	const plan = {
		lanes: {
			windows: lane(true, true, 'a | b changed', scoped),
			macos: lane(true, false, 'rows alone', { ...scoped, whole: [], files: [] }),
			linux: lane(false, false, 'green', full)
		},
		site: { runs: false, reason: 'no page' },
		android: { runs: true, reason: 'its data' },
		ios: { runs: false, reason: 'its data too' },
		common: { scope: { mode: 'scoped' }, reasons: ['one', 'two'] },
		features: ['hotstrings', 'settings']
	};
	const text = summaryTable({ narrow: true, reason: 'dev push' }, plan, ['Job A', 'Job B']);
	assert.equal(
		text,
		[
			'## Change impact plan',
			'',
			'Scope: narrowed to the changed files (dev push).',
			'',
			'| Part | Decision | Why |',
			'| --- | --- | --- |',
			'| Windows | runs | a \\| b changed |',
			'| Windows Unit tests | rows: a, b (whole); 2 listed file(s) |  |',
			'| Windows later stages | run |  |',
			'| macOS | runs | rows alone |',
			'| macOS Unit tests | rows: a, b |  |',
			'| macOS later stages | skipped |  |',
			'| Linux | skipped | green |',
			'| Android app | runs | its data |',
			'| iOS keyboard | skipped | its data too |',
			'| Common site chain | skipped | no page |',
			'| Common checks | the lots listed | one; two |',
			'',
			'Still red from an older run, run again whole: Job A, Job B.',
			'',
			'Features touched: hotstrings, settings.',
			'',
			'Left to the complete run of CI (main, a prerelease, or a manual run):',
			'',
			'- Screen readers: NVDA, VoiceOver and Orca',
			'- The real Windows driver used as a person does: menus, dialogs, keys, a pause, a reload',
			'- Rename drill on the three systems',
			'- Linux layout installer on every distribution',
			'- Update of the published macOS applications',
			'- Linux on the other distributions, and the package formats beside .deb, AppImage and archive',
			'- Unstable tests: every suite, several times, in random order',
			''
		].join('\n')
	);
}

function complete() {
	const whole = lane(true, true, 'release', full);
	const plan = {
		lanes: { windows: whole, macos: whole, linux: whole },
		site: { runs: true, reason: 'release' },
		android: { runs: false, reason: 'no file' },
		ios: { runs: true, reason: 'its folder' },
		common: { scope: { mode: 'full' }, reasons: [] },
		features: []
	};
	const text = summaryTable({ narrow: false, reason: 'publishing' }, plan, []);
	const rows = ['Windows', 'macOS', 'Linux'].flatMap((title) => [
		`| ${title} | runs | release |`,
		`| ${title} Unit tests | every row |  |`,
		`| ${title} later stages | run |  |`
	]);
	assert.equal(
		text,
		[
			'## Change impact plan',
			'',
			'Scope: complete (publishing).',
			'',
			'| Part | Decision | Why |',
			'| --- | --- | --- |',
			...rows,
			'| Android app | skipped | no file |',
			'| iOS keyboard | runs | its folder |',
			'| Common site chain | runs | release |',
			'| Common checks | every lot | nothing to check |',
			'',
			'No older red to carry.',
			'',
			'No feature domain touched.',
			''
		].join('\n')
	);
}

narrowed();
complete();
console.log('Change impact run summary: passed.');
