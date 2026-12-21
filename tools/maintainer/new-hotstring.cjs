// tools/maintainer/new-hotstring.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Scaffold
 * DESCRIPTION:
 * `npm run new:hotstring -- <language>/<file> <section> <trigger> <output>
 * [--word] [--auto-expand] [--case-sensitive] [--final-result]` adds one rule
 * to a section of a language pack of the hotstrings catalog
 * (packages/features/hotstrings/catalog/languages/<language>/<file>.toml) and
 * its regression sentence to
 * packages/features/hotstrings/tests/common/unit/catalogue_regression_vectors.json,
 * which test-hotstring-catalogue-regressions.cjs types through the engine.
 *
 * FEATURES & RATIONALE:
 * 1. The rule goes at the end of its section; the pre-commit hook sorts the
 *    section (tools/format_toml.py --hotstrings), as for a rule typed by hand.
 * 2. A rule has no locale key of its own: its section's label already exists
 *    in every locale (menu.hotstrings.<language>_<file>.<section>), so the
 *    scaffold refuses an unknown section instead of inventing a label.
 * 3. Fail fast: an unknown pack or section, a trigger the pack already has,
 *    or an empty output is refused before any file is written.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const toml = require('smol-toml');
const repoPaths = require('../lib/repo-paths.cjs');
const lib = require('./scaffold-lib.cjs');

const PACKAGE = repoPaths.rel('packages');
const CATALOG = `${PACKAGE}/features/hotstrings/catalog/languages`;
const VECTORS_REL = `${PACKAGE}/features/hotstrings/tests/common/unit/catalogue_regression_vectors.json`;
const MAGIC_KEY = '★';
const FLAGS = Object.freeze(['word', 'auto-expand', 'case-sensitive', 'final-result']);

/**
 * Resolves `<language>/<file>` to the pack's path.
 * @param {string} pack The pack, such as french/magickey.
 * @returns {string} The repository-relative TOML path.
 */
function packPath(pack) {
	if (!/^[a-z]+\/[a-z_]+$/.test(String(pack)))
		throw new Error(`pack « ${pack} »: write <language>/<file>, such as french/magickey`);
	return `${CATALOG}/${pack}.toml`;
}

/**
 * Plans the rule and its regression vector.
 * @param {Record<string, string>} texts The pack's and the vectors' texts.
 * @param {{pack: string, section: string, trigger: string, output: string,
 *   flags: Record<string, boolean>}} rule The rule.
 * @returns {Record<string, string>} The changed files.
 */
function plan(texts, rule) {
	const rel = packPath(rule.pack);
	if (!Object.hasOwn(texts, rel)) throw new Error(`no hotstring pack ${rel}`);
	if (typeof rule.trigger !== 'string' || rule.trigger === '') throw new Error('give the trigger');
	if (typeof rule.output !== 'string' || rule.output === '') throw new Error('give the output');
	const parsed = toml.parse(texts[rel]);
	const rules = parsed[rule.section];
	if (!Array.isArray(rules) || !/^[a-z0-9_]+$/.test(rule.section))
		throw new Error(
			`${rel} has no section [[${rule.section}]]; add the section and its label first`
		);
	for (const [name, value] of Object.entries(parsed))
		if (Array.isArray(value) && value.some((table) => Object.hasOwn(table, rule.trigger)))
			throw new Error(`${rel} already has the trigger « ${rule.trigger} » in [[${name}]]`);
	const line = `${JSON.stringify(rule.trigger)} = { output = ${JSON.stringify(rule.output)}, is_word = ${!!rule.flags.word}, auto_expand = ${!!rule.flags['auto-expand']}, is_case_sensitive = ${!!rule.flags['case-sensitive']}, final_result = ${!!rule.flags['final-result']} }`;
	const lines = texts[rel].split('\n');
	const header = lines.indexOf(`[[${rule.section}]]`);
	let end = header + 1;
	while (end < lines.length && !lines[end].startsWith('[')) end++;
	while (end > header + 1 && lines[end - 1].trim() === '') end--;
	lines.splice(end, 0, line);

	const vectors = JSON.parse(texts[VECTORS_REL]);
	const [language, file] = rule.pack.split('/');
	const suffix = rule.trigger.endsWith(MAGIC_KEY) ? '' : ' ';
	const slug = rule.trigger.replace(/[^A-Za-z0-9]+/g, '-').replace(/^-|-$/g, '') || 'rule';
	const id = `${rule.section.replace(/_/g, '-')}-${slug}`;
	if (vectors.vectors.some((v) => v.id === id)) throw new Error(`vector id ${id} already exists`);
	const vector = {
		id,
		typed: `${rule.trigger}${suffix}`,
		expected: `${rule.output}${suffix}`,
		sections: [`${language}_${file}.${rule.section}`]
	};
	// Inserted as text before the list's end, so the other vectors keep their
	// hand-chosen layout (a re-serialised file would expand every one).
	const text = texts[VECTORS_REL];
	const close = text.lastIndexOf('\n\t]');
	const body = text.slice(0, close).trimEnd();
	if (close === -1 || !body.endsWith('}'))
		throw new Error(`${VECTORS_REL}: the end of the vectors list was not found`);
	const nextVectors = `${body},\n\t\t${JSON.stringify(vector)}${text.slice(close)}`;
	const reread = JSON.parse(nextVectors);
	if (
		JSON.stringify(reread.vectors.at(-1)) !== JSON.stringify(vector) ||
		reread.vectors.length !== vectors.vectors.length + 1
	)
		throw new Error(`${VECTORS_REL}: the vector was not appended to the vectors list`);
	return {
		[rel]: lines.join('\n'),
		[VECTORS_REL]: nextVectors
	};
}

async function main() {
	const { options, words } = lib.parseArgs(process.argv.slice(2), FLAGS);
	if (words.length !== 4)
		throw new Error(
			'usage: npm run new:hotstring -- <language>/<file> <section> <trigger> <output> [--word] [--auto-expand] [--case-sensitive] [--final-result]'
		);
	const [pack, section, trigger, output] = words;
	const root = repoPaths.REPO_ROOT;
	const files = plan(lib.readTexts(root, [packPath(pack), VECTORS_REL]), {
		pack,
		section,
		trigger,
		output,
		flags: options
	});
	await lib.writeFiles(root, files);
	for (const rel of Object.keys(files)) console.log(`  ${rel}`);
	console.log(
		'Check the regression sentence, then run npm run gen and npm run test:hotstring-catalogue-regressions.'
	);
}

if (require.main === module) lib.run('new:hotstring', main);

module.exports = { plan, packPath, VECTORS_REL };
