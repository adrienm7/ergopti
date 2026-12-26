// tools/lib/modules/package-example.cjs

/**
 * ==============================================================================
 * MODULE: Package README Example
 * DESCRIPTION:
 * Reads the example a published package's README promises: the first `js`
 * block after the marker `<!-- example -->`, and the `text` block that follows
 * it, which is exactly what the example prints. The tarball gate runs it from
 * the installed package, so the README never shows code that does not work.
 * ==============================================================================
 */

'use strict';

/** The comment a README puts before its tested example. */
const MARKER = '<!-- example -->';

/**
 * Reads the tested example of a README.
 * @param {string} readme The README text.
 * @param {string} [language] The language of the example's block.
 * @returns {{code: string, output: string}} The program and what it prints.
 */
function readExample(readme, language = 'js') {
	const parts = readme.split(MARKER);
	if (parts.length !== 2)
		throw new Error(`a published README has one ${MARKER} marker, found ${parts.length - 1}`);
	const block = `^\\s*\`\`\`${language}\\n([\\s\\S]*?)\`\`\`\\n[\\s\\S]*?\`\`\`text\\n([\\s\\S]*?)\`\`\``;
	const match = new RegExp(block).exec(parts[1]);
	if (!match)
		throw new Error(
			`${MARKER} is followed by a ${language} block, then by a text block with its output`
		);
	return { code: match[1], output: match[2] };
}

module.exports = Object.freeze({ MARKER, readExample });
