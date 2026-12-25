// tools/mutation/modules/optimizer.preload.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Preload of the « optimizer » Lot
 * DESCRIPTION:
 * Loaded before each test file of a mutation run (optimizer.harness.cjs). A
 * test that reads a mounted copy of an optimizer script gets the package's
 * source, which holds the mutant. In the dry run it notes the mutants a test
 * reaches, in the file MUTATION_COVERAGE names; with a mutant, the first test
 * that fails ends the file, since the rest cannot change the verdict.
 *
 * FEATURES & RATIONALE:
 * 1. The tests run page scripts in vm contexts, each with its own globals:
 *    coverage goes through process.env, which every context shares.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const Module = require('node:module');
const path = require('node:path');
const { fileURLToPath } = require('node:url');
const repoPaths = require('../../lib/repo-paths.cjs');

const MOUNT = path.join(repoPaths.abs('lab.ui'), 'layout_optimizer');
const SOURCES = ['common', 'web'].map((side) => repoPaths.abs('optimizer', 'src', side));
const { MUTATION_COVERAGE, __STRYKER_ACTIVE_MUTANT__: MUTANT } = process.env;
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

if (MUTATION_COVERAGE) {
	Module.registerHooks({
		load(url, context, next) {
			const loaded = next(url, context);
			if (loaded.format === 'module' && loaded.source)
				loaded.source = Buffer.from(loaded.source).toString('utf8').replace(COVER, NOTE);
			return loaded;
		}
	});
	process.on('exit', () => {
		fs.writeFileSync(MUTATION_COVERAGE, process.env.MUTATION_REACHED || '');
	});
}

if (MUTANT !== undefined) {
	const real = require('node:test');
	const ending = (run) =>
		async function (...args) {
			try {
				return await run.apply(this, args);
			} catch (error) {
				process.stderr.write(`${error && error.stack}\n`);
				return process.exit(1);
			}
		};
	const quick = Object.assign(
		(...args) => real(...args.map((arg) => (typeof arg === 'function' ? ending(arg) : arg))),
		real
	);
	const load = Module.prototype.require;
	Module.prototype.require = function (id) {
		return id === 'node:test' ? quick : load.apply(this, arguments);
	};
}
