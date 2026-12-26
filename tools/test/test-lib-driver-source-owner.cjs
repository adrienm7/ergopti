// tools/test/test-lib-driver-source-owner.cjs

/**
 * ==============================================================================
 * MODULE: Driver Source Owner Lookup Test
 * DESCRIPTION:
 * Looks up production files of the real drivers: by a base name one file has, by
 * one several files share, and by a declaration only one holds.
 *
 * ROOT CAUSE ENCODED:
 * A lookup that picked the first of several files, or a test that quotes the
 * declaration, would let a check read the wrong file and stay green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const owner = require('../lib/drivers/driver-source-owner.cjs');

const { REPO_ROOT } = repoPaths;
const LEFT_OUT = ['tests', '_generated', 'vendor', 'build', 'docs'];

for (const [driver, folder] of Object.entries({
	windows: repoPaths.rel('ergoptia.windows'),
	macos: repoPaths.rel('ergoptia.macos'),
	linux: repoPaths.rel('ergoptia.linux')
})) {
	const root = `${folder}/`;
	const files = owner.driverProductionFiles(driver);
	const tracked = execFileSync('git', ['ls-files', '-z', '--', root], {
		cwd: REPO_ROOT,
		encoding: 'utf8',
		maxBuffer: 1 << 26
	})
		.split('\0')
		.filter(Boolean);
	const kept = new Set(files);
	assert.ok(files.length > 0 && files.every((file) => file.startsWith(root)), driver);
	const dropped = tracked.filter((file) => !kept.has(file));
	assert.equal(files.length + dropped.length, tracked.length, `${driver}: tracked files only`);
	const top = (file) => file.slice(root.length).split('/')[0];
	assert.deepEqual(
		[...new Set(dropped.map(top))].filter((folder) => !LEFT_OUT.includes(folder)),
		[],
		`${driver}: only the folders without production code are left out`
	);
	assert.ok(!files.some((file) => LEFT_OUT.includes(top(file))), `${driver}: and all of them are`);
	assert.ok(
		dropped.some((file) => top(file) === 'tests'),
		`${driver} has tests to leave out`
	);

	const names = Map.groupBy(files, (file) => path.posix.basename(file));
	const [alone, [only]] = [...names].find(([, paths]) => paths.length === 1);
	assert.deepEqual(owner.driverFileNamed(driver, alone), {
		rel: only,
		text: fs.readFileSync(path.join(REPO_ROOT, only), 'utf8')
	});
	assert.throws(
		() => owner.driverFileNamed(driver, 'no-such-file.x'),
		/no-such-file\.x must match exactly one production file; found 0: \(none\)/
	);
}

const lua = owner.driverProductionFiles('linux').filter((file) => file.endsWith('.lua'));
const shared = [...Map.groupBy(lua, (file) => path.posix.basename(file))].find(
	([, paths]) => paths.length > 1
);
assert.ok(shared, 'two Linux modules share a base name');
assert.throws(
	() => owner.driverFileNamed('linux', shared[0]),
	(error) => error.message.includes(`found ${shared[1].length}: ${shared[1].join(', ')}`)
);

// A declaration finds its one file, whatever the file is called.
const [sample] = lua;
const text = fs.readFileSync(path.join(REPO_ROOT, sample), 'utf8');
const whole = new RegExp(`^${text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}$`);
assert.deepEqual(owner.driverFileDefining('linux', '.lua', whole), { rel: sample, text });
assert.throws(
	() => owner.driverFileDefining('linux', '.ahk', whole),
	/linux declaration .* found 0/,
	'another extension is not searched'
);
assert.throws(() => owner.driverFileDefining('linux', '.lua', /\blocal\b/), /found \d{2,}: /);
assert.throws(() => owner.driverProductionFiles('nowhere'), /nowhere/);
// The folders left out, one of each, and a driver whose every file is left out.
let listed;
const gitPaths = require.cache[require.resolve('../lib/host/git-paths.cjs')];
gitPaths.exports = { ...gitPaths.exports, gitPaths: () => listed };
delete require.cache[require.resolve('../lib/drivers/driver-source-owner.cjs')];
const planted = require('../lib/drivers/driver-source-owner.cjs');
const linux = repoPaths.rel('ergoptia.linux');
const names = [...LEFT_OUT, 'core', 'tests_kept'].map((folder) => `${linux}/${folder}/build/x.lua`);
listed = names.map((name) => name.split('/').join(path.sep));
assert.deepEqual(planted.driverProductionFiles('linux'), names.slice(-2));
listed = listed.slice(0, 1);
assert.throws(
	() => planted.driverProductionFiles('linux'),
	(error) => error.message.includes(`${linux}/`)
);
console.log('[OK] driver source owner: one production file answers, or the lookup says which do.');
