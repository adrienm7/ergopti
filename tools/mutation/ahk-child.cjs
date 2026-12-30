// tools/mutation/ahk-child.cjs

/**
 * ==============================================================================
 * MODULE: What A Child Script Is Told
 * DESCRIPTION:
 * Tells the child scripts a test starts which mutant is on and where to write
 * what they enter.
 *
 * FEATURES & RATIONALE:
 * 1. It is a file the mutated source includes, not an environment variable: a
 *    fixture can answer EnvGet itself, and then no mutant was ever on there and
 *    nothing it entered was counted.
 * 2. Each worker has its own, at the root of its copy. It is written before the
 *    process starts, and a child reads it as it loads.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const wine = require('../test/lib/wine-host.cjs');

const TOLD = 'MutationTold';
const FILE = 'mutation_told.ahk';

/** Where one copy of the driver keeps the file. */
const childFile = (root) => path.join(root, FILE);

/** The line by which a source of that copy includes it. */
const childInclude = (root) => `#Include ${wine.windowsPath(childFile(root))}`;

/**
 * Writes what the next child scripts of a copy are told.
 * @param {string} root The copy.
 * @param {string} [log] Windows path of the log of what is entered; none by default.
 * @param {number} [mutant] The number of the woven mutant to switch on; none by default.
 */
function tellChildren(root, log = '', mutant = 0) {
	fs.writeFileSync(
		childFile(root),
		`class ${TOLD} {\n\tstatic Mutant := ${mutant}, Log := "${log.replaceAll('`', '``')}"\n}\n`
	);
}

/** Removes the file: the source no longer includes it. */
const forgetChildren = (root) => fs.rmSync(childFile(root), { force: true });

module.exports = { childFile, childInclude, forgetChildren, tellChildren, TOLD };
