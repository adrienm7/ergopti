// tools/test/tools-codegen/t-z/user-features-command.test.cjs

/**
 * ==============================================================================
 * MODULE: User Features, The Commands
 * DESCRIPTION:
 * Runs the two generators of what the app does in memory: the files they write
 * and remove, what the check says of a file that is late, and what they refuse.
 *
 * ROOT CAUSE ENCODED:
 * The folder of the stores belongs to the generator: a text no feature gives any
 * more would stay in the application stores. The README files belong to people:
 * one without its marks must be refused, never written from the start.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const repoPaths = require('#paths');
const { ROOT, load, until } = require('../helpers/memory-sandbox.cjs');

const SCRIPT = path.join('site', 'codegen-user-features.cjs');
const LISTS = path.join('site', 'codegen-user-feature-lists.cjs');
const { render } = require(repoPaths.abs('tools.codegen', SCRIPT));
const { DOCUMENTS, STORE } = require(
	repoPaths.abs('tools.lib', 'features', 'user-feature-outputs.cjs')
);
const absolute = (rel) => path.join(ROOT, rel);
const outputs = render();
const NAME = repoPaths.rel('tools.codegen', 'site', path.basename(SCRIPT));

/** A disk that holds these texts, by repository path, and keeps what is done to it. */
function disk(texts) {
	const files = new Map(Object.entries(texts).map(([rel, text]) => [absolute(rel), text]));
	const done = { written: {}, removed: [], folders: new Set() };
	const rel = (file) => path.relative(ROOT, file).split(path.sep).join('/');
	return {
		done,
		existsSync: (file) =>
			[...files.keys()].some((one) => one === file || one.startsWith(file + path.sep)),
		readFileSync: (file) => files.get(file),
		readdirSync: (folder, options) => {
			assert.deepEqual(options, { recursive: true, withFileTypes: true });
			return [...files.keys()]
				.filter((file) => file.startsWith(folder + path.sep))
				.flatMap((file) => [
					{ name: path.basename(file), parentPath: path.dirname(file), isFile: () => true },
					{ name: 'folder.txt', parentPath: path.dirname(file), isFile: () => false }
				]);
		},
		rmSync: (file) => done.removed.push(rel(file)),
		mkdirSync: (folder) => done.folders.add(folder),
		writeFileSync: (file, text) => {
			assert.ok(done.folders.has(path.dirname(file)), `${file}: no folder yet`);
			done.written[rel(file)] = text;
		}
	};
}
const STRAY = path.posix.join(STORE, 'en-US', 'gone.txt');
const run = (held, options) =>
	load(SCRIPT, { modules: { 'node:fs': held }, main: true, ...options });

test('every file is written, and the store texts nothing gives any more go', () => {
	const notOurs = path.posix.join(STORE, 'en-US', 'icon.png');
	const held = disk({ ...outputs, [STRAY]: 'old', [notOurs]: 'picture' });
	run(held);
	assert.deepEqual(held.done.written, outputs);
	assert.deepEqual(held.done.removed, [STRAY]);
});

test('a first run writes the store texts where no folder is yet', () => {
	const held = disk({});
	run(held);
	assert.deepEqual([held.done.written, held.done.removed], [outputs, []]);
});

test('the check names a file that is late, one that is missing and one too many', () => {
	const { en: late, fr: missing } = DOCUMENTS;
	const { [missing]: _, ...others } = outputs;
	const held = disk({ ...others, [late]: 'yesterday', [STRAY]: 'old' });
	const said = run(held, { argv: ['--check'] });
	assert.deepEqual(
		said.errors.toSorted(),
		[late, missing, STRAY].map((file) => `${file} is stale; run node ${NAME}`).toSorted()
	);
	assert.equal(said.process.exitCode, 1);
	assert.deepEqual([held.done.written, held.done.removed], [{}, []]);
});

test('the check of files that are right says nothing', () => {
	const said = run(disk(outputs), { argv: ['--check'] });
	assert.deepEqual([said.errors, said.process.exitCode], [[], undefined]);
});

test('nothing is written from features the code contradicts', () => {
	const held = disk({ [STRAY]: 'old' });
	const modules = {
		'node:fs': held,
		'../../lib/features/user-features-check.cjs': { featureProblems: () => ['one', 'two'] }
	};
	assert.throws(() => load(SCRIPT, { modules, main: true }), {
		message: 'user features:\n  one\n  two'
	});
	assert.deepEqual([held.done.written, held.done.removed], [{}, []]);
});

test('the table of the README files is written between its marks', async () => {
	const { lists } = require(repoPaths.abs('tools.codegen', LISTS));
	const kept = await lists();
	const emptied = kept.map(({ file, now }) => [
		absolute(file),
		now.replace(/(<!-- features:begin [^>]*-->)[^]*(<!-- features:end -->)/, '$1\n$2')
	]);
	const said = load(LISTS, { files: Object.fromEntries(emptied), main: true });
	await until(() => said.writes.size === kept.length || said.errors.length > 0);
	assert.deepEqual(said.errors, []);
	assert.deepEqual(
		Object.fromEntries(said.writes),
		Object.fromEntries(kept.map(({ file, now }) => [absolute(file), now]))
	);
});

test('a README file without its marks, or with them crossed, is refused and left alone', async () => {
	const { lists } = require(repoPaths.abs('tools.codegen', LISTS));
	const [{ file, now }] = await lists();
	const [begin] = /<!-- features:begin [^>]*-->/.exec(now);
	const end = '<!-- features:end -->';
	for (const text of [now.replace(begin, ''), `${end}\n${begin}\n`]) {
		const said = load(LISTS, { files: { [absolute(file)]: text }, main: true });
		await until(() => said.process.exitCode !== undefined);
		assert.deepEqual(said.errors, [`${file}: no place for the features (${begin})`]);
		assert.deepEqual([said.process.exitCode, said.writes.size], [1, 0]);
	}
});
