// tools/lib/modules/named-tools.cjs

/**
 * ==============================================================================
 * MODULE: Named Tools
 * DESCRIPTION:
 * The files that name a tool of a crowded folder by its bare name because a
 * function, or whoever reads their list, knows the folder: the helpers of a test and
 * the lists of gates. anchored-names.cjs follows the names whose folder the same file
 * says; here the list of helpers of the split says it.
 * ==============================================================================
 */

'use strict';

const posix = require('node:path').posix;

/** A bare file name, as the end of a regular expression. */
const NAME = String.raw`[\w@.-]+`;

/** The place of a bare name of the crowded folder below it, or null when it did not move. */
function below(context, folder, name) {
	const to = context.places.get(`${folder}/${name}`);
	return to && to.startsWith(`${folder}/`) && to !== `${folder}/${name}`
		? to.slice(folder.length + 1)
		: null;
}

/**
 * Follows the tools a test names by their bare name: in a helper call, in a
 * constant, and as the keys of its fake modules, which repeat how the tool under
 * test requires them. A helper without a call is a list of tools: each whole name
 * between quotes is one.
 * @param {string} text
 * @param {string} oldFile
 * @param {object} context
 * @returns {string}
 */
function followHelpers(text, oldFile, context) {
	let out = text;
	for (const { files, call, folder } of context.helpers || []) {
		if (!files.test(oldFile)) continue;
		let subject = null;
		const before = call
			? String.raw`(?:(?:\b(?:${call})\(\s*(?:\w+,\s*)?)|(?:\bconst \w+ = ))`
			: '';
		out = out.replace(
			new RegExp(String.raw`(${before}(['"]))(${NAME})(?=\2)`, 'g'),
			(match, head, _quote, name) => {
				const to = below(context, folder, name);
				subject ??= to && posix.dirname(`${folder}/${to}`);
				return to ? head + to : match;
			}
		);
		if (!call || !subject || context.late) continue;
		out = out.replace(/(['"])(\.\.?\/[\w@./-]+)\1(?=\]?\s*:)/g, (match, quote, link) => {
			const old = posix.join(folder, link);
			const to = context.places.get(old) ?? (context.exists(old) ? old : null);
			if (!to) return match;
			const next = posix.relative(subject, to);
			return quote + (next.startsWith('.') ? next : `./${next}`) + quote;
		});
	}
	return out;
}

module.exports = { NAME, below, followHelpers };
