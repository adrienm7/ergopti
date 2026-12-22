// tools/test/lib/bundle-paths.cjs

/**
 * ==============================================================================
 * MODULE: Bundle Path Index
 * DESCRIPTION:
 * Answers the questions the Windows bundle audit asks of the same few thousand
 * bundle paths for each of its mutated selections: which paths end with a file
 * name, which folders exist, and which paths a data file quotes.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');

/**
 * Indexes a list of bundle paths; one that grew since the last question is
 * indexed again.
 * @param {string[]} arcs Bundle paths, only ever appended to.
 * @returns {{named: (token: string) => string[], folders: () => string[]}} The
 *   paths that are a token or end with it as whole segments, and every folder,
 *   both in the list's order.
 */
function indexArcs(arcs) {
	let size = -1;
	let byName;
	let folders;
	const refresh = () => {
		if (size === arcs.length) return;
		size = arcs.length;
		byName = Map.groupBy(arcs, (arc) => path.posix.basename(arc));
		folders = [
			...new Set(
				arcs
					.map((arc) => arc.split('/'))
					.flatMap((segs) => segs.slice(0, -1).map((_, k) => segs.slice(0, k + 1).join('/')))
			)
		];
	};
	return {
		named(token) {
			refresh();
			return (byName.get(path.posix.basename(token)) || []).filter(
				(arc) => arc === token || arc.endsWith(`/${token}`)
			);
		},
		folders() {
			refresh();
			return folders;
		}
	};
}

/**
 * Reads the path values of quoted strings, once per file.
 * @param {RegExp} wholePath Matches a value that is one path, in its second group.
 * @param {(arc: string) => string} readArc Reads the file behind a bundle path.
 * @returns {(arc: string) => string[]} Path values of one file, with forward slashes.
 */
function quotedPaths(wholePath, readArc) {
	const known = new Map();
	return (arc) => {
		if (!known.has(arc)) {
			const paths = [];
			for (const quoted of readArc(arc).matchAll(/"((?:[^"\\\n]|\\.)*)"|'([^'\n]*)'/g)) {
				const match = wholePath.exec((quoted[1] !== undefined ? quoted[1] : quoted[2]).trim());
				if (match) paths.push(match[2].replace(/\\/g, '/'));
			}
			known.set(arc, paths);
		}
		return known.get(arc);
	};
}

module.exports = { indexArcs, quotedPaths };
