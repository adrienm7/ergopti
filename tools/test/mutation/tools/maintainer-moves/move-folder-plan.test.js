// tools/test/mutation/tools/maintainer-moves/move-folder-plan.test.js

/**
 * ==============================================================================
 * MODULE: Folder Move Plan Mutation Suite
 * DESCRIPTION:
 * What move-folder.cjs answers for a command line and a plan: the options read,
 * the plans refused with their reason, the former path recorded, and the moves
 * the disk must make.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import mover from '../../../../maintainer/move-folder.cjs';

const { parseArgs, planMoves, folderRenames, physicalRenames, mapPath } = mover;

const DEFAULTS = { apply: false, rewriteLiterals: false, allowRemoteBreak: false, gen: true };
const ONE = ['--id', 'a', '--to', 'b'];

test('each option changes its own setting and nothing else', () => {
	const moves = [{ id: 'a', to: 'b' }];
	assert.deepEqual(parseArgs(ONE), { moves, ...DEFAULTS });
	for (const [flag, changed] of [
		['--apply', { apply: true }],
		['--rewrite-literals', { rewriteLiterals: true }],
		['--allow-remote-break', { allowRemoteBreak: true }],
		['--no-gen', { gen: false }]
	])
		assert.deepEqual(parseArgs([...ONE, flag]), { moves, ...DEFAULTS, ...changed }, flag);
	assert.equal(parseArgs([...ONE, '--apply', '--dry-run']).apply, false);
	assert.deepEqual(parseArgs([...ONE, '--contents']).moves, [{ id: 'a', to: 'b', contents: true }]);
});

test('a plan file adds its moves to the one of the command line', (t) => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'plan-'));
	t.after(() => fs.rmSync(folder, { recursive: true }));
	const file = path.join(folder, 'moves.json');
	fs.writeFileSync(file, '[{ "id": "é", "to": "ü", "contents": true }]');
	const planned = { id: 'é', to: 'ü', contents: true };
	assert.deepEqual(parseArgs(['--plan', file]).moves, [planned]);
	assert.deepEqual(parseArgs([...ONE, '--plan', file]).moves, [planned, { id: 'a', to: 'b' }]);
});

test('a command line that says too little or too much is refused', () => {
	for (const [argv, message] of [
		[[], 'Nothing to move: give --id and --to, or --plan.'],
		[['--apply'], 'Nothing to move: give --id and --to, or --plan.'],
		[['--id'], '--id needs a value.'],
		[['--id', 'a', '--to'], '--to needs a value.'],
		[['--plan'], '--plan needs a value.'],
		[['--id', 'a'], '--id and --to go together.'],
		[['--to', 'b'], '--id and --to go together.'],
		[['--to', 'b', 'x'], 'Unknown argument x.'],
		[[...ONE, '--applied'], 'Unknown argument --applied.']
	])
		assert.throws(() => parseArgs(argv), { message }, argv.join(' '));
});

const MANIFEST = {
	schema: 1,
	roots: { app: 'old/app', site: 'web', tools: 'tools' },
	anchors: { 'app.ui': '{app}/ui', 'app.kit': '{app.ui}/kit' },
	former: { site: ['docs'] }
};
const plan = (...moves) => planMoves(structuredClone(MANIFEST), moves);

test('a plan moves roots and anchors and records every former path once', () => {
	const before = structuredClone(MANIFEST);
	const { next, renames } = planMoves(MANIFEST, [
		{ id: 'site', to: 'docs' },
		{ id: 'app.ui', to: '{app}/panels' }
	]);
	assert.deepEqual(MANIFEST, before, 'the manifest given is left as it was');
	assert.equal(next.roots.site, 'docs');
	assert.equal(next.anchors['app.ui'], '{app}/panels');
	assert.deepEqual(next.former, { site: ['docs', 'web'], 'app.ui': ['old/app/ui'] });
	assert.deepEqual(renames, [
		{ id: 'site', from: 'web', to: 'docs' },
		{ id: 'app.ui', from: 'old/app/ui', to: 'old/app/panels' }
	]);
	const again = planMoves({ ...MANIFEST, former: { site: ['web'] } }, [{ id: 'site', to: 'x' }]);
	assert.deepEqual(again.next.former.site, ['web']);
	const first = planMoves({ ...MANIFEST, former: undefined }, [{ id: 'site', to: 'x' }]);
	assert.deepEqual(first.next.former, { site: ['web'] });
});

test('a contents move keeps its mark, and only it may go inside itself', () => {
	assert.deepEqual(plan({ id: 'site', to: 'web/inner', contents: true }).renames, [
		{ id: 'site', from: 'web', to: 'web/inner', contents: true }
	]);
	assert.throws(() => plan({ id: 'site', to: 'web/inner' }), {
		message: '"site" cannot move inside itself; use a contents move.'
	});
	// A sibling whose name starts alike is not inside.
	assert.equal(plan({ id: 'site', to: 'web2' }).renames[0].to, 'web2');
});

test('a plan that cannot be followed is refused with its reason', () => {
	for (const [moves, message] of [
		[[{ id: 'nope', to: 'x' }], 'Unknown path id "nope".'],
		[
			[
				{ id: 'site', to: 'a' },
				{ id: 'site', to: 'b' }
			],
			'"site" is moved twice.'
		],
		[[{ id: 'site', to: 'web' }], '"site" already is web.']
	])
		assert.throws(() => planMoves(MANIFEST, moves), { message });
	for (const to of [undefined, 7, '', 'a\\b', 'a/', '/a'])
		assert.throws(
			() => plan({ id: 'site', to }),
			{ message: '"site": the target must be a repository-relative POSIX path.' },
			String(to)
		);
});

test('a folder spelled literally inside a moved one is refused unless it moves too', () => {
	const literal = {
		...MANIFEST,
		anchors: { 'app.ui': 'old/app/ui', 'app.peer': 'old/application' }
	};
	assert.throws(
		() => planMoves(literal, [{ id: 'app', to: 'new' }]),
		/^Error: "app\.ui" \(old\/app\/ui\) sits inside "app" but is \w+ literally; template it on \{app\} first\.$/
	);
	const both = [
		{ id: 'app', to: 'new' },
		{ id: 'app.ui', to: 'new/ui' }
	];
	assert.equal(planMoves(literal, both).renames.length, 2);
});

test('a move carried by another is made once, the shallowest folder first', () => {
	const deep = { from: 'a/b/c', to: 'x/y/c' };
	const outer = { from: 'd', to: 'e' };
	const inside = { from: 'd/f', to: 'e/f' };
	const lifted = { from: 'd/g', to: 'z/g' };
	const dropped = { from: 'h/i', to: 'e/i' };
	assert.deepEqual(folderRenames([deep, lifted, inside, outer, dropped]), [
		outer,
		lifted,
		dropped,
		deep
	]);
});

test('a contents move becomes one move for each tracked child but the target', () => {
	const tracked = ['web/b.js', 'web/a/x.js', 'web/a/y.js', 'web/in/z.js', 'webx/n.js', 'top.js'];
	assert.deepEqual(physicalRenames([{ from: 'web', to: 'web/in', contents: true }], tracked), [
		{ from: 'web/a', to: 'web/in/a' },
		{ from: 'web/b.js', to: 'web/in/b.js' }
	]);
	assert.deepEqual(physicalRenames([{ from: 'web', to: 'site' }], tracked), [
		{ from: 'web', to: 'site' }
	]);
});

test('a path follows the move that holds it, and no other', () => {
	const moves = [{ from: 'a/b', to: 'c' }];
	for (const [file, expected] of [
		['a/b', 'c'],
		['a/b/d.js', 'c/d.js'],
		['a/bc/d.js', 'a/bc/d.js'],
		['x/a/b', 'x/a/b']
	])
		assert.equal(mapPath(file, moves), expected);
});
