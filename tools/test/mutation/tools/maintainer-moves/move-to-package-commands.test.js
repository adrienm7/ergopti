// tools/test/mutation/tools/maintainer-moves/move-to-package-commands.test.js

/**
 * ==============================================================================
 * MODULE: Package Move Commands Mutation Suite
 * DESCRIPTION:
 * What the commands move-to-package.cjs starts may do: npm only writes the
 * lockfile, and a command that floods its output stops the move.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { readdirSync, realpathSync } from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

import { PKG, PREPARED, move, world } from './lib/package-world.js';
import { json } from './lib/repo.js';
import repoPaths from '../../../../lib/repo-paths.cjs';

const SCRIPT = 'move-to-package.cjs';
const REGISTRY = path.join(path.dirname(fileURLToPath(import.meta.url)), 'lib/fake-registry.js');
/** The most a command may print before the move gives up on it: 64 MiB. */
const OUTPUT_CAP = 64 * 1024 * 1024;

/** Starts the fake registry and answers its address. */
async function registry(t, log) {
	const server = spawn(process.execPath, [REGISTRY, log], { stdio: ['ignore', 'pipe', 'inherit'] });
	t.after(() => server.kill());
	const [port] = await once(server.stdout, 'data');
	return `http://127.0.0.1:${String(port).trim()}/`;
}

/** Every link below a folder, and where it leads. */
function links(folder) {
	return readdirSync(folder, { withFileTypes: true }).flatMap((entry) => {
		const file = path.join(folder, entry.name);
		if (entry.isSymbolicLink()) return [realpathSync(file)];
		return entry.isDirectory() ? links(file) : [];
	});
}

test('no link of the throwaway repository leads out of it, so npm cannot either', (t) => {
	const repo = world(t);
	const run = repo.run(SCRIPT, [PREPARED, '--apply']);
	assert.equal(run.status, 0, run.stderr + run.stdout);
	const outside = links(repo.root).filter((to) => !to.startsWith(`${repo.base}${path.sep}`));
	assert.deepEqual(outside, []);
});

test('npm runs no script of the repository and sends its registry no audit', async (t) => {
	const script = "node -e \"require('fs').writeFileSync('installed.txt','x')\"";
	const root = {
		name: 'world',
		version: '0.0.0',
		private: true,
		workspaces: [`${repoPaths.rel('packages')}/*`],
		scripts: {
			'sync:agent-skills': `node ${repoPaths.rel('tools')}/agents/sync.cjs`,
			postinstall: script
		}
	};
	const repo = world(t, { more: { 'package.json': json(root) } });
	const log = path.join(repo.base, 'registry.log');
	const run = repo.run(SCRIPT, [PREPARED, '--apply'], {
		npm_config_registry: await registry(t, log)
	});
	assert.equal(run.status, 0, run.stderr + run.stdout);
	assert.equal(repo.has('installed.txt'), false, 'no install script runs');
	assert.equal(repo.has('node_modules/@ergopti/feature'), false, 'nothing is installed');
	assert.ok(repo.has('package-lock.json'));
	// The fake registry only hears what npm sends it.
	assert.equal(
		repo.has('../registry.log') ? repo.read('../registry.log') : '',
		'',
		'nothing reaches the registry'
	);
});

test('a command may print up to 64 MiB, and more stops the move', (t) => {
	const flood = (bytes) => ({ gen: `process.stdout.write('x'.repeat(${bytes}));` });
	const under = world(t, { fake: flood(OUTPUT_CAP - 1024) });
	const fits = under.run(SCRIPT, [PREPARED, '--apply']);
	assert.equal(fits.status, 0, fits.stderr.slice(0, 500));
	// Less than the next MiB over the cap, so a cap one unit wider would take it.
	const over = world(t, { fake: flood(OUTPUT_CAP + 32 * 1024) });
	const stopped = over.run(SCRIPT, [PREPARED, '--apply']);
	assert.equal(stopped.status, 1);
	assert.match(stopped.stderr, /^move-to-package: spawnSync .* ENOBUFS\n$/);
});

test('a new package that takes no file yet is still written', (t) => {
	const moved = move({ moves: [], edits: [] });
	const repo = world(t, { moved });
	const run = repo.run(SCRIPT, [PREPARED, '--apply']);
	assert.equal(run.status, 0, run.stderr + run.stdout);
	assert.equal(repo.json(`${PKG}/module.json`).name, 'feature');
});
