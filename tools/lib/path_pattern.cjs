// tools/lib/path_pattern.cjs

/**
 * ==============================================================================
 * MODULE: Regular Expressions That Hold A Repository Path
 * DESCRIPTION:
 * Writes a regular expression whose folders are named by id, as every other text
 * of the repository names them:
 *   matching`^{tools.test}/test-.*\.cjs$`      a folder, read from the manifest
 *   matching.m`^run: node {tools.ci}/x\.cjs$`  the same with the flag m
 *
 * FEATURES & RATIONALE:
 * 1. The text is raw, so a backslash is written once, as in a literal, and a slash
 *    needs none.
 * 2. A folder is matched as text: the dot of ".github" matches a dot alone.
 * 3. An unknown id is refused. A quantifier ({2}) starts with a digit and an escaped
 *    brace is a brace, so neither is taken for one.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('./repo-paths.cjs');

const FLAGS = Object.freeze(['g', 'gm', 'i', 'm', 'u']);
const ID = /(\\?)\{([a-z][\w.]*)\}/g;

/** A folder as the text of a pattern. */
const escaped = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/** The tag that builds a pattern with some flags. */
const tag =
	(flags) =>
	(strings, ...values) =>
		new RegExp(
			String.raw(strings, ...values).replace(ID, (whole, backslash, id) =>
				backslash ? whole : escaped(repoPaths.rel(id))
			),
			flags
		);

/**
 * Builds a regular expression from a raw text whose folders are ids.
 * @type {((strings: TemplateStringsArray, ...values: *[]) => RegExp) &
 *   Record<string, (strings: TemplateStringsArray, ...values: *[]) => RegExp>}
 */
const matching = Object.assign(
	tag(''),
	Object.fromEntries(FLAGS.map((flags) => [flags, tag(flags)]))
);

module.exports = { matching };
