// packages/features/hotstrings/tests/web/unit/repo.js

/**
 * ==============================================================================
 * MODULE: Hotstrings Web Test Paths
 * DESCRIPTION:
 * Where the web tests read the shipped projection, the shared corpus and
 * @ergopti/hotstrings-web, resolved through manifest/paths.json
 * (tools/lib/repo-paths.cjs) so a folder move needs no edit here.
 *
 * FEATURES & RATIONALE:
 * 1. The corpus is read from apps/ergoptia/_shared/tests/corpus/hotstrings/,
 *    the folder every driver suite replays.
 * 2. @ergopti/hotstrings-web is imported from its TypeScript sources: Node
 *    22.18 and later strip their types, and matcher.ts, undo.ts and
 *    placeholders.ts import no value from a sibling, so they load one by one
 *    (its index.ts does not: its `./toml.js` specifiers need a bundler).
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath, pathToFileURL } from 'node:url';

// A file every checkout holds: walking up to it finds the root at any depth,
// so this file names no fixed climb (tools/test/test-repo-path-literals.cjs).
const MARKER = path.join('manifest', 'paths.json');

/**
 * The repository root.
 * @returns {string}
 * @throws {Error} When no parent folder holds the marker.
 */
function repositoryRoot() {
	let directory = path.dirname(fileURLToPath(import.meta.url));
	while (!fs.existsSync(path.join(directory, MARKER))) {
		const parent = path.dirname(directory);
		if (parent === directory) throw new Error(`no repository above ${directory}`);
		directory = parent;
	}
	return directory;
}

// Anchored at the root package.json, so its `#paths` import names the resolver.
const require = createRequire(path.join(repositoryRoot(), 'package.json'));
const repoPaths = require('#paths');

/** The generator, as CommonJS. */
export const generator = require(repoPaths.abs('tools.build', 'gen-hotstrings-web-catalogue.cjs'));

/** The projection folder. */
export const CATALOGUE_DIR = generator.OUT_DIR;

/**
 * Reads a JSON file of the projection.
 * @param {string} name - File name beside index.json.
 * @returns {object}
 */
export function readCatalogueFile(name) {
	return JSON.parse(fs.readFileSync(path.join(CATALOGUE_DIR, name), 'utf8'));
}

/**
 * Reads a file of the shared hotstring corpus.
 * @param {string} name - File name in tests/corpus/hotstrings/.
 * @returns {object}
 */
export function readCorpus(name) {
	return JSON.parse(
		fs.readFileSync(repoPaths.abs('ergoptia.shared', 'tests', 'corpus', 'hotstrings', name), 'utf8')
	);
}

/** The feature manifest's path, for an independent read of the defaults. */
export const MANIFEST_PATH = repoPaths.abs(
	'ergoptia.shared',
	'settings',
	'data',
	'features',
	'manifest.toml'
);

/**
 * Imports one source module of @ergopti/hotstrings-web.
 * @param {string} name - matcher, undo or placeholders.
 * @returns {Promise<object>}
 */
export function importHotstringsWeb(name) {
	return import(pathToFileURL(repoPaths.abs('hotstrings_web', 'src', 'web', `${name}.ts`)).href);
}
