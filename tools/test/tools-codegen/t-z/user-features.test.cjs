// tools/test/tools-codegen/t-z/user-features.test.cjs

/**
 * ==============================================================================
 * MODULE: User Features Codegen Commands
 * DESCRIPTION:
 * codegen-user-features.cjs and codegen-user-feature-lists.cjs as commands: what
 * they write over old texts, the store files they remove, what --check names, and
 * the features or the README they refuse.
 *
 * ROOT CAUSE ENCODED:
 * The committed files were compared with a render, so nothing said what happens
 * to a file that is missing, stale or no longer a store text.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { DOCUMENTS, MODEL, STORE } = require('../../../lib/features/user-feature-outputs.cjs');
const { load } = require('../helpers/memory-sandbox.cjs');

const SCRIPT = 'site/codegen-user-features.cjs';
const LISTS = repoPaths.abs('tools.codegen', 'site/codegen-user-feature-lists.cjs');
const at = (file) => path.join(repoPaths.REPO_ROOT, file);
const stray = path.posix.join(STORE, 'google-play', 'en-US', 'old.txt');

/** The real files under planted changes: a text, or null for a file that is not there. */
function planted(changes = {}, { hasStore = true } = {}) {
	const texts = new Map(Object.entries(changes).map(([file, text]) => [at(file), text]));
	const done = { made: new Set(), written: new Map(), removed: [] };
	const stub = {
		...fs,
		existsSync(file) {
			if (!hasStore && file === at(STORE)) return false;
			return texts.has(file) ? texts.get(file) !== null : fs.existsSync(file);
		},
		readFileSync(file, ...more) {
			if (texts.get(file) === null) throw Object.assign(new Error('ENOENT'), { code: 'ENOENT' });
			return texts.has(file) ? texts.get(file) : fs.readFileSync(file, ...more);
		},
		readdirSync(folder, options) {
			if (!hasStore) throw Object.assign(new Error('ENOENT'), { code: 'ENOENT' });
			const entry = (name, isFile) => ({
				name,
				parentPath: path.join(folder, 'google-play', 'en-US'),
				isFile: () => isFile
			});
			const real = fs.readdirSync(folder, options);
			if (!options.recursive) return real;
			return [...real, entry('old.txt', true), entry('notes.md', true), entry('kept.txt', false)];
		},
		mkdirSync(folder, options) {
			if (!options?.recursive) throw new Error('EEXIST');
			done.made.add(folder);
		},
		writeFileSync(file, text) {
			assert.ok(done.made.has(path.dirname(file)), file);
			done.written.set(path.relative(repoPaths.REPO_ROOT, file).split(path.sep).join('/'), text);
		},
		rmSync: (file) => done.removed.push(file)
	};
	return { ...done, modules: { fs: stub, 'node:fs': stub } };
}

const { exports: features } = load(SCRIPT);
const outputs = features.render();

test('the files are written again, and a store text nobody gives any more goes', () => {
	const plant = planted();
	load(SCRIPT, { main: true, modules: plant.modules });
	assert.deepEqual(Object.fromEntries(plant.written), { ...outputs });
	assert.deepEqual(plant.removed, [at(stray)]);
	const none = planted({}, { hasStore: false });
	load(SCRIPT, { main: true, modules: none.modules });
	assert.equal(none.written.size, plant.written.size, 'a first run makes the folder of the stores');
	assert.deepEqual(none.removed, []);
	const loaded = planted();
	load(SCRIPT, { modules: loaded.modules });
	assert.equal(loaded.written.size, 0, 'a module that loads it writes nothing');
});

test('--check names each file that is missing, changed or left behind', () => {
	const checked = (changes, store) => {
		const plant = planted(changes, store);
		const run = load(SCRIPT, { main: true, argv: ['--check'], modules: plant.modules });
		assert.equal(plant.written.size + plant.removed.length, 0);
		return run;
	};
	const said = (file) => `${file} is stale; run node ${repoPaths.rel('tools.codegen', SCRIPT)}`;
	const old = checked({ [MODEL]: null, [DOCUMENTS.fr]: 'an older text' });
	assert.deepEqual(old.errors, [MODEL, DOCUMENTS.fr, stray].map(said));
	assert.equal(old.process.exitCode, 1);
	const one = checked({ [MODEL]: null }, { hasStore: false });
	assert.deepEqual([one.errors, one.process.exitCode], [[said(MODEL)], 1]);
	const fresh = load(SCRIPT, { main: true, argv: ['--check'] });
	assert.deepEqual([fresh.errors, fresh.process.exitCode], [[], undefined]);
});

test('features that say what the code does not are refused, all at once', () => {
	const refused = (problems) => {
		const check = { featureProblems: () => problems };
		const { exports: generator } = load(SCRIPT, {
			modules: { '../../lib/features/user-features-check.cjs': check }
		});
		return () => generator.render();
	};
	assert.throws(refused(['one', 'two']), { message: 'user features:\n  one\n  two' });
	assert.throws(refused(['one']), { message: 'user features:\n  one' });
});

// ==============================================
// ======= 2/ The tables of the READMEs =========
// ==============================================

const README = path.posix.join(path.posix.dirname(repoPaths.rel('ergoptia.docs')), 'README.md');
const BEGIN = '<!-- features:begin (npm run codegen:user-features) -->';
const END = '<!-- features:end -->';

/** Runs the lists with another README, keeping what it would write. */
function lists(readme, script = LISTS) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'user-feature-lists-'));
	const log = path.join(folder, 'log');
	const preload = path.join(folder, 'preload.cjs');
	fs.writeFileSync(log, '');
	fs.writeFileSync(
		preload,
		`const fs = require('node:fs');
const { readFileSync } = fs;
const kept = fs.openSync(${JSON.stringify(log)}, 'a');
fs.readFileSync = (file, ...more) =>
	file === ${JSON.stringify(at(README))} ? ${JSON.stringify(readme)} : readFileSync(file, ...more);
// A text of the repository alone: what loads this process may keep a log of its own.
const write = fs.writeFileSync;
fs.writeFileSync = (file, text, ...more) =>
	String(file).startsWith(${JSON.stringify(repoPaths.REPO_ROOT + path.sep)})
		? fs.writeSync(kept, JSON.stringify([file, text]) + '\\n')
		: write(file, text, ...more);
`
	);
	try {
		const done = spawnSync(process.execPath, ['--require', preload, ...script.split(' ')], {
			encoding: 'utf8',
			cwd: repoPaths.REPO_ROOT
		});
		const written = fs.readFileSync(log, 'utf8').split('\n').filter(Boolean).map(JSON.parse);
		return { ...done, written };
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

test('each list is written between its marks, whatever was there', () => {
	const now = fs.readFileSync(at(README), 'utf8');
	const [start, end] = [now.indexOf(BEGIN), now.indexOf(END)];
	assert.ok(start > 0 && end > start);
	const done = lists(`${now.slice(0, start)}${BEGIN}\nold\n${now.slice(end)}`);
	assert.equal(done.status, 0, done.stderr);
	assert.equal(done.written.length, 2);
	for (const [file, text] of done.written) assert.equal(text, fs.readFileSync(file, 'utf8'), file);
	assert.equal(done.written[0][0], at(README));
	const loaded = lists(now, `-e require(${JSON.stringify(LISTS)})`);
	assert.deepEqual(
		[loaded.status, loaded.written],
		[0, []],
		'a module that loads it writes nothing'
	);
});

test('each list is given with the present text of its file', async () => {
	for (const { file, now } of await require(LISTS).lists())
		assert.equal(now, fs.readFileSync(at(file), 'utf8'), file);
});

test('a README without its two marks in order is refused, and nothing is written', () => {
	for (const text of ['no mark', `${END}\n${BEGIN}`, `before ${END}`, `${BEGIN} alone`]) {
		const refused = lists(text);
		assert.equal(refused.status, 1, text);
		assert.equal(refused.stderr, `${README}: no place for the features (${BEGIN})\n`);
		assert.deepEqual(refused.written, []);
	}
	const first = lists(`${BEGIN}\n${END}\n`);
	assert.equal(first.status, 0, first.stderr);
	assert.ok(first.written[0][1].startsWith(`${BEGIN}\n`), 'the marks may open the file');
});
