// tools/mutation/node-hook.cjs

/**
 * ==============================================================================
 * MODULE: Module Hook of the Node Mutation Lane
 * DESCRIPTION:
 * Preloaded in a check and, through NODE_OPTIONS, in the Node processes it
 * starts. It writes the scripts loaded while the coverage is measured, then
 * serves one mutant in place of its source while mutants are judged.
 *
 * FEATURES & RATIONALE:
 * 1. The file on disk keeps its text wherever the loader can serve the mutant, so
 *    a check that reads the source cannot kill it without running it.
 * 2. The source is recognized by its text, so a mount or a copy in a temporary
 *    folder receives the mutant too.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { registerHooks } = require('node:module');

const { ERGOPTI_MUTATION_LOADED: log, ERGOPTI_MUTATION_SERVED: served } = process.env;

/** Writes each script this process loads, once per load. */
function record(url, context, next) {
	if (url.startsWith('file:')) fs.appendFileSync(log, `${process.pid}\t${url}\n`);
	return next(url, context);
}

/** Builds the hook giving the mutant's text to whoever loads its source. */
function serve({ name, source, text }) {
	return (url, context, next) => {
		const loaded = next(url, context);
		// An import may carry a query, which the file's name comes before.
		if (!url.replace(/[?#].*$/, '').endsWith(name) || !loaded.source) return loaded;
		return String(loaded.source) === source ? { ...loaded, source: text } : loaded;
	};
}

if (log) registerHooks({ load: record });
if (served) registerHooks({ load: serve(JSON.parse(fs.readFileSync(served, 'utf8'))) });
