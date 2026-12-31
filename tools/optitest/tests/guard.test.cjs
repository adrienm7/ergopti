// tests/guard.test.cjs

/**
 * ==============================================================================
 * TEST MODULE: Guard Of What The Checks Read
 * DESCRIPTION:
 * A check that reads a file no selection runs it for is refused. These hold what is
 * watched, what is judged and what the refusal says.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const {
	createGuard,
	isRead,
	linkedCheckouts,
	omittedReads,
	trackedFiles
} = require('../src/guard.cjs');
const { FOLDER_VARIABLE, ROOTS_VARIABLE } = require('../src/watch.cjs');
const { privateRepository } = require('./helpers/private_repository.cjs');
const { temporaryFolder } = require('./helpers/temporary_folder.cjs');

test('the checkout is this one and the one whose packages it links', (t) => {
	const main = fs.realpathSync(temporaryFolder(t, 'main'));
	const linked = fs.realpathSync(temporaryFolder(t, 'linked'));
	assert.deepEqual(linkedCheckouts(linked), [linked]);
	fs.mkdirSync(path.join(main, 'node_modules'));
	fs.symlinkSync(path.join(main, 'node_modules'), path.join(linked, 'node_modules'), 'junction');
	assert.deepEqual(linkedCheckouts(linked), [linked, main]);
	assert.deepEqual(linkedCheckouts(main), [main]);
});

test('Git lists the tracked files, and the others when asked', (t) => {
	const repo = privateRepository(t);
	repo.commit({ 'a.txt': '', 'b/é.txt': '' });
	repo.write({ 'new.txt': '' });
	assert.deepEqual([...trackedFiles(repo.root)], ['a.txt', 'b/é.txt']);
	assert.deepEqual([...trackedFiles(repo.root, ['--others'])], ['new.txt']);
	assert.equal(isRead('a/package.json'), false);
	assert.equal(isRead('a/package.jsonc'), true);
});

test('only the tracked files that would not run the check are omitted, the first five', () => {
	const files = ['own.cjs', 'package.json', 'untracked', 'known', 'a', 'b', 'c', 'd', 'e', 'f'];
	const asked = [];
	const omitted = (names) =>
		omittedReads({ id: 'x', args: ['own.cjs'] }, names, {
			tracked: new Set(files.filter((file) => file !== 'untracked')),
			selects: (check, file) => {
				asked.push([check.id, file]);
				return file === 'known';
			}
		});
	assert.deepEqual(omitted(files), ['a', 'b', 'c', 'd', 'e']);
	assert.deepEqual(asked[0], ['x', 'known']);
	assert.equal(asked.length, 6, 'the refusal needs no more');
	assert.deepEqual(omitted(['a']), ['a']);
	assert.deepEqual(omitted(['known']), []);
});

test('a guard judges on Linux alone, where the record is made', () => {
	const on = (platform) => createGuard({ root: '.', folder: 'x', selects: null, platform });
	assert.equal(on('win32'), null);
	assert.equal(on('darwin'), null);
	assert.equal(on(undefined) === null, process.platform !== 'linux');
});

test('a check is refused for a tracked file whose change would not run it', (t) => {
	const repo = privateRepository(t);
	repo.commit({ 'known.txt': '', 'unseen.txt': '', 'deep/unseen.txt': '', 'package.json': '{}' });
	const root = fs.realpathSync(repo.root);
	const folder = temporaryFolder(t, 'guard');
	const selects = (check, file) => file === 'known.txt';
	const guard = createGuard({ root, folder, selects, recordCommand: 'record', platform: 'linux' });
	/** What the guard says of a check that read these files. */
	const refused = (check, ...files) => {
		const environment = guard.environment(check);
		assert.equal(environment[FOLDER_VARIABLE], path.join(folder, 'reads', check.id));
		assert.equal(environment[ROOTS_VARIABLE], root);
		assert.equal(environment.PATH, process.env.PATH);
		fs.writeFileSync(path.join(environment[FOLDER_VARIABLE], '1.json'), JSON.stringify(files));
		return guard.refusalOf(check);
	};
	const check = (id, more = {}) => ({ id, args: [], ...more });
	assert.equal(refused(check('one'), 'known.txt', 'package.json', 'untracked.txt'), null);
	assert.equal(
		refused(check('blind'), 'known.txt', 'unseen.txt'),
		[
			'blind read files whose change would not run it:',
			'  unseen.txt',
			'Its record of what it reads is incomplete. Run: record blind'
		].join('\n')
	);
	assert.equal(refused(check('always', { always: true }), 'unseen.txt'), null);
	assert.deepEqual(fs.readdirSync(path.join(folder, 'reads')), ['always'], 'a judged list goes');
	fs.mkdirSync(path.join(root, 'packages'));
	fs.symlinkSync(root, path.join(root, 'packages', 'own'), 'junction');
	fs.symlinkSync(os.tmpdir(), path.join(root, 'packages', 'other'), 'junction');
	assert.match(refused(check('linked'), 'packages/own/unseen.txt'), /\n  unseen\.txt\n/);
	assert.match(refused(check('deep'), 'packages/own/deep/unseen.txt'), /\n  deep\/unseen\.txt\n/);
	fs.rmSync(path.join(root, 'deep', 'unseen.txt'));
	assert.match(refused(check('gone'), 'deep/unseen.txt'), /\n  deep\/unseen\.txt\n/);
	assert.equal(refused(check('beside'), 'packages/own/known.txt', 'packages/other'), null);
	repo.commit({ 'later.txt': '' });
	assert.equal(refused(check('late'), 'later.txt'), null, 'Git lists the files once a run');
});
