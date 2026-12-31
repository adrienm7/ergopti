// apps/ergoptia/src/android/tools/lint-app.cjs

/**
 * ==============================================================================
 * MODULE: Android Lint
 * DESCRIPTION:
 * Runs the lint of Android, the one of Android Studio, over the app that was just
 * built. Its libraries are under the Apache license and it needs no Google SDK.
 *
 * FEATURES & RATIONALE:
 * 1. An error fails. Each rule keeps at most the warnings of tests/lint.json, which
 *    only shrink: a warning fixed lowers its number with --shrink.
 * 2. It must have read the Java files: with the sources missing it still ends well,
 *    so a run that names no class of ours is refused.
 *
 * USAGE:  npm run test:android runs it; node {ergoptia.android}/tools/lint-app.cjs
 *         --shrink writes what is left after a build.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const libraries = require('./libraries.cjs');
const { UBUNTU_SDK } = require('./build-apk.cjs');
const widgets = require('./make-widgets.cjs');
const { OUT, run } = require('./run-tool.cjs');

const ANDROID = repoPaths.abs('ergoptia.android');
const LEFT = path.join(ANDROID, 'tests', 'lint.json');
/** The Android the code compiles against: the target of the manifest. */
const COMPILE_SDK = 34;
/**
 * Rules that cannot apply here: ViewConstructor is about views named in layout files, and the two others ask for
 * libraries. The app has neither: Reglages takes the gesture of Back from Android itself since version 13.
 */
const OFF = ['ViewConstructor', 'UseRequiresApi', 'GestureBackNavigation'];

/** What the lint reads, in its own project format: every source file by name. */
function project(api) {
	const sources = [
		path.join(ANDROID, 'src', 'keyboard'),
		path.join(OUT, 'gen', 'keyboard'),
		widgets.CLASSES
	].flatMap((folder) => fs.readdirSync(folder).map((name) => path.join(folder, name)));
	return [
		`<project><sdk dir="${UBUNTU_SDK}"/><root dir="${ANDROID}"/>`,
		`<module name="app" android="true" library="false" compile-sdk-version="${COMPILE_SDK}">`,
		`<manifest file="${path.join(OUT, 'AndroidManifest.xml')}"/>`,
		`<resource file="${path.join(OUT, 'res')}"/>`,
		...sources.map((file) => `<src file="${file}"/>`),
		`<classes dir="${path.join(OUT, 'classes')}"/><classpath jar="${api}"/>`,
		'</module></project>'
	].join('\n');
}

/**
 * The findings of a report.
 * @param {string} xml The report of the lint.
 * @returns {{id: string, severity: string, message: string, file: string}[]}
 */
function findings(xml) {
	return xml
		.split('<issue\n')
		.slice(1)
		.map((issue) => {
			const read = (name) => new RegExp(`\\b${name}="([^"]*)"`).exec(issue)?.[1] ?? '';
			return {
				id: read('id'),
				severity: read('severity'),
				message: read('message'),
				file: read('file')
			};
		});
}

/**
 * Judges findings against what is left to fix.
 * @param {ReturnType<typeof findings>} found The findings.
 * @param {Record<string, number>} left The warnings each rule may still have.
 * @returns {string[]} What is refused.
 */
function refused(found, left) {
	const errors = found.filter(({ severity }) => ['Error', 'Fatal'].includes(severity));
	const warnings = found.filter((finding) => !errors.includes(finding));
	const beyond = [...new Set(warnings.map(({ id }) => id))].filter(
		(id) => warnings.filter((finding) => finding.id === id).length > (left[id] ?? 0)
	);
	return [...errors, ...warnings.filter(({ id }) => beyond.includes(id))].map(
		({ id, message, file }) => `${path.basename(file)}: ${message} [${id}]`
	);
}

/** Lints the app that stands in out/. */
function lint(shrink = false) {
	const [api] = libraries.files('api');
	const list = path.join(OUT, 'lint-project.xml');
	const report = path.join(OUT, 'lint.xml');
	fs.writeFileSync(list, project(api));
	fs.rmSync(report, { force: true });
	run('java', [
		...['-cp', libraries.files('lint').join(path.delimiter), 'com.android.tools.lint.Main'],
		...['--quiet', '--disable', OFF.join(','), '--project', list, '--xml', report]
	]);
	const found = findings(fs.readFileSync(report, 'utf8'));
	if (!found.some(({ file }) => file.endsWith('.java')) && !shrink)
		throw new Error('The lint named no Java file: it did not read the sources');
	const left = JSON.parse(fs.readFileSync(LEFT, 'utf8'));
	if (shrink) {
		const counts = {};
		for (const { id } of found) counts[id] = (counts[id] ?? 0) + 1;
		for (const id of Object.keys(left.warnings))
			left.warnings[id] = Math.min(left.warnings[id], counts[id] ?? 0);
		left.warnings = Object.fromEntries(Object.entries(left.warnings).filter(([, count]) => count));
		fs.writeFileSync(LEFT, `${JSON.stringify(left, null, '\t')}\n`);
	}
	const lines = refused(found, left.warnings);
	if (lines.length > 0) throw new Error(`Android lint refuses:\n  ${lines.join('\n  ')}`);
	console.log(`Android lint: no error, ${found.length} known warning(s) left.`);
}

if (require.main === module) libraries.runTool(() => lint(process.argv[2] === '--shrink'));

module.exports = Object.freeze({ findings, lint, refused });
