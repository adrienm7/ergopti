// tools/test/mutation/tools/maintainer-moves/rename-product-run.test.js

/**
 * ==============================================================================
 * MODULE: Product Rename Command Mutation Suite
 * DESCRIPTION:
 * rename-product.cjs run in a throwaway repository: a dry run writes nothing, an
 * applied rename carries every text, file name, pin and translation print,
 * stages the tree and reports the ratchet, and a refused rename changes nothing.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import test from 'node:test';

import ratchet from '../../../../lib/quality/literal-ratchet.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { assertRefused, json, manifestOf, repository } from './lib/repo.js';
import learn from '../../../lib/learn-content-check.cjs';
import prints from '../../../lib/learn-translation-check.cjs';

const SCRIPT = 'rename-product.cjs';
const sha = (text) => createHash('sha256').update(text).digest('hex');
const page = (name) => `---\ntitle: ${name}\n---\n\n${name} works.\n`;
const french = (mark) => `---\ntranslates: '${mark}'\ntitle: T\n---\n\nTout va.\n`;
const print = (text) => prints.printOf(learn.splitFrontMatter(text));
const POST = 'web/content/learn';

const PRODUCTS = {
	schema: 1,
	reverse_dns: { current: 'fr.old', target: 'fr.next', former: [] },
	products: {
		app: { current: { display: 'Oldapp', slug: 'oldapp' }, target: {}, former: [] }
	},
	literal_holders: { include: ['Oldapp.md', 'kept.txt'], exclude: ['evidence/**'] },
	manual_actions: ['Tell the store.', 'Tell the users.']
};

const BASELINES = repoPaths.rel('tools.lint', 'baselines');
const BASELINE = `${BASELINES}/product-name-literal-baseline.json`;
const GEN = repoPaths.rel('tools.build', 'generators/gen-all.cjs');
const RATCHET = repoPaths.rel('tools.test', 'test-product-name-literals.cjs');
const OTHER_BASELINES = ratchet.BASELINES.filter((file) => file !== BASELINE);

const FILES = {
	'manifest/products.json': json(PRODUCTS),
	'Oldapp.md': 'Oldapp at fr.old\n',
	'site/oldapp/page.txt': 'oldapp\n',
	'Oldapp.raw': '\0Oldapp',
	'pins.txt': `${sha('Oldapp at fr.old\n')}\n`,
	[`${POST}/en/articles/a.md`]: page('Oldapp'),
	[`${POST}/fr/articles/a.md`]: french(print(page('Oldapp'))),
	'evidence/log.txt': 'Oldapp\n',
	'history/h.txt': 'Oldapp\n',
	'kept.txt': 'nothing\n',
	[BASELINE]: json({ files: { 'Oldapp.md': { app: 1 }, 'kept.txt': { app: 1 } } }),
	...Object.fromEntries(OTHER_BASELINES.map((file) => [file, json({ files: {} })]))
};

/** Fakes of the three commands a rename ends with, each able to fail. */
const tools = (fail = {}) => ({
	[GEN]: "require('fs').writeFileSync('generated.txt','g');" + (fail.gen ?? ''),
	[`${repoPaths.rel('tools')}/agents/sync-skills.cjs`]:
		"require('fs').writeFileSync('skills.txt',process.argv[2]);" + (fail.skills ?? ''),
	[RATCHET]: "console.log('ratchet',process.argv[2]);" + (fail.ratchet ?? '')
});

const world = (t, { files = FILES, fail } = {}) =>
	repository(t, {
		files,
		manifest: manifestOf({ rest: { history: ['history/**'] } }),
		untracked: tools(fail)
	});

const RENAME = ['--product', 'app', '--set', 'display=Newapp', '--set', 'slug=newapp'];
const DNS = '--reverse-dns-to-target';
const MANUAL = '\nManual actions after a rename:\n  - Tell the store.\n  - Tell the users.\n';

test('a dry run prints the plan and writes nothing', (t) => {
	const repo = world(t);
	const before = repo.snapshot();
	const run = repo.run(SCRIPT, [...RENAME, DNS]);
	assert.equal(run.status, 0, run.stderr);
	const lines = run.stdout.split('\n');
	assert.deepEqual(lines.slice(0, 6), [
		'Dry run (add --apply to act):',
		'  products.app.display: Oldapp -> Newapp',
		'  products.app.slug: oldapp -> newapp',
		'  reverse_dns: fr.old -> fr.next',
		'  Oldapp.md -> Newapp.md',
		'  Oldapp.raw -> Newapp.raw'
	]);
	assert.equal(lines[6], '  site/oldapp/page.txt -> site/newapp/page.txt');
	assert.deepEqual(
		lines[7].replace('Files rewritten: ', '').split(', ').sort(),
		[
			'Oldapp.md',
			BASELINE,
			'manifest/products.json',
			'pins.txt',
			'site/oldapp/page.txt',
			`${POST}/en/articles/a.md`,
			`${POST}/fr/articles/a.md`
		].sort()
	);
	assert.ok(lines[7].startsWith('Files rewritten: manifest/products.json, '));
	assert.equal(lines[8], `Then: node ${GEN}; node ${RATCHET} --totals`);
	assert.ok(run.stdout.endsWith(`${MANUAL}`));
	assert.deepEqual(repo.snapshot(), before);
	assert.deepEqual(repo.status(), []);
});

test('an applied rename carries texts, names, pins and prints, then stages', (t) => {
	const repo = world(t);
	const run = repo.run(SCRIPT, [...RENAME, DNS, '--apply']);
	assert.equal(run.status, 0, run.stderr);
	assert.match(run.stdout, /^Renaming:\n/);
	assert.match(run.stdout, /ratchet --totals\nProduct-name ratchet: ok\.\n/);
	assert.ok(run.stdout.endsWith(MANUAL));
	assert.equal(repo.read('Newapp.md'), 'Newapp at fr.next\n');
	assert.equal(repo.read('site/newapp/page.txt'), 'newapp\n');
	assert.equal(repo.read('Newapp.raw'), '\0Oldapp');
	assert.equal(repo.read('pins.txt'), `${sha('Newapp at fr.next\n')}\n`);
	assert.equal(repo.read(`${POST}/fr/articles/a.md`), french(print(page('Newapp'))));
	for (const file of ['evidence/log.txt', 'history/h.txt', 'kept.txt'])
		assert.equal(repo.read(file), FILES[file], file);
	const manifest = repo.json('manifest/products.json');
	assert.deepEqual(manifest.products.app.former, [{ display: 'Oldapp', slug: 'oldapp' }]);
	assert.deepEqual(manifest.reverse_dns.former, ['fr.old']);
	assert.deepEqual(manifest.literal_holders.include, ['Newapp.md', 'kept.txt']);
	const written = repo.read('manifest/products.json');
	assert.ok(written.includes('"former": ["fr.old"]'), 'formatted');
	assert.match(written, /"reverse_dns": \{\n/, 'kept one field a line');
	assert.match(written, /"(?:current|target)": \{\n/, 'a short one too');
	assert.equal(
		repo.read(BASELINE),
		json({ files: { 'Newapp.md': { app: 1 }, 'kept.txt': { app: 1 } } })
	);
	assert.equal(repo.read('skills.txt'), 'write');
	const status = repo.status();
	assert.deepEqual(
		status.filter((line) => !/^[AMDR] {2}/.test(line)),
		[],
		'everything is staged'
	);
	assert.ok(status.includes('A  generated.txt'));
	assert.equal(repo.git('rev-list', '--count', 'HEAD').trim(), '1', 'nothing is committed');
});

test('a red ratchet fails the command once the rename is staged', (t) => {
	const repo = world(t, { fail: { ratchet: 'process.exit(1);' } });
	const run = repo.run(SCRIPT, [...RENAME, '--apply']);
	assert.equal(run.status, 1);
	assert.match(run.stdout, /Product-name ratchet: FAILED, see above\.\n/);
	assert.ok(run.stdout.includes('Manual actions'));
});

test('a step that fails stops the rename and is named', (t) => {
	for (const [fail, message] of [
		[{ gen: 'process.exit(1);' }, 'Regeneration failed.'],
		[{ skills: 'process.exit(1);' }, 'Skill mirror regeneration failed.'],
		[{ skills: "require('fs').writeFileSync('.git/index.lock','');" }, 'Staging failed.']
	]) {
		const run = world(t, { fail }).run(SCRIPT, [...RENAME, '--apply']);
		assert.equal(run.status, 1);
		assert.ok(run.stderr.endsWith(`rename-product: ${message}\n`), run.stderr);
	}
});

/** Refuses a rename in one test's repository. */
function refused(t, args, message, { prepare = () => {}, ...options } = {}) {
	const repo = world(t, options);
	prepare(repo);
	assertRefused(repo, SCRIPT, [...args, '--apply'], message);
}

test('uncommitted work refuses the rename', (t) => {
	refused(t, RENAME, /^rename-product: Commit or discard these changes first:\n\?\? mine\.txt/, {
		prepare: (repo) => repo.put({ 'mine.txt': 'work\n' })
	});
});

test('a taken file name refuses the rename before anything is written', (t) => {
	refused(t, RENAME, /^rename-product: Newapp\.raw already exists\.\n$/, {
		files: { ...FILES, 'Newapp.raw': 'taken\n' }
	});
});

test('a folder that is no repository refuses the rename', (t) => {
	const repo = world(t);
	const run = repo.run(SCRIPT, [...RENAME, '--apply'], { GIT_DIR: `${repo.base}/none` });
	assert.equal(run.status, 1);
	assert.match(run.stderr, /^rename-product: /);
	assert.equal(repo.read('Oldapp.md'), FILES['Oldapp.md']);
});

test('a Git that cannot tell the state of the tree refuses the rename', (t) => {
	const repo = world(t);
	repo.git('config', 'status.showUntrackedFiles', 'bogus');
	const run = repo.run(SCRIPT, [...RENAME, '--apply']);
	assert.equal(run.status, 1);
	assert.match(run.stderr, /^rename-product: git status failed: .*untracked/);
	assert.equal(repo.read('Oldapp.md'), FILES['Oldapp.md']);
});

test('a move or a formatting that fails is named', (t) => {
	for (const [files, lock, message] of [
		[FILES, true, 'Moving Oldapp.md failed.'],
		[{ ...FILES, '.prettierrc': '{ "semi": ' }, false, 'Formatting failed.']
	]) {
		const repo = world(t, { files });
		if (lock) repo.put({ '.git/index.lock': '' });
		const run = repo.run(SCRIPT, [...RENAME, '--apply']);
		assert.equal(run.status, 1);
		assert.ok(run.stderr.endsWith(`rename-product: ${message}\n`), run.stderr);
	}
});

test('an unknown product is refused with its name', (t) => {
	refused(t, ['--product', 'zz', '--to-target'], /^rename-product: Unknown product "zz"\.\n$/);
});

test('a rename that only changes the case is no taken name', (t) => {
	const repo = world(t);
	const run = repo.run(SCRIPT, ['--product', 'app', '--set', 'display=OLDAPP', '--apply']);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(repo.read('OLDAPP.md'), 'OLDAPP at fr.old\n');
});
