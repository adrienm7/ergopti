// tools/test/push_gates/never_kept_red.test.cjs

/**
 * ==============================================================================
 * TEST MODULE: A Red Is Never Kept As Green
 * DESCRIPTION:
 * Real checks of a small repository, observed by strace and kept by the evidence. Each
 * change turns one of them red by a way its source does not name: that check must run
 * again, while a change it does not read keeps it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { after, before, test } = require('node:test');
const { createCarrier, selectionSince } = require('../lib/carried-evidence.cjs');
const Entries = require('../../optitest/src/record_entries.cjs');
const Selection = require('../../optitest/src/selection.cjs');
const Store = require('../../optitest/src/evidence.cjs');
const { filesRead } = require('../../optitest/src/strace_reads.cjs');
const { unrecordedChanges } = require('../../optitest/src/tree_changes.cjs');
const { bashExecutable } = require('../../lib/host/git-bash.cjs');
const { privateRepository } = require('../../optitest/tests/helpers/private_repository.cjs');

const HAS_STRACE = spawnSync('strace', ['-V']).status === 0;
const REFUSES = "if (text.includes('bad')) process.exit(1);";
const CHECKS = {
	link: `const text = require('node:fs').readFileSync('shop/link.txt', 'utf8'); ${REFUSES}`,
	glob: `const fs = require('node:fs');
		const text = fs.readdirSync('pages').filter((name) => /^page.*[.]txt$/.test(name))
			.map((name) => fs.readFileSync('pages/' + name, 'utf8')).join(); ${REFUSES}`,
	child: `const { spawnSync } = require('node:child_process');
		const text = String(spawnSync(${JSON.stringify(bashExecutable())}, ['shop/tool.sh']).stdout); ${REFUSES}`,
	variable: `const text = require('node:fs').readFileSync(process.env.SHOP_WORDS, 'utf8'); ${REFUSES}`,
	copy: `const { execFileSync } = require('node:child_process');
		const text = String(execFileSync('git', ['show', 'HEAD:shop/stock.txt'])); ${REFUSES}`
};
const FILES = {
	'shop/real.txt': 'good',
	'shop/spare.txt': 'bad',
	'shop/tool.sh': '. ./shop/prices.sh\n',
	'shop/prices.sh': 'echo good\n',
	'shop/words.txt': 'good',
	'shop/worse.txt': 'bad',
	'shop/stock.txt': 'good',
	'pages/page_one.txt': 'good',
	// Most files of the folder are not read, so the record names the one that is.
	...Object.fromEntries([...'abcde'].map((name) => [`pages/${name}.txt`, 'unread'])),
	'pages/two.md': 'good',
	'notes/unread.md': 'good'
};
const WORDS = { SHOP_WORDS: 'shop/words.txt' };
const checks = Object.keys(CHECKS).map((id) => ({ id, script: `${id}.cjs` }));

/** Runs one check of a repository, under a program or alone. */
function runIn(root, { script }, environment, under = []) {
	const [program, ...args] = [...under, process.execPath, script];
	return spawnSync(program, args, { cwd: root, env: { ...process.env, ...environment } }).status;
}

const sourcesIn =
	(root) =>
	({ script }) => [{ source: fs.readFileSync(path.join(root, script), 'utf8'), depth: 0 }];

/** Makes the repository and the record of what strace sees each of its checks read. */
async function build(repo) {
	const root = fs.realpathSync(repo.root);
	const scripts = Object.entries(CHECKS).map(([id, source]) => [`${id}.cjs`, source]);
	fs.mkdirSync(path.join(root, 'shop'));
	fs.symlinkSync('real.txt', path.join(root, 'shop', 'link.txt'));
	repo.commit({ ...FILES, ...Object.fromEntries(scripts) });
	const tracked = repo.git('ls-files').split('\n');
	const sourcesOf = sourcesIn(root);
	const record = { checks: {}, known: Entries.knownPlaces(tracked) };
	const trace = path.join(root, '.git', 'trace');
	const observed = ['strace', '-f', '-qq', '-y', '-e', 'trace=execve,open,openat', '-o', trace];
	for (const check of checks) {
		assert.equal(runIn(root, check, WORDS, observed), 0, check.id);
		const lines = fs.readFileSync(trace, 'utf8').split('\n');
		const read = (await filesRead(lines, [root])).filter((file) => tracked.includes(file));
		record.checks[check.id] = {
			source: Selection.sourceHash(sourcesOf(check)),
			scans: Entries.readEntries(read, Entries.census(tracked))
		};
	}

	return record;
}

const template = {};
const cleanups = [];
before(async () => {
	if (!HAS_STRACE) return;
	const repo = privateRepository({ after: (clean) => cleanups.push(clean) });
	Object.assign(template, { root: repo.root, record: await build(repo) });
});
after(() => cleanups.forEach((clean) => clean()));

/** A copy of that repository, with every check kept green on its last commit. */
function shop(t) {
	const { record } = template;
	const repo = privateRepository(t);
	const root = fs.realpathSync(repo.root);
	fs.rmSync(root, { recursive: true });
	fs.cpSync(template.root, root, { recursive: true, verbatimSymlinks: true });
	const sourcesOf = sourcesIn(root);
	const changedFiles = (range) =>
		repo.git('diff', '--name-only', range).split('\n').filter(Boolean);
	const select = Selection.createSelection(record, { root, expand: (entry) => entry });
	/** What is kept of the checks for the commit checked out. */
	const evidence = (environment) => {
		const files = changedFiles('HEAD~1..HEAD');
		const since = selectionSince({
			checks,
			sourcesOf,
			ownerOf: () => undefined,
			readFile: () => '',
			unrecordedChanges: (range) => unrecordedChanges(root, range),
			changedFiles,
			diffTextReader: () => () => '',
			selectPushGates: () => new Map(),
			changeCheckIds: (changed) => new Set(select(checks, changed, sourcesOf))
		});
		return Store.openEvidence({
			root,
			range: 'HEAD~1..HEAD',
			files,
			integration: 'refs/heads/none',
			host: Store.hostFingerprint(
				{ ...process.env, ...environment },
				(name) => name === 'SHOP_WORDS'
			),
			isBound: since.isBound,
			carrierOf: (earlier) => createCarrier({ earlier, files, ...since })
		});
	};
	repo.commit({ 'notes/first.txt': '' });
	const ids = checks.map(({ id }) => id);
	evidence(WORDS).record('js', ids);
	return {
		repo,
		root,
		reds: (environment) =>
			checks.filter((check) => runIn(root, check, environment) !== 0).map(({ id }) => id),
		kept: (environment) => {
			const held = evidence(environment);
			return [...new Set([...held.passed('js'), ...held.carried('js', ids).keys()])].sort();
		}
	};
}

/** Each way a file reaches a check, the change that turns it red, and what may be kept. */
const WAYS = {
	'the file a link leads to': {
		red: 'link',
		change: ({ repo }) => repo.commit({ 'shop/real.txt': 'bad' }),
		kept: ['child', 'glob', 'variable']
	},
	'a link that leads elsewhere': {
		red: 'link',
		change: ({ repo, root }) => {
			fs.rmSync(path.join(root, 'shop/link.txt'));
			fs.symlinkSync('spare.txt', path.join(root, 'shop/link.txt'));
			repo.commit({});
		},
		kept: []
	},
	'a file that joins a listed folder': {
		red: 'glob',
		change: ({ repo }) => repo.commit({ 'pages/page_two.txt': 'bad' }),
		kept: []
	},
	'a file only a child program reads': {
		red: 'child',
		change: ({ repo }) => repo.commit({ 'shop/prices.sh': 'echo bad\n' }),
		kept: ['glob', 'link', 'variable']
	},
	'the file a variable names': {
		red: 'variable',
		change: ({ repo }) => repo.commit({ 'shop/words.txt': 'bad' }),
		kept: ['child', 'glob', 'link']
	},
	'a variable that names another file': {
		red: 'variable',
		change: ({ repo }) => repo.commit({}),
		environment: { SHOP_WORDS: 'shop/worse.txt' },
		kept: []
	},
	'a file Git takes out of a commit': {
		red: 'copy',
		change: ({ repo }) => repo.commit({ 'shop/stock.txt': 'bad' }),
		kept: ['child', 'glob', 'link', 'variable']
	}
};

for (const [way, { red, change, environment = WORDS, kept }] of Object.entries(WAYS))
	test(`${way} runs its check again`, { skip: !HAS_STRACE && 'no strace' }, (t) => {
		const opened = shop(t);
		assert.deepEqual(opened.reds(WORDS), [], 'green before the change');
		change(opened);
		assert.deepEqual(opened.reds(environment), [red], 'the change turns it red');
		assert.deepEqual(opened.kept(environment), kept);
	});

test(
	'a change no check reads keeps all but the one no record can speak for',
	{ skip: !HAS_STRACE && 'no strace' },
	(t) => {
		const opened = shop(t);
		opened.repo.commit({ 'notes/unread.md': 'bad' });
		assert.deepEqual(opened.kept(WORDS), ['child', 'glob', 'link', 'variable']);
	}
);
