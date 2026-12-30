// tools/lib/product/bundle-key-template.cjs

/**
 * ==============================================================================
 * MODULE: Bundle Files Shipped Without Their Keys
 * DESCRIPTION:
 * Gives the members of the Windows bundle the keys the builder took out of
 * them, for every tool that reads the archive of a built executable.
 *
 * FEATURES & RATIONALE:
 * 1. The rule is that of tools/build/bundle_key_template.py, which takes the
 *    keys out, and of bundle_template.ahk, which puts them back on the user's
 *    machine. test-ci-exe-av-limits.cjs holds this copy to the builder's
 *    own archive.
 * 2. The manifest names the files by their place in the repository, so a
 *    member is first given that place back.
 * 3. A restored member that is not JSON, or a keyless member without its one
 *    template, is refused: a reader never judges a text no user gets.
 * ==============================================================================
 */

'use strict';
const { globToRegExp } = require('../quality/literal-ratchet.cjs');

// A line of JSON is its indentation and key up to this mark, then the value.
const KEY_END = '": ';
// What a value starts with: a line that does is one that lost its key.
const VALUE_START = '"';

/**
 * The text the builder shortened.
 * @param {string} template The text that ships whole.
 * @param {string} shipped A text without the keys it shares with it.
 * @returns {string}
 */
function withKeys(template, shipped) {
	const keys = template.split('\n').map((line) => {
		const end = line.indexOf(KEY_END);
		return end < 0 ? '' : line.slice(0, end + KEY_END.length);
	});
	return shipped
		.split('\n')
		.map((line, at) => (line.startsWith(VALUE_START) ? (keys[at] ?? '') + line : line))
		.join('\n');
}

/**
 * The place in the repository of a member of the archive.
 * @param {string} name The member.
 * @param {Array<{source: string, dest: string}>} includes Those of the manifest.
 * @returns {string|undefined} Undefined for a member no include ships.
 */
function repositoryPath(name, includes) {
	const owner = includes.find(({ dest }) => name === dest || name.startsWith(`${dest}/`));
	return owner && owner.source + name.slice(owner.dest.length);
}

/**
 * The members of a bundle, each with the bytes an installation has.
 * @param {Array<{name: string, data: Buffer}>} members Those of the archive.
 * @param {object} manifest Parsed windows_bundle_manifest.json.
 * @returns {Array<{name: string, data: Buffer}>} In the same order.
 */
function restoreKeys(members, manifest) {
	const rule = manifest.key_template;
	if (!rule) return members;
	const placed = members.map((member) => repositoryPath(member.name, manifest.include) ?? '');
	const isTemplate = globToRegExp(rule.template);
	const globs = rule.globs.map(globToRegExp);
	const templates = members.filter((_, at) => isTemplate.test(placed[at]));
	const isKeyless = (at) =>
		!isTemplate.test(placed[at]) && globs.some((glob) => glob.test(placed[at]));
	return members.map((member, at) => {
		if (!isKeyless(at)) return member;
		if (templates.length !== 1)
			throw new Error(
				`${member.name}: its keys are in one shipped template, not ${templates.length}.`
			);
		const text = withKeys(templates[0].data.toString('utf8'), member.data.toString('utf8'));
		try {
			JSON.parse(text);
		} catch (error) {
			throw new Error(`${member.name} is not JSON once its keys are back: ${error.message}`, {
				cause: error
			});
		}
		return { name: member.name, data: Buffer.from(text, 'utf8') };
	});
}

module.exports = { withKeys, restoreKeys };
