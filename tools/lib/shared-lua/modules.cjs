// tools/lib/shared-lua/modules.cjs

/**
 * ==============================================================================
 * MODULE: Several Modules Of The Small Lua
 * DESCRIPTION:
 * Checks modules that call one another, each after those it uses, so that a generator
 * has only to write them.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');

const { check } = require('./checker.cjs');
const { parse } = require('./parser.cjs');

/**
 * Checks each module against the host and the modules before it.
 * @template {{ source: string }} Names
 * @param {Names[]} modules Each file, after those it uses, with what it is called in each language.
 * @param {(source: string) => string} read The Lua text of a file.
 * @param {object} host The signatures of the host.
 * @returns {{ names: Names, module: object, uses: (of: (other: Names) => string) => Record<string, string> }[]}
 *   `uses` gives, for each module it requires, what `of` picks of it.
 */
function checkModules(modules, read, host) {
	const done = new Map();
	for (const names of modules) {
		const parsed = parse(read(names.source));
		const used = (of) =>
			Object.fromEntries(
				Object.entries(parsed.uses).map(([name, lua]) => [
					name,
					of(done.get(lua.split('.').at(-1)))
				])
			);
		const module = check(
			parsed,
			host,
			used((other) => other.module)
		);
		done.set(path.basename(names.source, '.lua'), {
			names,
			module,
			uses: (of) => used((other) => of(other.names))
		});
	}
	return [...done.values()];
}

module.exports = { checkModules };
