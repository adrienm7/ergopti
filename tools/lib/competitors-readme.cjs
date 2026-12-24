// tools/lib/competitors-readme.cjs

/**
 * ==============================================================================
 * MODULE: Competitors README Section
 * DESCRIPTION:
 * Writes the Competitors section of a module's README from its competitors.json
 * (competitors.cjs), in English or with the words of another language, which
 * competitors-translation.cjs gives.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { COMPETITORS_FILE, PLATFORM_NAMES } = require('./competitors.cjs');
const repoPaths = require('./repo-paths.cjs');

/** The markers around the generated Competitors section of a README. */
const README_BEGIN = '<!-- competitors:begin (generated from competitors.json) -->';
const README_END = '<!-- competitors:end -->';

/** The command that rewrites every README section. */
const REGENERATE = `node ${repoPaths.rel('tools.codegen', 'codegen-competitors-readme.cjs')}`;

/** The words of a Competitors section around the facts, in English; a translation has the same. */
const SECTION_WORDS = Object.freeze({
	intro: `Facts, sources and dates live in [competitors.json](competitors.json); edit it, then\nrun \`${REGENERATE}\`.`,
	compared: (version, day) => `compared with ${version} on ${day}`,
	platforms: PLATFORM_NAMES,
	licences: Object.freeze({}),
	noLicence: 'licence not stated',
	shared: 'Shared facts:',
	better: 'Does better:',
	taken: 'Taken:',
	difference: 'Deliberate difference:',
	colon: ':',
	semicolon: ';',
	say: (text) => text
});

/**
 * States a product's licence and price as far as they are known.
 * @param {object} product The product block.
 * @param {typeof SECTION_WORDS} words The words of the section's language.
 * @returns {string} The licence, then the price when stated.
 */
function terms(product, words) {
	const licence = product.licence
		? (words.licences[product.licence] ?? product.licence)
		: words.noLicence;
	return product.price ? `${licence}, ${words.say(product.price)}` : licence;
}

/**
 * Renders the Competitors section of one module's README.
 * @param {ReturnType<typeof validateCompetitors>[number]} module The module's file.
 * @param {Map<string, object>} byId The product blocks by id.
 * @param {typeof SECTION_WORDS} [words] The words of its language; English when omitted.
 * @returns {string} The Markdown between the markers, markers included.
 */
function renderReadmeSection(module, byId, words = SECTION_WORDS) {
	const { say } = words;
	const lines = [README_BEGIN, '', words.intro, ''];
	for (const entry of module.file.competitors) {
		const p = byId.get(entry.id);
		const platforms = p.platforms
			.map((k) => {
				if (!Object.hasOwn(PLATFORM_NAMES, k))
					throw new Error(`renderReadmeSection: platform « ${k} » has no display name`);
				return words.platforms[k];
			})
			.join(', ');
		lines.push(
			`- **[${p.name}](${p.url})**, ${words.compared(say(p.version), p.checked)} (${platforms}${words.semicolon} ${terms(p, words)}).`
		);
		if (entry.summary) lines.push(`  - ${say(entry.summary)}`);
		if (entry.product_ref !== undefined)
			lines.push(
				`  ${words.shared} [${entry.product_ref}](${path.posix.relative(module.dir, entry.product_ref)}/${COMPETITORS_FILE}).`
			);
		for (const r of p.references || [])
			lines.push(`  - [${say(r.label)}](${r.url})${r.why ? `${words.colon} ${say(r.why)}` : ''}`);
		for (const b of entry.better) lines.push(`  - ${words.better} ${say(b)}`);
		for (const t of entry.taken)
			lines.push(`  - ${words.taken} ${say(t.what)} (${t.ref.replace(':', ' ')})`);
		for (const d of entry.differences) lines.push(`  - ${words.difference} ${say(d)}`);
		if (entry.notes) lines.push(`  - ${say(entry.notes)}`);
	}
	lines.push('', README_END);
	return lines.join('\n');
}

/**
 * Replaces the generated section of a README, which must hold the markers once.
 * @param {string} readme The README text.
 * @param {string} section The rendered section.
 * @returns {string} The README with the section replaced.
 * @throws {Error} When the markers are missing or repeated.
 */
function replaceReadmeSection(readme, section) {
	const begin = readme.indexOf(README_BEGIN);
	const end = readme.indexOf(README_END);
	if (
		begin < 0 ||
		end < begin ||
		readme.indexOf(README_BEGIN, begin + 1) >= 0 ||
		readme.indexOf(README_END, end + 1) >= 0
	)
		throw new Error(`the README must hold « ${README_BEGIN} » … « ${README_END} » exactly once`);
	return readme.slice(0, begin) + section + readme.slice(end + README_END.length);
}

module.exports = Object.freeze({
	README_BEGIN,
	README_END,
	REGENERATE,
	renderReadmeSection,
	replaceReadmeSection
});
