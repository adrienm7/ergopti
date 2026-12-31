// tools/test/test-structure-ahk-scriptdir.cjs

/**
 * ==============================================================================
 * MODULE: Structure Plan AutoHotkey Script-Directory Climbs
 * DESCRIPTION:
 * A Windows test that run_all.ahk includes runs with A_ScriptDir set to
 * windows/tests, so A_ScriptDir . "\..\adapters\file_system.ahk" names the
 * driver's adapter whatever folder the test lives in. The plan read such a
 * climb from the test's own folder, found nothing there and left it: after
 * S04 the keystats reaper child included an adapter that no longer existed
 * and never finished. The climb now starts at windows/tests for included
 * tests; a standalone fixture keeps reading from its own folder. A production
 * entry script launched on its own (#Include %A_ScriptDir%\..\x.ahk) climbs
 * from its own folder too: S09 broke the UIA worker's includes that way.
 * ==============================================================================
 */

'use strict';

const { REPO_ROOT: REPO, expand: repoPath } = require('#paths');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const Plan = require('../audit/structure/plan.cjs');
const Apply = require('../audit/structure/apply-step.cjs');
const { TREES_REL } = require('../lib/paths.cjs');

const ADAPTER = 'windows/adapters/file_system.ahk';

function run() {
	// Once the step that moves the adapter has landed, the case is gone.
	if (!fs.existsSync(path.join(REPO, TREES_REL, ADAPTER))) {
		console.log('[OK] AutoHotkey script-directory climbs: the adapter step has landed.');
		return;
	}
	const { map } = Plan.moveMap();
	const step = Plan.steps(map).find((s) => s.moves.some(([o]) => o === ADAPTER));
	const stepMap = new Map(
		[...map].map(([o, t]) => [o, step.moves.some(([so]) => so === o) ? t : o])
	);
	const fresh = map.get(ADAPTER).slice('windows/'.length).replace(/\//g, '\\');
	const text = "\t. '#Include ' . A_ScriptDir . '\\..\\adapters\\file_system.ahk' . \"`n\"\n";

	const included = repoPath('{ergoptia.windows}/tests/unit/zz_probe/test_zz_probe.ahk');
	const rows = Plan.scanFile(included, text, Plan.referenceContext(stepMap));
	assert.ok(!rows.some((r) => Plan.REFUSED_KINDS.has(r.kind)), JSON.stringify(rows));
	const out = Apply.rewriteText(text, rows, new Map(), included);
	assert.ok(out.includes(`A_ScriptDir . '\\..\\${fresh}'`), out);

	// A standalone fixture runs from its own folder: the same climb names
	// nothing of the driver from there, and stays as written.
	const fixture = repoPath('{ergoptia.windows}/tests/fixtures/zz_probe_fixture.ahk');
	const fixtureRows = Plan.scanFile(fixture, text, Plan.referenceContext(stepMap));
	assert.equal(Apply.rewriteText(text, fixtureRows, new Map(), fixture), text);
	// An entry script launched on its own (the UIA worker, the bundled app
	// entry) includes from %A_ScriptDir%, its own folder: the climb follows.
	const entry = repoPath('{ergoptia.windows}/modules/zz_probe/zz_probe_entry.ahk');
	const include = '#Include %A_ScriptDir%\\..\\..\\adapters\\file_system.ahk\n';
	const entryRows = Plan.scanFile(entry, include, Plan.referenceContext(stepMap));
	assert.ok(!entryRows.some((r) => Plan.REFUSED_KINDS.has(r.kind)), JSON.stringify(entryRows));
	const entryOut = Apply.rewriteText(include, entryRows, new Map(), entry);
	assert.ok(entryOut.includes(`%A_ScriptDir%\\..\\..\\${fresh}`), entryOut);
	// A scattered folder: kept while it holds files, refused once emptied.
	const folder = '\tRoot := A_ScriptDir . "\\..\\zz_probe_dir\\"\n';
	const keeps = new Map([
		['windows/zz_probe_dir/a.ahk', 'windows/core/zz_a/a.ahk'],
		['windows/zz_probe_dir/b.ahk', 'windows/zz_probe_dir/b.ahk']
	]);
	const kept = Plan.scanFile(included, folder, Plan.referenceContext(keeps));
	assert.ok(!kept.some((r) => Plan.REFUSED_KINDS.has(r.kind)), JSON.stringify(kept));
	const empties = new Map([
		['windows/zz_probe_dir/a.ahk', 'windows/core/zz_a/a.ahk'],
		['windows/zz_probe_dir/b.ahk', 'windows/core/zz_b/b.ahk']
	]);
	const emptied = Plan.scanFile(included, folder, Plan.referenceContext(empties));
	assert.ok(
		emptied.some((r) => r.kind === 'dir-split'),
		JSON.stringify(emptied)
	);
	console.log(`[OK] an included test's A_ScriptDir climb follows the file ${step.id} moves.`);
}

run();
