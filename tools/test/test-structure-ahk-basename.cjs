// tools/test/test-structure-ahk-basename.cjs

/**
 * ==============================================================================
 * MODULE: Structure Plan AutoHotkey Base-Name Lookups
 * DESCRIPTION:
 * Windows tests read a production file by its base name through
 * _DriverFileSource, often behind a reader of their own:
 * _VpnRet_ReadSource("network_info.ahk"). S08 renamed that file to
 * core/network/adapters/info.ahk and left the lookups on the old name, so
 * four network info cases failed on CI. A quoted base name of a production
 * file the step renames now follows it; a name another production file
 * shares after the step (a new name, or an unmoved file's name another file
 * takes) would find neither, so the step is refused.
 * ==============================================================================
 */

'use strict';

const { REPO_ROOT: REPO, expand: repoPath } = require('#paths');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const Plan = require('../audit/structure/plan.cjs');
const Apply = require('../audit/structure/apply-step.cjs');
const { escapeRegExp } = require('../lib/text/text-escape.cjs');
const { TREES_REL } = require('../lib/paths.cjs');

const RENAMED = 'windows/adapters/network_info.ahk';
const FILE = repoPath('{ergoptia.windows}/tests/meta/zz_probe/test_zz_probe.ahk');

function run() {
	if (!fs.existsSync(path.join(REPO, TREES_REL, RENAMED))) {
		console.log('[OK] AutoHotkey base-name lookups: the network step has landed.');
		return;
	}
	const { map } = Plan.moveMap();
	const step = Plan.steps(map).find((s) => s.moves.some(([o]) => o === RENAMED));
	const stepMap = new Map(
		[...map].map(([o, t]) => [o, step.moves.some(([so]) => so === o) ? t : o])
	);
	const fresh = map.get(RENAMED).split('/').pop();
	const text = '\tSrc := _VpnRet_ReadSource("network_info.ahk")\n';
	const rows = Plan.scanFile(FILE, text, Plan.referenceContext(stepMap));
	assert.ok(!rows.some((r) => Plan.REFUSED_KINDS.has(r.kind)), JSON.stringify(rows));
	const out = Apply.rewriteText(text, rows, new Map(), FILE);
	assert.ok(out.includes(`_VpnRet_ReadSource("${fresh}")`), out);
	// A new base name another production file shares is refused.
	const shared = new Map(stepMap);
	shared.set('windows/adapters/zz_probe_other.ahk', `windows/core/zz_probe/${fresh}`);
	const refused = Plan.scanFile(FILE, text, Plan.referenceContext(shared));
	assert.ok(
		refused.some((r) => r.kind === 'dir-split'),
		JSON.stringify(refused)
	);
	// A file that stays is shadowed when another takes its name: S10 renames
	// infra/text_utils.ahk to core/text/engine/utils.ahk, beside the unmoved
	// modules/shortcuts/utils.ahk.
	const SHADOWER = 'windows/infra/text_utils.ahk';
	if (fs.existsSync(path.join(REPO, TREES_REL, SHADOWER))) {
		const shadowStep = Plan.steps(map).find((s) => s.moves.some(([o]) => o === SHADOWER));
		const shadowMap = new Map(
			[...map].map(([o, t]) => [o, shadowStep.moves.some(([so]) => so === o) ? t : o])
		);
		const lookup = '\tShortcutSrc := _AOPS_ReadSource("utils.ahk")\n';
		const shadowed = Plan.scanFile(FILE, lookup, Plan.referenceContext(shadowMap));
		assert.ok(
			shadowed.some((r) => r.kind === 'dir-split' && r.old === '"utils.ahk"'),
			JSON.stringify(shadowed)
		);
	}
	// A regular expression over the entry's #Include in a Windows source, dots
	// escaped and slashes not: the startup source identity matched
	// infra/bundle.ahk after S06 had moved it, and identified nothing.
	const BUNDLE = 'windows/infra/bundle.ahk';
	if (fs.existsSync(path.join(REPO, TREES_REL, BUNDLE))) {
		const bundleStep = Plan.steps(map).find((s) => s.moves.some(([o]) => o === BUNDLE));
		const bundleMap = new Map(
			[...map].map(([o, t]) => [o, bundleStep.moves.some(([so]) => so === o) ? t : o])
		);
		const source = repoPath('{ergoptia.windows}/infra/zz_probe_identity.ahk');
		const regex = '\t\t|| !RegExMatch(Entry, "im)^#Include\\s+infra/bundle\\.ahk\\s*$")\n';
		const regexRows = Plan.scanFile(source, regex, Plan.referenceContext(bundleMap));
		const regexOut = Apply.rewriteText(regex, regexRows, new Map(), source);
		const moved = escapeRegExp(map.get(BUNDLE).slice('windows/'.length));
		assert.ok(regexOut.includes(`#Include\\s+${moved}\\s*$`), regexOut);
	}
	// A regular expression over a suite entry's #Include climbs out of
	// windows/tests: \.\./infra/app_state\.ahk names the driver's file.
	const APP_STATE = 'windows/infra/app_state.ahk';
	if (fs.existsSync(path.join(REPO, TREES_REL, APP_STATE))) {
		const stateStep = Plan.steps(map).find((s) => s.moves.some(([o]) => o === APP_STATE));
		const stateMap = new Map(
			[...map].map(([o, t]) => [o, stateStep.moves.some(([so]) => so === o) ? t : o])
		);
		const meta = repoPath('{ergoptia.windows}/tests/meta/zz_probe/test_zz_probe_entry.ahk');
		const pattern =
			'"shared", "(?im)^#Include[ \\t]+\\.\\./infra/app_state\\.ahk(?=[ \\t]*\\r?$)",\n';
		const patternRows = Plan.scanFile(meta, pattern, Plan.referenceContext(stateMap));
		const patternOut = Apply.rewriteText(pattern, patternRows, new Map(), meta);
		const fresh = escapeRegExp(map.get(APP_STATE).slice('windows/'.length));
		assert.ok(patternOut.includes(`\\.\\./${fresh}(?=`), patternOut);
	}
	console.log(`[OK] a Windows base-name lookup follows the file ${step.id} renames.`);
}

run();
