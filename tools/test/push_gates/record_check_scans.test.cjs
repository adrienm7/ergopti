// tools/test/push_gates/record_check_scans.test.cjs

/**
 * ==============================================================================
 * MODULE: Recorder Of The Files The JS Checks Read Units
 * DESCRIPTION:
 * Holds what the recorder observes, keeps and writes. A file it leaves out is a
 * file whose change will not run its check.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { test } = require('node:test');
const Recorder = require('../record-check-scans.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const COMMAND = path.join(__dirname, '..', 'record-check-scans.cjs');
const DOUBLE = path.join(__dirname, 'helpers', 'recorder_double.cjs');
// Asks for the module alone, not for its command.
const LOADED = Symbol('loaded');
const TESTS = repoPaths.rel('tools.test');
const hash = (text) => createHash('sha256').update(text).digest('hex').slice(0, 16);

test('a folder counts the files of each extension it holds, itself and below', () => {
	assert.deepEqual(
		Object.fromEntries(Recorder.census(['a/b/x.lua', 'a/y.lua', 'a/Makefile', 'z.lua'])),
		{
			'a/b/*.lua': 1,
			'a/*.lua': 2
		}
	);
});

test('a path is said from the most precise place of the manifest', () => {
	assert.equal(Recorder.fromPlace(`${TESTS}/x.cjs`), '{tools.test}/x.cjs');
	assert.equal(Recorder.fromPlace('nowhere/x.cjs'), 'nowhere/x.cjs');
	assert.equal(Recorder.fromPlace(TESTS), Recorder.fromPlace(TESTS));
	const longest = Object.values(repoPaths.ids)
		.filter((folder) => `${repoPaths.rel('ergoptia.shared')}/ui/x.js`.startsWith(`${folder}/`))
		.sort((a, b) => b.length - a.length)[0];
	const said = Recorder.fromPlace(`${repoPaths.rel('ergoptia.shared')}/ui/x.js`);
	assert.equal(repoPaths.expand(said.slice(0, said.indexOf('}') + 1)), longest);
});

const tree = (folder, count) => Array.from({ length: count }, (_, at) => `${folder}/${at}.lua`);

test('three files in four make a folder, and the highest folder says the others', () => {
	const all = Recorder.census([...tree('p/a', 4), ...tree('p/b', 4), 'p/b/Makefile']);
	const entries = (read) => Recorder.readEntries(read, all);
	assert.deepEqual(entries(tree('p/a', 3)), ['p/a/*.lua']);
	assert.deepEqual(entries(tree('p/a', 2)), ['p/a/0.lua', 'p/a/1.lua']);
	assert.deepEqual(entries([...tree('p/a', 3), ...tree('p/b', 3)]), ['p/*.lua']);
	assert.deepEqual(entries(['p/b/Makefile', ...tree('p/a', 3)]), ['p/a/*.lua', 'p/b/Makefile']);
	assert.deepEqual(entries([]), []);
});

test('three files of one name, nearly all there are, are said once', () => {
	const named = Recorder.byName([
		...tree('a', 1),
		...'abcd'.split('').map((at) => `${at}/m.json`),
		'a/n.json',
		'b/n.json'
	]);
	assert.deepEqual(named.get('m.json'), ['a/m.json', 'b/m.json', 'c/m.json', 'd/m.json']);
	const of = (...scans) => Recorder.withNames(scans, named);
	assert.deepEqual(of('a/m.json', 'b/m.json', 'c/m.json', 'z.lua'), ['**/m.json', 'z.lua']);
	assert.deepEqual(of('a/m.json', 'b/m.json'), ['a/m.json', 'b/m.json']);
	assert.deepEqual(of('b/n.json', 'a/n.json'), ['a/n.json', 'b/n.json']);
	assert.deepEqual(of('a/m.json', 'b/m.json', 'c/*.json', 'd/*.json'), [
		'a/m.json',
		'b/m.json',
		'c/*.json',
		'd/*.json'
	]);
	assert.deepEqual(of('a/*.lua', 'b/*.lua', 'c/*.lua'), ['a/*.lua', 'b/*.lua', 'c/*.lua']);
	assert.deepEqual(of('x/gone.md', 'y/gone.md', 'z/gone.md'), ['**/gone.md']);
	const half = Recorder.byName('abcdefgh'.split('').map((at) => `${at}/m.json`));
	const three = ['a/m.json', 'b/m.json', 'c/m.json'];
	assert.deepEqual(Recorder.withNames(three, half), three);
});

test('a place is new when no file it holds was only moved there', () => {
	const tracked = ['a/x.lua', 'b/x.lua', 'b/y.lua', 'Makefile', 'c/x.toml'];
	assert.deepEqual(Recorder.knownPlaces(tracked), ['a/*.lua', 'b/*.lua', 'c/*.toml']);
	const added = (...moved) => Recorder.addedPlaces(tracked, ['a/*.lua'], new Set(moved));
	assert.deepEqual(added(), ['b/*.lua', 'c/*.toml']);
	assert.deepEqual(added('b/x.lua', 'c/x.toml'), ['b/*.lua']);
	assert.deepEqual(added('b/x.lua', 'b/y.lua', 'c/x.toml'), []);
});

test('a check may read an added folder it lists and does not hold', () => {
	const sources = [{ source: 'x' }, { source: "readdirSync(x) '.lua'" }];
	const may = (added, scans) => Recorder.mayReadAdded(sources, added, scans);
	assert.equal(may(['a/*.lua']), true);
	assert.equal(may(['a/*.toml', 'a/*.lua']), true);
	assert.equal(may(['a/*.toml']), false);
	assert.equal(may(['a/b/*.lua'], ['a/*.lua']), false);
	assert.equal(may([]), false);
	assert.equal(may(['{tools.test}/*.lua'], [`${TESTS}/*.lua`]), false);
});

test('a trace says the files a program read, and none it copied, wrote or listed', async () => {
	const program = (pid, name, args = `"${name}"`) =>
		`${pid} execve("/bin/${name}", [${args}], 0) = 0`;
	const open = (pid, file, flags = 'O_RDONLY') =>
		`${pid} openat(AT_FDCWD</r>, "f", ${flags}) = 3<${file}>`;
	const trace = [
		open(1, '/r/first.lua'),
		'+++ exited with 0 +++',
		program(1, 'node'),
		open(1, '/r/a.lua'),
		open(1, '/r/a.lua'),
		open(1, '/r/listed', 'O_RDONLY|O_DIRECTORY'),
		open(1, '/r/written', 'O_WRONLY'),
		open(1, '/rest/x.lua'),
		open(1, '/m/linked.lua'),
		'1 openat(AT_FDCWD</r>, "f", O_RDONLY) = -1 ENOENT',
		...['cp', 'tar', 'rsync', 'install', 'git'].flatMap((name, at) => [
			program(10 + at, name),
			open(10 + at, `/r/${name}.lua`)
		]),
		program(20, 'git', '"git", "grep", "x"'),
		open(20, '/r/grep.lua'),
		'1 openat(AT_FDCWD</r>, "cut", O_RDONLY <unfinished ...>',
		program(2, 'cat'),
		'4 execve("/bin/cp", ["cp"] <unfinished ...>',
		'4 <... execve resumed>, 0) = 0',
		open(4, '/r/copied.lua'),
		'1 <... openat resumed>) = 4</r/cut.lua>',
		'3 <... openat resumed>) = 4</r/lost.lua>',
		open(1, '/r/\\303\\251t\\303\\251.lua')
	];
	assert.deepEqual(await Recorder.filesRead(trace, ['/r', '/m']), [
		'first.lua',
		'a.lua',
		'linked.lua',
		'grep.lua',
		'cut.lua',
		'été.lua'
	]);
	assert.deepEqual(await Recorder.filesRead([open(1, `${repoPaths.REPO_ROOT}/x.lua`)]), ['x.lua']);
});

test('the record has a line for each place and each check', () => {
	assert.equal(
		Recorder.recordText({ description: 'd', known: ['a', 'b'], checks: { x: { s: 1 }, y: 2 } }),
		'{\n\t"description": "d",\n\t"known": [\n\t\t"a",\n\t\t"b"\n\t],\n\t"checks": {\n\t\t"x": {"s":1},\n\t\t"y": 2\n\t}\n}\n'
	);
});

const LISTS = "readdirSync(x) '.lua'";
const check = (id, rest = {}) => ({ id, args: [`${id}.cjs`], ...rest });
const entry = (id, ...scans) => ({ source: hash(`source of ${id}`), scans });

/** Records a scenario and answers the file written, what was said and what was started. */
function record(t, scenario, ...args) {
	const folder = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-record-')));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const own = path.join(folder, 'tmp');
	fs.mkdirSync(own);
	const file = path.join(folder, 'scenario.json');
	const whole = {
		platform: 'linux',
		tracked: ['p/a.lua', 'p/b.lua', 'p/package.json', 'q/c.lua'],
		before: { checks: {}, known: ['p/*.lua', 'p/*.json', 'q/*.lua'] },
		record: path.join(folder, 'record.json'),
		log: path.join(folder, 'log'),
		...scenario
	};
	whole.sources = {
		...Object.fromEntries(whole.checks.map(({ id }) => [id, `source of ${id}`])),
		...scenario.sources
	};
	fs.writeFileSync(file, JSON.stringify(whole));
	fs.writeFileSync(whole.log, '');
	const program =
		args[0] === LOADED ? ['-e', `require(${JSON.stringify(COMMAND)})`] : [COMMAND, ...args];
	const done = spawnSync(process.execPath, ['--require', DOUBLE, ...program], {
		encoding: 'utf8',
		env: { ...process.env, PUSH_GATES_SCENARIO: file, TMPDIR: own, TEMP: own }
	});
	assert.deepEqual(fs.readdirSync(own), [], 'no folder is left');
	const rows = fs
		.readFileSync(whole.log, 'utf8')
		.split('\n')
		.filter(Boolean)
		.map((row) => JSON.parse(row));
	return {
		status: done.status,
		said: done.stdout,
		errors: done.stderr,
		written: fs.existsSync(whole.record) ? JSON.parse(fs.readFileSync(whole.record, 'utf8')) : null,
		started: rows.filter((row) => !row.stopped),
		stopped: rows.filter((row) => row.stopped).map((row) => row.stopped)
	};
}

test('a check without a sound entry is observed, and the others kept', (t) => {
	const { written, said, started, errors } = record(t, {
		checks: [check('new'), check('kept'), check('edited'), check('all', { always: true })],
		before: {
			checks: { kept: entry('kept', 'p/b.lua'), edited: entry('x', 'gone'), left: entry('left') },
			known: ['p/*.lua', 'p/*.json', 'q/*.lua']
		},
		runs: {
			new: { strace: { reads: ['q/c.lua', 'p/a.lua', 'p/package.json', 'untracked.lua'] } },
			edited: { strace: { reads: ['p/a.lua', 'p/b.lua'] } }
		}
	});
	assert.equal(errors, '');
	assert.deepEqual(written, {
		description:
			'Written by record-check-scans.cjs: the files and folders each JS check reads, observed by running it. Do not edit by hand.',
		known: ['p/*.json', 'p/*.lua', 'q/*.lua'],
		checks: {
			edited: entry('edited', 'p/*.lua'),
			kept: entry('kept', 'p/b.lua'),
			new: entry('new', 'p/a.lua', 'q/*.lua')
		}
	});
	assert.deepEqual(Object.keys(written.checks), ['edited', 'kept', 'new']);
	assert.equal(said, '2 check(s) to observe, 1 up to date.\n3 check(s) recorded.\n');
	const [program, args, options] = started.find(([, given]) => given.at(-1) === 'new.cjs');
	assert.equal(program, 'strace');
	const trace = args[args.indexOf('-o') + 1];
	assert.deepEqual(args, [
		...['-f', '-qq', '-y', '-e', 'trace=execve,open,openat', '-o', trace],
		...[process.execPath, 'new.cjs']
	]);
	assert.deepEqual(
		[path.basename(trace), path.basename(path.dirname(trace)).slice(0, 12)],
		['trace', 'check-scans-']
	);
	assert.deepEqual(options, {
		cwd: repoPaths.REPO_ROOT,
		stdio: 'ignore',
		detached: true,
		shell: false
	});
});

test('a check is observed again when it is asked for', (t) => {
	const scenario = {
		checks: [check('one', { cmd: 'npm', args: ['run', 'x'] }), check('two')],
		before: {
			checks: { one: entry('one'), two: entry('two') },
			known: ['p/*.lua', 'p/*.json', 'q/*.lua']
		},
		runs: { one: { strace: { reads: ['q/c.lua'] } }, two: { strace: {} } }
	};
	assert.equal(record(t, scenario).started.length, 0);
	const one = record(t, scenario, 'one');
	assert.deepEqual(
		one.started.map(([, args]) => args.slice(-3)),
		[['npm', 'run', 'x']]
	);
	assert.deepEqual(one.written.checks.one.scans, ['q/*.lua']);
	assert.equal(record(t, scenario, '--all').started.length, 2);
});

test('a folder added since is looked at by the checks that list, unless it only moved', (t) => {
	const scenario = {
		checks: [check('lists'), check('plain')],
		sources: { lists: LISTS },
		before: {
			checks: { lists: { source: hash(LISTS), scans: [] }, plain: entry('plain') },
			known: ['p/*.lua', 'p/*.json']
		},
		since: 'abc',
		moved: ['q/c.lua'],
		runs: { lists: { strace: { reads: ['q/c.lua'] } } }
	};
	const added = record(t, scenario);
	assert.deepEqual(
		added.started.map(([, args]) => args.at(-1)),
		['lists.cjs']
	);
	const moved = record(t, scenario, '--moved-since=abc');
	assert.deepEqual([moved.errors, moved.started], ['', []]);
	assert.deepEqual(moved.written.known, ['p/*.json', 'p/*.lua', 'q/*.lua']);
});

test('a check red under strace alone says what Node saw beside what it read before', (t) => {
	const scenario = {
		checks: [check('passes'), check('fails'), check('unknown')],
		before: {
			checks: { passes: entry('x', 'z.lua'), fails: entry('x', 'z.lua') },
			known: []
		},
		runs: {
			passes: { strace: { code: 1 }, node: { reads: ['p/a.lua', 'p/package.json'] } },
			// What a red check read says nothing of what it reads once it passes.
			fails: { strace: { code: 2 }, node: { code: 1, reads: ['q/c.lua'] } },
			unknown: { strace: { code: 2 }, node: { code: 1, reads: ['q/c.lua'] } }
		}
	};
	const { written, said, started } = record(t, scenario);
	assert.deepEqual(written.checks, {
		fails: { source: null, scans: ['z.lua'] },
		passes: entry('passes', 'p/a.lua', 'z.lua'),
		unknown: { source: null, scans: ['q/*.lua'] }
	});
	assert.match(said, /\n {2}it did not pass here, its last record is kept: fails\n/);
	assert.match(said, /\n {2}it did not pass here, only what it read is recorded: unknown\n/);
	assert.doesNotMatch(said, /: passes/);
	assert.equal(started.length, 6);
	const windows = record(t, { ...scenario, platform: 'win32' });
	assert.deepEqual(windows.written.checks, written.checks);
	assert.deepEqual(
		windows.started.map(([program, , options]) => [program, options.detached, options.shell]),
		[
			[process.execPath, false, false],
			[process.execPath, false, false],
			[process.execPath, false, false]
		]
	);
});

test('a check that never ends is stopped with all it started', (t) => {
	const scenario = {
		checks: [check('hangs')],
		runs: { hangs: { strace: { hangs: true }, node: { reads: ['p/a.lua'] } } }
	};
	const { written, stopped } = record(t, scenario);
	assert.deepEqual(stopped, [[-4242, 'SIGKILL']]);
	assert.deepEqual(written.checks.hangs.scans, ['p/a.lua']);
	const windows = record(t, {
		...scenario,
		platform: 'win32',
		runs: { hangs: { node: { hangs: true } } }
	});
	assert.deepEqual(windows.stopped, [[4242, 'the child alone']]);
	assert.equal(windows.written.checks.hangs.source, null);
});

test('npm needs a shell on Windows', (t) => {
	const { started } = record(t, {
		platform: 'win32',
		checks: [check('one', { cmd: 'npm' })],
		runs: { one: { node: {} } }
	});
	assert.deepEqual([started[0][0], started[0][2].shell], ['npm', true]);
});

test('an entry holds the modules its scripts load since this branch', (t) => {
	const { written } = record(t, {
		checks: [check('one')],
		tracked: ['p/a.cjs', 'q/b.cjs', 'q/c.cjs'],
		loads: { 'p/a.cjs': ['q/b.cjs'] },
		runs: { one: { strace: { reads: ['p/a.cjs'] } } }
	});
	assert.deepEqual(written.checks.one.scans, ['p/*.cjs', 'p/a.cjs'].slice(0, 1));
	const alone = record(t, {
		checks: [check('one')],
		tracked: ['p/a.cjs', 'p/z.cjs', 'q/b.cjs', 'q/c.cjs', `${TESTS}/x.cjs`],
		loads: { 'p/a.cjs': ['q/b.cjs', `${TESTS}/x.cjs`] },
		runs: { one: { strace: { reads: ['p/a.cjs'] } } }
	});
	assert.deepEqual(alone.written.checks.one.scans, ['p/a.cjs', 'q/b.cjs', '{tools.test}/x.cjs']);
});

test('a host without strace is told so, and nothing is written', (t) => {
	const { status, errors, written } = record(t, {
		checks: [check('one')],
		runs: { one: { strace: { error: 'ENOENT' } } }
	});
	assert.equal(status, 1);
	assert.match(errors, /strace is needed to observe the checks on Linux\.[^]*cause[^]*ENOENT/);
	assert.equal(written, null);
});

test('loading the recorder records nothing', (t) => {
	const { status, said, written, started } = record(
		t,
		{ checks: [check('one')], runs: { one: { strace: {} } } },
		LOADED
	);
	assert.deepEqual([status, said, written, started], [0, '', null, []]);
});
