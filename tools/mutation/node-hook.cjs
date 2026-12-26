// tools/mutation/node-hook.cjs

/**
 * ==============================================================================
 * MODULE: Module Hook of the Node Mutation Lane
 * DESCRIPTION:
 * Preloaded in a check and, through NODE_OPTIONS, in the Node processes it
 * starts. It serves one mutant in place of its source while mutants are judged.
 *
 * FEATURES & RATIONALE:
 * 1. The source is recognized by its text, so a mount or a copy in a temporary
 *    folder receives the mutant too.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { registerHooks } = require('node:module');

const { ERGOPTI_MUTATION_SERVED: served } = process.env;

/** Builds the hook giving the mutant's text to whoever loads its source. */
function serve({ name, source, text }) {
	return (url, context, next) => {
		const loaded = next(url, context);
		if (!url.endsWith(name) || !loaded.source) return loaded;
		return String(loaded.source) === source ? { ...loaded, source: text } : loaded;
	};
}

if (served) registerHooks({ load: serve(JSON.parse(fs.readFileSync(served, 'utf8'))) });
