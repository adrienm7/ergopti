// tools/test/lib/word-engine-lua.cjs

/**
 * ==============================================================================
 * MODULE: Lua Modules of the Windows Word Engine
 * DESCRIPTION:
 * Lists the shared Lua modules the Windows word engine host loads, read from
 * their own require calls, so the bundle gate knows which Lua must ship.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { SHARED_REL } = require('../../lib/paths.cjs');

/**
 * The Lua modules the word engine host loads: the engine's folder (engine.lua requires its parts by name) and every
 * shared module those files require, in turn.
 * @param {string} root The repository root.
 * @returns {Set<string>} Paths inside the bundle.
 */
function wordEngineLua(root) {
	const folder = `${SHARED_REL}/dictionary/engine/words`;
	const pending = fs
		.readdirSync(path.join(root, folder), { recursive: true })
		.map((name) => `${folder}/${name.split(path.sep).join('/')}`)
		.filter((arc) => arc.endsWith('.lua'));
	assert(pending.includes(`${folder}/host.lua`), 'the word engine host has its request module');
	const found = new Set();
	while (pending.length) {
		const arc = pending.pop();
		if (found.has(arc)) continue;
		found.add(arc);
		const source = fs.readFileSync(path.join(root, arc), 'utf8');
		for (const [, name] of source.matchAll(/\brequire\(?\s*"([a-z0-9_.]*[a-z0-9_])"/g))
			pending.push(`${SHARED_REL}/${name.replaceAll('.', '/')}.lua`);
	}
	return found;
}

module.exports = { wordEngineLua };
