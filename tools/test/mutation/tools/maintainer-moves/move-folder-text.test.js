// tools/test/mutation/tools/maintainer-moves/move-folder-text.test.js

/**
 * ==============================================================================
 * MODULE: Folder Move Text Mutation Suite
 * DESCRIPTION:
 * What move-folder.cjs writes in a file: every spelling of a moved path and no
 * look-alike, the relative chains that must change, the history lines that must
 * not, and the files a later merge left under a former path.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import movedText from '../../../../lib/modules/moved-text.cjs';
import mover from '../../../../maintainer/move-folder.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { rewritePaths, fixRelative, strayUnderFormer } = mover;
const { rewriteJoined, outsideHistory } = movedText;

const MOVES = [
	{ from: 'old/app', to: 'dest/app' },
	{ from: 'old/app/ui', to: 'pkg/ui' },
	{ from: 'a.b', to: 'c' },
	{ from: 'web', to: 'site/web' }
];
const rewrite = (text) => rewritePaths(text, MOVES);

test('a moved path is rewritten wherever it stands as a whole path', () => {
	for (const end of ['', '/x', "'", '"', '`', ' ', '\t', ',', ';', ':', ')', ']', '#', '*', '\nz'])
		assert.equal(rewrite(`old/app${end}`), `dest/app${end}`, JSON.stringify(end));
	for (const start of ['', ' ', "'", '(', '=', './', '"./', '\n'])
		assert.equal(rewrite(`${start}old/app/x`), `${start}dest/app/x`, JSON.stringify(start));
	assert.equal(rewrite('old/app/ui/p.js old/app/p.js'), 'pkg/ui/p.js dest/app/p.js');
	assert.equal(rewrite('web web/a.b'), 'site/web site/web/a.b');
	assert.equal(rewrite('a.b/x'), 'c/x');
});

test('every piecewise spelling is rewritten, and a new name is not moved again', () => {
	assert.equal(rewrite("a('old', 'app') b('old', 'app')"), "a('dest', 'app') b('dest', 'app')");
	const passed = [
		{ from: 'web', to: 'n' },
		{ from: 'lib', to: 'web' }
	];
	assert.equal(rewritePaths("x('lib')", passed), "x('web')");
});

test('a look-alike is left as written', () => {
	for (const same of [
		'old/apps',
		'old/app.js',
		'old/app-x',
		'gold/app',
		'@old/app',
		'$old/app',
		'.old/app',
		'-old/app',
		'/old/app',
		'x/old/app',
		'../old/app',
		'x./old/app',
		'aXb/x'
	])
		assert.equal(rewrite(same), same);
	assert.equal(rewritePaths(' old/app\n', []), ' old/app\n');
});

test('a path joined to the root a source found follows, whatever the join', () => {
	const moves = [
		{ from: 'old/app/kept', to: 'old/app/kept' },
		{ from: 'old/app', to: 'new/x/app' },
		{ from: 'docs', to: 'texts' }
	];
	for (const [before, after] of [
		['root .. "/old/app/a"', 'root .. "/new/x/app/a"'],
		["root + '/old/app'", "root + '/new/x/app'"],
		['$ROOT/old/app/a', '$ROOT/new/x/app/a'],
		['${root}/old/app/a', '${root}/new/x/app/a'],
		['"^(.*)/old/app/"', '"^(.*)/new/x/app/"'],
		['a\n/old/app/b', 'a\n/new/x/app/b'],
		['$root\\old\\app\\a', '$root\\new\\x\\app\\a'],
		['"old\\\\app\\\\a"', '"new\\\\x\\\\app\\\\a"'],
		['"/old/app/kept/a"', '"/old/app/kept/a"']
	])
		assert.equal(rewriteJoined(before, moves), after);
	for (const same of [
		'x/old/app',
		'https://a.b/old/app',
		'"/old/apps"',
		'"/docs/a"',
		'gold\\app',
		'old\\apps',
		'old\\\\app-x'
	])
		assert.equal(rewriteJoined(same, moves), same);
	assert.equal(rewriteJoined('"/docs"', [{ from: 'docs', to: 'texts' }]), '"/docs"');
});

test('a path spelled segment by segment follows, with its quotes', () => {
	assert.equal(rewrite("join(r, 'old', 'app', 'x')"), "join(r, 'dest', 'app', 'x')");
	assert.equal(rewrite('join(r, "old","app")'), 'join(r, "dest", "app")');
	assert.equal(rewrite("['old' ,\n\t'app']"), "['dest', 'app']");
	assert.equal(rewrite("'old', 'app', 'ui'"), "'pkg', 'ui'");
	for (const same of ['\'old\', "app"', "'old' + 'app'", "'a', 'old'"])
		assert.equal(rewrite(same), same);
});

const TOOLS = repoPaths.rel('tools');
const TOOL = `${TOOLS}/t.js`;
const TREE = new Set([
	'old',
	'old/app',
	'old/app/a.js',
	'old/app/d',
	TOOLS,
	TOOL,
	'web',
	'web/r',
	'web/r/p.js',
	'top.js'
]);
const exists = (p) => TREE.has(p);
const moves = [{ from: 'old/app', to: 'dest/deep/app' }];
const fromTool = (text) => fixRelative(text, TOOL, TOOL, moves, exists);
const UP = '..';

test('a chain to a moved file names its new place', () => {
	assert.equal(fromTool(`'${UP}/old/app/a.js'`), `'${UP}/dest/deep/app/a.js'`);
	assert.equal(fromTool(`'${UP}/old/app'`), `'${UP}/dest/deep/app'`);
	assert.equal(fromTool(`'${UP}\\old\\app\\a.js'`), `'${UP}\\dest\\deep\\app\\a.js'`);
	// The part that does not exist yet is carried over.
	assert.equal(fromTool(`'${UP}/old/app/out/new.txt'`), `'${UP}/dest/deep/app/out/new.txt'`);
	const fromRoot = (text) => fixRelative(text, 'x.js', 'x.js', moves, exists);
	assert.equal(fromRoot(`'${UP}/old/app'`), `'${UP}/old/app'`, 'above the repository');
});

test('a chain of a moved file is counted from its new place', () => {
	const fix = (text, from = 'old/app/d/f.js', to = 'dest/deep/app/d/f.js') =>
		fixRelative(text, from, to, moves, exists);
	assert.equal(fix(`'${UP}/${UP}/${UP}/${TOOLS}/t.js'`), `'${UP}/${UP}/${UP}/${UP}/${TOOLS}/t.js'`);
	// Moving with its target, the chain still says the right thing.
	assert.equal(fix(`'${UP}/a.js'`), `'${UP}/a.js'`);
	// Nothing exists there and the folder is unknown: left alone.
	assert.equal(fix(`'${UP}/${UP}/none'`), `'${UP}/${UP}/none'`);
	assert.equal(fix(`'x${UP}/${UP}/top.js'`), `'x${UP}/${UP}/top.js'`);
});

test('a chain naming the repository root follows the depth of its file', () => {
	const fix = (text) => fixRelative(text, 'old/app/d/f.js', 'dest/deep/app/d/f.js', moves, exists);
	assert.equal(fix(`'${UP}/${UP}/${UP}'`), `'${UP}/${UP}/${UP}/${UP}'`);
	assert.equal(fix(`'${UP}\\${UP}\\${UP}'`), `'${UP}\\${UP}\\${UP}\\${UP}'`);
	// A bare chain is as often a token the code compares with: it stays.
	assert.equal(fix(`'${UP}/${UP}/${UP}/'`), `'${UP}/${UP}/${UP}/'`);
	// A file that lands at the root spells it as its own folder.
	const lifted = [{ from: 'old/app/d/f.js', to: 'f.js' }];
	const up = fixRelative(`'${UP}/${UP}/${UP}'`, 'old/app/d/f.js', 'f.js', lifted, exists);
	assert.equal(up, `'.'`);
	const longWay = `'${UP}/${UP}/${UP}/web/${UP}'`;
	assert.equal(fixRelative(longWay, 'old/app/d/f.js', 'f.js', lifted, exists), `'.'`);
});

test('a chain to the folder its file lands in is that folder', () => {
	const landed = [{ from: 'old/app/f.js', to: 'web/f.js' }];
	const fix = (text) => fixRelative(text, 'old/app/f.js', 'web/f.js', landed, exists);
	assert.equal(fix(`'${UP}/${UP}/web'`), `'.'`);
	assert.equal(fix(`'${UP}/${UP}/web/new.js'`), `'./new.js'`);
});

test('a chain the moves do not concern stays as written', () => {
	const any = () => true;
	assert.equal(fixRelative(`'${UP}/x'`, 'a.js', 'd/a.js', [], any), `'${UP}/x'`);
	// Its existing part stays put and its file too, whatever the rest would become.
	const later = [{ from: 't/x', to: 'u' }];
	const kept = fixRelative(`'${UP}/t/x/y'`, 't/f.js', 't/f.js', later, (p) => p === 't');
	assert.equal(kept, `'${UP}/t/x/y'`);
});

test('a chain that lands beside its new file starts with a dot', () => {
	const near = [{ from: 'web/r', to: `${TOOLS}/r` }];
	const fixed = fixRelative(`'${UP}/web/r/p.js'`, TOOL, TOOL, near, exists);
	assert.equal(fixed, `'./r/p.js'`);
});

test('a bare chain follows a folder the caller knows, slash kept', () => {
	const known = () => true;
	const fixed = fixRelative(`'${UP}/'`, 'old/app/d/f.js', 'dest/deep/app/d/f.js', moves, known);
	assert.equal(fixed, `'${UP}/'`);
	const lifted = fixRelative(`'${UP}/${UP}/'`, 'old/app/d/f.js', 'dest/deep/app/d/f.js', [], known);
	assert.equal(lifted, `'${UP}/${UP}/${UP}/${UP}/old/'`);
});

test('a chain that lands on the folder of its file is one dot', () => {
	const near = [{ from: 'web/r', to: TOOLS }];
	const fixed = fixRelative(`'${UP}/web/r'`, TOOL, TOOL, near, exists);
	assert.equal(fixed, `'.'`);
});

test('the lines marked as history keep their words', () => {
	const run = (text) => outsideHistory(text, (part) => part.toUpperCase(), 'f.js');
	assert.equal(run('a\nb'), 'A\nB');
	for (const mark of ['# ', '// ', '-- ', '; ', '//', '#\t'])
		assert.equal(run(`a\nk ${mark}move-folder: history\nb`), `A\nk ${mark}move-folder: history\nB`);
	const block = '# move-folder: history-begin\nk\n\nl\n# move-folder: history-end';
	assert.equal(run(`a\n${block}\nb`), `A\n${block}\nB`);
	assert.equal(run(`a // move-folder: history  \nb`), `a // move-folder: history  \nB`);
	assert.equal(run('a move-folder: history'), 'A MOVE-FOLDER: HISTORY');
	assert.equal(run('# move-folder: history x'), '# MOVE-FOLDER: HISTORY X');
	// The text between marked lines is rewritten in one piece, never an empty one.
	const seen = [];
	outsideHistory(
		'# move-folder: history\nq\nr\n# move-folder: history\n# move-folder: history\ns',
		(part) => (seen.push(part), part),
		'f.js'
	);
	assert.deepEqual(seen, ['q\nr', 's']);
});

test('a block that does not pair is refused with its line', () => {
	const begin = '# move-folder: history-begin';
	const end = '# move-folder: history-end';
	const run = (text) => () => outsideHistory(text, (part) => part, 'f.js');
	assert.throws(run(`a\n${begin}\nb`), { message: 'f.js:2: a history block is never closed.' });
	assert.throws(run(`a\n${end}`), {
		message: 'f.js:2: a history block closes without opening.'
	});
	assert.throws(run(`${begin}\n${begin}\n${end}`), {
		message: 'f.js:2: a history block opens inside another.'
	});
	assert.equal(outsideHistory(`${begin}\n${end}\n${begin}\n${end}`, String, 'f').length, 111);
});

test('a file left under a former path is named with its id', () => {
	const manifest = {
		schema: 1,
		roots: { app: 'new/app', kept: 'gone/kept', exact: 'held' },
		anchors: {},
		former: { app: 'old/app', kept: ['gone'], exact: ['held', 'left'] },
		remote_contracts: { app: { frozen: ['left/frozen'] } }
	};
	const files = [
		'old/app/a',
		'old/apps/b',
		'old/app',
		'gone/c',
		'held/d',
		'left/e',
		'left/frozen/f',
		'left/frozenx'
	];
	assert.deepEqual(strayUnderFormer(files, manifest), [
		{ file: 'old/app/a', id: 'app', former: 'old/app' },
		{ file: 'left/e', id: 'exact', former: 'left' },
		{ file: 'left/frozenx', id: 'exact', former: 'left' }
	]);
	assert.deepEqual(strayUnderFormer(['a/b'], { schema: 1, roots: {}, anchors: {} }), []);
});
