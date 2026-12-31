// tools/test/test-package-api.cjs

/**
 * ==============================================================================
 * MODULE: Package Public API Gate
 * DESCRIPTION:
 * The public API of every prepared package is typed, and a change that breaks it
 * cannot be released without a new major version.
 *
 * FEATURES & RATIONALE:
 * 1. No exported name reaches `any`: it would take any value, tell the user
 *    nothing, and hide every later change from the comparison.
 * 2. Each kind of breaking change is planted and must be reported, each kind that
 *    breaks nobody must not.
 * 3. A planted repository releases, moves, breaks and raises a package, because no
 *    real package is published yet.
 * 4. Every real package equals itself in another folder and differs once an export
 *    is taken out, so the comparison reads what they really ship.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { loadModules } = require('../lib/modules/modules.cjs');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { breakingChanges, typedEntries, untyped } = require('../lib/modules/package-api.cjs');
const Release = require('../ci/publishing/package-api-release.cjs');
const { packPackage } = require('../ci/publishing/pack-package.cjs');
const { isolatedGitEnv, isolateProcessGitEnv } = require('./lib/isolated-git-env.cjs');

const work = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-package-api-')));

// ==============================
// ==============================
// ======= 1/ The judge =========
// ==============================
// ==============================

/**
 * Writes a package made of one declaration file.
 * @param {string} text Its declarations.
 * @param {Record<string, unknown>} [more] Other entries.
 * @returns {{folder: string, exports: Record<string, unknown>}} The package.
 */
function declare(text, more = {}) {
	const folder = fs.mkdtempSync(path.join(work, 'declared-'));
	fs.writeFileSync(path.join(folder, 'package.json'), '{ "type": "module" }');
	fs.writeFileSync(path.join(folder, 'index.d.ts'), text);
	return { folder, exports: { '.': { types: './index.d.ts' }, ...more } };
}

const DRAW = 'export function draw(key: string, options?: { size?: number }): { width: number };';
const BOX = 'export class Box {\n\tprivate a;\n\tconstructor(n: number);\n\topen(): string;\n}';
for (const [before, after] of [
	[DRAW, DRAW],
	[DRAW, `${DRAW}\nexport const more: number;`],
	[DRAW, DRAW.replace('size?: number', 'size?: number; bold?: boolean')],
	[DRAW, DRAW.replace('key: string', 'key: string | number')],
	[DRAW, DRAW.replace('width: number', 'width: number; height: number')],
	[BOX, BOX.replace('private a', 'private b')],
	['export const LIMIT: 5;', 'export const LIMIT: 6;'],
	['export interface Key { id: string }', 'export interface Key { id: string; code?: string }']
])
	assert.deepEqual(breakingChanges(declare(before), declare(after)), [], `${before} -> ${after}`);
for (const [before, after, reason] of [
	[DRAW, 'export {};', /draw is gone/],
	[DRAW, DRAW.replace('size?: number', 'size: number'), /draw was/],
	[DRAW, DRAW.replace('key: string', 'key: "a" | "b"'), /draw was/],
	[DRAW, DRAW.replace('): {', ', other: number): {'), /draw was/],
	[DRAW, DRAW.replace('width', 'height'), /draw was/],
	[BOX, BOX.replace('open(): string;', 'close(): string;'), /Box was/],
	[BOX, BOX.replace('n: number', 'n: string'), /Box was/],
	['export interface Key { id: string }', 'export {};', /Key is gone/]
]) {
	const changes = breakingChanges(declare(before), declare(after));
	assert.equal(changes.length, 1, `${before} -> ${after}`);
	assert.match(changes[0], reason);
}
assert.deepEqual(breakingChanges(declare(DRAW, { './x.css': './x.css' }), declare(DRAW)), [
	'the entry ./x.css is gone'
]);
// A typed entry that is gone is told once, and one that lost its types loses every name.
assert.deepEqual(
	breakingChanges(declare(DRAW, { './more': { types: './index.d.ts' } }), declare(DRAW)),
	['the entry ./more is gone']
);
assert.deepEqual(
	breakingChanges(declare(DRAW), { ...declare(DRAW), exports: { '.': './index.js' } }),
	['. draw is gone']
);
const absent = declare(DRAW);
fs.rmSync(path.join(absent.folder, 'index.d.ts'));
assert.throws(() => breakingChanges(absent, declare(DRAW)), /index\.d\.ts declares no module/);

for (const [text, places] of [
	[DRAW, []],
	[BOX, []],
	['export function f(a: any): void;', ['. f(a)']],
	['export function f(): { a: { b: any }[] };', ['. f()<>.a<>.b']],
	['export interface Key { id: any }', ['. Key.id']],
	['export const table: Record<string, any>;', ['. table[]']]
]) {
	const { folder, exports } = declare(text);
	assert.equal(untyped(folder, exports).length, places.length, text);
}
const lost = declare("import type { X } from 'zz-absent';\nexport const x: X;");
assert.throws(() => untyped(lost.folder, lost.exports), /zz-absent/, 'an unread import is no type');

// ===============================
// ===============================
// ======= 2/ The releases =======
// ===============================
// ===============================

/**
 * A repository to release a package from.
 * @param {string} root Its folder.
 * @returns {{git: (...args: string[]) => string, commit: () => string,
 *   write: (dir: string, pkg: {version: string, code: string, private?: boolean, owned?: string})
 *   => void}} Git in it; a commit of everything, which returns its hash; and the package's files,
 *   « owned » being the one it hands out for another module.
 */
function plantRepository(root) {
	const env = {
		...isolatedGitEnv(),
		GIT_AUTHOR_NAME: 'a',
		GIT_AUTHOR_EMAIL: 'a@example.com',
		GIT_COMMITTER_NAME: 'a',
		GIT_COMMITTER_EMAIL: 'a@example.com'
	};
	const git = (...args) => execFileSync('git', args, { cwd: root, env, encoding: 'utf8' }).trim();
	const put = (file, text) => {
		fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
		fs.writeFileSync(path.join(root, file), text);
	};
	put('elsewhere/table.json', '{}');
	const ids = { schema: 1, roots: { elsewhere: 'elsewhere' }, anchors: {} };
	put('manifest/paths.json', JSON.stringify(ids));
	git('init', '-q', '-b', 'dev');
	return {
		git,
		write(dir, { code, owned = 'index.js', ...rest }) {
			const pkg = {
				name: 'zz-released',
				description: 'A planted package.',
				type: 'module',
				files: ['index.js', 'types'],
				exports: { '.': './index.js' },
				publishConfig: {
					exports: { '.': { types: './types/index.d.ts', default: './index.js' } },
					include: { 'types/owned': owned }
				},
				...rest
			};
			put(`${dir}/package.json`, JSON.stringify(pkg, null, '\t'));
			put(`${dir}/index.js`, code);
		},
		commit() {
			git('add', '-A');
			git('commit', '-q', '--no-gpg-sign', '-m', 'change');
			return git('rev-parse', 'HEAD');
		}
	};
}

/**
 * Releases, moves, breaks and raises a package in a repository of its own.
 * @returns {Promise<void>}
 */
async function checkReleases() {
	const root = path.join(work, 'repository');
	const { git, commit, write } = plantRepository(root);
	const one = '/** @param {number} n @returns {number} */\nexport const twice = (n) => 2 * n;\n';
	const two = `${one}/** @returns {string} */\nexport const name = () => 'x';\n`;
	const [old, dir] = ['group/old', 'group/new'];
	write(old, { version: '1.0.0', code: two, private: true });
	commit();
	assert.deepEqual(Release.releases(root, old), [], 'a private package has no release');
	// This id is of the planted manifest alone, so only the released tree can resolve it.
	write(old, { version: '1.0.0', code: one, owned: '{elsewhere}/table.json' });
	const first = commit();
	const check = (major = false) => Release.unannounced(root, dir, { major });
	git('mv', old, dir);
	commit();
	write(dir, { version: '1.0.0', code: two });
	commit();
	assert.deepEqual(
		Release.releases(root, dir),
		[{ commit: first, dir: old, version: '1.0.0' }],
		'the release is found under its former folder, not where its version was last seen'
	);
	assert.deepEqual(await check(), [], 'a new export breaks nobody');
	write(dir, { version: '1.1.0', code: two });
	const second = commit();
	write(dir, { version: '1.1.0', code: one });
	assert.deepEqual(await check(), ['zz-released 1.1.0 breaks 1.1.0: . name is gone']);
	assert.deepEqual(await check(true), [], 'a waiting major changeset announces it');
	write(dir, { version: '1.2.0', code: one });
	commit();
	assert.deepEqual(
		Release.releases(root, dir).map(({ version }) => version),
		['1.2.0', '1.1.0']
	);
	assert.equal(Release.releases(root, dir)[1].commit, second);
	assert.deepEqual(await check(), ['zz-released 1.2.0 breaks 1.1.0: . name is gone']);
	write(dir, { version: '2.0.0', code: one });
	commit();
	assert.deepEqual(await check(), [], 'the major version announces it');
	git('clone', '-q', '--depth', '1', `file://${root}`, path.join(work, 'shallow'));
	assert.throws(() => Release.releases(path.join(work, 'shallow'), dir), /fetch all of it/);
}

// ====================================
// ====================================
// ======= 3/ The real packages =======
// ====================================
// ====================================

/**
 * Checks what every prepared package ships.
 * @returns {Promise<number>} How many there are.
 */
async function checkPackages() {
	const prepared = loadModules(REPO_ROOT)
		.filter(({ kind }) => kind !== 'app')
		.map(({ dir }) => path.join(REPO_ROOT, dir))
		.filter((dir) => require(path.join(dir, 'package.json')).publishConfig);
	const packed = await Promise.all(prepared.map((dir) => packPackage(dir, work)));
	assert.ok(packed.length > 0, 'no package is prepared');
	const [ours, theirs] = ['ours', 'theirs'].map((project) =>
		packed.map((one) => Release.unpack(path.join(work, project), one))
	);
	const places = packed.flatMap(({ name }, index) =>
		untyped(ours[index].folder, ours[index].exports).map((place) => `${name}: ${place}`)
	);
	assert.deepEqual(places, [], 'the public API says « any »: type it in the JSDoc of the source');
	for (const [index, { name }] of packed.entries()) {
		assert.deepEqual(breakingChanges(ours[index], theirs[index]), [], `${name} equals itself`);
		const { folder, exports } = theirs[index];
		const [[, file]] = typedEntries(exports);
		fs.writeFileSync(path.join(folder, file), 'export {};\n');
		assert.notDeepEqual(breakingChanges(ours[index], theirs[index]), [], `${name} lost its API`);
	}
	return packed.length;
}

(async () => {
	try {
		isolateProcessGitEnv();
		await checkReleases();
		const count = await checkPackages();
		// A shallow checkout has no release to read: the pre-push hook, on a full one, compared them.
		const args = ['rev-parse', '--is-shallow-repository'];
		const shallow = execFileSync('git', args, { cwd: REPO_ROOT, encoding: 'utf8' }).trim();
		if (shallow === 'false') assert.deepEqual((await Release.check()).problems, []);
		console.log(
			`\x1b[32m[OK] ${count} packages type their whole public API, and no release breaks one unannounced.\x1b[0m`
		);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
})().catch((error) => {
	process.stderr.write(`${error.stack}\n`);
	process.exit(1);
});
