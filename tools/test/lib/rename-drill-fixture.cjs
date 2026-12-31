// tools/test/lib/rename-drill-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Rename Drill Fixture
 * DESCRIPTION:
 * Runs the rename drill over a planted list of scanned files, with each command it
 * would start recorded instead of run.
 * ==============================================================================
 */

'use strict';

const childProcess = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { preloadPatch } = require('./preload-patch.cjs');

const SCRIPT = require.resolve('../../ci/drills/rename-drill.cjs');
const ROOT = repoPaths.REPO_ROOT;
const GENERATORS = require.resolve('../../build/generators/generators.cjs');

/** Records every command and stands in for the archive and the extraction. */
const FAKE_SPAWN = `(() => {
	const fs = require('node:fs');
	const path = require('node:path');
	const real = require('node:child_process').spawnSync;
	return { spawnSync: (cmd, args, options) => {
		// Only the drill's own commands inherit the console; the generators read Git.
		if (options?.stdio !== 'inherit') return real(cmd, args, options);
		fs.appendFileSync(process.env.DRILL_LOG, JSON.stringify({ cmd, args, cwd: options.cwd, plan: args.includes('--plan') ? JSON.parse(fs.readFileSync(args[args.indexOf('--plan') + 1], 'utf8')) : undefined, lua: options.env.LUA, git: options.env.GIT_DIR, shell: options.shell }) + '\\n');
		if (args[0] === 'archive') fs.writeFileSync(args[args.indexOf('-o') + 1], 'tar');
		if (cmd === 'git' && args[0] === 'init') fs.mkdirSync(path.join(options.cwd, '.git', 'info'), { recursive: true });
		if (cmd === 'tar') {
			const manifest = path.join(options.cwd, ${JSON.stringify(repoPaths.MANIFEST_REL)});
			fs.mkdirSync(path.dirname(manifest), { recursive: true });
			fs.copyFileSync(path.join(${JSON.stringify(ROOT)}, ${JSON.stringify(repoPaths.MANIFEST_REL)}), manifest);
		}
		const call = [cmd, ...args].join(' ');
		if (process.env.DRILL_FAIL && call.includes(process.env.DRILL_FAIL)) return { status: 3 };
		if (process.env.DRILL_BROKEN && call.includes(process.env.DRILL_BROKEN)) return { error: new Error('spawn ENOENT') };
		return { status: 0 };
	} };
})()`;

/** Runs the drill; `files` maps each scanned file to its text. */
function drill(work, args, { files = {}, env = {}, extra = '', given = true } = {}) {
	const run = fs.mkdtempSync(path.join(work, 'run-'));
	const log = path.join(run, 'calls');
	const preload = path.join(run, 'preload.cjs');
	fs.writeFileSync(
		preload,
		`Object.assign(require('node:child_process'), ${FAKE_SPAWN});\n` +
			// Listing every generated file reads the whole checkout, and the planted list replaces the scan.
			`require.cache[${JSON.stringify(GENERATORS)}] = { loaded: true, exports: { allOutputs: () => [] } };\n` +
			preloadPatch([
				[
					require.resolve('../../lib/host/git-paths.cjs'),
					`{ gitPaths: () => ${JSON.stringify(Object.keys(files))} }`
				],
				[
					require.resolve('../../lib/quality/literal-ratchet.cjs'),
					`{ readText: (file) => (${JSON.stringify(files)})[file] }`
				]
			]) +
			extra
	);
	const scratch = path.join(run, 'scratch');
	const done = childProcess.spawnSync(
		process.execPath,
		['--require', preload, SCRIPT, ...args, ...(given ? ['--scratch', scratch] : [])],
		{
			encoding: 'utf8',
			env: { ...process.env, GITHUB_RUN_ID: '', AHK: '', DRILL_LOG: log, GIT_DIR: 'hooked', ...env }
		}
	);
	const calls = fs.existsSync(log)
		? fs
				.readFileSync(log, 'utf8')
				.trim()
				.split('\n')
				.map((line) => JSON.parse(line))
		: [];
	return { ...done, calls, scratch, run };
}

module.exports = { SCRIPT, drill };
