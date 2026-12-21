// tools/test/test-wpm-child-fixture-canon.cjs

/**
 * ==============================================================================
 * MODULE: WPM Child Fixture Canon
 * DESCRIPTION:
 * A Windows test child that boots on the private shared root of
 * `_MBPT_StageAssets` and calls `WPMWidget_LoadSharedConst` reads the WPM
 * canon and the timing registry from that root. The parent test must stage
 * both files there, and the child must load the timing registry first.
 *
 * ROOT CAUSE ENCODED:
 * The native graph toggle child gained a `WPMWidget_LoadSharedConst()` call so
 * the pill could read its edit bounds, but its private root held neither
 * `metrics\data\wpm_widget\constants.toml` nor the timing registry. The loader
 * returned false on Windows CI and all five modes failed on "the WPM canon must
 * load"; no Linux gate runs AutoHotkey, so only a source contract can see it.
 * The first repair then called TimingsLoadShared without including its owner,
 * so every mode failed on an unset name; the parent must name that owner too.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');

const repoPaths = require('../lib/repo-paths.cjs');

// The Windows driver's anchor, found by its role so its product name stays out.
const WINDOWS_DRIVER_ID = Object.keys(repoPaths.manifest.anchors).find((id) =>
	id.endsWith('.windows')
);
const ROOT = repoPaths.REPO_ROOT;
const TESTS = repoPaths.abs(WINDOWS_DRIVER_ID, 'tests');
const FIXTURES = path.join(TESTS, 'fixtures');
const CANON_FILES = [
	'core\\timing\\data\\constants.toml',
	'metrics\\data\\wpm_widget\\constants.toml'
];

/**
 * Lists every .ahk file under a folder.
 * @param {string} dir The folder to walk.
 * @returns {string[]} Absolute paths.
 */
function listAhk(dir) {
	const out = [];
	for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
		const full = path.join(dir, entry.name);
		if (entry.isDirectory()) out.push(...listAhk(full));
		else if (entry.name.endsWith('.ahk')) out.push(full);
	}
	return out;
}

/**
 * Returns the source of the parents that include a fixture by its tests-relative path.
 * @param {string} relative The fixture path relative to tests/, backslash separated.
 * @param {string[]} files Every test .ahk file.
 * @returns {{file: string, text: string}[]}
 */
function parentsOf(relative, files) {
	return files
		.filter((file) => !file.startsWith(FIXTURES))
		.map((file) => ({ file, text: fs.readFileSync(file, 'utf8') }))
		.filter(({ text }) => text.includes(relative));
}

const failures = [];
const testFiles = listAhk(TESTS);
let checked = 0;
for (const fixture of listAhk(FIXTURES)) {
	const body = fs.readFileSync(fixture, 'utf8');
	const loadAt = body.indexOf('WPMWidget_LoadSharedConst(');
	if (loadAt < 0) continue;
	const relative = path.relative(TESTS, fixture).split(path.sep).join('\\');
	for (const parent of parentsOf(relative, testFiles)) {
		if (!parent.text.includes('_MBPT_StageAssets(')) continue;
		checked += 1;
		const name = path.relative(ROOT, parent.file).split(path.sep).join('/');
		for (const canon of CANON_FILES)
			if (!parent.text.includes(`"${canon}"`))
				failures.push(`${name} must stage ${canon} under the private shared root of ${relative}`);
		const timingAt = body.indexOf('TimingsLoadShared(');
		if (timingAt < 0 || timingAt > loadAt)
			failures.push(`${relative} must call TimingsLoadShared() before WPMWidget_LoadSharedConst()`);
		// The child source holds only the owners the parent names; an absent
		// reader is an unset name, which AutoHotkey reports only at run time.
		if (!parent.text.includes('"TimingsLoadShared"'))
			failures.push(`${name} must include the TimingsLoadShared owner in the child of ${relative}`);
	}
}

if (!checked)
	failures.push(
		'no private-root child calls WPMWidget_LoadSharedConst: the contract lost its subject'
	);
if (failures.length) {
	for (const failure of failures) console.error(`FAIL ${failure}`);
	process.exit(1);
}
console.log(`PASS ${checked} private-root WPM child(ren) stage and load the canon`);
