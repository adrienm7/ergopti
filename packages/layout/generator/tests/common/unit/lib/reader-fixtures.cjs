// packages/layout/generator/tests/common/unit/lib/reader-fixtures.cjs

/**
 * ==============================================================================
 * MODULE: Layout DLL Reader Fixtures
 * DESCRIPTION:
 * What the tests of the layout DLL reader share: images built by hand
 * (reader-builder.cjs) from small layouts (reader-layouts.cjs), and the
 * assertions on what the reader gives or refuses. Reads run under a time limit:
 * a loop that no longer ends fails its test instead of blocking the suite.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { readDll, parsePe, DllError } = require('../../../../src/common/kbd-dll/reader.cjs');
const { build } = require('./reader-builder.cjs');
const layouts = require('./reader-layouts.cjs');
const { FLAGS } = require('./reader-pe-parts.cjs');

const READ_LIMIT_MS = 2000;

/** An image of the smallest layout, with some of its tables replaced. */
const small = (changes, options, arch = 'x64') =>
	build(arch, { ...layouts.smallLayout(), ...changes }, options);

const sandbox = vm.createContext({});
const call = new vm.Script('run()');

let endless = false;

/**
 * Runs a read under the time limit, so an endless loop is a plain failure. After
 * one, the next reads fail at once: the whole suite ends within one limit.
 */
function bounded(run) {
	if (endless) throw new Error('not read: an earlier read did not end');
	sandbox.run = run;
	try {
		return call.runInContext(sandbox, { timeout: READ_LIMIT_MS });
	} catch (error) {
		endless = error.code === 'ERR_SCRIPT_EXECUTION_TIMEOUT';
		throw error;
	}
}

const read = (image, options) => bounded(() => readDll(image.bytes, options));
const parse = (image) => bounded(() => parsePe(image.bytes));

/** Asserts the whole error of a refusal, `where` included or absent. */
function refuses(run, reason, where) {
	assert.throws(
		() => bounded(run),
		(error) => {
			assert.equal(
				error.message,
				where === undefined ? `kbd dll: ${reason}` : `kbd dll: ${reason} (${where})`
			);
			assert.ok(error instanceof DllError);
			assert.equal(error.name, 'DllError');
			assert.equal(error.code, 'kbd_dll_invalid');
			assert.equal(error.reason, reason);
			return true;
		}
	);
}

const refused = (image, reason, where, options) =>
	refuses(() => readDll(image.bytes, options), reason, where);

/** The layout the reader gives for the smallest layout with some changes. */
const layoutOf = (changes) => read(small(changes)).layout;

module.exports = {
	...layouts,
	FLAGS,
	build,
	layoutOf,
	parse,
	read,
	refused,
	refuses,
	small
};
