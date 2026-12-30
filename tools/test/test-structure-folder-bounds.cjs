// tools/test/test-structure-folder-bounds.cjs

/**
 * ==============================================================================
 * MODULE: Structure Folder Bounds Ratchet (Rule B)
 * DESCRIPTION:
 * Holds the shape of the driver trees to the named ledger of folders admitted
 * when the structure plan was written ({docs}/design/structure-plan.md),
 * structure-folder-bounds-ledger.json: folders outside
 * the 2..20 entry bounds (40 in tests), per tree, and the top-level folders
 * (features, core, platform, today's layers) present on one or two drivers
 * only. A
 * one-entry folder that mirrors a real folder on another driver is kept for
 * parity and not listed. A folder missing from the ledger fails by name; a
 * listed folder that is fixed fails too until its entry goes in the same
 * change, so the ratchet never carries slack a regression could hide in. A
 * bare count let a fixed folder and a new one cancel out and named neither.
 *
 * WHY A RATCHET:
 * The plan moves about three thousand files in some fifty steps, after the
 * feature work in flight lands. Until then the trees keep growing, and the
 * one thing that must not happen is a new oversized or single-entry folder,
 * or a new folder on one driver only, making the plan longer while it waits.
 *
 * The measurement is {tools}/audit/structure/census.cjs, which reads the Git
 * index only. `--update-baseline` drops the entries of fixed folders and
 * refuses while any folder is new; with `--allow-rise`, under
 * ERGOPTI_STRUCTURE_PHASE=2 only, it records the new folders of a structure
 * step instead, one `[RISE]` line each.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const Census = require('../audit/structure/census.cjs');
const { compareKnownDebt } = require('./lib/known-debt.cjs');

const LEDGER_FILE = path.join(__dirname, 'structure-folder-bounds-ledger.json');
const KEYS = ['code_oversized', 'code_singleton', 'tests_oversized', 'tests_singleton'];

/** The folders a census admits, per ledger section. */
function offenders(census) {
	const out = {};
	for (const tree of Object.keys(census.summary)) for (const k of KEYS) out[`${tree}.${k}`] = [];
	for (const f of census.folders) {
		// A one-entry folder whose counterpart on another driver is a real
		// folder is not listed: the feature-first tree gives every feature the
		// same sub-folders (engine/, adapters/, ui/, data/) on every driver, and
		// Rule B's "same tree" wins over "no singleton" ({docs}/design/
		// structure-plan.md, decisions). The census still reports them.
		if (f.violation !== 'oversized' && f.violation !== 'singleton') continue;
		out[`${f.tree}.${f.tests ? 'tests' : 'code'}_${f.violation}`].push(`${f.tree}/${f.folder}`);
	}
	// The top level only: a feature holds the sub-folders its code needs
	// (decided by the maintainer on 2026-11-11), so gestures/adapters/ exists
	// where gestures bind the OS; the census reports those asymmetries.
	out['drivers.mismatched_top_level'] = census.mismatches
		.filter((m) => !m.folder.includes('/'))
		.map((m) => `${m.folder} (on ${m.on.join(', ') || 'none'})`);
	return out;
}

/** Compares the found folders with the ledger; returns the failures. */
function compare(found, ledger) {
	const failures = [];
	for (const [section, folders] of Object.entries(found)) {
		const admitted = ledger[section];
		if (!admitted) {
			for (const folder of folders) failures.push(`${section}: new ${folder} (no ledger section)`);
			continue;
		}
		const reasons = Object.fromEntries(admitted.entries.map((entry) => [entry, admitted.reason]));
		const { added, fixed } = compareKnownDebt(folders, reasons);
		for (const folder of added) failures.push(`${section}: new ${folder}`);
		for (const folder of fixed)
			failures.push(
				`${section}: ${folder} is fixed; drop its entry in this change (--update-baseline)`
			);
	}
	for (const section of Object.keys(ledger))
		if (!section.startsWith('_') && !(section in found))
			failures.push(`${section}: ledger section without a measurement`);
	return failures;
}

/** The gate can fail: synthetic trees that break each bound. */
function selfTest() {
	const files = [];
	for (const d of Census.DRIVERS)
		for (let i = 0; i < 3; i++)
			files.push(
				`${d}/infra/a${i}.lua`,
				`${d}/ui/x/f${i}.lua`,
				`${d}/ui/z/f${i}.lua`,
				`${d}/modules/m${i}.lua`
			);
	const clean = Census.measure(files);
	const crowded = Census.measure([
		...files,
		...Array.from({ length: 25 }, (_, i) => `linux/infra/b${i}.lua`)
	]);
	assert.equal(clean.summary.linux.code_oversized, 0);
	assert.equal(crowded.summary.linux.code_oversized, 1, 'a 28-entry folder is oversized');
	const lonely = Census.measure([...files, 'macos/modules/only/one.lua']);
	assert.equal(lonely.summary.macos.code_singleton, 1, 'a one-entry folder is a singleton');
	const alone = Census.measure([...files, 'macos/launcher/a.swift', 'macos/launcher/b.swift']);
	assert.deepEqual(
		offenders(lonely)['drivers.mismatched_top_level'],
		[],
		'a sub-folder asymmetry is reported, not ratcheted'
	);
	assert.deepEqual(
		offenders(alone)['drivers.mismatched_top_level'],
		['launcher (on macos)'],
		'a top-level folder on one driver is a mismatch'
	);
	const parity = Census.measure([
		...files,
		'macos/ui/y/a.lua',
		'macos/ui/y/b.lua',
		'linux/ui/y/a.lua',
		'windows/ui/y.ahk'
	]);
	assert.equal(
		parity.summary.linux.code_singleton_parity,
		1,
		'a singleton mirroring a real folder is counted apart'
	);
	assert.equal(
		parity.mismatches.length,
		0,
		'a module that is one file on a driver is not a mismatch'
	);
	const exempt = Census.measure([...files, 'windows/vendor/one/x.ahk']);
	assert.equal(exempt.summary.windows.code_singleton, 0, 'vendor is exempt');
	assert.deepEqual(offenders(lonely)['macos.code_singleton'], ['macos/modules/only']);
	const ledger = { a: { reason: 'r', entries: ['x/one'] } };
	assert.equal(compare({ a: ['x/one', 'x/two'] }, ledger).length, 1, 'a new folder fails');
	assert.equal(compare({ a: [] }, ledger).length, 1, 'a fixed folder still listed fails');
	assert.equal(
		compare({ a: ['x/two'] }, ledger).length,
		2,
		'a fixed folder and a new one do not cancel out'
	);
	assert.deepEqual(compare({ a: ['x/one'] }, ledger), []);
}

function main() {
	selfTest();
	const census = Census.census();
	const totalFolders = Object.values(census.summary).reduce((n, s) => n + s.folders, 0);
	// A broken walk would measure nothing and pass forever.
	assert.ok(totalFolders > 500, `the census walked only ${totalFolders} folders`);
	const found = offenders(census);
	const ledger = JSON.parse(fs.readFileSync(LEDGER_FILE, 'utf8'));
	const failures = compare(found, ledger);

	if (process.argv.includes('--update-baseline')) {
		const rising = failures.filter((f) => /: new /.test(f));
		// A structure step may pass through a tree with more single-entry
		// folders than the last (the first core/ feature has one child until
		// the next fills it). Only the phase 2 runner may raise a count, and
		// only by naming each rise, which it writes into the step's commit.
		const allowRise =
			process.argv.includes('--allow-rise') && process.env.ERGOPTI_STRUCTURE_PHASE === '2';
		if (process.argv.includes('--allow-rise') && !allowRise) {
			console.error('[ERROR] --allow-rise is for the structure phase 2 runner only.');
			process.exit(1);
		}
		if (allowRise) for (const r of rising) console.log(`[RISE] ${r}`);
		if (rising.length > 0 && !allowRise) {
			console.error(
				'[ERROR] refusing to add to the structure ledger:\n    - ' + rising.join('\n    - ')
			);
			process.exit(1);
		}
		const out = { _comment: ledger._comment };
		for (const [section, folders] of Object.entries(found))
			out[section] = {
				reason: ledger[section]?.reason ?? `${section}, recorded by a structure step.`,
				entries: folders
			};
		fs.writeFileSync(LEDGER_FILE, JSON.stringify(out, null, '\t') + '\n', 'utf8');
		// The format gate holds the ledger like any other tracked JSON.
		require('../lint/format.cjs').prettierWrite([LEDGER_FILE]);
		console.log(
			`[OK] structure folder bounds ledger ${
				rising.length > 0 ? 'moved' : 'shrunk'
			} to the measurement.`
		);
		return;
	}
	if (failures.length > 0) {
		console.error('\x1b[31m[ERROR] structure folder bounds (Rule B):\x1b[0m');
		for (const f of failures) console.error('    - ' + f);
		console.error(
			repoPath(
				'    See {docs}/design/structure-plan.md; `node {tools}/audit/structure/census.cjs` measures the tree.'
			)
		);
		process.exit(1);
	}
	console.log(
		`\x1b[32m[OK] structure folder bounds (Rule B): every out-of-bounds folder named in the ` +
			`ledger; ${census.mismatches.length} architecture folders on one or two drivers.\x1b[0m`
	);
}

main();
