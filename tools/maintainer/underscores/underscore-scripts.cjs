// tools/maintainer/underscores/underscore-scripts.cjs

/**
 * ==============================================================================
 * MODULE: Underscores In The npm Script Names
 * DESCRIPTION:
 * Plans the step that gives every npm script an underscore for each hyphen: its key in
 * package.json and each text that names it. It writes nothing.
 *
 * FEATURES & RATIONALE:
 * 1. A name with a colon belongs to a script wherever it stands. One without
 *    (`kbd-dll`) is also a word, so it is only taken after `npm run`.
 * 2. The start of a name (`test:mutation-${lane}`) follows the scripts it starts.
 * 3. The groups before a colon and the pre and post pairs stay as they are: only the
 *    hyphen changes, on both sides of a pair.
 * ==============================================================================
 */

'use strict';

const { underscored } = require('./hyphen-rules.cjs');

const GROUPED = /(?<![\w:.@-])[\w.]+(?:-+[\w.]+)*(?::[\w.*-]+)+/g;
const escaped = (text) => text.replace(/[.+?^${}()|[\]\\]/g, '\\$&');
const RUN = /\b(npm(?:\.cmd)? run(?:-script)?(?: -[\w-]+)* )([\w.-]*-[\w.-]*)(?![\w:])/g;

/**
 * The script names of the manifests that hold a hyphen.
 * @param {Map<string, string>} manifests Each package.json and its text.
 * @returns {Set<string>}
 * @throws {Error} When two scripts of a manifest would share a name.
 */
function hyphenScripts(manifests) {
	const found = new Set();
	for (const [file, text] of manifests) {
		const names = Object.keys(JSON.parse(text).scripts ?? {});
		const taken = new Set(names);
		for (const name of names.filter((one) => one.includes('-'))) {
			if (taken.has(underscored(name)))
				throw new Error(`${file} has both the scripts ${name} and ${underscored(name)}.`);
			found.add(name);
		}
	}
	return found;
}

/**
 * A text with the new script names.
 * @param {string} text
 * @param {Set<string>} scripts What hyphenScripts() answers.
 * @returns {string}
 */
function renameScripts(text, scripts) {
	const names = [...scripts];
	const renamed = (word) => {
		if (!word.includes('-')) return word;
		const name = word.replace(/[.:]+$/, '');
		// The start of a name a script completes, or a pattern over names.
		const parts = (/[-:]$/.test(name) ? `${name}*` : name).split('*').map(escaped);
		const like = new RegExp(`^${parts.join('.*')}$`);
		const isScript = parts.length > 1 ? names.some((one) => like.test(one)) : scripts.has(name);
		return isScript ? underscored(word) : word;
	};
	return text
		.replace(GROUPED, renamed)
		.replace(RUN, (match, command, name) => command + renamed(name));
}

/** The keys of a manifest: those without a colon are not found by their shape. */
function renameKeys(text, scripts) {
	return text.replace(/^(\s*")([\w:.-]+)(":)/gm, (match, open, name, close) =>
		scripts.has(name) ? open + underscored(name) + close : match
	);
}

module.exports = { hyphenScripts, renameKeys, renameScripts };
