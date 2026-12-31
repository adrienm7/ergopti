// tools/test/test-check-scans.cjs

/**
 * ==============================================================================
 * TEST MODULE: Selection Of The Checks That Scan Folders
 * DESCRIPTION:
 * On 2026-12-23 a new .ahk file with a typed delay passed two pre-push hooks and
 * turned dev red: the timer inventory reads the whole driver, names no file, and
 * so was never picked. A file planted in each folder a check scans must pick it.
 * The next day a page of a folder of four files did the same: folders under five
 * files were left out of the record. Every file read is now recorded, and a check
 * that opens one its record leaves out is refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { expand, rel, REPO_ROOT } = require('#paths');
const Scans = require('./lib/check-scans.cjs');
const { APP_ROOT, loadInventory } = require('./lib/change-features.cjs');
const { checkSources } = require('./lib/check-sources.cjs');
const { changeCheckIds } = require('./verify-change.cjs');
const fs = require('node:fs');
const os = require('node:os');
const { spawnSync } = require('node:child_process');
const Guard = require('./lib/read-guard.cjs');
const Modules = require('./lib/module-reads.cjs');
const Recorder = require('./record-check-scans.cjs');
const { withScratchRepository } = require('./lib/scratch-repository.cjs');
const { carriedScans, namesGoneFile, standing } = require('./lib/carried-scans.cjs');
const { census, filesRead, knownPlaces, mayReadAdded, readEntries } = Recorder;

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
	for (const folder of ['core', 'planted'])
		assert.ok(
			chosen(`${APP_ROOT}/${driver}/${folder}/new.${extension}`).has(TIMERS),
			`a new ${driver} file in ${folder} runs the timer inventory`
		);

// 2/ Every check, for a new file of every folder it was seen scanning, and for one of
// every name it reads wherever it is.
const plantedFor = (scan) => {
	if (Scans.isName(scan)) return `planted/${path.posix.basename(scan)}`;
	if (!Scans.isPattern(scan)) return expand(scan);
	return `${expand(path.posix.dirname(scan))}/planted/new${path.posix.basename(scan).slice(1)}`;
};
let planted = 0;
for (const { id } of checks)
	for (const scan of record.checks[id]?.scans ?? []) {
		const file = plantedFor(scan);
		const [check] = checks.filter((one) => one.id === id);
		const picked = Scans.checksScanning([check], [file], checkSources);
		assert.equal(picked.length, 1, `${file} runs ${id}`);
		planted++;
	}
assert.ok(planted > 1000, `${planted} files planted`);

// The page of the small folder, and a module no check names.
const idOf = (script) => checks.find(({ args }) => args[0]?.endsWith(`/${script}`)).id;
assert.ok(
	chosen(expand('{lab.ui}/layout_optimizer/optimizer_markup.js')).has(
		idOf('test-studio-semantic-html.cjs')
	)
);

// The registration file of a module that does not exist yet: the check that reads each
// of them listed them one by one, and a push of 45 minutes was refused for the next.
assert.ok(
	chosen(`${rel('packages')}/planted/module.json`).has(idOf('test-commit-identity.cjs')),
	'a new module runs the check that reads every module.json'
);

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
const pick = (entry, one, known = []) =>
	Scans.createSelection({ checks: entry ? { scanner: entry } : {}, known })(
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
const page = `${WINDOWS}/core/page.html`;
assert.ok(pick({ ...fresh, scans: [page] }, page), 'one file');
assert.ok(
	!pick({ ...fresh, scans: [page] }, `${WINDOWS}/core/other.html`, [`${WINDOWS}/core/*.html`])
);
assert.ok(pick({ source: 'old', scans: [page] }, page), 'what a changed check read before');
assert.ok(pick({ ...fresh, scans: [`${WINDOWS}/gone/*.ahk`] }, file), 'a moved folder');
assert.ok(!pick(undefined, `${WINDOWS}/core/new.toml`), 'another extension');

// 4/ An entry stands for the check's own scripts, not for the helpers they load: the
// push that edits a helper picks those checks by its name, and the guard judges them.
const hashOf = (depth, source) =>
	Scans.sourceHash([
		{ depth: 0, source: 'own' },
		{ depth, source }
	]);
assert.equal(hashOf(1, 'fs.readdirSync(a)'), hashOf(1, 'fs.readdirSync(b)'));
assert.notEqual(hashOf(0, 'a'), hashOf(0, 'b'));

// 5/ What strace writes: reads of any program count, copies, writes and listings do not.
const inside = (name) => `${REPO_ROOT}/${name}`;
const line = (pid, name, flags = 'O_RDONLY|O_CLOEXEC') =>
	`${pid}  openat(AT_FDCWD<${REPO_ROOT}>, "${name}", ${flags}) = 3<${inside(name)}>`;
const TRACE = [
	'7  execve("/usr/bin/python3", ["python3", "x.py"], 0x7f /* 9 vars */) = 0',
	line(7, 'a.py'),
	// A module Python runs from the cache an earlier run left beside its source.
	line(7, 'lib/__pycache__/cached_module.cpython-313.pyc'),
	line(7, 'lib/__pycache__/optimized-one.cpython-313.opt-1.pyc'),
	line(7, 'R\\303\\251sultats.jpg'),
	line(7, 'folder', 'O_RDONLY|O_DIRECTORY'),
	line(7, 'written.txt', 'O_WRONLY|O_CREAT'),
	'8  execve("/usr/bin/cp", ["cp", "-r"], 0x7f /* 9 vars */) = 0',
	line(8, 'copied.lua'),
	'9  execve("/usr/bin/git", ["git", "grep", "x"], 0x7f /* 9 vars */) = 0',
	`7  openat(AT_FDCWD<${REPO_ROOT}>, "cut.lua", O_RDONLY <unfinished ...>`,
	line(9, 'grepped.lua'),
	// The packages of the checkout whose node_modules a worktree links.
	'7  openat(AT_FDCWD</tmp>, "b.js", O_RDONLY) = 4</main/shared/b.js>',
	`7  <... openat resumed>)             = 21<${inside('cut.lua')}>`,
	'9  openat(AT_FDCWD</tmp>, "/etc/hosts", O_RDONLY) = 4</etc/hosts>'
];
const traced = filesRead(TRACE, [REPO_ROOT, '/main']).then((files) =>
	assert.deepEqual(files, [
		'a.py',
		'lib/cached_module.py',
		'lib/optimized-one.py',
		'Résultats.jpg',
		'grepped.lua',
		'shared/b.js',
		'cut.lua'
	])
);

// 6/ A folder counts when most of it was read, the highest such one alone; a file outside
// one counts by itself, however few they are.
const tree = ['a', 'b', 'c', 'd', 'e', 'f'].flatMap((name) => [
	`planted/one/${name}.ahk`,
	`planted/two/${name}.ahk`
]);
const all = census(tree);
assert.deepEqual(readEntries(tree, all), ['planted/*.ahk']);
assert.deepEqual(
	readEntries(
		tree.filter((name) => name.includes('/one/')),
		all
	),
	['planted/one/*.ahk']
);
assert.deepEqual(readEntries(['planted/one/a.ahk', 'top.ahk'], all), [
	'planted/one/a.ahk',
	'top.ahk'
]);
const small = ['planted/ui/a.js', 'planted/ui/b.js', 'planted/ui/_generated/c.js'];
assert.deepEqual(
	readEntries(small.slice(0, 2), census(small)),
	['planted/ui/a.js', 'planted/ui/b.js'],
	'a small folder with a part left out'
);
assert.deepEqual(knownPlaces([...tree, 'top.ahk']), [
	'./*.ahk',
	'planted/one/*.ahk',
	'planted/two/*.ahk'
]);
assert.ok(mayReadAdded(sources, ['planted/three/*.ahk']), 'a folder added since is looked at');
assert.ok(!mayReadAdded(sources, ['planted/three/*.ahk'], ['planted/*.ahk']), 'held already');
assert.ok(mayReadAdded(sources, ['planted/three/*.ahk'], ['planted/one/*.ahk']));
assert.ok(!mayReadAdded(sources, ['planted/three/*.toml']) && !mayReadAdded(sources, []));
// A move leaves the entry on the old path: the check is observed again.
const present = new Set([rel('tools', 'planted.py')]);
assert.ok(namesGoneFile(['{tools}/planted.py', '{tools}/gone.py'], present));
assert.ok(!namesGoneFile(['{tools}/planted.py', '{tools}/*.cjs', '**/module.json'], present));
// A replayed move keeps an entry true: the file is read where it went, and at its old
// place too while a mount serves it there; a file moved twice is read at the last place.
const gone = ['planted/a.py', 'planted/b.py', 'planted/box/b.py', 'planted/c.lua'];
const stands = ['planted/box/a.py', 'planted/far/b.py', 'planted/kit/c.lua'];
const moves = [
	[gone[0], stands[0]],
	[gone[1], gone[2]],
	[gone[2], stands[1]],
	[gone[3], stands[2]],
	['planted/mount.lua', 'planted/kit/mount.lua']
];
const now = new Set([...stands, 'planted/mount.lua', 'planted/kit/mount.lua']);
const moved = standing(moves, now);
assert.deepEqual(moved.get(gone[1]), [stands[1]]);
assert.deepEqual(carriedScans(gone.slice(0, 2), moved, now), stands.slice(0, 2));
assert.deepEqual(carriedScans(['planted/mount.lua'], moved, now), [
	'planted/kit/mount.lua',
	'planted/mount.lua'
]);
assert.deepEqual(carriedScans(['planted/*.py'], moved, now), ['planted/*.py'], 'held already');
const outside = standing([['planted/a.py', 'other/a.py']], new Set(['other/a.py']));
assert.deepEqual(carriedScans(['planted/*.py'], outside, now), ['other/*.py', 'planted/*.py']);
assert.deepEqual(carriedScans(['planted/lost.py'], moved, now), ['planted/lost.py'], 'seen again');
// A check of every text file names no extension: the first file of a new one is read all the same.
const knownBefore = ['planted/one/*.ahk', 'planted/two/*.lua', 'planted/three/*.md'];
const ofNewKind = ['planted/image/*.dockerfile'];
const readsNew = (scans) =>
	Recorder.mayReadUnseen({ scans }, [{ source: 'every file' }], ofNewKind, [
		...knownBefore,
		...ofNewKind
	]);
assert.ok(readsNew(knownBefore.slice(0, 2)), 'it reads all the tree');
assert.ok(!readsNew(knownBefore.slice(0, 1)), 'it reads one folder');
assert.ok(!readsNew([...knownBefore, 'planted/*.dockerfile']), 'held already');
// Whoever reads files of most kinds sorts them by their content and not by their name, even
// where most of the folders do not concern it.
const manyFolders = ['a', 'b', 'c', 'd', 'e'].map((name) => `planted/${name}/*.ahk`);
const readsOf = (scans, place) =>
	Recorder.mayReadUnseen(
		{ scans },
		[{ source: 'every file' }],
		[place],
		[...manyFolders, ...knownBefore.slice(1), place]
	);
const twoKinds = [manyFolders[0], 'planted/two/notes.lua'];
assert.ok(readsOf(twoKinds, ofNewKind[0]), 'it reads most kinds');
assert.ok(!readsOf(twoKinds.slice(0, 1), ofNewKind[0]), 'it reads one kind');
assert.ok(!readsOf(twoKinds, 'planted/new/*.ahk'), 'the kind is not a new one');
const split = ['planted/one/a.ahk', 'planted/one/sub/b.ahk'];
const knew = ['planted/one/*.ahk'];
assert.deepEqual(Recorder.addedPlaces(split, knew, new Set()), ['planted/one/sub/*.ahk']);
assert.deepEqual(Recorder.addedPlaces(split, knew, new Set([split[1]])), [], 'files only moved');
assert.deepEqual(
	Recorder.addedPlaces([...split, 'planted/one/sub/new.ahk'], knew, new Set([split[1]])),
	['planted/one/sub/*.ahk'],
	'one new file makes the folder a new one'
);

// A check of the CI plan judges the record, which is the old one until it is written:
// once it is, such a check gets a second try; one that fails for its own reason does not.
async function testSecondTry() {
	const RECORD_ITEM = rel('tools', 'data', 'check-scans.json');
	const reads = (id) => Scans.isRecordedRead(id, RECORD_ITEM);
	const judge = checks.find(({ id }) => reads(id));
	const other = checks.find(({ id }) => !reads(id));
	const waiting = [{ check: judge }, { check: other }];
	const steps = [];
	const passed = new Set();
	const observeNext = async ({ check }) => {
		if (check === judge && steps.includes('write')) passed.add(check);
		steps.push(check.id);
	};
	const failed = () => waiting.filter(({ check }) => !passed.has(check));
	await Recorder.observeAll(waiting, observeNext, failed, () => steps.push('write'));
	assert.deepEqual(steps, [judge.id, other.id, 'write', judge.id, 'write']);
}

// 6a/ The files of one name are said once when nearly all of them were read.
const modules = ['a', 'b', 'c', 'd'].map((name) => `planted/${name}/module.json`);
const others = ['planted/a/x.json', 'planted/b/x.json', 'planted/c/y.json'];
const namesOf = (scans, tracked = [...modules, ...others]) =>
	Recorder.withNames(scans, Recorder.byName(tracked));
assert.deepEqual(namesOf([...modules, others[0]]), ['**/module.json', others[0]]);
assert.deepEqual(namesOf(modules.slice(1)), ['**/module.json'], 'most of them');
assert.deepEqual(namesOf(modules.slice(2)), modules.slice(2), 'half of them');
assert.deepEqual(namesOf(others.slice(0, 2)), others.slice(0, 2), 'two may share a name by chance');
assert.deepEqual(
	namesOf(['planted/a/*.json', ...modules.slice(1)]),
	['**/module.json', 'planted/a/*.json'],
	'those of a whole folder count, and the folder stays'
);
assert.deepEqual(namesOf(['**/module.json', others[0]]), ['**/module.json', others[0]]);

// 6b/ An entry is incomplete once a script it holds loads a module it leaves out: the
// check that runs the script did not change, so its own source says nothing.
const program = rel('tools.ci', 'program.cjs');
const loaded = Modules.modulesOf(
	program,
	"const a = require('./added.cjs');\nconst b = require('node:fs');\n\tconst c = require('./late.cjs');"
);
assert.deepEqual(loaded, [rel('tools.ci', 'added.cjs')], 'what it loads as it starts');
const lacks = (scans, source = '') =>
	Modules.unrecordedModules({ scans }, [{ source }], (name) => (name === program ? loaded : []));
assert.deepEqual(lacks([program]), loaded);
assert.deepEqual(lacks([program, loaded[0]]), [], 'recorded by its path');
assert.deepEqual(lacks([program, rel('tools.ci', '*.cjs')]), [], 'recorded by its folder');
assert.deepEqual(lacks([program], 'runs added.cjs'), [], 'named by the check');
assert.deepEqual(lacks([rel('tools.ci', 'other.cjs')]), [], 'a script the check never opened');
const [first, second] = [loaded[0], rel('tools.lib', 'second.cjs')];
const chain = { [program]: [first], [first]: [second], [second]: [first] };
assert.deepEqual(
	Modules.unrecordedModules(
		{ scans: [program] },
		[{ source: 'names added.cjs' }],
		(name) => chain[name] ?? []
	),
	[second],
	'what a module of this branch loads, though the check names the module'
);
// Nor does its source speak of a file added beside those it reads by their paths.
const scripts = (...names) => names.map((name) => rel('tools.ci', `${name}.py`));
const beside = new Map([[scripts('new')[0], scripts('a', 'b', 'c')]]);
const joins = (...names) => Modules.unrecordedNeighbours({ scans: scripts(...names) }, beside);
assert.deepEqual(joins('a', 'b'), scripts('new'), 'it reads most of them');
assert.deepEqual(joins('a'), [], 'one of three is a file it names');
assert.deepEqual(joins('a', 'b', 'new'), [], 'already recorded');
assert.deepEqual(joins('*'), [], 'the folder is recorded');
assert.deepEqual(
	Modules.unrecordedNeighbours({ scans: [] }, new Map([['planted/new.py', []]])),
	[],
	'the first file of its folder is judged by the sources'
);
// Files added to one folder share the count of the files beside them, each check its own.
const pair = ['x', 'y'].map((name) => [scripts(name)[0], beside.get(scripts('new')[0])]);
assert.deepEqual(
	Modules.unrecordedNeighbours({ scans: scripts('a', 'b', 'x') }, new Map(pair)),
	scripts('y')
);
assert.deepEqual(Modules.unrecordedNeighbours({ scans: scripts('a') }, new Map(pair)), []);
// covers is ownersOf without the owners, after each entry added.
const covering = new Scans.Coverage();
const asked = ['top.ahk', 'LICENSE', 'planted/LICENSE', 'planted/a/b.ahk', 'planted/a/b.lua'];
const agreed = asked.map(() => []);
for (const entry of [undefined, '*.ahk', '**/LICENSE', 'planted/a/b.lua', 'planted/*.ahk']) {
	if (entry) covering.add(entry, 'reader');
	asked.forEach((name, index) => {
		assert.equal(covering.covers(name), covering.ownersOf(name) !== null, `${entry}: ${name}`);
		agreed[index].push(covering.covers(name));
	});
}
assert.ok(agreed.every((seen) => !seen[0] && seen.at(-1)));
// The file added beside them loads one more, which the same record must hold too.
assert.deepEqual(
	Modules.unrecorded({ scans: scripts('a', 'b') }, [], {
		addedModules: (file) => (file === program ? loaded : []),
		beside: new Map([[program, scripts('a', 'b', 'c')]])
	}),
	[program, ...loaded],
	'one record leaves nothing to a second'
);
// A name said once covers the files the check did not open, whose new neighbors join too.
const packs = ['a', 'b', 'c', 'd'].map((name) => `planted/${name}/one.json`);
const fourth = new Map([['planted/d/new.json', [packs[3]]]]);
assert.deepEqual(
	Recorder.completed(packs.slice(0, 3), Recorder.byName(packs), (scans) =>
		Modules.unrecordedNeighbours({ scans }, fourth)
	),
	['**/one.json', 'planted/d/new.json'],
	'the names come before the neighbors'
);
// Two branches that took each other in have two merge bases: what either holds is not new, and
// what neither holds still is.
withScratchRepository(({ root, git, write, commit }) => {
	const load = (...names) =>
		names.map((name) => `const ${name} = require('./${name}.cjs');\n`).join('');
	write('place/one.cjs', '');
	write('place/two.cjs', '');
	const start = commit('start');
	const side = (script, name) => {
		git('checkout', '-q', '--detach', start);
		write(`place/${script}.cjs`, load(name));
		write(`place/${name}.cjs`, '');
		return commit(name);
	};
	const [left, right] = [side('one', 'a'), side('two', 'b')];
	const join = (first, second) => {
		git('checkout', '-q', '--detach', first);
		git('merge', '-q', '--no-edit', second);
		return git('rev-parse', 'HEAD');
	};
	git('update-ref', 'refs/remotes/origin/dev', join(left, right));
	join(right, left);
	assert.equal(git('merge-base', '--all', 'HEAD', 'origin/dev').split('\n').length, 2);
	write('place/one.cjs', load('a', 'fresh'));
	write('place/fresh.cjs', '');
	commit('fresh');
	write('place/untracked.cjs', '');
	const held = ['a', 'b', 'one', 'two'].map((name) => `place/${name}.cjs`);
	const beside = Modules.addedBeside(undefined, root);
	assert.deepEqual([...beside.keys()], ['place/fresh.cjs', 'place/untracked.cjs']);
	assert.deepEqual(beside.get('place/fresh.cjs'), held);
	const added = Modules.createAddedModules(undefined, root);
	assert.deepEqual(added('place/one.cjs'), ['place/fresh.cjs']);
	assert.deepEqual(added('place/two.cjs'), []);
});
// So is no entry of this branch, or the guard of the whole suite says it much later.
const branch = { addedModules: Modules.createAddedModules(), beside: Modules.addedBeside() };
const lacking = checks.flatMap((check) =>
	Modules.unrecorded(record.checks[check.id] ?? { scans: [] }, checkSources(check), branch).map(
		(file) => `${check.id} reads ${file}`
	)
);
assert.deepEqual(lacking, [], 'run npm run record:check-scans');

// 7/ The record is JSON with one line for each check.
const text = Recorder.recordText({ description: 'd', known: ['./*.md'], checks: { a: fresh } });
assert.deepEqual(JSON.parse(text), {
	description: 'd',
	known: ['./*.md'],
	checks: { a: fresh }
});
assert.equal(text.split('\n').filter((row) => row.includes(fresh.source)).length, 1);

// 8/ A check that opens a tracked file nothing would run it for is refused.
const SCRIPT = rel('tools.test', 'reader.cjs');
const MODULE = rel('tools.lib', 'text/text-escape.cjs');
const reader = { id: 'reader', args: [SCRIPT] };
const repository = {
	tracked: new Set(['a.lua', 'b.lua', 'package.json', SCRIPT]),
	selects: (check, name) => name === 'a.lua'
};
const omitted = (...read) => Guard.omittedReads(reader, read, repository);
assert.deepEqual(omitted('a.lua', 'b.lua'), ['b.lua']);
assert.deepEqual(omitted('a.lua', 'untracked.lua', 'package.json', SCRIPT), []);
assert.equal(Guard.createReadGuard('/nowhere', 'win32'), null, 'the record is made on Linux');

const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'read-guard-'));
try {
	// The reads of a child count, through each way Node opens a file.
	const script = `
		const fs = require('node:fs');
		fs.readFileSync('TODO.md');
		fs.closeSync(fs.openSync('AGENTS.md', 'r'));
		fs.promises.readFile('README.md');
		require('node:child_process').spawnSync(process.execPath, ['-e',
			"require('./${MODULE}')"]);`;
	const guard = Guard.createReadGuard(folder, 'linux');
	const environment = guard.environment(reader);
	const child = spawnSync(process.execPath, ['-e', script], {
		cwd: REPO_ROOT,
		env: environment,
		encoding: 'utf8'
	});
	assert.equal(child.status, 0, child.stderr);
	const seen = Guard.watchedReads(environment.ERGOPTI_READ_WATCH);
	for (const name of ['TODO.md', 'AGENTS.md', 'README.md', MODULE])
		assert.ok(seen.includes(name), `${name} was seen`);
	assert.match(
		guard.refusalOf(reader),
		/read files[^]*TODO\.md[^]*npm run record:check-scans -- reader/
	);
	guard.environment(reader);
	assert.equal(guard.refusalOf(reader), null, 'nothing read');
	guard.environment(reader);
	assert.equal(guard.refusalOf({ ...reader, always: true }), null, 'it runs for every change');
} finally {
	fs.rmSync(folder, { recursive: true, force: true });
}

traced
	.then(testSecondTry)
	.then(() => console.log(`[OK] ${planted} planted files each run the check that reads them.`));
