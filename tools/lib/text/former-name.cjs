// tools/lib/text/former-name.cjs

/**
 * ==============================================================================
 * MODULE: Name Before The Underscores
 * DESCRIPTION:
 * The name a file, a check or an npm script had in an older tree. This repository
 * writes underscores where it wrote hyphens, and a change is still compared with a
 * base from before: the base answers to the former name.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { gitPaths } = require('../host/git-paths.cjs');

const underscored = (name) => name.replaceAll('-', '_');
const folded = new WeakMap();

/** The names of an older tree by their spelling with underscores. */
function foldedNames(names) {
	if (!folded.has(names)) {
		const list = Array.isArray(names) ? names : Object.keys(names);
		folded.set(names, new Map(list.map((name) => [underscored(name), name])));
	}
	return folded.get(names);
}

/**
 * How an older tree spells a present name.
 * @param {string} name The present name.
 * @param {string[]|object} names The names of the older tree, or an object keyed by them.
 * @returns {string} The older spelling, or the name itself when the tree has neither.
 */
function formerName(name, names) {
	const list = foldedNames(names);
	const isKept = Array.isArray(names) ? names.includes(name) : Object.hasOwn(names, name);
	return isKept ? name : (list.get(underscored(name)) ?? name);
}

const trackedOf = new Map();
/**
 * A file of an older checkout, under the name it had there.
 * @param {string} root The older checkout.
 * @param {string} file Its present repository-relative path.
 * @returns {string} The absolute path there; the present one when it has neither.
 */
function formerFile(root, file) {
	if (fs.existsSync(path.join(root, file))) return path.join(root, file);
	if (!trackedOf.has(root)) trackedOf.set(root, gitPaths(root, ['ls-files', '-z']));
	return path.join(root, formerName(file, trackedOf.get(root)));
}

module.exports = { formerFile, formerName };
