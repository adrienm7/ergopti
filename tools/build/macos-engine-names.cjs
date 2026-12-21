// tools/build/macos-engine-names.cjs

/**
 * ==============================================================================
 * MODULE: macOS Embedded Engine Names
 * DESCRIPTION:
 * Lists the edits that make the embedded engine's property lists name the
 * application instead of Hammerspoon. tools/build/build_macos_app.sh converts
 * the engine's Info.plist and every localized InfoPlist.strings to JSON with
 * plutil, pipes it here, and applies each printed « key<TAB>value » line with
 * plutil -replace before the bundle is signed.
 *
 * WHY THIS EXISTS:
 * The build already sets CFBundleName and CFBundleDisplayName of Info.plist,
 * but macOS shows other texts of the engine to the user: the usage
 * descriptions of its permission prompts (NS…UsageDescription), and a
 * localized InfoPlist.strings overrides the Info.plist names in the language
 * it covers. Any of them naming « Hammerspoon » would show a program the user
 * never installed.
 *
 * FEATURES & RATIONALE:
 * 1. Names: CFBundleName and CFBundleDisplayName become the application name.
 * 2. Usage descriptions: every NS…UsageDescription string has « Hammerspoon »
 *    replaced by the application name; the rest of its text is kept.
 * 3. Untouched: NSHumanReadableCopyright keeps « Includes Hammerspoon », which
 *    its MIT licence requires, and every other key keeps its value.
 * 4. Fail fast: a value that one plutil argument line cannot carry (a tab or a
 *    line break), an empty application name or input that is not a JSON
 *    object stops the build.
 * ==============================================================================
 */

'use strict';

const RUNTIME_NAME = /Hammerspoon/g;
const NAME_KEYS = new Set(['CFBundleName', 'CFBundleDisplayName']);
const USAGE_KEY = /^NS[A-Za-z]+UsageDescription$/;

/**
 * The edits that name the application in one property list.
 * @param {Record<string, unknown>} plist The property list, as plutil converts it to JSON.
 * @param {string} appName The application's display name.
 * @returns {Array<[string, string]>} Key and new value, in key order.
 */
function engineNameEdits(plist, appName) {
	if (typeof appName !== 'string' || appName.trim() === '' || /[\t\r\n]/.test(appName))
		throw new Error(`invalid application name: ${JSON.stringify(appName)}`);
	if (plist === null || typeof plist !== 'object' || Array.isArray(plist))
		throw new Error('the property list is not a dictionary');
	const edits = [];
	for (const key of Object.keys(plist).sort()) {
		const value = plist[key];
		if (typeof value !== 'string') continue;
		let next = value;
		if (NAME_KEYS.has(key)) next = appName;
		else if (USAGE_KEY.test(key)) next = value.replace(RUNTIME_NAME, appName);
		if (next === value) continue;
		if (/[\t\r\n]/.test(next) || /[\t\r\n]/.test(key))
			throw new Error(`${key} cannot be written as one plutil argument: ${JSON.stringify(next)}`);
		edits.push([key, next]);
	}
	return edits;
}

module.exports = { engineNameEdits };

if (require.main === module) {
	const appName = process.argv[2];
	if (process.argv.length !== 3) {
		process.stderr.write(
			'Usage: plutil -convert json -o - <plist> | node tools/build/macos-engine-names.cjs <app name>\n'
		);
		process.exit(2);
	}
	let input = '';
	process.stdin.setEncoding('utf8');
	process.stdin.on('data', (chunk) => (input += chunk));
	process.stdin.on('end', () => {
		for (const [key, value] of engineNameEdits(JSON.parse(input), appName))
			process.stdout.write(`${key}\t${value}\n`);
	});
}
