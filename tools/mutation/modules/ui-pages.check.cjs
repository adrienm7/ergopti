// tools/mutation/modules/ui-pages.check.cjs

/**
 * ==============================================================================
 * MODULE: ui-pages Mutation Verdict
 * DESCRIPTION:
 * Judges the reports of ui-pages.stryker.mjs: every mutant is killed or listed
 * in ui-pages.equivalents.json with the reason nothing can observe it.
 *
 * FEATURES & RATIONALE:
 * 1. An entry names its mutant by the source line's text, not its number, so an
 *    edit elsewhere in the file does not move it.
 * 2. An entry matching no surviving mutant fails too, so the list never hides a
 *    test that came later.
 *
 * USAGE:
 *   node <this file> <folder of the groups' JSON reports>
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const SHARED_PAGES = /^.*?_shared\/ui\//;
const KEYS = ['file', 'source', 'mutator', 'replacement'];
const SURVIVED = ['Survived', 'NoCoverage'];

const key = (entry) => JSON.stringify(KEYS.map((name) => entry[name]));

/** The surviving mutants of one report, named as the list names them. */
function survivorsOf(report) {
	return Object.entries(report.files).flatMap(([file, { source, mutants }]) => {
		const lines = source.split('\n');
		return mutants
			.filter((mutant) => SURVIVED.includes(mutant.status))
			.map((mutant) => ({
				file: file.replace(SHARED_PAGES, ''),
				source: lines[mutant.location.start.line - 1].trim(),
				mutator: mutant.mutatorName,
				replacement: mutant.replacement ?? ''
			}));
	});
}

/**
 * Compares the reports with the list.
 * @param {object[]} reports Stryker's JSON reports.
 * @param {Array<object>} equivalents Entries of the list, each with its reason.
 * @returns {{unlisted: object[], stale: object[]}} What fails the lot.
 */
function judge(reports, equivalents) {
	const survivors = reports.flatMap(survivorsOf);
	const listed = new Set(equivalents.map(key));
	const alive = new Set(survivors.map(key));
	const measured = new Set(
		reports.flatMap((report) =>
			Object.keys(report.files).map((file) => file.replace(SHARED_PAGES, ''))
		)
	);
	return {
		unlisted: survivors.filter((survivor) => !listed.has(key(survivor))),
		stale: equivalents.filter((entry) => measured.has(entry.file) && !alive.has(key(entry)))
	};
}

if (require.main === module) {
	const folder = process.argv[2];
	if (!folder) throw new Error('usage: node ui-pages.check.cjs <reports folder>');
	const reports = fs
		.readdirSync(folder)
		.filter((name) => name.endsWith('.json'))
		.map((name) => JSON.parse(fs.readFileSync(path.join(folder, name), 'utf8')));
	if (reports.length === 0) throw new Error(`no report in ${folder}`);
	const list = JSON.parse(
		fs.readFileSync(path.join(__dirname, 'ui-pages.equivalents.json'), 'utf8')
	);
	const { unlisted, stale } = judge(reports, list);
	for (const entry of unlisted) console.error(`SURVIVED ${key(entry)}`);
	for (const entry of stale) console.error(`STALE ${key(entry)}`);
	console.log(`${reports.length} report(s), ${unlisted.length} unlisted, ${stale.length} stale`);
	process.exitCode = unlisted.length + stale.length === 0 ? 0 : 1;
}

module.exports = { judge };
