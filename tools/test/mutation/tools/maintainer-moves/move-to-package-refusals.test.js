// tools/test/mutation/tools/maintainer-moves/move-to-package-refusals.test.js

/**
 * ==============================================================================
 * MODULE: Package Move Refusal Mutation Suite
 * DESCRIPTION:
 * move-to-package.cjs refusing: each prepared move the tree cannot take is
 * named with its reason before anything is written. A move into an existing
 * package and one without npm on the PATH are applied.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';

import { assertRefused, json } from './lib/repo.js';
import repoPaths from '../../../../lib/repo-paths.cjs';
import {
	COMPETITORS,
	ENGINE,
	FORM,
	GUIDE,
	PKG,
	PREPARED,
	READER,
	SHARED,
	move,
	world
} from './lib/package-world.js';

const SCRIPT = 'move-to-package.cjs';

/** Refuses a move of one test's repository. */
function refused(t, message, { args = [PREPARED, '--apply'], prepare, ...options } = {}) {
	const repo = world(t, options);
	prepare?.(repo);
	assertRefused(repo, SCRIPT, args, message);
}

const exactly = (text) =>
	new RegExp(`^move-to-package: ${text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\n$`);

test('a command line that does not name one prepared folder is refused', (t) => {
	const usage = exactly('usage: move-to-package.cjs <prepared folder> [--apply [--moves=<file>]]');
	const wrong = [
		[],
		['--apply'],
		[PREPARED, PREPARED],
		[PREPARED, '--aply'],
		[PREPARED, '--moves=']
	];
	for (const args of wrong) refused(t, usage, { args });
});

test('a move.json that says too little or too much is refused', (t) => {
	for (const [fields, message] of [
		[{ id: undefined }, 'move.json: missing "id".'],
		[{ moves: undefined }, 'move.json: missing "moves".'],
		[{ dir: undefined }, 'move.json: a new module needs its "dir".'],
		[{ id: 'updater' }, '"updater" is a path id already.'],
		[{ dir: undefined, module: undefined }, '"feature" is no path id: give its "dir".'],
		[{ module: undefined }, `${PKG} does not exist: describe its "module".`]
	])
		refused(t, exactly(message), { moved: move(fields) });
});

test('a move waiting for a package of another branch is refused', (t) => {
	const moved = move({ needs: 'other' });
	const message = exactly('apply it once the tree holds the package "other".');
	// Its rules may name files the other branch brings, so they are not planned.
	moved.moves.push({ from: 'apps/not/there', to: 'code' });
	refused(t, message, { moved });
});

test('a move the tree is not ready for is refused', (t) => {
	refused(t, exactly(`${PKG} is a module already.`), {
		more: { [`${PKG}/module.json`]: '{}\n' }
	});
	refused(t, exactly(`${PKG}/catalog/common/a.json already exists.`), {
		more: { [`${PKG}/catalog/common/a.json`]: '{}\n' }
	});
	refused(t, /^move-to-package: commit or discard these changes first:\n M .*x\.ahk\n/, {
		prepare: (repo) => repo.put({ [`${ENGINE}/x.ahk`]: 'edited\n' })
	});
	// Every changed file is listed, and a plan that cannot hold is named first.
	const prepare = (repo) =>
		repo.put({ [`${ENGINE}/x.ahk`]: 'edited\n', [`${SHARED}/feature/data/a.json`]: '{}\n' });
	refused(t, /x\.ahk\n|a\.json\n M .*x\.ahk\n/, { prepare });
	const moved = move();
	moved.moves.push({ from: 'apps/not/there', to: 'code' });
	refused(t, exactly('the move of apps/not/there takes no tracked file.'), { moved, prepare });
});

test('a command that fails stops the move with its words', (t) => {
	const gen = "console.log('said');console.error('cried');process.exit(3);";
	const repo = world(t, { fake: { gen } });
	const run = repo.run(SCRIPT, [PREPARED, '--apply']);
	assert.equal(run.status, 1);
	assert.match(run.stderr, /^move-to-package: .*node.* .*gen-all\.cjs failed:\nsaid\ncried\n/);
	const bad = world(t, { more: { '.prettierrc': '{ "semi": ' } });
	const broken = bad.run(SCRIPT, [PREPARED, '--apply']);
	assert.equal(broken.status, 1);
	assert.match(broken.stderr, /prettier\.cjs --write --log-level failed:\n/);
});

test('a folder that is a module mount already is not moved again', (t) => {
	const from = `${SHARED}/feature/data`;
	for (const to of [`${SHARED}/feature`, from]) {
		const repo = world(t, { extra: { mounts: [{ to, from: ['history'] }] } });
		const { checkReady } = createRequire(`${repo.root}/`)(
			`./${repoPaths.rel('tools.maintainer', SCRIPT)}`
		);
		const planned = { dir: PKG, rules: [{ from }] };
		assert.throws(() => checkReady(planned, []), { message: `${from} is a module mount already.` });
		assert.doesNotThrow(() =>
			checkReady({ dir: PKG, rules: [{ from: `${SHARED}/featurex` }] }, [])
		);
	}
});

test('a prepared edit of a file the move writes waits for it', (t) => {
	const edits = [
		{ file: `${PKG}/package.json`, replace: [['0.0.0', '1.0.0']] },
		{ file: GUIDE, replace: [[`${PKG}/src`, 'there']] },
		// The second replacement reads what the first one wrote.
		{ file: '{tools.test}/reader.cjs', replace: [['read(', 'load(']] },
		{ file: '{tools.test}/reader.cjs', replace: [['load(', 'open(']] }
	];
	const repo = world(t, { moved: move({ edits }) });
	const run = repo.run(SCRIPT, [PREPARED, '--apply']);
	assert.equal(run.status, 0, run.stderr + run.stdout);
	assert.equal(repo.json(`${PKG}/package.json`).version, '1.0.0');
	assert.match(repo.read(READER), /^open\(/);
});

test('a plan the mounts could not serve is refused', (t) => {
	refused(t, exactly(`${ENGINE}/x.tmp: no move rule takes it.`), {
		moved: move({
			moves: [{ from: ENGINE, to: 'code', except: ['*.tmp'] }],
			edits: []
		}),
		more: { [`${ENGINE}/x.tmp`]: 'ignored\n' }
	});
	refused(t, exactly(`tracked but ignored, so no mount would hold it: ${ENGINE}/x.tmp.`), {
		more: { [`${ENGINE}/x.tmp`]: 'ignored\n' }
	});
	refused(t, exactly(`a generator writes ${ENGINE}/x.ahk: use a generated rule.`), {
		fake: { outputs: [`${ENGINE}/x.ahk`] }
	});
	const merged = move();
	merged.moves.push({ from: 'kept.md', to: 'catalog/common/kept.md' });
	refused(t, exactly(`kept.md would also be served in ${SHARED}/feature/data: move it beside.`), {
		moved: merged
	});
});

test('a prepared edit whose text is gone refuses the move before anything moves', (t) => {
	for (const file of ['{tools.test}/reader.cjs', `${PKG}/src/windows/engine/x.ahk`]) {
		const moved = move({ edits: [{ file, replace: [['gone text', 'new']] }] });
		const named = file.replace('{tools.test}', repoPaths.rel('tools.test'));
		refused(t, exactly(`${named}: « gone text » is not there any more.`), { moved });
	}
});

test('a list the move must enter and cannot find refuses it before anything moves', (t) => {
	refused(t, exactly('competitors.cjs: no INTERNAL_MODULES list.'), {
		more: { [COMPETITORS]: '// empty\n' }
	});
	refused(t, exactly('the contributor form lists no module.'), {
		more: { [FORM]: 'body:\n' }
	});
});

test('a move into an existing package writes no module file', (t) => {
	const moved = move({ id: 'held', dir: undefined, module: undefined, internal: undefined });
	moved.edits = [{ file: GUIDE, replace: [[`${PKG}/src`, 'there']] }];
	const repo = world(t, {
		moved,
		extra: { anchors: undefined },
		more: { [`${PKG}/kept.txt`]: 'kept\n' }
	});
	const manifest = repo.json('manifest/paths.json');
	manifest.anchors.held = PKG;
	repo.put({ 'manifest/paths.json': json(manifest) });
	repo.git('commit', '-qam', 'held');
	const run = repo.run(SCRIPT, [PREPARED, '--apply']);
	assert.equal(run.status, 0, run.stderr + run.stdout);
	assert.equal(repo.has(`${PKG}/module.json`), false);
	assert.equal(repo.has(`${PKG}/README.md`), false);
	assert.deepEqual(Object.keys(repo.json('manifest/paths.json').anchors), [
		'ergoptia.shared',
		'held'
	]);
	assert.equal(repo.read(GUIDE), 'Read there/windows/engine/x.ahk now.\n');
});

test('the move applies where no npm command can be started, as on Windows', (t) => {
	const repo = world(t);
	// Only Git and Node on the PATH: Windows cannot start the npm script either.
	const bin = path.join(repo.base, 'bin');
	fs.mkdirSync(bin);
	// npm starts its scripts in a shell, which Windows finds by its full path.
	for (const tool of ['git', 'sh']) {
		const found = spawnSync('which', [tool], { encoding: 'utf8' }).stdout.trim();
		fs.symlinkSync(found, path.join(bin, tool));
	}
	fs.symlinkSync(process.execPath, path.join(bin, 'node'));
	const run = repo.run(SCRIPT, [PREPARED, '--apply'], { PATH: bin });
	assert.equal(run.status, 0, run.stderr);
	assert.ok(repo.has('package-lock.json'));
});
