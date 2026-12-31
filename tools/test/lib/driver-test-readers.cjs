// tools/test/lib/driver-test-readers.cjs

/**
 * ==============================================================================
 * MODULE: Driver Tests That Read A File
 * DESCRIPTION:
 * Finds the driver tests a changed file concerns though no feature links them: the
 * tests that name it, those whose helper does, those that list its folder, those that
 * read the tooling, those that spell the settings it declares, and the AutoHotkey ones
 * that extract one of its functions by name.
 * verify-change.cjs selects the local suites with it.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { rel } = require('#paths');
const Features = require('./change-features.cjs');
const { createNameSearch } = require('./file-naming.cjs');

const DRIVERS = Object.freeze(['windows', 'macos', 'linux']);

// What the scanning tests of a Lua driver take: 18 s on Linux and 113 s on macOS in
// one process (2026-12-24), beside the other gates and in shards.
const SCANNING_DRIVERS = new Set(['macos', 'linux']);

// A function an AutoHotkey source defines or calls at column zero, and an identifier a
// test holds as a string. A comment that quotes a name extracts nothing.
const AHK_DEFINITION = /^([A-Za-z_]\w*)\(/gm;
const REMOVED_AHK_DEFINITION = /^-([A-Za-z_]\w*)\(/gm;
const AHK_COMMENT_LINE = /^[ \t]*;.*$/gm;
const QUOTED_IDENTIFIER = /(["'])([A-Za-z_]\w*)\1/g;

// Declares every setting: a row stands under the section it is saved in.
const SETTINGS = rel('ergoptia.catalog', 'settings/manifest.toml');
const SETTINGS_SECTION = /^[ +-]\[\[features\.([\w.]+)\]\]/gm;

/** The answer kept under a key, found the first time it is asked. */
function once(answers, key, find) {
	if (!answers.has(key)) answers.set(key, Object.freeze(find()));
	return answers.get(key);
}

class DriverTestReaders {
	/**
	 * @param {{trackedFiles: () => string[], readTracked: (file: string) => string,
	 *   basenameCounts: () => Map<string, number>}} checkout The files of this checkout.
	 */
	constructor(checkout) {
		this.checkout = checkout;
		this.nameSearches = new Map();
		// The test files a driver's runner does not select: the helpers other tests load.
		this.helpers = new Map();
		this.scanning = new Map();
		// What was already answered, by file: a CI plan asks again for each of its parts.
		this.reading = new Map();
		this.tooling = new Map();
		// The AutoHotkey tests by each identifier they hold as a string.
		this.quoting = null;
	}

	/**
	 * The runnable test files of a driver that name a file.
	 * @param {string} driver windows, macos or linux.
	 * @param {string} file Repo-relative path.
	 * @returns {string[]} Test files, in order.
	 */
	runnableNaming(driver, file) {
		if (!this.nameSearches.has(driver)) {
			const tests = this.checkout
				.trackedFiles()
				.filter((one) => Features.isRunnableTest(one, driver));
			this.nameSearches.set(driver, {
				tests,
				naming: createNameSearch(tests.map(this.checkout.readTracked), this.checkout.basenameCounts)
			});
		}
		const { tests, naming } = this.nameSearches.get(driver);
		return naming(file).map((index) => tests[index]);
	}

	/**
	 * The runnable tests of a driver that read a file: those that name it, and
	 * those that load a test helper reading it, however many helpers lie between.
	 * @param {string} driver windows, macos or linux.
	 * @param {string} file Repo-relative path.
	 * @returns {string[]} Test files.
	 */
	testsReading(driver, file) {
		return once(this.reading, `${driver}\0${file}`, () => this.findReading(driver, file));
	}

	findReading(driver, file) {
		if (!this.helpers.has(driver)) {
			const files = Features.driverTestHelpers(this.checkout.trackedFiles(), driver);
			this.helpers.set(driver, {
				files,
				naming: createNameSearch(files.map(this.checkout.readTracked), this.checkout.basenameCounts)
			});
		}
		const helpers = this.helpers.get(driver);
		const reached = new Set([file]);
		const found = new Set();
		// A set grows while it is walked: each helper reached is asked for in turn.
		for (const source of reached) {
			for (const test of this.runnableNaming(driver, source)) found.add(test);
			for (const index of helpers.naming(source)) reached.add(helpers.files[index]);
		}
		return [...found];
	}

	/**
	 * The AutoHotkey tests that name, as a string, a function a source defines: they copy
	 * it into a script of their own (_DriverFuncBody("DeadKey")) or read its body, from any
	 * feature's folder and without naming the file. Moving a line of DeadKey into a new
	 * function turned 17 of them red with this gate green (2026-12-24).
	 * @param {string} file Repo-relative path.
	 * @param {string} [changed] The change's added and removed lines, for the functions it
	 *   deletes.
	 * @returns {string[]} Test files, none for another language or a test.
	 */
	testsExtracting(file, changed = '') {
		if (!file.endsWith('.ahk') || file.includes('/tests/')) return [];
		if (this.quoting === null) {
			this.quoting = new Map();
			for (const test of this.checkout
				.trackedFiles()
				.filter((one) => Features.isRunnableTest(one, 'windows'))) {
				const code = this.checkout.readTracked(test).replace(AHK_COMMENT_LINE, '');
				for (const [, , name] of code.matchAll(QUOTED_IDENTIFIER))
					this.quoting.set(name, (this.quoting.get(name) ?? new Set()).add(test));
			}
		}
		const names = [
			...this.checkout.readTracked(file).matchAll(AHK_DEFINITION),
			...changed.matchAll(REMOVED_AHK_DEFINITION)
		].map(([, name]) => name);
		return [...new Set(names.flatMap((name) => [...(this.quoting.get(name) ?? [])]))];
	}

	/**
	 * The tests that spell the section of a setting whose declaration changed: they write
	 * the file a user has, or expect one, and never name the manifest. A combination given
	 * an action from the start added a row to what a clear of every setting writes, and
	 * the Windows CI alone saw it (2026-12-31).
	 * @param {string} driver windows, macos or linux.
	 * @param {string} file Repo-relative path.
	 * @param {string} changed The changed lines of the file, with their headings.
	 * @returns {string[]} Test files, none for another file than the manifest.
	 */
	testsSpelling(driver, file, changed) {
		if (file !== SETTINGS) return [];
		const sections = new Set([...changed.matchAll(SETTINGS_SECTION)].map(([, section]) => section));
		// A section of one word is a word of the language too: only its heading counts.
		const spellings = [...sections].map((section) =>
			section.includes('.') ? section : `[${section}]`
		);
		return this.checkout
			.trackedFiles()
			.filter(
				(test) =>
					Features.isRunnableTest(test, driver) &&
					spellings.some((spelling) => this.checkout.readTracked(test).includes(spelling))
			);
	}

	/**
	 * The tests of a Lua driver that judge its sources by listing their folders: they
	 * name no file, so no search finds them. One was red on dev after a gate that had
	 * reported 1,090 green files (run 51471683187). The AutoHotkey ones stay with their
	 * feature and with CI, as a process per file makes them minutes under Wine.
	 * @param {string} driver windows, macos or linux.
	 * @returns {string[]} Test files.
	 */
	scanningTests(driver) {
		if (!SCANNING_DRIVERS.has(driver)) return [];
		if (!this.scanning.has(driver))
			this.scanning.set(
				driver,
				this.checkout
					.trackedFiles()
					.filter((file) => file.includes('/tests/meta/') && Features.isRunnableTest(file, driver))
			);
		return this.scanning.get(driver);
	}

	/**
	 * The driver tests that read a file outside the applications: a Lua test reads the
	 * macOS lane's workflow, and only CI ran it (run 51466833904). A comment that tells
	 * how to run a test is no read.
	 * @param {string} file Repo-relative path.
	 * @returns {[string, string[]][]} Test files by driver, none for a document.
	 */
	testsOfTooling(file) {
		return once(this.tooling, file, () => this.findTooling(file));
	}

	findTooling(file) {
		// The catalog is judged as the shared tree: by the features its changed lines name.
		const application = [Features.APP_ROOT, Features.CATALOG_ROOT];
		if (file.endsWith('.md') || application.some((root) => file.startsWith(`${root}/`))) return [];
		const spells = (line) => line.includes(path.basename(file)) && !/^\s*(?:;|--|\*)/.test(line);
		const reads = (test) => this.checkout.readTracked(test).split('\n').some(spells);
		return DRIVERS.map((driver) => [driver, this.testsReading(driver, file).filter(reads)]);
	}
}

module.exports = { DriverTestReaders };
