// tests/change_run.test.cjs

/**
 * ==============================================================================
 * MODULE: Change Run Tests
 * DESCRIPTION:
 * Holds what a run tells, what it keeps for a later commit, and what it always runs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { FILE } = require('../src/config.cjs');
const { STORE_NAME } = require('../src/evidence.cjs');
const { NAME, temporaryPrefix } = require('../src/identity.cjs');
const { shop } = require('./helpers/shop.cjs');

const DEV = 'refs/remotes/origin/dev';

/** A configuration with these checks and nothing else. */
const configured = (...checks) =>
	`module.exports = { base: 'origin/dev', record: 'checks/record.json', checks: ${JSON.stringify(checks)} };`;
const check = (id, more) => ({ id, run: ['node', `checks/${id}.cjs`], ...more });

/** A shop with a record and a base, made without running a check. */
function opened(t, files = {}, scans = {}) {
	const repo = shop(t, files);
	const { openSession } = require('../src/session.cjs');
	const { sourceHash } = require('../src/selection.cjs');
	const Entries = require('../src/record_entries.cjs');
	const { configuration, sourcesOf, tracked } = openSession(repo.root);
	const checks = Object.fromEntries(
		configuration.checks.map((one) => [
			one.id,
			{
				source: sourceHash(sourcesOf(one)),
				scans: [`checks/${one.id}.cjs`, `shop/${one.id}.txt`],
				...scans[one.id]
			}
		])
	);
	const known = Entries.knownPlaces(tracked);
	repo.commit({ 'checks/record.json': JSON.stringify({ known, checks }) });
	repo.git('update-ref', DEV, 'HEAD');
	return repo;
}

/** The titles of the stages a run showed. */
const titles = (text) => [...text.matchAll(/^(.+)\n={50}$/gm)].map(([, title]) => title);
const names = ({ ran }) => ran.map((line) => line.split(' ')[0]).sort();

test('a run names its stages, and shows no stage with nothing to run', async (t) => {
	const { commit, git, root, type } = opened(t);
	commit({ 'shop/style.txt': 'good 1', 'shop/words.txt': 'bad', 'shop/prices.txt': 'good 1' });
	const first = await type('run');
	assert.equal(first.said[0], '3 changed file(s), 3 check(s) needed.');
	assert.equal(first.said[1], '', 'nothing was kept yet');
	const again = ['Checks of this change', 'The red ones again, alone'];
	assert.deepEqual(titles(first.text), ['Checks that stop the run', ...again, 'On the base']);
	assert.equal(
		first.text.match(/^ {2}RUNNING 1\/1 — words$/gm).length,
		2,
		'alone, then on the base'
	);
	assert.match(first.text, /All 1 check\(s\) passed\./);
	assert.match(first.text, /1\/2 check\(s\) FAILED:/);
	const second = await type('run');
	assert.equal(second.said[1], '2 unit(s) already passed on this exact commit; not run again.');
	assert.deepEqual(titles(second.text), again, 'the base is asked once');
	const store = path.join(root, '.git', STORE_NAME);
	const base = fs.readdirSync(store).find((name) => name.startsWith('base-'));
	const { units } = JSON.parse(fs.readFileSync(path.join(store, base), 'utf8'));
	assert.deepEqual(units, { checks: { words: 'green' } });
	assert.equal(git('worktree', 'list').split('\n').length, 1, 'the base checkout is gone');
	commit({ 'shop/words.txt': 'good' });
	const third = await type('run');
	assert.deepEqual(titles(third.text), ['Checks of this change']);
	assert.match(third.said[1], /^2 unit\(s\) passed on [0-9a-f]{10} and nothing changed since/);
});

test('a green run leaves no folder, a red one leaves what it printed', async (t) => {
	const own = process.env.TMPDIR;
	const { commit, root, type } = opened(t);
	const folder = path.join(root, 'out', 'temporary');
	fs.mkdirSync(folder, { recursive: true });
	t.after(() => {
		if (own === undefined) delete process.env.TMPDIR;
		else process.env.TMPDIR = own;
	});
	process.env.TMPDIR = folder;
	assert.equal(os.tmpdir(), folder);
	const runs = () =>
		fs.readdirSync(folder).filter((name) => name.startsWith(temporaryPrefix('run')));
	commit({ 'shop/words.txt': 'good 1' });
	await type('run');
	assert.deepEqual(runs(), []);
	await type('run', '--fresh', '--journals=out/kept');
	assert.equal(fs.readdirSync(path.join(root, 'out/kept')).length, 1);
	commit({ 'shop/words.txt': 'bad' });
	await type('run');
	assert.equal(runs().length, 2, 'the red one, and it alone');
});

test('what was kept from an earlier commit is kept for this one too', async (t) => {
	const { commit, type } = opened(t);
	commit({ 'shop/words.txt': 'good 1' });
	await type('run');
	commit({ 'notes/one.txt': 'other' });
	assert.match((await type('run')).said[1], /^1 unit\(s\) passed on/);
	const kept = (await type('run')).said;
	assert.deepEqual(kept.slice(1), [
		'1 unit(s) already passed on this exact commit; not run again.'
	]);
	commit({ 'notes/one.txt': 'another' });
	assert.deepEqual(names(await type('run', '--fresh')), ['words'], 'nothing is kept when asked');
});

test('a check that looks beyond its files runs for each commit and each base', async (t) => {
	const files = {
		[FILE]: configured(
			check('plain'),
			check('ever', { always: true }),
			check('history'),
			check('partial')
		),
		'checks/plain.cjs': '',
		'checks/ever.cjs': '',
		'checks/history.cjs': '// It reads:\nconst used = "git log --oneline";',
		'checks/partial.cjs': ''
	};
	const { commit, git, type } = opened(t, files, { partial: { partial: true } });
	commit({ 'notes/one.txt': 'x' });
	const every = ['ever', 'history', 'partial', 'plain'];
	assert.deepEqual(names(await type('run', '--all')), every);
	assert.deepEqual(names(await type('run', '--all')), [], 'the same commit, the same base');
	commit({ 'notes/one.txt': 'y' });
	const beyond = ['ever', 'history', 'partial'];
	assert.deepEqual(names(await type('run', '--all')), beyond);
	git('update-ref', DEV, git('commit-tree', '-m', 'moved', '-p', DEV, `${DEV}^{tree}`));
	assert.deepEqual(names(await type('run', '--all')), beyond, 'the base moved');
});

test('a check whose record says nothing is not kept', async (t) => {
	const { commit, git, type } = opened(t);
	const record = JSON.parse(git('show', 'HEAD:checks/record.json'));
	delete record.checks.words;
	commit({ 'checks/record.json': JSON.stringify(record) });
	git('update-ref', DEV, 'HEAD');
	commit({ 'notes/one.txt': 'x' });
	const first = await type('run', '--all');
	assert.ok(names(first).includes('prices'));
	commit({ 'notes/one.txt': 'y' });
	const second = names(await type('run', '--all'));
	assert.ok(second.includes('words'));
	assert.ok(!second.includes('prices'));
});

test('another value of a variable a check names starts afresh', async (t) => {
	const variable = 'SHOP_MODE_OF_THIS_TEST';
	t.after(() => delete process.env[variable]);
	const { commit, type } = opened(t, {
		'checks/words.cjs': `if (process.env.${variable} === 'bad') process.exit(1);`
	});
	commit({ 'shop/words.txt': 'good 1' });
	assert.deepEqual(names(await type('run')), ['words']);
	process.env.UNNAMED_IN_THE_SHOP = '1';
	t.after(() => delete process.env.UNNAMED_IN_THE_SHOP);
	assert.deepEqual(names(await type('run')), [], 'no check names this one');
	process.env[variable] = 'good';
	assert.deepEqual(names(await type('run')), ['words']);
});

test('what a check says it left out or measured is shown, green or not', async (t) => {
	const { commit, type } = opened(t, {
		'checks/words.cjs': "console.log('SKIPPED: no printer\\nMEASURED: 3 words\\nnothing else');"
	});
	commit({ 'shop/words.txt': 'good 1' });
	const { text } = await type('run');
	assert.match(text, /SKIPPED: no printer/);
	assert.match(text, /MEASURED: 3 words/);
	assert.doesNotMatch(text, /nothing else/);
});

test('a check that passes alone is said so, by its name', async (t) => {
	const once = `const fs = require('fs');
		fs.mkdirSync('out', { recursive: true });
		if (!fs.existsSync('out/seen')) { fs.writeFileSync('out/seen', ''); process.exit(1); }`;
	const { commit, type } = opened(t, { 'checks/words.cjs': once });
	commit({ 'shop/words.txt': 'good 1' });
	const { code, text } = await type('run');
	assert.equal(code, 0);
	assert.match(text, /^passed when re-run alone: words$/m);
	assert.deepEqual(titles(text), ['Checks of this change', 'The red ones again, alone']);
});

test('the base has a checkout of its own', async (t) => {
	const { commit, git, type } = opened(t, {
		'checks/words.cjs': 'console.error(`at ${process.cwd()}`); process.exit(1);'
	});
	commit({ 'shop/words.txt': 'good 1' });
	const { code, text } = await type('run');
	assert.equal(code, 0);
	assert.match(text, /^pre-existing \(also red on the base\): words$/m);
	assert.match(text, new RegExp(`at \\S+\\.git/${NAME}-base/`));
	assert.equal(git('worktree', 'list').split('\n').length, 1);
});

test('a module the change adds does not hide what the base says', async (t) => {
	const { commit, type } = opened(t, { 'checks/words.cjs': 'process.exit(1);' });
	commit({ 'checks/words.cjs': "require('./new.cjs');", 'checks/new.cjs': 'process.exit(1);' });
	const { code, text } = await type('run', '--all');
	assert.equal(code, 0);
	assert.match(text, /^pre-existing \(also red on the base\): words$/m);
});

test('the longest starts first', async (t) => {
	const many = Array.from({ length: os.availableParallelism() + 3 }, (_, at) => `c${at}`);
	const files = Object.fromEntries(
		many.map((id) => [`checks/${id}.cjs`, 'setTimeout(() => {}, 150);'])
	);
	const { commit, root, type } = opened(t, {
		[FILE]: configured(...many.map((id, at) => check(id, { seconds: at + 1 }))),
		...files
	});
	commit({ 'notes/one.txt': 'x' });
	await type('run', '--all', '--journals=out/times');
	const [folder] = fs.readdirSync(path.join(root, 'out/times'));
	const rows = fs
		.readFileSync(path.join(root, 'out/times', folder, 'timings.ndjson'), 'utf8')
		.split('\n')
		.filter(Boolean)
		.map((line) => JSON.parse(line));
	const started = rows.filter(({ type: kind }) => kind === 'start').map((row) => row.check_id);
	assert.equal(started.length, many.length);
	assert.equal(started.at(-1), 'c0');
	assert.ok(started.indexOf(many.at(-1)) < os.availableParallelism());
});

test('the guard says which command writes the record', async (t) => {
	const { commit, type } = opened(t, {
		'checks/words.cjs': "require('fs').readFileSync(['notes', 'one.txt'].join('/'));"
	});
	commit({ 'shop/words.txt': 'good 1' });
	const { code, text } = await type('run');
	assert.equal(code, 1);
	assert.match(text, new RegExp(`${NAME} record`));
});
