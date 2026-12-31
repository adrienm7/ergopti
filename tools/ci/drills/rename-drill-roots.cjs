// tools/ci/drills/rename-drill-roots.cjs

/**
 * ==============================================================================
 * MODULE: Rename Drill Roots
 * DESCRIPTION:
 * Which roots the rename drill moves, how, and where to: those that move with the manifest
 * alone, those whose literals are rewritten, and those that stay, each with its reason.
 *
 * FEATURES & RATIONALE:
 * 1. The path ratchet's own counter decides whether a root is still spelled.
 * 2. A root that is neither movable nor fixed for a reason is refused: a new one cannot
 *    stay out of the drill unseen.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { scannedFiles, readText } = require('../../lib/quality/literal-ratchet.cjs');
const { makeCounter } = require('../../test/test-repo-path-literals.cjs');
const { allOutputs } = require('../../build/generators/generators.cjs');
const { withoutHistory } = require('../../lib/path-literals/history.cjs');

/**
 * The texts that can tie a root to its place. A path kept as a fact is emptied: it stays
 * true once its folder has moved.
 * @param {string[]} files Repository-relative paths.
 * @returns {[string, string][]} Each readable file with its text.
 */
function referencesOf(files) {
	return files
		.map((file) => [file, readText(file)])
		.filter(([, text]) => text !== null)
		.map(([file, text]) => [file, withoutHistory(file, text)]);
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
	const texts = referencesOf(files);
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

// The roots a tool looks for by name, or that only hold modules, each with its reason.
const FIXED_BY_NAME = {
	tools: 'its files find the repository root by their depth, and package.json names it',
	docs: 'GitHub and the package readers look for this folder by name',
	github: 'GitHub reads its workflows and actions in this folder only',
	agents: 'the coding agents look for their skills in this folder only',
	packages: 'it only holds modules, whose folders are their names'
};

/**
 * The roots that cannot move by themselves, each with its reason.
 * @returns {Record<string, string>}
 */
function fixedRoots() {
	const fixed = {};
	for (const id of Object.keys(repoPaths.manifest.roots)) {
		if (repoPaths.manifest.movable.includes(id)) continue;
		const root = repoPaths.rel(id);
		if (fs.existsSync(repoPaths.abs(id, 'module.json')))
			fixed[id] = 'its folder is the name of the module';
		else if (/\/src\/[a-z]+$/.test(root) && fs.existsSync(repoPaths.abs(id, '../../module.json')))
			fixed[id] = 'the module template fixes the place of its code';
		else if (Object.hasOwn(FIXED_BY_NAME, id)) fixed[id] = FIXED_BY_NAME[id];
		else
			throw new Error(`${id} (${root}) is neither movable in the manifest nor fixed for a reason.`);
	}
	return fixed;
}

/**
 * The throwaway path a root moves to. A root the public map serves moves
 * inside the folder that serves it, so it stays published (at a new URL) and
 * the generators that derive its URLs from the map still resolve it; any other
 * root keeps its own name in a throwaway folder, since the application's folder is
 * the application's name. A module root never moves, since its folder is its name;
 * the application is the one that does, because it keeps that name.
 * @param {string} id A movable root id.
 * @param {string} suffix The run's unique suffix.
 * @returns {string} Repository-relative target path.
 */
function drillTarget(id, suffix) {
	const name = `zz_drill_${id.replace(/\W/g, '_')}_${suffix}`;
	const root = repoPaths.rel(id);
	// A module's folder is its name (the module manifest check): moving it renames
	// the npm package, which is a module rename, not a path move.
	if (id !== repoPaths.APP_ID && fs.existsSync(path.join(repoPaths.REPO_ROOT, root, 'module.json')))
		throw new Error(
			`${id} (${root}) is a module root; remove it from the manifest's movable list.`
		);
	const servers = repoPaths.manifest.public
		.map((entry) => repoPaths.rel(entry.from))
		.filter((from) => root.startsWith(`${from}/`))
		.sort((a, b) => b.length - a.length);
	return servers.length
		? `${servers[0]}/${name}`
		: `zz_drill_${suffix}/${path.posix.basename(root)}`;
}

module.exports = { referencesOf, readyRoots, fixedRoots, drillTarget };
