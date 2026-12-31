// tools/test/mutation/tools/structure/plan-report.test.js

/**
 * ==============================================================================
 * MODULE: The Appendices Of The Plan
 * DESCRIPTION:
 * The command prints a summary, the whole move map, or writes the pages a reviewer
 * reads before a step: the two trees, the moves, the rewrites, the files a move
 * breaks silently, and the steps with their gates.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import worlds from '../lib/structure-plan-world.cjs';

const { at, long, openPlan, runPlan } = worlds;

const PAGES = long('{docs}/design/structure-plan');
const numbered = (folder, count, end = 'lua') =>
	Object.fromEntries(
		Array.from({ length: count }, (_, i) => [`${folder}/f${i}.${end}`, `${folder}/f${i}.${end}`])
	);

// Where each file goes. The three drivers share zz/; one or two of them have the rest.
const MOVES = {
	'linux/oo/a.lua': 'linux/metrics/engine/a.lua',
	'linux/oo/b.lua': 'linux/metrics/engine/fresh.lua',
	'linux/oo/README.md': null,
	'linux/old/m.lua': 'linux/menu/m.lua',
	// Scatters, and keeps a file.
	'linux/ss/a.lua': 'linux/menu/ss_a.lua',
	'linux/ss/b.lua': 'linux/metrics/ss_b.lua',
	'linux/kk/a.lua': 'linux/kk/a.lua',
	'linux/kk/b.lua': 'linux/kk/b.lua',
	'linux/kk/c.lua': 'linux/menu/kk_c.lua',
	...numbered('linux/metrics', 2),
	...numbered('linux/menu', 2),
	...numbered('linux/zz', 2),
	...numbered('macos/zz', 20),
	...numbered('windows/zz', 21, 'ahk'),
	...numbered('linux/zz/one', 1),
	...numbered('linux/install', 2, 'sh'),
	...numbered('linux/install/deep', 2, 'sh'),
	...numbered('linux/install/deep/more', 2),
	...numbered('linux/install/deep/more/most', 2),
	...numbered('linux/installer', 2),
	...numbered('macos/onboarding/ui', 2),
	...numbered('macos/onboarding', 2),
	...numbered('macos/keyboard/data', 2),
	...numbered('windows/keyboard/data', 2, 'ahk'),
	...numbered('linux/pair', 2),
	...numbered('macos/pair', 2),
	...numbered('linux/mirror', 2),
	...numbered('linux/a/b/c', 2),
	...numbered('linux/a/b/c/d', 2),
	...numbered('linux/tests/unit', 41),
	...numbered('linux/tests/meta/lone', 1),
	...numbered('linux/vendor/lib', 1),
	...numbered('extensions/pack', 2),
	'common/lua/mirror/x.lua': 'common/mirror/x.lua',
	'common/lua/mirror/y.lua': 'common/mirror/y.lua',
	'common/i18n/locales/fr.json': 'common/i18n/locales/fr.json',
	'common/i18n/x.json': 'common/i18n/x.json',
	'common/zz/x.json': 'common/zz/x.json',
	'common/zz/y.json': 'common/zz/y.json',
	'common/tests/lua/x.lua': 'common/tests/lua/x.lua',
	'common/tests/lua/y.lua': 'common/tests/lua/y.lua'
};
const TEXTS = {
	'{github.workflows}/ci.yml': 'run: linux/old/m.lua',
	'x/manifest.json': '"linux/oo/a.lua"',
	'{tools}/lint/x.cjs': `f('linux/oo/a.lua')`,
	'x/any.toml': 'a = "linux/oo/a.lua"',
	'~/linux/zz/f0.lua': 'require("oo.a")\nrequire("old.m")\nrequire("mirror.x")',
	'~/linux/zz/f1.lua': 'require("oo.a")',
	'~/linux/tests/unit/f0.lua': 'x = "~/linux/oo/b.lua"',
	'~/windows/zz/f0.ahk': '; ~/linux/old/m.lua',
	'{docs}/x.md': '~/linux/oo/a.lua and ~/linux/oo/README.md, in linux/oo, or',
	'{tools}/dev/x.cjs': `f('linux/old/m.lua'); g('linux/oo/a.lua'); h("linux/oo/b.lua")`,
	'{tools}/dev/z.cjs': `f('linux/ss'); g('linux/kk')`,
	'{tools}/dev/y.cjs': `f('linux/old/m.lua')`,
	'{tools}/build/x.cjs': `f('linux/oo/a.lua')`,
	'{docs}/design/structure-plan/move-map.tsv': 'old\tnew\tstep\n'
};

/** Runs the command on that repository. */
function run(args) {
	const planned = Object.fromEntries(Object.keys(MOVES).map((file) => [at(file), '']));
	const texts = Object.fromEntries(
		Object.entries(TEXTS).map(([file, text]) => [long(file), long(text)])
	);
	return runPlan({ ...planned, ...texts }, args, {
		mapPath: (file) => (file in MOVES ? MOVES[file] : file)
	});
}

test('the command alone prints the summary and writes nothing', () => {
	const { printed, written } = run([]);
	assert.deepEqual(printed, [
		'files: 140; moved: 18; retired: 1; steps: 6',
		'now: code 1 oversized, 7 singleton; tests 1 oversized, 3 singleton; 22 mismatched architecture folders',
		'target: code 1 oversized, 0 singleton; tests 1 oversized, 3 singleton; 16 mismatched architecture folders'
	]);
	assert.deepEqual(written, {});
});

test('the whole map says for each file where it goes, and in which step', () => {
	const { printed, written } = run(['--map-all']);
	const [text, ...more] = printed;
	assert.deepEqual([more, written, text.endsWith('\n')], [[], {}, true]);
	const rows = text.trimEnd().split('\n');
	assert.equal(rows.length, 1 + Object.keys(MOVES).length + 2);
	assert.deepEqual(rows.slice(1), [...rows.slice(1)].sort());
	const moving = rows
		.filter((row) => !/\t=\t-$/.test(row))
		.map((row) => row.replaceAll(at(''), '~/'));
	assert.deepEqual(moving, [
		'old\tnew\tstep',
		'~/common/lua/mirror/x.lua\t~/common/mirror/x.lua\tS01',
		'~/common/lua/mirror/y.lua\t~/common/mirror/y.lua\tS01',
		'~/linux/a/b/c/d/f0.lua\t~/linux/a/d/f0.lua\tS03',
		'~/linux/a/b/c/d/f1.lua\t~/linux/a/d/f1.lua\tS03',
		'~/linux/a/b/c/f0.lua\t~/linux/a/f0.lua\tS03',
		'~/linux/a/b/c/f1.lua\t~/linux/a/f1.lua\tS03',
		'~/linux/kk/c.lua\t~/linux/menu/kk_c.lua\tS02',
		'~/linux/old/m.lua\t~/linux/menu/m.lua\tS02',
		'~/linux/oo/README.md\t(retired)\tS05',
		'~/linux/oo/a.lua\t~/linux/metrics/engine/a.lua\tS05',
		'~/linux/oo/b.lua\t~/linux/metrics/engine/fresh.lua\tS05',
		'~/linux/ss/a.lua\t~/linux/menu/ss_a.lua\tS02',
		'~/linux/ss/b.lua\t~/linux/metrics/ss_b.lua\tS05',
		'~/linux/zz/one/f0.lua\t~/linux/zz/one_f0.lua\tS06',
		'~/macos/keyboard/data/f0.lua\t~/macos/keyboard/f0.lua\tS04',
		'~/macos/keyboard/data/f1.lua\t~/macos/keyboard/f1.lua\tS04',
		'~/windows/keyboard/data/f0.ahk\t~/windows/keyboard/f0.ahk\tS04',
		'~/windows/keyboard/data/f1.ahk\t~/windows/keyboard/f1.ahk\tS04'
	]);
	assert.ok(rows.includes(`${at('linux/zz/f0.lua')}\t=\t-`));
});

/** The lines of one written page. */
const page = (name) => {
	const { written } = run(['--write']);
	return written[`${PAGES}/${name}`]
		.trimEnd()
		.replaceAll(at(''), '~/')
		.replaceAll(PAGES, '{pages}')
		.replaceAll(long('{tools}/'), '{tools}/')
		.replaceAll(long('{github.workflows}/'), '{github.workflows}/')
		.split('\n');
};

test('the pages are written, named on the terminal and formatted when they are Markdown', () => {
	const { printed, written, formatted } = run(['--write']);
	const names = [
		'current-trees.md',
		'target-tree.md',
		'move-map.tsv',
		'rewrites.tsv',
		'referencing-files.md',
		'steps.md'
	];
	assert.deepEqual(
		Object.keys(written),
		names.map((name) => `${PAGES}/${name}`)
	);
	assert.deepEqual(
		printed.slice(-names.length),
		names.map((name) => `wrote ${PAGES}/${name}`)
	);
	assert.deepEqual(
		formatted,
		names.filter((name) => name.endsWith('.md')).map((name) => `${PAGES}/${name}`)
	);
});

test('the first page describes the trees of today', () => {
	assert.deepEqual(page('current-trees.md'), [
		'<!-- {pages}/current-trees.md -->',
		'',
		'# Current driver trees (structure plan, appendix 1)',
		'',
		'GENERATED by `node {tools}/audit/structure/plan.cjs --write` from the Git index; do not edit.',
		'',
		'Bounds: 2 to 20 direct entries per folder. Bold counts are outside them; — means the folder does not exist on that driver. Architecture folders only (tests and exempt folders are listed below).',
		'',
		'| folder | windows | macos | linux |',
		'| --- | --: | --: | --: |',
		'| `a` | — | — | **1** |',
		'| `a/b` | — | — | **1** |',
		'| `a/b/c` | — | — | 3 |',
		'| `install` | — | — | 3 |',
		'| `install/deep` | — | — | 3 |',
		'| `install/deep/more` | — | — | 3 |',
		'| `installer` | — | — | 2 |',
		'| `keyboard` | **1** | **1** | — |',
		'| `keyboard/data` | 2 | 2 | — |',
		'| `kk` | — | — | 3 |',
		'| `menu` | — | — | 2 |',
		'| `metrics` | — | — | 2 |',
		'| `mirror` | — | — | 2 |',
		'| `old` | — | — | **1** |',
		'| `onboarding` | — | 3 | — |',
		'| `onboarding/ui` | — | 2 | — |',
		'| `oo` | — | — | 3 |',
		'| `pair` | — | 2 | 2 |',
		'| `ss` | — | — | 2 |',
		'| `zz` | **21** | 20 | 3 |',
		'| `zz/one` | — | — | **1** |',
		'',
		'## Folders outside the bounds (code)',
		'',
		'- singleton (1) `common/lua`',
		'- singleton (1) `linux/a`',
		'- singleton (1) `linux/a/b`',
		'- singleton (1) `linux/old`',
		'- singleton (1) `linux/zz/one`',
		'- singleton (1) `macos/keyboard`',
		'- singleton (1) `windows/keyboard`',
		'- oversized (21) `windows/zz`',
		'',
		'## Folders outside the bounds (tests)',
		'',
		'- singleton (1) `common/tests`',
		'- singleton (1) `linux/tests/meta`',
		'- singleton (1) `linux/tests/meta/lone`',
		'- oversized (41) `linux/tests/unit`',
		'',
		'## Architecture folders on one or two drivers only',
		'',
		'- `a` on linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `a/b` on linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `a/b/c` on linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `a/b/c/d` on linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `install` on linux — declared OS-specific',
		'- `install/deep` on linux — declared OS-specific',
		'- `install/deep/more` on linux — declared OS-specific',
		'- `install/deep/more/most` on linux — declared OS-specific',
		'- `installer` on linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `keyboard` on windows + macos — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `keyboard/data` on windows + macos — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `kk` on linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `menu` on linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `metrics` on linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `mirror` on linux — the Lua drivers share it from `common/lua/mirror/`',
		'- `old` on linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `onboarding` on macos — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `onboarding/ui` on macos — declared OS-specific',
		'- `oo` on linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `pair` on macos + linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `ss` on linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `zz/one` on linux — code exists on these drivers only; the counterpart gains the folder with its first file'
	]);
});

test('the second one the trees after the moves', () => {
	assert.deepEqual(page('target-tree.md'), [
		'<!-- {pages}/target-tree.md -->',
		'',
		'# Target driver trees (structure plan, appendix 2)',
		'',
		'GENERATED by `node {tools}/audit/structure/plan.cjs --write` from the Git index; do not edit.',
		'',
		'The same rules ({tools}/audit/structure/rules.cjs) applied to the three drivers. Bold counts are outside the bounds.',
		'',
		'| folder | windows | macos | linux |',
		'| --- | --: | --: | --: |',
		'| `a` | — | — | 3 |',
		'| `a/d` | — | — | 2 |',
		'| `install` | — | — | 3 |',
		'| `install/deep` | — | — | 3 |',
		'| `install/deep/more` | — | — | 3 |',
		'| `installer` | — | — | 2 |',
		'| `keyboard` | 2 | 2 | — |',
		'| `kk` | — | — | 2 |',
		'| `menu` | — | — | 5 |',
		'| `metrics` | — | — | 4 |',
		'| `metrics/engine` | — | — | 2 |',
		'| `mirror` | — | — | 2 |',
		'| `onboarding` | — | 3 | — |',
		'| `onboarding/ui` | — | 2 | — |',
		'| `pair` | — | 2 | 2 |',
		'| `zz` | **21** | 20 | 3 |',
		'',
		'## Residual folders outside the bounds (code)',
		'',
		'- oversized (21) `windows/zz`',
		'',
		'## Residual folders outside the bounds (tests)',
		'',
		'- singleton (1) `common/tests`',
		'- singleton (1) `linux/tests/meta`',
		'- singleton (1) `linux/tests/meta/lone`',
		'- oversized (41) `linux/tests/unit`',
		'',
		'## Architecture folders on one or two drivers only, after the moves',
		'',
		'- `a` on linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `a/d` on linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `install` on linux — declared OS-specific',
		'- `install/deep` on linux — declared OS-specific',
		'- `install/deep/more` on linux — declared OS-specific',
		'- `install/deep/more/most` on linux — declared OS-specific',
		'- `installer` on linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `keyboard` on windows + macos — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `kk` on linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `menu` on linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `metrics` on linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `metrics/engine` on linux — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `mirror` on linux — the Lua drivers share it from `common/lua/mirror/`',
		'- `onboarding` on macos — code exists on these drivers only; the counterpart gains the folder with its first file',
		'- `onboarding/ui` on macos — declared OS-specific',
		'- `pair` on macos + linux — code exists on these drivers only; the counterpart gains the folder with its first file'
	]);
});

test('the map of the moves leaves out what stays', () => {
	assert.deepEqual(page('move-map.tsv'), [
		'old\tnew\tstep',
		'~/common/lua/mirror/x.lua\t~/common/mirror/x.lua\tS01',
		'~/common/lua/mirror/y.lua\t~/common/mirror/y.lua\tS01',
		'~/linux/a/b/c/d/f0.lua\t~/linux/a/d/f0.lua\tS03',
		'~/linux/a/b/c/d/f1.lua\t~/linux/a/d/f1.lua\tS03',
		'~/linux/a/b/c/f0.lua\t~/linux/a/f0.lua\tS03',
		'~/linux/a/b/c/f1.lua\t~/linux/a/f1.lua\tS03',
		'~/linux/kk/c.lua\t~/linux/menu/kk_c.lua\tS02',
		'~/linux/old/m.lua\t~/linux/menu/m.lua\tS02',
		'~/linux/oo/README.md\t(retired)\tS05',
		'~/linux/oo/a.lua\t~/linux/metrics/engine/a.lua\tS05',
		'~/linux/oo/b.lua\t~/linux/metrics/engine/fresh.lua\tS05',
		'~/linux/ss/a.lua\t~/linux/menu/ss_a.lua\tS02',
		'~/linux/ss/b.lua\t~/linux/metrics/ss_b.lua\tS05',
		'~/linux/zz/one/f0.lua\t~/linux/zz/one_f0.lua\tS06',
		'~/macos/keyboard/data/f0.lua\t~/macos/keyboard/f0.lua\tS04',
		'~/macos/keyboard/data/f1.lua\t~/macos/keyboard/f1.lua\tS04',
		'~/windows/keyboard/data/f0.ahk\t~/windows/keyboard/f0.ahk\tS04',
		'~/windows/keyboard/data/f1.ahk\t~/windows/keyboard/f1.ahk\tS04'
	]);
});

test('each rewrite is counted by the kind of file that holds it', () => {
	assert.deepEqual(page('rewrites.tsv'), [
		'step\tkind\told\tnew\tfiles\tby_category',
		'S01\tlua-module\tmirror.x\tmirror.x\t1\tlua-require:1',
		'S02\tdir-kept\tlinux/kk\tlinux/kk\t1\ttooling:1',
		'S02\tlua-module\told.m\tmenu.m\t1\tlua-require:1',
		'S02\tpath\t~/linux/old/m.lua\t~/linux/menu/m.lua\t1\tahk-include:1',
		'S02\tpath\tlinux/old/m.lua\t~/linux/menu/m.lua\t3\ttooling:2,ci-workflow:1',
		'S05\tdir\tlinux/oo\t~/linux/metrics/engine\t1\tdocs:1',
		'S05\tdir-split\tlinux/ss\t(split)\t1\ttooling:1',
		'S05\tlua-module\too.a\tmetrics.engine.a\t2\tlua-require:2',
		'S05\tpath\t~/linux/oo/README.md\t(retired)\t1\tdocs:1',
		'S05\tpath\t~/linux/oo/a.lua\t~/linux/metrics/engine/a.lua\t1\tdocs:1',
		'S05\tpath\t~/linux/oo/b.lua\t~/linux/metrics/engine/fresh.lua\t1\tdriver-test:1',
		'S05\tpath\tlinux/oo/a.lua\t~/linux/metrics/engine/a.lua\t5\tpackaging-manifest:1,repo-test:1,other:1,tooling:1,build:1',
		'S05\tpath\tlinux/oo/b.lua\t~/linux/metrics/engine/fresh.lua\t1\ttooling:1'
	]);
});

test('the files a move would break in silence are listed by kind', () => {
	assert.deepEqual(page('referencing-files.md'), [
		'<!-- {pages}/referencing-files.md -->',
		'',
		'# Files outside the drivers that name moved paths (structure plan, appendix 4)',
		'',
		'GENERATED by `node {tools}/audit/structure/plan.cjs --write` from the Git index; do not edit.',
		'',
		'Workflows, packaging manifests, build scripts, tools and repository tests that spell a path the plan moves. A move that misses one of these fails at packaging or CI time, not at load time.',
		'',
		'',
		'## ci-workflow (1 file)',
		'',
		'- `{github.workflows}/ci.yml` — S02',
		'',
		'## packaging-manifest (1 file)',
		'',
		'- `x/manifest.json` — S05',
		'',
		'## build (1 file)',
		'',
		'- `{tools}/build/x.cjs` — S05',
		'',
		'## tooling (3 files)',
		'',
		'- `{tools}/dev/x.cjs` — S02, S05',
		'- `{tools}/dev/y.cjs` — S02',
		'- `{tools}/dev/z.cjs` — S02, S05',
		'',
		'## repo-test (1 file)',
		'',
		'- `{tools}/lint/x.cjs` — S05',
		'',
		'## other (1 file)',
		'',
		'- `x/any.toml` — S05'
	]);
});

test('the steps come with their counts and their gates', () => {
	assert.deepEqual(page('steps.md'), [
		'<!-- {pages}/steps.md -->',
		'',
		'# Ordered steps (structure plan, appendix 3)',
		'',
		'GENERATED by `node {tools}/audit/structure/plan.cjs --write` from the Git index; do not edit.',
		'',
		'6 steps, 18 moved files (5 of them renamed), 1 retired files, 20 reference rewrites (1 to read in review, 1 refused). Each step moves one feature on every tree at once and is applied by `node {tools}/audit/structure/apply-step.cjs <feature>`.',
		'',
		'| step | feature | moves | renames | rewrites | review | rewrite categories | gates beyond the base set |',
		'| --- | --- | --: | --: | --: | --: | --- | --- |',
		'| S01 | `common` | 2 | 0 | 1 | 0 | lua-require 1 | G-linux, G-macos |',
		'| S02 | `menu` | 3 | 2 | 6 | 1 | tooling 3, lua-require 1, ahk-include 1, ci-workflow 1 | G-ahk-encoding, G-ci, G-js, G-linux, G-macos, G-windows |',
		'| S03 | `a` | 4 | 0 | 0 | 0 | — | — |',
		'| S04 | `keyboard` | 4 | 0 | 0 | 0 | — | — |',
		'| S05 | `metrics` | 4 | 2 | 13 | 1 | docs 3, tooling 3, lua-require 2, driver-test 1, packaging-manifest 1, repo-test 1, other 1, build 1 | G-docs, G-js, G-linux, G-macos, G-packaging, G-review, G-windows |',
		'| S06 | `zz` | 1 | 1 | 0 | 0 | — | — |',
		'',
		'Base gates of every step: G-lint, G-tree, G-bounds, G-js (defined in {pages}.md).',
		'',
		'## Retired files',
		'',
		'- `~/linux/oo/README.md`'
	]);
});

test('a plan that moves nothing says so', () => {
	const files = {
		[at('linux/a/x.lua')]: '',
		[at('common/i18n/locales/fr.json')]: '',
		[at('common/i18n/x.json')]: '',
		[at('linux/a/y.lua')]: '',
		[long('{docs}/design/structure-plan/move-map.tsv')]: ''
	};
	const { printed, written } = runPlan(files, ['--write'], { mapPath: (file) => file });
	assert.equal(printed[0], 'files: 6; moved: 0; retired: 0; steps: 0');
	const [current, , moves, rewrites, referencing] = Object.values(written);
	assert.equal(moves, 'old\tnew\tstep\n');
	assert.equal(rewrites, 'step\tkind\told\tnew\tfiles\tby_category\n');
	assert.ok(current.includes('\n## Folders outside the bounds (tests)\n\n- none\n'));
	assert.ok(!referencing.includes('##'));
	assert.ok(/not at load time\.\n$/.test(referencing), 'one last line break');
});

test('a driver folder whose name ends like the shared one shares nothing', () => {
	const files = [...Object.keys(numbered('macos/pair', 2)), 'linux/alua/pair/a.lua'];
	const { written } = runPlan(
		Object.fromEntries(files.map((file) => [at(file), ''])),
		['--write'],
		{
			mapPath: (file) => file
		}
	);
	const line = '- `pair` on macos — code exists on these drivers only; the counterpart gains';
	assert.ok(Object.values(written)[0].includes(line), Object.values(written)[0]);
});

test('each kind of file a step rewrites has its gates', () => {
	const { BASE_GATES, CATEGORY_GATES } = openPlan({});
	assert.deepEqual(
		[BASE_GATES, CATEGORY_GATES],
		[
			['G-lint', 'G-tree', 'G-bounds', 'G-js'],
			{
				'lua-require': ['G-macos', 'G-linux'],
				'driver-test': ['G-macos', 'G-linux', 'G-windows'],
				'ahk-include': ['G-windows', 'G-ahk-encoding'],
				'packaging-manifest': ['G-packaging'],
				build: ['G-packaging'],
				'ci-workflow': ['G-ci'],
				'repo-test': ['G-js'],
				tooling: ['G-js'],
				docs: ['G-docs'],
				other: ['G-review']
			}
		]
	);
});
