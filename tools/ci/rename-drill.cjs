// tools/ci/rename-drill.cjs

/**
 * ==============================================================================
 * MODULE: Rename Drill
 * DESCRIPTION:
 * Proves on every CI run that the repository survives a folder move (restructure
 * plan section 1.8): exports HEAD to a scratch folder, makes it a Git
 * repository, moves every movable root that no file outside the literal
 * holders spells any more to a throwaway name with tools/maintainer/move-folder.cjs,
 * regenerates, then runs the path ratchet, the site build and a fast subset of
 * Node gates in the scratch copy.
 *
 * WHY ONLY THE ROOTS AT ZERO:
 * A root that code still spells literally would break on the move by design;
 * the path ratchet already tracks those. The drill's reach grows as the
 * baseline shrinks, and phase 1 is done when every movable root is in it.
 *
 * USAGE: node tools/ci/rename-drill.cjs [--scratch <dir>] [--skip-build] [--list]
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { scannedFiles, readText } = require('../lib/literal-ratchet.cjs');
const { makeCounter } = require('../test/test-repo-path-literals.cjs');
const { allOutputs } = require('../build/generators.cjs');

/** The Node gates run in the moved copy: fast, and each reads the manifest. */
const FAST_SUBSET = [
	// Moved files change their baseline keys, so the ratchets compare totals.
	['tools.test', 'test-repo-path-literals.cjs', '--totals'],
	['tools.test', 'test-product-name-literals.cjs', '--totals'],
	['tools.test', 'test-move-folder.cjs'],
	['tools.test', 'test-rename-product.cjs'],
	['tools.test', 'test-generators-registered.cjs'],
	['tools.test', 'test-generator-output-ownership.cjs']
];

function parseArgs(argv) {
	const opts = { scratch: null, build: true, list: false };
	for (let i = 0; i < argv.length; i++) {
		if (argv[i] === '--scratch') opts.scratch = path.resolve(argv[++i]);
		else if (argv[i] === '--skip-build') opts.build = false;
		else if (argv[i] === '--list') opts.list = true;
		else throw new Error(`Unknown argument ${argv[i]}.`);
	}
	return opts;
}

/**
 * The movable roots nothing outside the literal holders spells any more: no
 * literal of the root or of an anchor inside it, and no hop out of it.
 * @returns {{ready: string[], blocked: Record<string, number>}}
 */
function readyRoots() {
	const { manifest, ids } = repoPaths;
	const files = scannedFiles({
		exemptGlobs: [
			`${path.posix.dirname(repoPaths.MANIFEST_REL)}/**`,
			...manifest.literal_holders,
			...manifest.history,
			'**/package-lock.json',
			'uv.lock',
			'.claude/**'
		],
		exemptFiles: allOutputs()
	});
	const texts = files.map((f) => [f, readText(f)]).filter(([, t]) => t !== null);
	const rootValues = Object.keys(manifest.roots).map((id) => ids[id]);
	const ready = [];
	const blocked = {};
	for (const id of manifest.movable) {
		const root = ids[id];
		const values = Object.values(ids).filter((v) => v === root || v.startsWith(`${root}/`));
		const count = makeCounter(values, rootValues, manifest.independent_projects);
		let total = 0;
		for (const [file, text] of texts) {
			const counts = count(file, text);
			// A hop only matters when it leaves this root.
			if (!file.startsWith(`${root}/`)) delete counts.hop;
			total += Object.values(counts).reduce((a, b) => a + b, 0);
		}
		if (total === 0) ready.push(id);
		else blocked[id] = total;
	}
	return { ready, blocked };
}

function run(cwd, cmd, args, env = {}) {
	console.log(`$ ${cmd} ${args.join(' ')}`);
	const result = spawnSync(cmd, args, {
		cwd,
		stdio: 'inherit',
		env: { ...process.env, ...env },
		shell: false
	});
	if (result.error) throw result.error;
	if (result.status !== 0)
		throw new Error(`${cmd} ${args.join(' ')} failed with status ${result.status}.`);
}

function main() {
	const opts = parseArgs(process.argv.slice(2));
	const { ready, blocked } = readyRoots();
	console.log(`Movable roots ready for the drill: ${ready.join(', ') || '(none)'}`);
	for (const [id, n] of Object.entries(blocked))
		console.log(`  not yet: ${id} (${n} literal(s) left)`);
	if (opts.list) return;
	if (!ready.length) {
		console.log('No root is ready yet; the drill has nothing to move.');
		return;
	}

	const scratch =
		opts.scratch ||
		fs.mkdtempSync(path.join(process.env.RUNNER_TEMP || os.tmpdir(), 'rename-drill-'));
	fs.mkdirSync(scratch, { recursive: true });
	if (fs.readdirSync(scratch).length) throw new Error(`${scratch} is not empty.`);
	const root = repoPaths.REPO_ROOT;
	// git archive writes exactly the tracked tree of HEAD.
	const archive = path.join(os.tmpdir(), `rename-drill-${process.pid}.tar`);
	run(root, 'git', ['archive', '--format=tar', '-o', archive, 'HEAD']);
	run(scratch, 'tar', ['-xf', archive]);
	fs.rmSync(archive);
	const ident = [
		'-c',
		'user.name=Rename drill',
		'-c',
		'user.email=drill@invalid',
		'-c',
		'core.hooksPath=/dev/null'
	];
	run(scratch, 'git', ['init', '-q']);
	run(scratch, 'git', ['add', '-A']);
	run(scratch, 'git', [...ident, 'commit', '-q', '-m', 'drill base']);
	// The site build and the gates need the installed packages, not a second npm ci.
	fs.symlinkSync(path.join(root, 'node_modules'), path.join(scratch, 'node_modules'), 'junction');

	const suffix = process.env.GITHUB_RUN_ID || String(process.pid);
	const plan = ready.map((id) => ({ id, to: `zz_drill/${id.replace(/\W/g, '_')}_${suffix}` }));
	const planFile = path.join(scratch, '..', `rename-drill-plan-${suffix}.json`);
	fs.writeFileSync(planFile, JSON.stringify(plan));
	const mover = path.join(scratch, repoPaths.rel('tools.maintainer', 'move-folder.cjs'));
	run(scratch, process.execPath, [mover, '--plan', planFile, '--apply', '--allow-remote-break']);
	for (const [id, file, ...args] of FAST_SUBSET)
		run(scratch, process.execPath, [path.join(scratch, repoPaths.rel(id, file)), ...args]);
	// A root the site serves keeps its URL only through the public map of
	// restructure batch M2; until then a moved served root would 404 at
	// prerender, so the build proves only moves of unserved roots.
	const servedRoot = repoPaths.rel('site_static');
	const served = ready.filter((id) => repoPaths.rel(id).startsWith(`${servedRoot}/`));
	if (opts.build && served.length)
		console.log(
			`Site build skipped: ${served.join(', ')} is served by the site and has no public map yet (batch M2).`
		);
	else if (opts.build) run(scratch, 'npm', ['run', 'build']);
	console.log(`Rename drill passed: ${plan.map((m) => `${m.id} -> ${m.to}`).join(', ')}`);
}

if (require.main === module) main();

module.exports = { readyRoots };
