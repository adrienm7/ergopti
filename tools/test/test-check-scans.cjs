// tools/test/test-check-scans.cjs

/**
 * ==============================================================================
 * TEST MODULE: Selection Of The Checks That Scan Folders
 * DESCRIPTION:
 * On 2026-12-23 a new .ahk file with a typed delay passed two pre-push hooks and
 * turned dev red: the timer inventory reads the whole driver, names no file, and
 * so was never picked. A file planted in each folder a check scans must pick it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { expand, REPO_ROOT } = require('#paths');
const Scans = require('./lib/check-scans.cjs');
const { APP_ROOT, loadInventory } = require('./lib/change-features.cjs');
const { checkSources } = require('./lib/check-sources.cjs');
const { changeCheckIds } = require('./verify-change.cjs');
const { filesRead, scannedFolders, unscannedFolders, census } = require('./record-check-scans.cjs');

const record = Scans.readRecord();
const checks = loadInventory(REPO_ROOT).checks.filter((check) => check.always !== true);
const chosen = (file) => changeCheckIds([file], () => '');

// 1/ The delay that got through, on each driver, by the ids the hook runs.
const TIMERS = checks.find(({ args }) => args[0]?.endsWith('/test-fast-timer-inventory.cjs')).id;
for (const [driver, extension] of [
	['windows', 'ahk'],
	['macos', 'lua'],
	['linux', 'lua']
])
	assert.ok(
		chosen(`${APP_ROOT}/${driver}/core/planted/new.${extension}`).has(TIMERS),
		`a new ${driver} file runs the timer inventory`
	);

// 2/ Every check, for a new file of every folder it was seen scanning.
let planted = 0;
for (const { id } of checks)
	for (const scan of record.checks[id]?.scans ?? []) {
		const file = `${expand(path.posix.dirname(scan))}/planted/new${path.posix.basename(scan).slice(1)}`;
		const [check] = checks.filter((one) => one.id === id);
		const picked = Scans.checksScanning([check], [file], checkSources);
		// An entry gone stale is judged by the source, which must name the extension.
		const stale = Scans.sourceHash(checkSources(check)) !== record.checks[id].source;
		assert.ok(picked.length === 1 || stale, `${file} runs ${id}`);
		planted++;
	}
assert.ok(planted > 1000, `${planted} files planted`);

// 3/ A stale entry, a missing one, a folder that moved and a new place are judged by
// the source: it lists folders and names the extension, or it is left out.
const scanner = { id: 'scanner' };
const sources = [
	{ depth: 0, source: "readdirSync(folder).filter((name) => name.endsWith('.ahk'))" }
];
const WINDOWS = `${APP_ROOT}/windows`;
const place = `${WINDOWS}/core/*.ahk`;
const file = `${WINDOWS}/core/new.ahk`;
const elsewhere = `${WINDOWS}/ai/new.ahk`;
const pick = (entry, one, unscanned = []) =>
	Scans.createSelection({ checks: entry ? { scanner: entry } : {}, unscanned })(
		[scanner],
		[one],
		() => sources
	).length === 1;
const fresh = { source: Scans.sourceHash(sources), scans: [place] };
assert.ok(pick(fresh, file));
assert.ok(!pick(fresh, elsewhere, [`${WINDOWS}/ai/*.ahk`]), 'a place it does not scan');
assert.ok(pick(fresh, elsewhere), 'a place nobody had seen');
assert.ok(pick(undefined, file), 'no entry');
assert.ok(pick({ ...fresh, source: 'old' }, elsewhere, [place]), 'a changed check');
assert.ok(pick({ ...fresh, scans: [`${WINDOWS}/gone/*.ahk`] }, file), 'a moved folder');
assert.ok(!pick(undefined, `${WINDOWS}/core/new.toml`), 'another extension');

// 4/ A helper that lists folders is part of what an entry stands for; others are not.
const helper = (source) => Scans.sourceHash([...sources, { depth: 1, source }]);
assert.notEqual(helper('fs.readdirSync(a)'), helper('fs.readdirSync(b)'));
assert.equal(helper('const A = 1;'), helper('const A = 2;'));

// 5/ What strace writes: reads of any program count, copies, writes and listings do not.
const inside = (name) => `${REPO_ROOT}/${name}`;
const line = (pid, name, flags = 'O_RDONLY|O_CLOEXEC') =>
	`${pid}  openat(AT_FDCWD<${REPO_ROOT}>, "${name}", ${flags}) = 3<${inside(name)}>`;
assert.deepEqual(
	filesRead(
		[
			'7  execve("/usr/bin/python3", ["python3", "x.py"], 0x7f /* 9 vars */) = 0',
			line(7, 'a.py'),
			line(7, 'folder', 'O_RDONLY|O_DIRECTORY'),
			line(7, 'written.txt', 'O_WRONLY|O_CREAT'),
			'8  execve("/usr/bin/cp", ["cp", "-r"], 0x7f /* 9 vars */) = 0',
			line(8, 'copied.lua'),
			'9  execve("/usr/bin/git", ["git", "grep", "x"], 0x7f /* 9 vars */) = 0',
			line(9, 'grepped.lua'),
			'9  openat(AT_FDCWD</tmp>, "/etc/hosts", O_RDONLY) = 4</etc/hosts>'
		].join('\n')
	),
	['a.py', 'grepped.lua']
);

// 6/ A folder counts when nearly all of it was read, the highest such one alone.
const tree = ['a', 'b', 'c', 'd', 'e', 'f'].flatMap((name) => [
	`planted/one/${name}.ahk`,
	`planted/two/${name}.ahk`
]);
const all = census(tree);
assert.deepEqual(scannedFolders(tree, all), ['planted/*.ahk']);
assert.deepEqual(
	scannedFolders(
		tree.filter((name) => name.includes('/one/')),
		all
	),
	['planted/one/*.ahk']
);
assert.deepEqual(scannedFolders(tree.slice(0, 3), all), [], 'a few files it names');
assert.deepEqual(unscannedFolders([...tree, 'top.ahk'], ['planted/one/*.ahk']), [
	'*.ahk',
	'planted/two/*.ahk'
]);

console.log(`[OK] ${planted} planted files each run the check that scans their folder.`);
