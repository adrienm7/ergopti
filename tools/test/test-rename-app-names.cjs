// tools/test/test-rename-app-names.cjs

/**
 * ==============================================================================
 * MODULE: Application Name Codemod Test
 * DESCRIPTION:
 * Runs the codemod that gives the application its own name on planted trees:
 * what a step renames, what it holds back, and that a second run changes
 * nothing.
 *
 * FEATURES & RATIONALE:
 * 1. Each reason to hold a name back is a way an installed application broke or
 *    could break: a name kept elsewhere, a file, a clash, a built name, an
 *    escaped dash, a quoted literal no one read.
 * 2. No product name is spelled here: they come from the products manifest.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { createHash } = require('node:crypto');
const { spawnSync } = require('node:child_process');
const products = require('../lib/product/products.cjs');
const { rel } = require('../lib/repo-paths.cjs');
const Codemod = require('../maintainer/rename-app-names.cjs');
const { carry } = require('../maintainer/renames/carry-check-record.cjs');
const { isolatedGitEnv } = require('./lib/isolated-git-env.cjs');

const L = products.manifest.products.layout.current;
const A = products.manifest.products.app.current;
const OLD = products.manifest.products.app.former.find((entry) => !entry.folder_only);
const UPPER = L.slug.toUpperCase();
const RULES = rel('tools', 'audit', 'product-name-occurrences.rules.json');

/** The rules of the planted trees: two areas of names, one kept name, one record. */
const raw = (more = {}) => ({
	schema: 1,
	exclude: [RULES],
	areas: [],
	steps: [
		{ id: 'text', subject: 'docs: words', by_place: true },
		{ id: 'code', subject: 'refactor: names' },
		{
			id: 'module',
			subject: 'refactor: folder',
			by_place: true,
			moves: [`lib/${OLD.file_stem}`, `lib/${OLD.slug}_a.png`]
		}
	],
	shipped: { path: ['app/**'], not_path: ['app/tests/**'] },
	reviewed_literals: { why: 'read', names: [`${L.slug}_read\\w*`] },
	rules: [
		{ id: 'past', class: 'former_record', why: 'history', path: ['past/**'] },
		{ id: 'pin', class: 'app', why: 'a binary', defer: 'pinned', path: ['pinned/**'] },
		{ id: 'old', class: 'app', why: 'a name', step: 'module', segment: '^{app.former.file_stem}$' },
		{ id: 'name', class: 'app', why: 'a name', step: 'code', segment: '[_-]|\\w[A-Z]' },
		{ id: 'word', class: 'app', why: 'a word', step: 'text', near: 'quit ⟦' },
		{ id: 'rest', class: 'layout', why: 'the layout', segment: '.' }
	],
	...more
});

/** Runs a test in a planted checkout that is removed afterwards. */
function planted(files, run) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'app-names-'));
	try {
		const git = (...args) => {
			const done = spawnSync('git', args, {
				cwd: root,
				encoding: 'utf8',
				env: isolatedGitEnv()
			});
			assert.equal(done.status, 0, done.stderr);
		};
		for (const [file, text] of Object.entries({ [RULES]: JSON.stringify(raw()), ...files })) {
			fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
			fs.writeFileSync(path.join(root, file), text);
		}
		git('init', '-q');
		git('add', '.');
		run(root, (file) => fs.readFileSync(path.join(root, file), 'utf8'));
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

/** The lines a command line prints. */
function printed(run) {
	const lines = [];
	const { log } = console;
	console.log = (line) => lines.push(String(line));
	try {
		run();
	} finally {
		console.log = log;
	}
	return lines.join('\n');
}

const heldOf = (files, name) => {
	let reason = null;
	planted(files, (root) => {
		reason = Codemod.plan({ root, raw: raw() }).held.get(name)?.reason ?? null;
	});
	return reason;
};

/** Each spelling takes the application's name in the same case, and only there. */
function spellings() {
	const files = {
		'a.md': `quit ${L.display}, on the ${L.display} layout\n`,
		'b.lua': `${L.display}_Start(${L.slug}_x, ${UPPER}_X, k${L.display}Id, "${L.slug}")\n`,
		'past/c.md': `quit ${L.display}, ${L.slug}_x\n`
	};
	planted(files, (root, read) => {
		const dry = printed(() => Codemod.main([], { root }));
		assert.match(dry, /^Dry run/);
		for (const [file, text] of Object.entries(files)) assert.equal(read(file), text, 'a dry run');

		assert.throws(() => printed(() => Codemod.main(['--check'], { root })), /left to rename/);
		assert.equal(
			printed(() => Codemod.main(['--step=code', '--subject'], { root })),
			'refactor: names'
		);
		assert.equal(read('a.md'), files['a.md'], 'a check writes nothing');

		printed(() => Codemod.main(['--step=text', '--apply'], { root }));
		assert.equal(read('a.md'), `quit ${A.display}, on the ${L.display} layout\n`);
		assert.equal(read('b.lua'), files['b.lua'], 'another step waits');

		const out = printed(() => Codemod.main(['--apply'], { root }));
		assert.equal(
			read('b.lua'),
			`${A.display}_Start(${A.slug}_x, ${A.env_prefix}_X, k${A.display}Id, "${L.slug}")\n`
		);
		assert.match(out, /code: 4 names/);
		assert.match(out, /Commit subject: refactor: names/);
		assert.equal(read('past/c.md'), files['past/c.md'], 'history stays');

		const { texts, moves } = Codemod.plan({ root, raw: raw() });
		assert.deepEqual([texts.size, moves.size], [0, 0], 'a second run changes nothing');
		printed(() => Codemod.main(['--check'], { root }));
	});
}

/** A former name of the application becomes its name, with the paths the step lists. */
function moves() {
	const before = `lib/${OLD.file_stem}/main.txt`;
	const picture = `lib/${OLD.slug}_a.png`;
	planted({ [before]: `import ${OLD.file_stem}\n`, [picture]: 'x' }, (root, read) => {
		printed(() => Codemod.main(['--apply'], { root }));
		assert.equal(read(`lib/${A.slug}_a.png`), 'x', 'a file moves like a folder');
		assert.ok(!fs.existsSync(path.join(root, picture)));
		assert.equal(read(`lib/${A.file_stem}/main.txt`), `import ${A.file_stem}\n`);
		assert.ok(!fs.existsSync(path.join(root, before)));
		assert.equal(Codemod.plan({ root, raw: raw() }).moves.size, 0);
		fs.mkdirSync(path.dirname(path.join(root, before)));
		fs.writeFileSync(path.join(root, before), 'new\n');
		spawnSync('git', ['add', '.'], { cwd: root });
		assert.throws(() => Codemod.plan({ root, raw: raw() }), /both exist/);
	});
}

/** An edit is made once, after the renames, in the one file it names; a lost text stops the run. */
function edits() {
	const edit = { file: 'deep/a.lua', from: `${A.slug}_x("^N")`, to: `${A.slug}_x("^NA?")` };
	const withEdit = (more) =>
		JSON.stringify(
			raw({
				steps: raw().steps.map((step) =>
					step.id === 'code' ? { ...step, edits: [{ ...edit, ...more }] } : step
				)
			})
		);
	const files = { 'any/deep/a.lua': `${L.slug}_x("^N")\n`, 'b/a.lua': 'other\n' };
	planted({ ...files, [RULES]: withEdit() }, (root, read) => {
		printed(() => Codemod.main(['--step=text', '--apply'], { root }));
		assert.equal(read('any/deep/a.lua'), files['any/deep/a.lua'], 'the edit waits for its step');
		for (const run of ['first', 'second']) {
			printed(() => Codemod.main(['--apply'], { root }));
			assert.equal(read('any/deep/a.lua'), `${edit.to}\n`, run);
		}
		fs.writeFileSync(path.join(root, 'any/deep/a.lua'), 'rewritten\n');
		assert.throws(() => Codemod.main([], { root }), /holds 0 times the text of an edit/);
	});
	planted({ ...files, [RULES]: withEdit({ file: 'a.lua' }) }, (root) => {
		assert.throws(() => Codemod.main([], { root }), /2 tracked files end with/);
	});
}

/** The reasons that keep a name in the whole tree, and the closest case that does not. */
function heldBack() {
	const name = `${L.slug}_x`;
	const use = { 'a.lua': `${name}()\n` };
	assert.equal(heldOf(use, name), null);
	assert.equal(heldOf({ ...use, 'pinned/b.c': `int ${name};\n` }, name), 'split');
	assert.equal(
		heldOf({ ...use, 'pinned/b.c': `int _${name};\n` }, name),
		'split',
		'a glued prefix'
	);
	assert.equal(heldOf({ ...use, 'past/b.md': `${name}\n` }, name), null, 'history keeps nothing');
	assert.equal(heldOf({ ...use, [`c/${name}.png`]: 'x' }, name), 'file');
	assert.equal(heldOf({ 'a.lua': `${name}() ${A.slug}_x()\n` }, name), 'collision');
	assert.equal(heldOf({ ...use, 'b.lua': `${A.slug}_x()\n` }, name), null, 'renamed before');

	const dashed = `${L.slug}-tmp-x`;
	for (const mark of ['%', '\\'])
		assert.equal(
			heldOf({ 'a.sh': `${dashed}\n`, 'b.lua': `m("${L.slug}${mark}-tmp${mark}-x")\n` }, dashed),
			'pattern',
			mark
		);

	const prefix = `${UPPER}_`;
	const built = { 'a.cjs': `env[${prefix} + key]\n` };
	assert.equal(heldOf(built, prefix), null);
	assert.equal(heldOf({ ...built, 'pinned/b.c': `${UPPER}_KEY\n` }, prefix), 'prefix');
}

/** A name shipped code quotes waits for a person; a test or a comment does not. */
function reviews() {
	const name = `${L.slug}_new`;
	assert.equal(heldOf({ 'app/a.lua': `save("${name}")\n` }, name), 'unreviewed');
	assert.equal(heldOf({ 'app/a.lua': `save("it\\"s", '${name}')\n` }, name), 'unreviewed');
	assert.equal(heldOf({ 'app/a.lua': `f("x") ${name}()\n` }, name), null);
	assert.equal(heldOf({ 'app/tests/a.lua': `save("${name}")\n` }, name), null);
	assert.equal(heldOf({ 'app/a.lua': `save("${L.slug}_ready")\n` }, `${L.slug}_ready`), null);
	planted({ 'app/a.lua': `save("${name}")\n` }, (root) => {
		assert.match(
			printed(() => Codemod.main([], { root })),
			new RegExp(`no one reviewed it: 1\\n  ${name}\tapp/a\\.lua:1`)
		);
	});
}

/** One quoted text that two files read differently stays whole: a program compares its halves. */
function splitStrings() {
	const said = `quit ${L.display}`;
	const files = {
		'a.lua': `title("${said} now")\n`,
		'b.lua': `-- quit ${L.display}\nexpect("${said} now", "${said} later")\n`,
		'pinned/c.lua': `title("${said} now")\n`
	};
	planted(files, (root, read) => {
		const out = printed(() => Codemod.main(['--apply'], { root }));
		assert.equal(read('a.lua'), files['a.lua'], 'the other half is pinned');
		assert.equal(
			read('b.lua'),
			`-- quit ${A.display}\nexpect("${said} now", "quit ${A.display} later")\n`
		);
		assert.match(out, /same quoted text as something else: 1\n.*pinned\/c\.lua:1/);
	});
	const both = `quit ${L.display}, then the ${L.display} layout`;
	planted({ 'a.lua': `f("${both}")\n`, 'past/a.md': `"${said} now"\n` }, (root, read) => {
		printed(() => Codemod.main(['--apply'], { root }));
		assert.equal(
			read('a.lua'),
			`f("quit ${A.display}, then the ${L.display} layout")\n`,
			'one text can hold both meanings'
		);
	});
	const text = 'a \'x\' "it\\"s N" N';
	assert.deepEqual(Codemod.quotedText(text, text.indexOf('N')), { text: 'it\\"s N', at: 6 });
	assert.equal(Codemod.quotedText(text, text.lastIndexOf('N')), null);
}

/** A digest that pins a renamed file follows it. */
function pins() {
	const digest = (text) => createHash('sha256').update(text).digest('hex');
	const source = `${L.slug}_x()\n`;
	planted({ 'a.lua': source, 'pin.json': `{"a":"${digest(source)}"}\n` }, (root, read) => {
		printed(() => Codemod.main(['--apply'], { root }));
		assert.equal(read('pin.json'), `{"a":"${digest(`${A.slug}_x()\n`)}"}\n`);
	});
}

/** The rule lines of a section follow the length of its renamed title. */
function banners() {
	const banner = (name) => {
		const title = `-- ======= 1/ quit ${name} =======`;
		const rule = `-- ${'='.repeat(title.length - '-- '.length)}`;
		return [rule, rule, title, rule, rule].join('\n');
	};
	const other = `\n\n-- ====\n`;
	planted({ 'a.lua': banner(L.display) + other }, (root, read) => {
		printed(() => Codemod.main(['--apply'], { root }));
		assert.equal(read('a.lua'), banner(A.display) + other);
	});
}

/** The record of what the checks read follows the names, and stays stale where it was. */
function record() {
	const [old, now] = [`media/${L.slug}`, `media/${A.slug}`];
	const moves = new Map([
		[`${old}/in/a.gif`, `${now}/in/a.gif`],
		[`img/${L.slug}.png`, `img/${A.slug}.png`]
	]);
	const hashes = new Map([
		['true', { before: '1', after: '2' }],
		['same', { before: '3', after: '3' }],
		['stale', { before: '5', after: '6' }]
	]);
	const scans = [`${old}/in/*.gif`, `img/${L.slug}.png`, `other/${L.slug}.png`, '**/a.json'];
	const checks = {
		true: { source: '1', scans },
		same: { source: '3', scans: [`${old}/*.gif`] },
		stale: { source: '4', scans: [] },
		failed: { source: null, scans: ['b.md'] }
	};
	const known = [`${old}/in/*.gif`, 'media/*.gif'];
	const result = carry({ description: 'd', known, checks }, hashes, moves);
	assert.deepEqual(result.carried, ['true'], 'only an entry that was true takes the new hash');
	assert.deepEqual(result.record, {
		description: 'd',
		known: ['media/*.gif', `${now}/in/*.gif`],
		checks: {
			true: {
				source: '2',
				scans: ['**/a.json', `img/${A.slug}.png`, `${now}/in/*.gif`, `other/${L.slug}.png`]
			},
			same: { source: '3', scans: [`${now}/*.gif`] },
			stale: { source: '4', scans: [] },
			failed: { source: null, scans: ['b.md'] }
		}
	});
}

/** A command line that asks for nothing known is refused. */
function refusals() {
	planted({}, (root) => {
		assert.throws(() => Codemod.main(['--step=nope'], { root }), /Unknown step "nope"/);
		assert.throws(() => Codemod.main(['--all'], { root }), /Unknown argument --all/);
	});
}

for (const scenario of [
	spellings,
	moves,
	edits,
	heldBack,
	reviews,
	splitStrings,
	pins,
	banners,
	record,
	refusals
])
	scenario();
console.log('application name codemod: ok');
