// tools/mutation/modules/optimizer.preload.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Preload of the « optimizer » Lot
 * DESCRIPTION:
 * Loaded before each test file of a mutation run (optimizer.harness.cjs). A
 * test that reads a mounted copy of an optimizer script gets the package's
 * source, which holds the mutant; in the dry run, the mutants a test reaches
 * are noted in the file MUTATION_COVERAGE names.
 *
 * FEATURES & RATIONALE:
 * 1. The tests run page scripts in vm contexts, each with its own globals:
 *    coverage goes through process.env, which every context shares.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { registerHooks } = require('node:module');
const path = require('node:path');
const { fileURLToPath } = require('node:url');
const repoPaths = require('../../lib/repo-paths.cjs');

const MOUNT = path.join(repoPaths.abs('lab.ui'), 'layout_optimizer');
const SOURCES = ['common', 'web'].map((side) =>
	path.join(repoPaths.REPO_ROOT, 'packages', 'analysis', 'optimizer', 'src', side)
);
const COVERAGE = process.env.MUTATION_COVERAGE;
// What Stryker's instrumenter writes in each mutated file; none, a plain source.
const COVER = 'function stryCov_9fa48() {';
const NOTE = `${COVER}
	if (typeof process !== 'undefined' && process.env.MUTATION_COVERAGE) {
		const seen = stryCov_9fa48.seen || (stryCov_9fa48.seen = new Set());
		for (const id of arguments)
			if (!seen.has(id)) {
				seen.add(id);
				process.env.MUTATION_REACHED = (process.env.MUTATION_REACHED || '') + ',' + id;
			}
		return;
	}
`;

/** The package's file behind a mounted one, else the file itself. */
function sourceOf(file) {
	if (path.dirname(file) !== MOUNT) return file;
	const name = path.basename(file);
	return SOURCES.map((folder) => path.join(folder, name)).find((own) => fs.existsSync(own)) || file;
}

const readFileSync = fs.readFileSync;
fs.readFileSync = function (file, options) {
	const asked = file instanceof URL ? fileURLToPath(file) : file;
	if (typeof asked !== 'string' || !asked.endsWith('.js'))
		return readFileSync.call(this, file, options);
	const content = readFileSync.call(this, sourceOf(path.resolve(asked)), options);
	return typeof content === 'string' ? content.replace(COVER, NOTE) : content;
};

if (COVERAGE) {
	registerHooks({
		load(url, context, next) {
			const loaded = next(url, context);
			if (loaded.format === 'module' && loaded.source)
				loaded.source = String(
					typeof loaded.source === 'string' ? loaded.source : Buffer.from(loaded.source)
				).replace(COVER, NOTE);
			return loaded;
		}
	});
	process.on('exit', () => {
		fs.writeFileSync(COVERAGE, process.env.MUTATION_REACHED || '');
	});
}
