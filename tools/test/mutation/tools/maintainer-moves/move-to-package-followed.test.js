// tools/test/mutation/tools/maintainer-moves/move-to-package-followed.test.js

/**
 * ==============================================================================
 * MODULE: Package Move Follow-Up Mutation Suite
 * DESCRIPTION:
 * What move-to-package.cjs does with the less common shapes of a move: a split
 * folder, a single file, French pages in step, a package without optional files,
 * one prepared outside the repository and a mount inside a moved folder.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import content from '../../../../lib/site/site-content.cjs';
import translation from '../../../../lib/modules/readme-translation.cjs';
import competitors from '../../../../lib/site/competitors/competitors-readme.cjs';
import { json } from './lib/repo.js';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { ENGINE, LINT, PKG, PREPARED, SHARED, move, world } from './lib/package-world.js';

const SCRIPT = 'move-to-package.cjs';
const DATA = `${SHARED}/feature/data`;
const PACKAGES = repoPaths.rel('packages');
const FOLDERS = `${repoPaths.rel('docs')}/folders.md`;
const OPTIONAL = ['README.fr.md', 'competitors.json', 'competitors.fr.json'];
const english = `# other\n\nRead ${ENGINE}/x.ahk.\n\n## Purpose\n\nWhy.\n`;
const french =
	'# other\n\n<!-- translates: 0 -->\n\nLe rôle.\n\n## Rôle\n\n<!-- translates: 0 -->\n\nPourquoi.\n';
const stamped = (text) =>
	translation.stampReadme(content.readmeParts(text, 'README.md'), french, 'README.fr.md');

/** Applies a move and fails with what the command said. */
function applied(repo, folder = PREPARED) {
	const run = repo.run(SCRIPT, [folder, '--apply']);
	assert.equal(run.status, 0, run.stderr + run.stdout);
}

test('a split folder, a single file and the pages in step follow the move', (t) => {
	const moved = move({
		moves: [
			{ from: '{ergoptia.shared}/feature/data', to: 'catalog/common', except: ['*.md'] },
			{ from: '{ergoptia.shared}/feature/data', to: 'docs', only: ['*.md'] },
			{ from: '{ergoptia.shared}/other.md', to: 'extra/other.md' },
			{ from: '{ergoptia}/src/windows/feature/engine', to: '{src}/windows/engine' },
			{ from: '{ergoptia.shared}/feature/gen', to: '_generated', generated: true }
		],
		edits: []
	});
	const script = `; [o](../../../common/other.md)\n`;
	const repo = world(t, {
		moved,
		drop: OPTIONAL.map((file) => `${PREPARED}/${file}`),
		more: {
			[`${ENGINE}/x.ahk`]: script,
			[`${DATA}/b.toml`]: 'x = 1\n',
			[`${PACKAGES}/other/README.md`]: english,
			[`${PACKAGES}/other/README.fr.md`]: stamped(english),
			[`${PACKAGES}/stale/README.md`]: english,
			[`${PACKAGES}/stale/README.fr.md`]: french,
			[FOLDERS]: `Engine \`${ENGINE}/\` and data \`${DATA}/\`.\n`
		}
	});
	repo.put({ [`${PKG}/notes.txt`]: 'mine\n' });
	applied(repo);

	assert.equal(repo.read(`${PKG}/src/windows/engine/x.ahk`), script, 'moved files are untouched');
	for (const file of OPTIONAL) assert.equal(repo.has(`${PKG}/${file}`), false, file);
	assert.doesNotMatch(repo.read(`${PKG}/README.md`), /<!--/);
	assert.ok(repo.read(`${PKG}/module.json`).startsWith('{\n\t"schema": 1,\n'));
	assert.match(repo.read('.prettierignore'), /\n\*\*\/common\/other\.md\n/);
	assert.match(repo.read('.prettierignore'), /\n\*\*\/common\/feature\/data\/\n/);
	assert.equal(
		repo.read(FOLDERS),
		`Engine \`${PKG}/src/windows/engine/\` and data \`${DATA}/\`.\n`
	);
	const followed = english.replace(ENGINE, `${PKG}/src/windows/engine`);
	assert.equal(repo.read(`${PACKAGES}/other/README.fr.md`), stamped(followed));
	assert.equal(repo.read(`${PACKAGES}/stale/README.fr.md`), french);
	assert.deepEqual(
		repo.json('manifest/formats.json').formats.map((format) => format.id),
		['feature-a', 'feature-b']
	);
	// Only what the move wrote is staged, never a file that was already there.
	assert.deepEqual(
		repo.status().filter((line) => !/^[AMDR] {2}/.test(line)),
		[`?? ${PKG}/notes.txt`]
	);
});

test('a move prepared outside the repository leaves the mounts and data alone', (t) => {
	const moved = move({
		internal: undefined,
		edits: [],
		moves: [{ from: '{ergoptia}/src/windows/feature/engine', to: '{src}/windows/engine' }]
	});
	const readme = `# feature\n\nWhat.\n\n${competitors.README_BEGIN}\n${competitors.README_END}\n`;
	const products = JSON.stringify({
		schema: 1,
		reverse_dns: { current: 'fr.x', target: 'fr.x', former: [] },
		products: { app: { current: { display: 'X', slug: 'x' }, target: {}, former: [] } },
		literal_holders: { include: ['kept.md'], exclude: [] }
	});
	const counts = json({ files: { [`${ENGINE}/x.ahk`]: 1 } });
	const prepared = {
		'move.json': json(moved),
		'README.md': readme,
		'competitors.json': '{}\n',
		'competitors.fr.json': '{"a":1}\n'
	};
	const repo = world(t, {
		moved,
		drop: ['move.json', 'README.md', ...OPTIONAL].map((file) => `${PREPARED}/${file}`),
		extra: { mounts: [{ to: `${ENGINE}/shared`, from: ['history'] }] },
		more: {
			[`${ENGINE}/shared/m.txt`]: 'mounted\n',
			'manifest/products.json': products,
			[`${LINT}/conf.toml`]: 'a = 1\n',
			[`${LINT}/sizes.json`]: counts
		},
		fake: {
			paths: `require('fs').writeFileSync('${LINT}/baselines/name-baseline.json','{"files":{}}');`
		}
	});
	const folder = path.join(repo.base, 'prepared');
	fs.mkdirSync(folder);
	for (const [file, text] of Object.entries(prepared))
		fs.writeFileSync(path.join(folder, file), text);
	applied(repo, folder);

	assert.equal(fs.existsSync(folder), false);
	assert.equal(repo.read(`${ENGINE}/shared/m.txt`), 'mounted\n');
	assert.equal(repo.read(`${PKG}/README.md`), readme);
	assert.equal(repo.read(`${PKG}/competitors.fr.json`), '{ "a": 1 }\n');
	assert.equal(repo.read('manifest/products.json'), products);
	assert.equal(
		repo.read(`${LINT}/baselines/note-baseline.json`),
		json({ files: { 'kept.md': 1 } })
	);
	assert.equal(repo.read(`${LINT}/baselines/name-baseline.json`), '{ "files": {} }\n');
	assert.deepEqual(Object.keys(repo.json(`${LINT}/sizes.json`).files), [
		`${PKG}/src/windows/engine/x.ahk`
	]);
	assert.equal(repo.read('manifest/formats.json'), json({ schema: 1, formats: [] }));
	assert.doesNotMatch(repo.read('calls.tmp'), /formats/);
	assert.equal(repo.has('node_modules/@ergopti/feature'), false, 'npm only writes the lockfile');
	assert.deepEqual(
		repo.status().filter((line) => !/^[AMDR] {2}/.test(line)),
		[]
	);
});

test('a page the move cannot tie is named', (t) => {
	for (const [file, text, named] of [
		['README.fr.md', french.replace('<!-- translates: 0 -->\n\n', ''), `has 2 parts`],
		['README.md', 'no title\n', `${PREPARED}/README.md`]
	]) {
		const repo = world(t, { more: { [`${PREPARED}/${file}`]: text } });
		const before = repo.status();
		const run = repo.run(SCRIPT, [PREPARED, '--apply']);
		assert.equal(run.status, 1);
		assert.ok(run.stderr.includes(named), run.stderr);
		assert.deepEqual(repo.status(), before, 'and nothing moved');
	}
});
