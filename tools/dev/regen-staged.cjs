// tools/dev/regen-staged.cjs

/**
 * ==============================================================================
 * MODULE: Pre-commit Regeneration
 * DESCRIPTION:
 * Regenerates the committed generated files when a commit stages one of their
 * sources, and stages what changed, so a commit never ships a stale projection.
 * On 2026-11-23 a manifest change reached dev without its parity table and
 * turned the Linux parity check red: only CI saw it.
 *
 * FEATURES & RATIONALE:
 * 1. One list: the generators and their outputs are {tools.build}/generators/generators.cjs.
 * 2. Only when it matters: nothing runs unless a staged path that is not itself
 *    a generated output lies under a source root (SOURCE_ROOTS) or under the
 *    precommitInputs of a generator (the module manifests live everywhere).
 * 3. Bounded cost: a generator may name its own `precommitInputs` (the layout
 *    analysis, 13 s, runs only for its sources) or a `precommitSkip` reason
 *    (a host tool a development machine may lack); CI still runs them all.
 * 4. Chains are followed: a generator also runs when one that ran before it in
 *    this commit changed one of its inputs. The article data keys once stayed
 *    behind the site content they are drawn from, and the drift guard was red.
 * 5. No unrelated edit is committed: an output with unstaged changes is refused
 *    before anything runs, as format.cjs --staged refuses a partly staged file.
 * 6. Fail fast: a failing generator stops the commit with its own output.
 *
 * USAGE:  node <this file>
 * ==============================================================================
 */

'use strict';

const { execFileSync } = require('child_process');
const { GENERATORS, allOutputs } = require('../build/generators/generators.cjs');
const { runGenerator } = require('../build/generators/run-generator.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;

/** Paths whose change can alter a generated file. */
const SOURCE_ROOTS = [
	repoPaths.expand('{ergoptia.shared}/'),
	`${repoPaths.rel('corpus')}/`,
	// A package file feeds its module mount and the generators that read it.
	`${repoPaths.rel('packages')}/`,
	`${repoPaths.rel('site_img', 'logo')}/`,
	repoPaths.expand('{tools.codegen}/'),
	repoPaths.expand('{tools.build}/'),
	repoPaths.expand('{tools.lib}/'),
	// The site shows how many checks the suites hold.
	`${repoPaths.rel('tools.test', 'features')}/`
];

/**
 * Runs git and returns its NUL-separated path list.
 * @param {string[]} args Git arguments (with -z).
 * @returns {string[]} Paths.
 */
function gitPaths(args) {
	return execFileSync('git', args, { maxBuffer: 64 * 1024 * 1024, cwd: ROOT, encoding: 'utf8' })
		.split('\0')
		.filter(Boolean);
}

/**
 * Whether the pre-commit regeneration must run a generator.
 * @param {{precommitSkip?: string, precommitInputs?: string[]}} generator Registry entry.
 * @param {string[]} sources Staged sources.
 * @param {() => string[]} regenerated Outputs the earlier generators changed;
 *   asked only when the staged sources do not decide.
 * @returns {boolean}
 */
function mustRun(generator, sources, regenerated) {
	if (generator.precommitSkip) return false;
	const inputs = generator.precommitInputs;
	// A generator without its own inputs runs only for a change under a source root.
	if (!inputs) return sources.some((p) => SOURCE_ROOTS.some((root) => p.startsWith(root)));
	const touched = (paths) => paths.some((p) => inputs.some((input) => p.startsWith(input)));
	return touched(sources) || touched(regenerated());
}

function main() {
	const outputs = new Set(allOutputs());
	const sources = gitPaths(['diff', '--cached', '--name-only', '-z', '--diff-filter=ACMRD']).filter(
		(p) =>
			!outputs.has(p) &&
			(SOURCE_ROOTS.some((root) => p.startsWith(root)) ||
				GENERATORS.some((g) => (g.precommitInputs || []).some((i) => p.startsWith(i))))
	);
	if (sources.length === 0) return;

	const unstaged = gitPaths(['diff', '--name-only', '-z']).filter((p) => outputs.has(p));
	if (unstaged.length > 0) {
		console.error(
			'[regen-staged] these generated files have unstaged changes; stage or discard them first:'
		);
		for (const p of unstaged) console.error('  ' + p);
		process.exit(1);
	}

	const changedOutputs = () =>
		gitPaths(['diff', '--name-only', '-z']).filter((p) => outputs.has(p));
	for (const g of GENERATORS) {
		if (!mustRun(g, sources, changedOutputs)) continue;
		try {
			runGenerator(g.script);
		} catch (err) {
			console.error(`[regen-staged] ${g.script} failed:`);
			console.error(String(err.stdout || '') + String(err.stderr || ''));
			process.exit(1);
		}
	}

	const changed = changedOutputs();
	if (changed.length === 0) return;
	execFileSync('git', ['add', '--', ...changed], { cwd: ROOT });
	console.log('[regen-staged] regenerated and staged:');
	for (const p of changed) console.log('  ' + p);
}

if (require.main === module) main();

module.exports = { mustRun };
