// apps/ergoptia/src/android/tools/bundletool.cjs

/**
 * ==============================================================================
 * MODULE: Android Bundletool
 * DESCRIPTION:
 * Runs bundletool, the tool of Google that makes the APKs of a phone from an App
 * Bundle: build-bundle.cjs packs with it, type-from-bundle.cjs chooses with it.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const libraries = require('./libraries.cjs');
const { run } = require('./run-tool.cjs');

/** The APKs a store would make of the test build. */
const TEST_APKS = 'test.apks';

/** Runs bundletool. */
function bundletool(args) {
	run('java', [
		...['-cp', libraries.files('bundle').concat(shared()).join(path.delimiter)],
		...['com.android.tools.build.bundletool.BundleToolMain', ...args]
	]);
}

/** The library bundletool needs that the tests have locked already. */
function shared() {
	const files = libraries
		.files('test')
		.filter((file) => /^javax\.inject-/.test(path.basename(file)));
	if (files.length !== 1) throw new Error('libraries.json: javax.inject was expected once');
	return files;
}

module.exports = Object.freeze({ TEST_APKS, bundletool });
