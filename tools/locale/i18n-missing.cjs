// tools/locale/i18n-missing.cjs

/**
 * ==============================================================================
 * MODULE: Missing Translations Report
 * DESCRIPTION:
 * `npm run i18n:missing` prints the translator's work list of the shared
 * catalogue (the locales/ of the i18n package): per locale, the keys en.json
 * has and the locale lacks, the empty values, the values still equal to the
 * English source that the allowlist does not cover, or covers only as a pending
 * translation (what new:locale-key writes). Placeholder drift is not
 * reported: test-locale-catalogue-complete.cjs records why that rule was
 * measured and rejected (a correct translation may drop a %s).
 *
 * FEATURES & RATIONALE:
 * 1. Read-only, one source: it reads the package catalogue (never the
 *    generated mount) and the identical-to-English allowlist the shrink-only
 *    gate (test-locale-catalogue-complete.cjs) owns, after filling the
 *    product-name placeholders as the drivers do.
 * 2. `--locale <code>` lists that locale's keys with the English text;
 *    `--json` prints the whole report for a translation platform; `--strict`
 *    exits 1 when anything is left, for a pre-release check.
 * 3. Pure core: missingTranslations() takes the catalogues, so the gate
 *    proves each category on planted input.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { fillCatalogue } = require('../lib/product/products.cjs');
const { PENDING } = require('../maintainer/scaffold-lib.cjs');

const ROOT = repoPaths.REPO_ROOT;
const LOCALES_REL = path.posix.join(repoPaths.rel('i18n.package'), 'locales');
const ALLOWLIST_REL = repoPaths.rel(
	'tools.lint',
	'baselines/locale-identical-to-english-allowlist.json'
);
const REFERENCE = 'en';
const META_PREFIX = '_meta.';
const CATEGORIES = Object.freeze(['absent', 'empty', 'untranslated']);
/**
 * Builds the work list of every locale.
 * @param {Map<string, Record<string, string>>} catalogues Locale code to catalogue.
 * @param {Record<string, {reason?: string, locales: string|string[]}>} allow The allowlist entries.
 * @returns {Record<string, Record<string, string[]>>} Locale to category to keys.
 */
function missingTranslations(catalogues, allow) {
	const reference = catalogues.get(REFERENCE);
	if (!reference) throw new Error(`no ${REFERENCE} catalogue`);
	// A pending entry keeps the shrink-only gate green; it is still work for a translator.
	const listed = (key, code) => {
		const entry = allow[key];
		return (
			entry !== undefined &&
			entry.reason !== PENDING &&
			(entry.locales === '*' || entry.locales.includes(code))
		);
	};
	const report = {};
	for (const [code, catalogue] of catalogues) {
		if (code === REFERENCE) continue;
		const found = Object.fromEntries(CATEGORIES.map((category) => [category, []]));
		for (const [key, english] of Object.entries(reference)) {
			if (key.startsWith(META_PREFIX)) continue;
			if (!Object.hasOwn(catalogue, key)) found.absent.push(key);
			else if (catalogue[key] === '') found.empty.push(key);
			else if (catalogue[key] === english && !listed(key, code)) found.untranslated.push(key);
		}
		report[code] = found;
	}
	return report;
}

/**
 * Reads the catalogues and the allowlist from a repository root.
 * @param {string} root The repository root.
 * @returns {{catalogues: Map<string, Record<string, string>>, allow: object}} The sources.
 */
function readSources(root) {
	const dir = path.join(root, LOCALES_REL);
	const catalogues = new Map();
	for (const file of fs.readdirSync(dir).sort())
		if (file.endsWith('.json'))
			catalogues.set(
				file.slice(0, -'.json'.length),
				fillCatalogue(JSON.parse(fs.readFileSync(path.join(dir, file), 'utf8')))
			);
	const allow = JSON.parse(fs.readFileSync(path.join(root, ALLOWLIST_REL), 'utf8')).entries;
	return { catalogues, allow };
}

/**
 * Runs the report from the command line.
 * @param {string[]} argv The arguments.
 * @returns {number} The exit status.
 */
function main(argv) {
	const { catalogues, allow } = readSources(ROOT);
	const report = missingTranslations(catalogues, allow);
	const total = (found) => CATEGORIES.reduce((sum, category) => sum + found[category].length, 0);
	const left = Object.values(report).reduce((sum, found) => sum + total(found), 0);
	const localeIndex = argv.indexOf('--locale');
	if (argv.includes('--json')) console.log(JSON.stringify(report, null, '\t'));
	else if (localeIndex !== -1) {
		const code = argv[localeIndex + 1];
		if (!Object.hasOwn(report, code)) {
			console.error(`i18n:missing: unknown locale « ${code} » (${Object.keys(report).join(' ')})`);
			return 2;
		}
		const english = catalogues.get(REFERENCE);
		for (const category of CATEGORIES)
			for (const key of report[code][category])
				console.log(`${category}\t${key}\t${JSON.stringify(english[key])}`);
	} else {
		console.log(`locale  ${CATEGORIES.map((c) => c.padStart(12)).join('  ')}`);
		for (const [code, found] of Object.entries(report))
			console.log(
				`${code.padEnd(6)}  ${CATEGORIES.map((c) => String(found[c].length).padStart(12)).join('  ')}`
			);
		console.log(
			left === 0
				? 'i18n:missing: every locale is complete.'
				: `i18n:missing: ${left} value(s) left; --locale <code> lists them.`
		);
	}
	return argv.includes('--strict') && left > 0 ? 1 : 0;
}

if (require.main === module) process.exitCode = main(process.argv.slice(2));

module.exports = { missingTranslations, readSources, CATEGORIES, LOCALES_REL };
