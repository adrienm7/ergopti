// tools/ci/publishing/check-package-sizes.cjs

/**
 * ==============================================================================
 * MODULE: Package Size Budgets
 * DESCRIPTION:
 * Prints the size of each built package beside its budget and fails when one is
 * over it. The packaging jobs run it on the files they are about to upload.
 *
 * FEATURES & RATIONALE:
 * 1. A download grows unnoticed: the Linux packages shipped 26 MB of test suites
 *    for weeks, because no job looked at their size.
 * 2. One manifest, package-size-budgets.json: the packages of each platform, a
 *    recorded size and one margin. A package the job did not build fails too.
 * 3. Every row is printed before the verdict, in the log and in the job summary,
 *    so one run names every package to look at and the size to record.
 *
 * USAGE:  node check-package-sizes.cjs windows|macos|linux
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const Products = require('../../lib/product/products.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const BUDGETS_PATH = path.join(__dirname, 'package-size-budgets.json');
const BYTES_PER_MEGABYTE = 1e6;

/**
 * The packages one platform's job builds.
 * @param {object} budgets The manifest.
 * @param {string} platform windows, macos or linux.
 * @returns {{name: string, file: string, recorded: number}[]}
 * @throws {Error} On an unknown platform or a size that is no byte count.
 */
function platformPackages(budgets, platform) {
	const declared = Object.hasOwn(budgets.platforms, platform) ? budgets.platforms[platform] : null;
	if (!declared) throw new Error(`no packages are declared for the platform ${platform}`);
	const folder = path.join(repoPaths.REPO_ROOT, repoPaths.expand(declared.folder));
	return Object.entries(declared.packages).map(([template, recorded]) => {
		if (!Number.isInteger(recorded) || recorded <= 0)
			throw new Error(`${template}: ${recorded} is no recorded size`);
		const name = template.replace(/\{(\w+)\}/g, (_, field) => Products.name('app', field));
		return { name, file: path.join(folder, name), recorded };
	});
}

/**
 * Judges built packages against their recorded sizes.
 * @param {number} margin Growth allowed over a recorded size, in percent.
 * @param {{name: string, recorded: number, bytes: number}[]} built The weighed packages.
 * @returns {{rows: object[], errors: string[]}} One row per package, and the refusals.
 */
function judge(margin, built) {
	if (!Number.isFinite(margin) || margin < 0)
		throw new Error(`margin_percent is not a percentage: ${margin}`);
	const rows = built.map((one) => ({
		...one,
		budget: Math.floor(one.recorded * (1 + margin / 100))
	}));
	const errors = rows
		.filter((row) => row.bytes > row.budget)
		.map(
			(row) =>
				`${row.name} is ${row.bytes} bytes, ${row.bytes - row.budget} over its budget of ` +
				`${row.budget}: find what grew (package-size-budgets.json says when to record a new size).`
		);
	return { rows, errors };
}

/**
 * The size table as Markdown, readable as text in a log.
 * @param {object[]} rows From judge().
 * @returns {string}
 */
function table(rows) {
	const megabytes = (bytes) => `${(bytes / BYTES_PER_MEGABYTE).toFixed(2)} MB`;
	const change = ({ bytes, recorded }) => `${(((bytes - recorded) / recorded) * 100).toFixed(1)} %`;
	return [
		'| Package | Bytes | Size | Against the recorded size | Budget |',
		'| --- | ---: | ---: | ---: | ---: |',
		...rows.map(
			(row) =>
				`| ${row.name} | ${row.bytes} | ${megabytes(row.bytes)} | ${change(row)} | ${megabytes(row.budget)} |`
		)
	].join('\n');
}

if (require.main === module) {
	if (process.argv.length !== 3) {
		console.error('Usage: check-package-sizes.cjs windows|macos|linux');
		process.exit(2);
	}
	const budgets = JSON.parse(fs.readFileSync(BUDGETS_PATH, 'utf8'));
	const built = platformPackages(budgets, process.argv[2]).map((one) => ({
		...one,
		bytes: fs.statSync(one.file).size
	}));
	const { rows, errors } = judge(budgets.margin_percent, built);
	const text = table(rows);
	console.log(text);
	if (process.env.GITHUB_STEP_SUMMARY)
		fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, `### Package sizes\n\n${text}\n\n`);
	for (const error of errors) console.log(`::error title=Package size::${error}`);
	process.exit(errors.length > 0 ? 1 : 0);
}

module.exports = { BUDGETS_PATH, platformPackages, judge, table };
