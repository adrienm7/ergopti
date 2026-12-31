// tools/test/test-verify-change-features.cjs

/**
 * ==============================================================================
 * MODULE: verify-change Feature Map Self-Test
 * DESCRIPTION:
 * Proves that the change selector cannot leave a test or a feature unreached,
 * and replays the changes whose CI reds of 2026-12-16 were first seen in CI.
 *
 * FEATURES & RATIONALE:
 * 1. Every tracked driver test file selects the gate that runs it, so no test
 *    belongs to nothing.
 * 2. Every feature folder of every driver maps to at least one test of that
 *    driver or of the JS gate, so no source folder maps to no tests.
 * 3. A feature change on one driver selects the three driver suites and the
 *    feature's JS checks: a tap-hold edit runs every tap-hold test on every OS.
 * 4. The always-run cross-cutting checks are selected for every change and
 *    contain each check whose red reached dev on 2026-12-16 without a local
 *    selection.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { expand: repoExpand, rel } = require('#paths');
const { keptPath } = require('../lib/drivers/driver-tests.cjs');
const { checkDeclaredSettings } = require('./lib/declared-settings-check.cjs');
const Features = require('./lib/change-features.cjs');

const APP = Features.APP_ROOT;
const { DriverTestReaders } = require('./lib/driver-test-readers.cjs');
const {
	GATE_COMMANDS,
	FEATURE_DRIVER_GATES,
	changeCheckIds,
	driverTestScope,
	selectGates
} = require('./verify-change.cjs');

const ROOT = require('#paths').REPO_ROOT;
const failures = [];

/**
 * Records a failed assertion and continues, so one run lists every gap.
 * @param {boolean} condition Expected truth.
 * @param {string} message Failure description.
 */
function check(condition, message) {
	if (!condition) failures.push(message);
}

const tracked = execFileSync('git', ['ls-files', '-z'], {
	cwd: ROOT,
	encoding: 'utf8',
	maxBuffer: 1 << 28
})
	.split('\0')
	.filter(Boolean);
const inventory = Features.loadInventory(ROOT);
const domains = Features.featureDomains(ROOT);
assert(domains.length >= 10, `feature discovery found only ${domains.length} domains`);
assert(domains.includes('tap_hold'), 'tap_hold must be a feature domain');

// ==================================================
// ==================================================
// ======= 1/ Every test belongs to a gate ==========
// ==================================================
// ==================================================

const DRIVER_GATE = { windows: 'ahk-suite', macos: 'hs', linux: 'linux' };
let driverTests = 0;
for (const [driver, gate] of Object.entries(DRIVER_GATE)) {
	const prefix = `${APP}/${driver}/tests/`;
	const extension = driver === 'windows' ? '.ahk' : '.lua';
	for (const file of tracked) {
		if (!file.startsWith(prefix) || !file.endsWith(extension)) continue;
		driverTests += 1;
		check(
			selectGates([file], { full: true }).has(gate),
			`${file} belongs to no gate: ${gate} is not selected`
		);
	}
}
assert(driverTests > 1000, `driver test discovery found only ${driverTests} files`);
const TOOLS_TEST = repoExpand('{tools.test}');
for (const testFile of tracked.filter(
	(file) =>
		path.posix.dirname(file) === TOOLS_TEST && /^test-.+\.cjs$/.test(path.posix.basename(file))
)) {
	const gates = selectGates([testFile]);
	check(gates.has('js'), `${testFile} belongs to no gate: js is not selected`);
}

// ==================================================
// ==================================================
// ======= 2/ Every feature folder has tests ========
// ==================================================
// ==================================================

for (const domain of domains) {
	const driverTestsOf = Features.featureDriverTests(tracked, domain);
	const jsChecks = Features.featureJsChecks(inventory, domain);
	for (const root of Features.FEATURE_ROOTS) {
		const folder = path.join(ROOT, `${APP}/${root}/${domain}`);
		if (!fs.existsSync(folder)) continue;
		// A shared folder is consumed by the drivers, so their tests cover it.
		const own = root === 'common' ? [...driverTestsOf.values()].flat() : driverTestsOf.get(root);
		const shared = driverTestsOf.get('common');
		check(
			own.length + shared.length + jsChecks.length > 0,
			`${root}/${domain} maps to no tests: name a test of this feature after it`
		);
		if (root !== 'common')
			check(
				own.length > 0,
				`${root}/${domain} has no ${root} test naming the feature; its OS would run none of it`
			);
	}
}

// ==================================================
// ==================================================
// ======= 3/ Feature changes reach every OS ========
// ==================================================
// ==================================================

// The backup mount sits inside settings: its folder there must not hide its tests.
for (const [driver, file] of [
	['macos', 'common/settings/engine/backup/backup_job.lua'],
	['windows', 'windows/settings/engine/backup/backup_job.ahk']
]) {
	const { tests } = driverTestScope([`${APP}/${file}`], () => '');
	check(
		[...tests.get(driver)].some((one) => /\/test_backup_job\.[a-z]+$/.test(one)),
		`${file}: a change of the backup must run its own ${driver} tests`
	);
}

const tapHoldSources = [
	'windows/tap_hold/engine/tap_hold.ahk',
	'macos/tap_hold/engine/tap_hold.lua',
	'linux/tap_hold/engine/tap_hold.lua',
	'common/tap_hold/data/defaults.toml',
	'common/tests/corpus/tap_hold/vectors.json'
].map((file) => `${APP}/${file}`);
const tapHoldJs = Features.featureJsChecks(inventory, 'tap_hold')
	.filter((entry) => entry.always !== true)
	.map((entry) => entry.id);
assert(tapHoldJs.length >= 3, 'the tap-hold JS checks must be discovered by name');
for (const file of tapHoldSources) {
	const gates = selectGates([file]);
	for (const gate of FEATURE_DRIVER_GATES)
		check(gates.has(gate), `${file}: a tap-hold change must run ${gate}`);
	// A JSON or TOML change selects the whole JS gate, which covers feature-js.
	if (!gates.has('js'))
		check(
			tapHoldJs.every((id) => gates.get('feature-js')?.checks.includes(id)),
			`${file}: a tap-hold change must run every tap-hold JS check`
		);
}
const menuRow = rel('ergoptia.catalog', 'menu/menu.toml');
const menuGates = selectGates([menuRow], {
	changedText: () => '+[[rows]]\n+id = "tap_hold_key_delay"'
});
for (const gate of FEATURE_DRIVER_GATES)
	check(menuGates.has(gate), `a tap-hold row in menu.toml must run ${gate}`);
check(
	!selectGates([`${APP}/macos/tests/unit/test_probe.lua`]).has('ahk-suite'),
	'a test edit re-runs its own suite only'
);
check(
	!selectGates([`${APP}/windows/tap_hold/README.md`]).has('hs'),
	'prose under a feature folder runs no driver suite'
);

// ==================================================
// ==================================================
// ======= 3b/ Feature changes run only their tests =
// ==================================================
// ==================================================

// The pre-push run must finish in minutes: a tap-hold change runs the tap-hold
// test files of each OS, not the complete suites (about 13 h for the AHK one on
// the maintainer's PC). The complete suites stay in CI and in --all.
const DRIVER_OF = { 'ahk-suite': 'windows', hs: 'macos', linux: 'linux' };
const runnableCount = Object.fromEntries(
	Object.values(DRIVER_OF).map((driver) => [
		driver,
		tracked.filter((file) => Features.isRunnableTest(file, driver)).length
	])
);
const tapHoldScope = selectGates([`${APP}/windows/tap_hold/engine/tap_hold.ahk`]);
const menuScope = selectGates([menuRow], {
	changedText: () => '+[[rows]]\n+id = "tap_hold_key_delay"'
});
for (const [gate, driver] of Object.entries(DRIVER_OF)) {
	const files = tapHoldScope.get(gate)?.files || [];
	check(files.length > 0, `a tap-hold change must run the ${driver} tap-hold tests`);
	check(
		files.length < runnableCount[driver] / 10,
		`a tap-hold change must not run the complete ${driver} suite (${files.length} files)`
	);
	check(
		files.every((file) => Features.isRunnableTest(file, driver)),
		`a tap-hold change lists only files the ${driver} runner selects`
	);
	check(
		Features.featureRunnableTests(tracked, driver, 'tap_hold', null).every((file) =>
			files.includes(file)
		),
		`a tap-hold change runs every ${driver} test named after tap_hold`
	);
	check(
		JSON.stringify(menuScope.get(gate)?.files) === JSON.stringify(files),
		`a tap-hold row in menu.toml runs exactly the ${driver} tap-hold tests, not the menu ones`
	);
	check(
		selectGates([`${APP}/windows/tap_hold/engine/tap_hold.ahk`], { full: true }).get(gate)
			?.files === undefined,
		`--all keeps the complete ${driver} suite`
	);
}
checkDeclaredSettings({ check, selectGates, runnable: runnableCount });
// The recommended navigation layer belongs to layouts, and the Linux tap-hold
// manager's tests read it through two helpers: its change once reached dev with
// six of them red, unseen before CI (2026-12-23).
// A driver's suite reads tooling too: the replay's Lua test reads the macOS lane's
// workflow, and only CI ran it (run 51466833904). A mere comment selects nothing.
const laneScope = selectGates([rel('github.workflows', 'ci-macos.yml')]);
assert.ok(
	laneScope.get('hs')?.files.some((file) => file.endsWith('/test_e2e_exercises_real_dispatch.lua')),
	'a lane edit runs the Lua test that reads it'
);
assert.ok(!laneScope.has('ahk-suite') && !laneScope.has('linux'), 'no other suite reads it');
assert.ok(
	!selectGates([rel('tools.test', 'run-ahk-wine-suite.cjs')]).has('ahk-suite'),
	'named in comments'
);

// A test that lists folders names no file: the CapsWord single-source test was red on
// dev for this very file, after a gate that had not picked it (run 51471683187).
const sequenceScope = selectGates([`${APP}/linux/shortcuts/engine/sequences.lua`]);
assert.ok(
	sequenceScope
		.get('linux')
		.files.includes(
			`${APP}/linux/tests/meta/architecture/test_caps_word_auto_off_single_source.lua`
		),
	'a driver source runs the tests that scan its folders'
);

const layerScope = selectGates([`${APP}/common/layouts/data/layers.recommended.toml`]);
check(
	layerScope
		.get('linux')
		?.files?.includes(
			keptPath(`${APP}/linux/tests/unit/keyboard/tap_hold/test_manager_lifecycle.lua`)
		) === true,
	'shared data runs the tests of other features that read it through a helper'
);
for (const [gate, driver] of Object.entries(DRIVER_OF))
	check(
		(layerScope.get(gate)?.files || []).length < runnableCount[driver] / 4,
		`shared data must not run the complete ${driver} suite`
	);
check(
	Array.isArray(menuScope.get('js')?.checks) &&
		menuScope.get('js').checks.length > 0 &&
		menuScope.get('js').checks.length < inventory.checks.length / 2,
	'a data file runs the JS checks that read it, not the complete JS suite'
);
const macTest = keptPath(
	`${APP}/macos/tests/unit/keyboard/engine/config/test_tap_hold_shared_file.lua`
);
assert(tracked.includes(macTest), `${macTest} moved; name another macOS test here`);
check(
	JSON.stringify(selectGates([macTest]).get('hs')?.files) === JSON.stringify([macTest]),
	'a test edit runs that test file alone'
);
check(
	selectGates([TOOLS_TEST + '/verify-change.cjs']).get('format')?.changedOnly === true &&
		selectGates([TOOLS_TEST + '/verify-change.cjs'], { full: true }).get('format')?.changedOnly ===
			undefined,
	'a change checks the format of its own files; --all checks the whole tree'
);
const { wasInterrupted } = require('./verify-change.cjs');
check(wasInterrupted({ status: null, signal: 'SIGTERM' }), 'a killed gate is an interruption');
check(wasInterrupted({ status: 0xc000013a }), 'a Ctrl+C on Windows is an interruption');
check(wasInterrupted({ status: 130 }), 'a shell-reported SIGINT is an interruption');
check(!wasInterrupted({ status: 1 }), 'a failing gate is not an interruption');

// ==================================================
// ==================================================
// ======= 4/ Cross-cutting checks always run =======
// ==================================================
// ==================================================

const always = Features.alwaysCheckIds(inventory);
assert.equal(GATE_COMMANDS['cross-cutting'].npm, 'test:js:always');
const pkg = JSON.parse(fs.readFileSync(path.join(ROOT, 'package.json'), 'utf8'));
assert.match(pkg.scripts['test:js:always'], /run-js-suite\.cjs --always --jobs=auto$/);
for (const file of [
	`${APP}/macos/keyboard/engine/probe.lua`,
	`${APP}/windows/menu/engine/probe.ahk`,
	`${APP}/linux/platform/probe.lua`,
	repoExpand('{docs}/audits/performance/ahk/report.md')
])
	check(selectGates([file]).has('cross-cutting'), `${file}: cross-cutting checks must run`);
check(!selectGates([]).has('cross-cutting'), 'an empty change runs nothing');
// A script added to the root manifest runs what reads the scripts; any other change of it
// runs what loads the paths module, which is found through it. A comment of that module
// named the manifest, and each new test ran 499 checks (2026-12-29).
{
	const lines = (text) => changeCheckIds(['package.json'], () => text);
	const [first, last] = Object.entries(pkg.scripts).filter(
		(_, i, all) => !i || i === all.length - 1
	);
	const line = (sign, [name, command]) =>
		`${sign}\t\t${JSON.stringify(name)}: ${JSON.stringify(command)},`;
	const added = lines(line('+', first));
	const aliases = inventory.checks.find(({ args }) =>
		args[0]?.endsWith('/test-npm-aliases-match-the-suite.cjs')
	);
	check(added.has(aliases.id), 'a new script runs the check of the aliases');
	const moved = lines('+\t\t"left-pad": "^1.0.0",');
	check(added.size * 2 < moved.size, 'a new script runs far fewer checks than a dependency');
	check([...added].every((id) => moved.has(id)));
	const comma = `${line('-', last).slice(0, -1)}\n${line('+', last)}\n${line('+', first)}`;
	assert.equal(lines(comma).size, added.size, 'the line before gains a comma');
	for (const text of [
		line('-', first),
		`${line('-', [first[0], 'other'])}\n${line('+', first)}`,
		`${line('+', first)}\n+\t"imports": {`,
		line('+', [first[0], 'not what the manifest says']),
		''
	])
		assert.equal(lines(text).size, moved.size, `runs everything: ${text}`);
}
// A change the js rule matches drops the cross-cutting gate as covered by js,
// so the scoped js gate must carry every always-run check itself (until
// 2026-12-21 it carried none, and a tools/ change ran no ratchet).
for (const file of [
	TOOLS_TEST + '/verify-change.cjs',
	repoExpand('{tools.lib}/quality/literal-ratchet.cjs')
]) {
	const gates = selectGates([file]);
	const ran = new Set([
		...(gates.get('js')?.checks || []),
		...(gates.has('cross-cutting') ? always : [])
	]);
	const missing = always.filter((id) => !ran.has(id));
	check(
		missing.length === 0,
		`${file}: always-run checks skipped: ${missing.slice(0, 5).join(', ')}`
	);
}

// The repository-wide checks whose reds reached dev on 2026-12-16. The selector
// named the js gate for most of them, but the whole JS suite was not run
// before the push; these now run for every change, test edit or driver edit.
const MISSED_ON_2026_12_16 = {
	'js-0557': 'product-name literals only shrink',
	'js-0559': 'repository-path literals only shrink',
	'js-0251': 'npm alias parity',
	'js-0545': 'every referenced translation key resolves',
	'js-0508': 'shared literal inventory (Rule A)',
	'js-0507': 'structure folder bounds (Rule B)',
	'js-0233': 'logger closed vocabulary',
	'js-0039': 'architecture diagram in sync',
	'js-0556': 'Python sibling imports resolve after a move',
	'js-0296': 'formatting gate (Prettier ignore of a new workflow)'
};
for (const [id, label] of Object.entries(MISSED_ON_2026_12_16))
	check(always.includes(id), `${id} (${label}) must run for every change`);

// The introducing changes of that day, replayed by their driver files alone:
// each must select the gate that turned red in CI.
const REPLAYS = [
	// f5a46db32f: an AHK-only tap-hold timing fix broke the exe AV surface check.
	[
		['windows/platform/input/key_state.ahk'],
		['cross-cutting', 'windows-exe-surface', 'ahk-suite', 'hs', 'linux']
	],
	// 5c4f26d5fc: a macOS permissions page broke the logger vocabulary and Rule A.
	[
		['macos/onboarding/ui/permission_dialog/assistant.lua'],
		['cross-cutting', 'hs', 'ahk-suite', 'linux']
	],
	// 3fa4d8a6df: a menu row drawn on macOS only changed the Windows row count.
	[
		['../catalog/common/menu/menu.toml', 'macos/menu/engine/probe.lua'],
		['ahk-suite', 'hs', 'linux', 'js']
	],
	// 0478b5622c: a Linux config read fix broke a Linux tap-hold test run in order.
	[['linux/settings/engine/config_reader.lua'], ['cross-cutting', 'linux', 'hs', 'ahk-suite']]
];
for (const [files, expected] of REPLAYS) {
	const gates = selectGates(files.map((file) => path.posix.join(APP, file)));
	for (const gate of expected)
		check(gates.has(gate), `${files.join(', ')}: the 2026-12-16 replay must select ${gate}`);
}

// ==================================================
// ==================================================
// ======= 5/ AutoHotkey functions by name ==========
// ==================================================
// ==================================================

// e25347830b moved a line of DeadKey into DeadKeyOutputs. The capture tests, in the
// platform's folder, copy DeadKey into a script of their own: 17 were red, this gate green.
const layoutSource = `${APP}/windows/layouts/engine/layout.ahk`;
const captureTest = `${APP}/windows/tests/unit/platform/input/test_suppressive_capture_settlement.ahk`;
assert(tracked.includes(captureTest), 'the replayed capture test must exist');
check(
	selectGates([layoutSource]).get('ahk-suite').files.includes(captureTest),
	`${layoutSource}: the tests that extract DeadKey by name must run`
);

const probeSource = `${APP}/windows/layouts/engine/probe.ahk`;
const probeTests = `${APP}/windows/tests/unit/platform`;
const probeFiles = {
	[probeSource]: 'ProbeKept(Text) {\n\treturn Text\n}\n\tProbeNested(1)\n',
	[`${probeTests}/test_extracts.ahk`]: 'for Name in ["ProbeKept"]\n\t_DriverFuncBody(Name)\n',
	[`${probeTests}/test_extracts_removed.ahk`]: "Body := _DriverFuncBody('ProbeRemoved')\n",
	[`${probeTests}/test_only_mentions.ahk`]:
		'; ProbeKept, or "ProbeKept", in a comment\nProbeKept(1)\n',
	[`${probeTests}/test_other_name.ahk`]: 'Body := _DriverFuncBody("ProbeKeptToo")\n'
};
const probeReaders = new DriverTestReaders({
	trackedFiles: () => Object.keys(probeFiles),
	readTracked: (file) => probeFiles[file] ?? '',
	basenameCounts: () => new Map()
});
const extracting = (file, changed) =>
	probeReaders.testsExtracting(file, changed).map((test) => path.posix.basename(test));
assert.deepEqual(extracting(probeSource), ['test_extracts.ahk'], 'a string names the function');
assert.deepEqual(
	extracting(probeSource, '-ProbeRemoved(Text) {\n+\treturn Text'),
	['test_extracts.ahk', 'test_extracts_removed.ahk'],
	'a deleted function still reaches the tests that name it'
);
assert.deepEqual(extracting(`${probeTests}/test_extracts.ahk`), [], 'a test defines no source');
assert.deepEqual(extracting(probeSource.replace('.ahk', '.lua')), [], 'another language');

// A CI plan asks for the readers of the same files once for each of its parts: 15,679 times in
// 75 s on 2026-12-30. The second answer reads nothing.
const toolingFile = 'probe/tooling.toml';
const toolingTest = `${APP}/linux/tests/unit/platform/test_reads_tooling.lua`;
const toolingFiles = { [toolingFile]: '', [toolingTest]: 'read("probe/tooling.toml")\n' };
let toolingReads = 0;
const toolingReaders = new DriverTestReaders({
	trackedFiles: () => Object.keys(toolingFiles),
	readTracked: (file) => ((toolingReads += 1), toolingFiles[file] ?? ''),
	basenameCounts: () => new Map()
});
const toolingAnswer = toolingReaders.testsOfTooling(toolingFile);
assert.deepEqual(new Map(toolingAnswer).get('linux'), [toolingTest]);
const readsOfOne = toolingReads;
assert.ok(readsOfOne > 0);
assert.deepEqual(toolingReaders.testsOfTooling(toolingFile), toolingAnswer);
assert.deepEqual(toolingReaders.testsReading('linux', toolingFile), [toolingTest]);
assert.equal(toolingReads, readsOfOne, 'an answer is kept');
assert.deepEqual(new Map(toolingReaders.testsOfTooling('probe/other.toml')).get('linux'), []);

if (failures.length > 0) {
	console.error(`verify-change feature map: ${failures.length} problem(s):`);
	for (const failure of failures.slice(0, 50)) console.error(`  - ${failure}`);
	process.exit(1);
}
console.log(
	`[OK] verify-change feature map (${domains.length} features, ${driverTests} driver tests, ${always.length} always-run checks).`
);
