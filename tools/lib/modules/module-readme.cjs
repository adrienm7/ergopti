// tools/lib/modules/module-readme.cjs

/**
 * ==============================================================================
 * MODULE: Module README Template
 * DESCRIPTION:
 * The one README template of every module (discoverability item 3,
 * the module-readme.md template of the docs) and the check that a module README keeps
 * its sections: purpose, public API, data, tests and « how to add… » recipes.
 *
 * FEATURES & RATIONALE:
 * 1. The template is the source: the required sections are its level-two
 *    headings, read from the file, so a section added to the template is
 *    required everywhere at once and never listed twice.
 * 2. Order matters: a reader finds the same section at the same place in
 *    every module, so the headings must appear in the template's order.
 * 3. The scaffold renders the same template with the module's values.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const repoPaths = require('../repo-paths.cjs');

/** The README template, beside the other documentation. */
const TEMPLATE_REL = repoPaths.rel('docs', 'templates/module-readme.md');

/**
 * Reads the README template.
 * @returns {string} Its text.
 */
function readTemplate() {
	return fs.readFileSync(repoPaths.abs('docs', 'templates/module-readme.md'), 'utf8');
}

/**
 * Lists the level-two headings of a Markdown text, outside code fences.
 * @param {string} text Markdown.
 * @returns {string[]} The heading texts, in order.
 */
function headings(text) {
	const found = [];
	let fenced = false;
	for (const line of text.split('\n')) {
		if (/^(```|~~~)/.test(line)) fenced = !fenced;
		else if (!fenced && line.startsWith('## ')) found.push(line.slice(3).trim());
	}
	return found;
}

/**
 * Lists the sections every module README must hold.
 * @param {string} [template] The template text.
 * @returns {string[]} The required headings, in order.
 */
function requiredSections(template = readTemplate()) {
	const sections = headings(template);
	if (sections.length === 0) throw new Error(`${TEMPLATE_REL}: the template has no section`);
	return sections;
}

/**
 * Checks a README against the required sections.
 * @param {string} text The README.
 * @param {string[]} sections The required headings.
 * @returns {string[]} The problems, empty when the README conforms.
 */
function checkReadme(text, sections) {
	const present = headings(text);
	const problems = sections
		.filter((s) => !present.includes(s))
		.map((s) => `missing the « ## ${s} » section`);
	const order = present.filter((s) => sections.includes(s));
	if (problems.length === 0 && order.join('\n') !== sections.join('\n'))
		problems.push(`the sections must follow the template order: ${sections.join(', ')}`);
	return problems;
}

/**
 * Renders the template for one module.
 * @param {string} rel The README's repository-relative path, for its header.
 * @param {Record<string, string>} values The {{placeholder}} values.
 * @param {string} [template] The template text.
 * @returns {string} The README.
 */
function renderReadme(rel, values, template = readTemplate()) {
	const body = template.replace(/^<!--[^\n]*-->\n/, `<!-- ${rel} -->\n`);
	return body.replace(/\{\{([a-z]+)\}\}/g, (_, key) => {
		if (!Object.hasOwn(values, key)) throw new Error(`${TEMPLATE_REL}: no value for {{${key}}}`);
		return values[key];
	});
}

module.exports = Object.freeze({
	TEMPLATE_REL,
	readTemplate,
	headings,
	requiredSections,
	checkReadme,
	renderReadme
});
