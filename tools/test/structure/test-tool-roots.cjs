// tools/test/structure/test-tool-roots.cjs

/**
 * ==============================================================================
 * MODULE: Sorted Tool Folders Gate
 * DESCRIPTION:
 * Refuses a new file at the root of the build, diagnostics or test tools,
 * a kept file that is gone, a folder their README does not describe, and a file at
 * any place a landed group of the move lists left.
 *
 * ROOT CAUSE:
 * The three folders were sorted once by hand while branches kept adding files at
 * the old places, and nothing said so: 126 files had come back to the build tools and
 * 108 to the diagnostics when the move was replayed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { gitPaths } = require('../../lib/host/git-paths.cjs');
const { parseMap, planSplit } = require('../../lib/modules/path-moves.cjs');
const {
	KEPT,
	PAGE,
	ROOTS,
	homelessFiles,
	pageFaults,
	staleKept
} = require('../../lib/modules/tool-roots.cjs');

// Each rule, on an invented tree.
const [root] = ROOTS;
const [kept] = Object.keys(KEPT);
const row = (from, to) => ({ from: `${root}/${from}`, to: `${root}/${to}` });
assert.deepEqual(homelessFiles([`${root}/new.cjs`], []), [`${root}/new.cjs`]);
assert.deepEqual(homelessFiles([`${root}/new.cjs`], [row('new.cjs', 'site/new.cjs')]), []);
assert.deepEqual(homelessFiles([`${root}/new_a.py`], [row('new_*.py', 'site/')]), []);
assert.deepEqual(
	homelessFiles([`${root}/new.cjs`], [row('old.cjs', 'site/old.cjs')]),
	[`${root}/new.cjs`],
	'a row for another file places nothing'
);
assert.deepEqual(homelessFiles([`${root}/site/a.cjs`, `${root}/${PAGE}`, kept, 'a.cjs'], []), []);
assert.deepEqual(staleKept(Object.keys(KEPT).slice(1)), [kept]);
assert.deepEqual(staleKept(Object.keys(KEPT)), []);

const page = (...lines) => ({
	root,
	page: lines.join('\n'),
	tracked: [`${root}/site/a.cjs`, `${root}/late.cjs`],
	rows: [row('late.cjs', 'late/late.cjs')]
});
const site = '- `site/`: what the site serves.';
assert.deepEqual(pageFaults(page(site)), []);
assert.deepEqual(pageFaults(page(site, '- `late/`: a folder a list fills.')), []);
assert.match(pageFaults(page('- `site/`:'))[0], /say in one line what site\/ holds/);
assert.match(pageFaults(page(site, '- `gone/`: nothing.'))[0], /gone\/ does not exist/);
assert.match(pageFaults(page(site, site))[0], /site\/ is described twice/);

// The live tree, with what the move lists still have to place.
const MOVES = repoPaths.abs('tools', 'maintainer/moves');
const { groups } = JSON.parse(fs.readFileSync(path.join(MOVES, 'groups.json'), 'utf8'));
const rowsOf = ({ map }) => parseMap(fs.readFileSync(path.join(MOVES, map), 'utf8'));
const splits = groups.filter(({ kind }) => kind === 'split');
const rows = splits.flatMap(rowsOf);
const tracked = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z']);
const problems = [
	...homelessFiles(tracked, rows).map(
		(file) =>
			`${file}: put it in the folder of its subject; ${path.dirname(file)}/${PAGE} lists them`
	),
	...splits
		.filter(({ landed }) => landed)
		.flatMap((group) => planSplit(rowsOf(group), tracked).moves)
		.map(
			({ from, to }) =>
				`${from}: goes to ${to}; npm run replay:moves -- --late <commit before the merge> --apply`
		),
	...staleKept(tracked).map((file) => `${file}: gone, so remove it from KEPT in tool-roots.cjs`),
	...ROOTS.flatMap((folder) => {
		const text = fs.readFileSync(path.join(repoPaths.REPO_ROOT, folder, PAGE), 'utf8');
		return pageFaults({ root: folder, page: text, tracked, rows });
	})
];
assert.deepEqual(problems, [], `sorted tool folders:\n  ${problems.join('\n  ')}`);

console.log(`tool roots: ${ROOTS.join(', ')} hold folders, ${Object.keys(KEPT).length} kept files`);
