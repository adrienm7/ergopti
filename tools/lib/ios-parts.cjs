// tools/lib/ios-parts.cjs

/**
 * ==============================================================================
 * MODULE: Parts Of The iOS Simulator Suite
 * DESCRIPTION:
 * Cuts the UI tests of the iOS keyboard into parts that need nothing of each
 * other, so that several Macs share them. The workflow names them, and
 * run-simulator.mjs runs one.
 *
 * FEATURES & RATIONALE:
 * 1. The tests are read from their source and dealt one by one: a new test falls
 *    in exactly one part, with no list to keep up to date.
 * 2. An Intel Mac needs three hours for all of them (run 52765549495) and is given
 *    at once: eight share them. The iPad draws more and is slower there: ten of its
 *    tests did not end in 90 minutes (run 52884016559), so it is cut in four. Apple
 *    silicon is scarce, and faster: three.
 * 3. The figures are a part of their own. Their release build, beside a simulator,
 *    was stopped after 30 minutes on that run.
 * 4. The screens shown alone, with no keyboard to open, are one more: they say in
 *    minutes what a page shows and what each of its buttons does.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

/** The simulators, by the name of their part. */
const DEVICES = Object.freeze({ iphone: 'iPhone 17', ipad: 'iPad Air 11-inch (M3)' });
const FIGURES = 'figures';
/** The tests that show one screen at a time, within the app. */
const SCREENS = 'screens';
/** Their bundles, with the folder of each. */
const BUNDLES = Object.freeze({ AppTests: 'app', KeyboardTests: 'keyboard' });
/** What only builds the app with its tests, and types nothing. */
const BUILD = 'build';
/** How many Intel Macs share the tests of each. */
const INTEL_SHARES = Object.freeze({ iphone: 3, ipad: 4 });
/** Those a workflow runs on each kind of Mac. */
const PARTS = Object.freeze({
	apple: [...Object.keys(DEVICES), SCREENS, FIGURES],
	intel: [
		...Object.entries(INTEL_SHARES).flatMap(([device, count]) =>
			Array.from({ length: count }, (_, i) => `${device}-${i + 1}-of-${count}`)
		),
		SCREENS,
		FIGURES
	]
});

/**
 * Reads the name of a part.
 * @param {string} name « iphone », « ipad-2-of-4 », « figures » or « screens ».
 * @returns {{name: string, device: string, type: string, index: number, count: number}|{name: string, device: null}}
 *   Which share of the tests it runs, on which simulator; no device for the figures and the screens, which choose theirs.
 * @throws When no part has this name.
 */
function readPart(name) {
	if (name === FIGURES || name === SCREENS) return { name, device: null };
	const [, device, index = '1', count = '1'] = /^([a-z]+)(?:-(\d+)-of-(\d+))?$/.exec(name) ?? [];
	const part = { name, device, type: DEVICES[device], index: Number(index), count: Number(count) };
	if (!part.type || part.index < 1 || part.index > part.count)
		throw new Error(`no part « ${name} »: ${Object.values(PARTS).flat().join(', ')}`);
	return part;
}

/**
 * Reads what a run is asked.
 * @param {string[]} names The parts, all those of an Apple Mac without one, or « build » alone.
 * @returns {{parts: object[], builds: boolean}} What readPart() gives of each, none to build alone, and whether the app
 *   to try is built.
 */
function readRun(names) {
	const isBuild = names.length === 1 && names[0] === BUILD;
	const parts = isBuild ? [] : (names.length > 0 ? names : PARTS.apple).map(readPart);
	return { parts, builds: isBuild || parts.some(({ device }) => device) };
}

/**
 * Reads the names of the UI tests.
 * @param {string} swift The source of their class.
 * @returns {string[]} In the order of the source.
 */
const testsOf = (swift) => [...swift.matchAll(/^\tfunc (test\w+)\(\)/gm)].map(([, name]) => name);

/** The tests of one part: every count-th one, so that long neighbors do not fall together. */
const shareOf = (tests, { index, count }) => tests.filter((_, i) => i % count === index - 1);

/**
 * Reads the tests that show one screen at a time.
 * @param {string} folder Where they are, one folder for each bundle.
 * @returns {string[]} « ClipPageTests testListsTheCopies », as Xcode writes them once they passed.
 */
const screenTestsOf = (folder) =>
	Object.values(BUNDLES).flatMap((name) =>
		fs
			.readdirSync(path.join(folder, name))
			.filter((file) => file.endsWith('Tests.swift'))
			.flatMap((file) => {
				const swift = fs.readFileSync(path.join(folder, name, file), 'utf8');
				return testsOf(swift).map((test) => `${path.basename(file, '.swift')} ${test}`);
			})
	);

module.exports = Object.freeze({
	BUILD,
	BUNDLES,
	DEVICES,
	FIGURES,
	PARTS,
	SCREENS,
	readPart,
	readRun,
	screenTestsOf,
	shareOf,
	testsOf
});
