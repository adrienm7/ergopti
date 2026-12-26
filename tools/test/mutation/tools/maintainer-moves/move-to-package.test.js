// tools/test/mutation/tools/maintainer-moves/move-to-package.test.js

/**
 * ==============================================================================
 * MODULE: Package Move Command Mutation Suite
 * DESCRIPTION:
 * move-to-package.cjs run in a throwaway repository: a dry run writes nothing,
 * an applied move leaves a package, its mounts in the manifest, every reference
 * followed and exactly that staged.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { APP, ENGINE, PKG, PREPARED, SHARED, world } from './lib/package-world.js';

const SCRIPT = 'move-to-package.cjs';
const PLAN = [
	`3 files into ${PKG}:`,
	`  ${SHARED}/feature/data -> catalog/common`,
	`  ${ENGINE} -> src/windows/engine`,
	`  ${SHARED}/feature/gen -> _generated`
];

test('a dry run prints the plan and writes nothing', (t) => {
	const repo = world(t);
	const before = repo.snapshot();
	const run = repo.run(SCRIPT, [PREPARED]);
	assert.equal(run.status, 0, run.stderr);
	const [count, ...rules] = PLAN;
	assert.equal(
		run.stdout,
		[count.replace('3', '4'), ...rules, 'Dry run (add --apply to act).', ''].join('\n')
	);
	assert.deepEqual(repo.snapshot(), before);
	assert.deepEqual(repo.status(), []);
});

/** The moved files, byte for byte. */
function assertMoved(repo) {
	// The moved files, byte for byte.
	assert.equal(repo.read(`${PKG}/catalog/common/a.json`), '{ "schema_version": 2 }\n');
	assert.equal(repo.read(`${PKG}/src/windows/engine/x.ahk`), '; engine\n');
	assert.equal(repo.has(`${ENGINE}/x.ahk`), false);
	// A generated file stays where the generators read it until its mount is written.
	assert.equal(repo.read(`${PKG}/_generated/list_data.lua`), 'return {}\n');
	assert.equal(repo.read(`${SHARED}/feature/gen/list_data.lua`), 'return {}\n');
}

/** The new module. */
function assertModule(repo) {
	// The new module.
	assert.deepEqual(repo.json(`${PKG}/module.json`), {
		schema: 1,
		name: 'feature',
		kind: 'package',
		description: 'A feature.',
		entry: 'src/windows/engine/x.ahk',
		test: 'none',
		platforms: ['windows'],
		where: 'menu'
	});
	const npm = repo.json(`${PKG}/package.json`);
	assert.deepEqual(
		[npm.name, npm.version, npm.private, npm.license, npm.main],
		['@ergopti/feature', '0.0.0', true, 'MIT', 'src/windows/engine/x.ahk']
	);
	const changelog = repo.read(`${PKG}/CHANGELOG.md`);
	assert.ok(changelog.startsWith(`<!-- ${PKG}/CHANGELOG.md -->\n\n# @ergopti/feature\n`));
	assert.ok(changelog.endsWith('## Unreleased\n\n- Moved into its package.\n'));
	for (const file of ['competitors.json', 'competitors.fr.json'])
		assert.equal(repo.read(`${PKG}/${file}`), '{}\n');
	assert.match(repo.read(`${PKG}/README.md`), /Why\.\n\n## .+\n\n<!-- .*\n<!-- .*\n$/);
	assert.doesNotMatch(repo.read(`${PKG}/README.fr.md`), /translates: 0 /);
}

/** The manifest. */
function assertManifest(repo) {
	// The manifest.
	const manifest = repo.json('manifest/paths.json');
	assert.equal(manifest.anchors.feature, PKG);
	assert.deepEqual(manifest.mounts, [
		{ to: '{ergoptia.shared}/feature/data', from: ['{feature}/catalog/common'] },
		{ to: '{ergoptia}/src/windows/feature/engine', from: ['{feature}/src/windows/engine'] },
		{
			to: '{ergoptia.shared}/feature/gen/list_data.lua',
			from: ['{feature}/_generated/list_data.lua'],
			generated: true
		}
	]);
}

/** What named a moved file. */
function assertReferences(repo) {
	// What named a moved file.
	assert.equal(repo.read('docs/guide.md'), `Read ${PKG}/src/windows/engine/x.ahk now.\n`);
	for (const kept of [
		'docs/plans/p.md',
		'history/h.md',
		'CHANGELOG.md',
		'.claude/skills/s.md',
		'kept.txt',
		'docs/tooling/f-field-report-coverage.md'
	])
		assert.equal(repo.read(kept), `${ENGINE}/x.ahk\n`, kept);
	assert.equal(
		repo.read('docs/quiet.md'),
		'*  untouched  *\n',
		'a file not changed is not formatted'
	);
	assert.equal(
		repo.read(`${PKG}/catalog/common/NOTES.md`),
		`See [other](https://git.test/o/r/blob/dev/${SHARED}/other.md) and [a](a.json) in \`_shared/feature/data/NOTES.md\`.\n`
	);
	assert.equal(repo.read('tools/test/reader.cjs'), `read('${PKG}/catalog/common/a.json');\n`);
	assert.deepEqual(repo.json('manifest/products.json').literal_holders.include, [
		`${PKG}/src/windows/engine/x.ahk`,
		'kept.md'
	]);
	assert.deepEqual(Object.keys(repo.json('tools/lint/name-baseline.json').files), [
		`${PKG}/src/windows/engine/x.ahk`
	]);
	assert.deepEqual(Object.keys(repo.json('tools/lint/baselines/hex-literal-baseline.json').files), [
		`${ENGINE}/x.ahk`
	]);
	assert.equal(
		repo.read('.prettierignore'),
		'# Package mounts: copies\n**/_shared/old/\n**/_shared/feature/data/\n**/windows/feature/engine/\n**/_shared/feature/gen/\n'
	);
	assert.match(
		repo.read('tools/lib/site/competitors/competitors.cjs'),
		/'feature': "No one's choice\.",|feature.*No one's choice/
	);
	assert.match(
		repo.read('.github/ISSUE_TEMPLATE/contributor_task.yml'),
		/- corpus\n {8}- feature\n {8}- zeta\n/
	);
	assert.deepEqual(
		repo.json('manifest/formats.json').formats.map((f) => [f.id, f.version]),
		[['feature-a', 2]]
	);
}

/** What ran, in order. */
function assertRun(repo) {
	// What ran, in order.
	assert.equal(
		repo.read('calls.tmp'),
		['formats --record', 'codegen ', 'gen ', 'sync ', 'paths --shrink', 'names --shrink', ''].join(
			'\n'
		)
	);
	assert.ok(repo.has('package-lock.json'));
	assert.equal(repo.has(PREPARED), false);
	const status = repo.status();
	assert.deepEqual(
		status.filter((line) => !/^[AMDR] {2}/.test(line)),
		[],
		'all staged'
	);
	for (const line of [`D  ${PREPARED}/move.json`, 'A  gen-out.txt', 'A  package-lock.json'])
		assert.ok(status.includes(line), `${line}\n${status.join('\n')}`);
	assert.equal(repo.git('rev-list', '--count', 'HEAD').trim(), '1', 'nothing is committed');
	assert.ok(repo.has(`${APP}/src/_shared/other.md`));
}

test('an applied move leaves a package and follows every reference', (t) => {
	const repo = world(t);
	const run = repo.run(SCRIPT, [PREPARED, '--apply']);
	assert.equal(run.status, 0, run.stderr + run.stdout);
	assert.match(run.stdout, /Staged the move; run the gates, then commit it as one commit\.\n$/);

	assertMoved(repo);
	assertModule(repo);
	assertManifest(repo);
	assertReferences(repo);
	assertRun(repo);
});
