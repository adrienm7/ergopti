// tools/test/lib/mutation-web-load.cjs

/**
 * ==============================================================================
 * MODULE: Web Feature Loader for Mutation Tests
 * DESCRIPTION:
 * Loads the real modules of a web feature package, either in place or as a
 * copy beside altered generated data, so the load-time guards and the branches
 * the shipped data never takes can be exercised on the real code.
 *
 * FEATURES & RATIONALE:
 * 1. The copy holds the real source files byte for byte; only the generated
 *    data module differs, and it starts from the real values.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const repoPaths = require('../../lib/repo-paths.cjs');

// The feature packages sit side by side; the tap-hold one has a path id.
const FEATURES = path.dirname(repoPaths.abs('tap_hold.package'));
const feature = (name, ...segments) => path.join(FEATURES, name, ...segments);

/** Imports one source module of a feature package in place. */
const load = (name, file) => import(pathToFileURL(feature(name, 'src', 'web', file)).href);

/** A mutable copy of the exports of one generated data module. */
async function generated(name, file) {
	const url = pathToFileURL(feature(name, '_generated', 'web', file)).href;
	return structuredClone({ ...(await import(url)) });
}

/**
 * Imports a source module from a scratch copy whose generated data is `exports`.
 * @param {object} t The node:test context, which removes the copy.
 * @param {{feature: string, files: string[], data: string, exports: object,
 *   extra?: string[]}} spec `files` are copied sources, the first one imported;
 *   `extra` are generated modules copied unchanged.
 * @returns {Promise<object>} The module namespace.
 */
function loadWithData(t, spec) {
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'mutation-web-'));
	t.after(() => fs.rmSync(scratch, { recursive: true, force: true }));
	const sources = path.join(scratch, 'src', 'web');
	const data = path.join(scratch, '_generated', 'web');
	fs.mkdirSync(sources, { recursive: true });
	fs.mkdirSync(data, { recursive: true });
	fs.writeFileSync(path.join(scratch, 'package.json'), '{"type":"module"}\n');
	for (const file of spec.files)
		fs.copyFileSync(feature(spec.feature, 'src', 'web', file), path.join(sources, file));
	for (const file of spec.extra || [])
		fs.copyFileSync(feature(spec.feature, '_generated', 'web', file), path.join(data, file));
	const module = Object.entries(spec.exports)
		.map(([key, value]) => `export const ${key} = ${JSON.stringify(value)};`)
		.join('\n');
	fs.writeFileSync(path.join(data, spec.data), module);
	return import(pathToFileURL(path.join(sources, spec.files[0])).href);
}

module.exports = { load, generated, loadWithData };
