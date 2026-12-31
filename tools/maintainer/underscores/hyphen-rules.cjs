// tools/maintainer/underscores/hyphen-rules.cjs

/**
 * ==============================================================================
 * MODULE: Hyphens That Stay
 * DESCRIPTION:
 * Says which part of a tracked path keeps its hyphen, and the path of a file once
 * the others have an underscore. The renamer and the gate read the same rules,
 * hyphens.rules.json, where each exception has its reason.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const { globToRegExp } = require('../../lib/quality/literal-ratchet.cjs');
const { publicFiles } = require('../../build/build-site-static.cjs');

const RULES = path.join(__dirname, 'hyphens.rules.json');
const underscored = (name) => name.replaceAll('-', '_');

/**
 * The rules of the repository.
 * @returns {{enforced: string[], keep: object[]}}
 */
const readRules = () => JSON.parse(fs.readFileSync(RULES, 'utf8'));

/**
 * Whether a path fits one of some patterns. A pattern is written with hyphens and
 * holds after the renaming too, so both are compared with underscores.
 * @param {string[]} globs
 * @returns {(file: string) => boolean}
 */
function matcher(globs) {
	const tests = globs.map((glob) =>
		globToRegExp(
			repoPaths.expand(glob).replace(/\[[^\]]*\]|-/g, (part) => (part === '-' ? '_' : part))
		)
	);
	return (file) => tests.some((test) => test.test(underscored(file)));
}

/**
 * What says why a part of a path keeps its hyphen.
 * @param {object[]} keep The exceptions.
 * @param {string[]} tracked Every tracked file.
 * @param {object} [manifest] The paths manifest that publishes the site.
 * @returns {(prefix: string) => string|null} The reason for the last part of a path from the
 *   root, or null when it takes underscores.
 */
function createKeeper(keep, tracked, manifest = repoPaths.manifest) {
	const isPublic = keep.some((rule) => rule.public);
	const published = isPublic ? partsOf(publicFiles(tracked, manifest)) : new Set();
	// A mirror and its source, or the same file of each package, keep one name.
	const files = new Set(tracked);
	const namesakes = new Set(
		[...published].filter((part) => files.has(part)).map((part) => path.posix.basename(part))
	);
	const rules = keep.map((rule) => ({
		...rule,
		holdsPath: matcher(rule.path || []),
		name: rule.segment ? new RegExp(rule.segment) : null
	}));
	return (prefix) => {
		const holds = ({ holdsPath, name, public: site }) =>
			(site &&
				(published.has(prefix) ||
					(files.has(prefix) && namesakes.has(path.posix.basename(prefix))))) ||
			(name && name.test(path.posix.basename(prefix))) ||
			holdsPath(prefix);
		return rules.find(holds)?.why ?? null;
	};
}

/** The parts of the published files that their address shows. */
function partsOf(published) {
	const parts = new Set();
	for (const { url, source } of published) {
		let [address, at] = [url, source];
		while (at !== '.' && path.posix.basename(address) === path.posix.basename(at)) {
			parts.add(at);
			[address, at] = [path.posix.dirname(address), path.posix.dirname(at)];
		}
	}
	return parts;
}

/**
 * The new path of each file that has one.
 * @param {string[]} tracked Every tracked file.
 * @param {(prefix: string) => string|null} whyKept What createKeeper() answers.
 * @returns {Map<string, string>} Old to new.
 * @throws {Error} When two files would share a path.
 */
function newPaths(tracked, whyKept) {
	const known = new Map();
	const renamed = (prefix) => {
		if (!known.has(prefix)) {
			const name = path.posix.basename(prefix);
			const stays = !name.includes('-') || whyKept(prefix) !== null;
			known.set(prefix, stays ? name : underscored(name));
		}
		return known.get(prefix);
	};
	const moves = new Map();
	const owners = new Map();
	for (const file of tracked) {
		const parts = file.split('/');
		const to = parts.map((_, at) => renamed(parts.slice(0, at + 1).join('/'))).join('/');
		const owner = owners.get(to.toLowerCase());
		if (owner) throw new Error(`${file} and ${owner} would both be ${to}.`);
		owners.set(to.toLowerCase(), file);
		if (to !== file) moves.set(file, to);
	}
	return moves;
}

module.exports = { RULES, createKeeper, matcher, newPaths, readRules, underscored };
