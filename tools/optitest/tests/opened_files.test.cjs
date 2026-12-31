// tests/opened_files.test.cjs

/**
 * ==============================================================================
 * MODULE: Opened Files Tests
 * DESCRIPTION:
 * Holds what the library notes in real programs, and what a journal says of each part.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { after, test } = require('node:test');
const { temporaryPrefix } = require('../src/identity.cjs');
const { MARK, library, observedEnvironment, readJournal } = require('../src/opened_files.cjs');
const { temporaryFolder } = require('./helpers/temporary_folder.cjs');

const home = fs.mkdtempSync(path.join(os.tmpdir(), temporaryPrefix('home')));
after(() => fs.rmSync(home, { recursive: true }));
const file = library({ folder: home });
const CAN_COMPILE = process.platform === 'linux' && spawnSync('cc', ['--version']).status === 0;
const observed = (name, run) =>
	test(name, { skip: !CAN_COMPILE && 'no C compiler, or not Linux' }, run);

/** Runs a shell program in a folder of small files and tells what each part opened. */
function run(t, script, files = ['a', 'b', 'c', 'd']) {
	const root = fs.realpathSync(temporaryFolder(t, 'opened'));
	const outside = temporaryFolder(t, 'journal');
	for (const name of files) fs.writeFileSync(path.join(root, name), 'text\n');
	const journal = path.join(outside, 'journal');
	const env = observedEnvironment(file, journal, [root]);
	const { status, stderr } = spawnSync('/bin/sh', ['-c', script], {
		cwd: root,
		env,
		encoding: 'utf8'
	});
	assert.equal(status, 0, stderr);
	const { shared, parts } = readJournal(fs.readFileSync(journal, 'utf8'));
	const named = (list) => [...list].map((one) => path.relative(root, one)).sort();
	return {
		shared: named(shared),
		parts: Object.fromEntries(
			[...parts].map(([name, part]) => [name, [named(part.files), part.isWhole]])
		)
	};
}
const mark = (name) => `(: < ${MARK}${name}) 2> /dev/null || true`;

observed('each part has what it and the programs it starts opened', (t) => {
	const script = `cat a; ${mark('one')}; cat b; sh -c 'cat < c'; ${mark('two')}; read x < d; cat gone || true`;
	assert.deepEqual(run(t, script), {
		shared: ['a'],
		parts: { one: [['b', 'c'], true], two: [['d'], true] }
	});
});

observed('a link, a relative path and a script count as the file itself', (t) => {
	const { parts } = run(
		t,
		`mkdir x; ln -s ../a x/link; printf '#!/bin/sh\\n:\\n' > s; chmod +x s; ${mark('one')}; cd x; cat link; ../s; node -e "require('fs').readFileSync('../b')"`
	);
	assert.deepEqual(parts.one, [['a', 'b', 's'], true]);
});

observed('a program that loses the environment leaves its part in doubt', (t) => {
	const { parts } = run(t, `${mark('one')}; env -i /bin/cat a; ${mark('two')}; cat b`);
	assert.equal(parts.one[1], false);
	assert.deepEqual(parts.two, [['b'], true]);
});

observed('the library is compiled once a version, and nothing else is left', (t) => {
	const folder = temporaryFolder(t, 'library');
	const made = library({ folder });
	const kept = path.dirname(made);
	assert.equal(kept, path.join(folder, '.cache', 'optitest'));
	assert.match(path.basename(made), /^opened_files_[0-9a-f]{16}\.so$/);
	assert.deepEqual(fs.readdirSync(kept), [path.basename(made)]);
	assert.equal(library({ folder, compiler: 'false' }), made, 'it is not compiled again');
	assert.equal(library({ folder: home }), file);
});

observed('the compiler works in a folder that says so', (t) => {
	const folder = temporaryFolder(t, 'library');
	const compiler = path.join(folder, 'compiler');
	fs.writeFileSync(compiler, `#!/bin/sh\nprintf '%s\\n' "$@" > '${folder}/asked'\nexit 1\n`, {
		mode: 0o755
	});
	assert.equal(library({ folder, compiler }), null);
	assert.match(
		fs.readFileSync(path.join(folder, 'asked'), 'utf8'),
		new RegExp(`^${folder}/\\.cache/optitest/${temporaryPrefix('build')}\\w+/library\\.so$`, 'm')
	);
});

test('without Linux or a compiler that works, there is nothing to load', (t) => {
	const folder = temporaryFolder(t, 'library');
	assert.equal(library({ platform: 'darwin', folder }), null);
	assert.equal(library({ platform: 'linux', compiler: 'no-such-compiler', folder }), null);
	assert.equal(library({ platform: 'linux', compiler: 'false', folder }), null);
	assert.deepEqual(fs.readdirSync(path.join(folder, '.cache', 'optitest')), []);
});

test('the environment keeps a library already loaded', (t) => {
	const root = fs.realpathSync(temporaryFolder(t, 'roots'));
	const env = observedEnvironment('/x.so', '/j', [root, root], { LD_PRELOAD: '/y.so', A: '1' });
	assert.deepEqual(env, {
		A: '1',
		LD_PRELOAD: '/x.so /y.so',
		OPTITEST_OPENED_JOURNAL: '/j',
		OPTITEST_OPENED_ROOTS: `${root}:${root}`
	});
	assert.equal(observedEnvironment('/x.so', '/j', [], {}).LD_PRELOAD, '/x.so');
});

/** A journal of these lines, with sorted lists. */
function journal(...lines) {
	const { shared, parts } = readJournal(`${lines.join('\n')}\n`);
	const said = [...parts].map(([name, { files, isWhole }]) => [name, [...files], isWhole]);
	return [[...shared], ...said];
}

test('a process belongs to the part that started it, and to the one it ends in', () => {
	assert.deepEqual(
		journal('B 1 0 /lua', 'R 1 /a', 'M 1 one', 'B 2 1 /sh', 'M 1 two', 'R 2 /b c', 'R 1 /d'),
		[['/a'], ['one', ['/b c'], true], ['two', ['/b c', '/d'], true]]
	);
	const again = ['M 1 one', 'B 2 1 /sh', 'M 1 two', 'B 2 1 /cat', 'M 1 three', 'R 2 /b'];
	assert.deepEqual(journal(...again), [
		[],
		['one', ['/b'], true],
		['two', ['/b'], true],
		['three', ['/b'], true]
	]);
	assert.deepEqual(journal('M 1 one', 'R 1 /a', 'M 1 two', 'M 1 one', 'R 1 /b'), [
		[],
		['one', ['/a', '/b'], true],
		['two', [], true]
	]);
});

test('a doubt holds for the part, and for all of them before the first', () => {
	assert.deepEqual(journal('M 1 one', '? 1 static /x', 'M 1 two'), [
		[],
		['one', [], false],
		['two', [], true]
	]);
	assert.deepEqual(journal('M 1 one', 'B 2 1 /sh', 'M 1 two', '? 2 static /x', 'M 1 three'), [
		[],
		['one', [], false],
		['two', [], false],
		['three', [], true]
	]);
	assert.deepEqual(journal('? 1 static /x', 'M 1 one', 'M 1 two'), [
		[],
		['one', [], false],
		['two', [], false]
	]);
	assert.deepEqual(journal('M 1 one', 'R 1', 'M 1 two'), [
		[],
		['one', [], false],
		['two', [], true]
	]);
});
