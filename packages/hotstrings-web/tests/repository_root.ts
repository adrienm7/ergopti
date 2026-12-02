// packages/hotstrings-web/tests/repository_root.ts

/**
 * Locates the repository from a test, for the fixtures the package does not
 * own (Ergopti's shared hotstring corpus and its demo extension).
 *
 * The package normally sits at `<repository>/packages/hotstrings-web`, so a
 * fixed `../../../` reaches the root. Mutation testing copies the package into
 * `.stryker-tmp/sandbox-*`, where that fixed depth is wrong; the sandbox still
 * lives inside the repository, so walking up to a repository marker finds the
 * same fixtures there.
 */

import { existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

/** A file every checkout of the repository holds, used to recognise its root. */
const MARKER = join(
	'static',
	'ergopti_plus',
	'_shared',
	'tests',
	'corpus',
	'hotstrings',
	'vectors.json'
);

/**
 * The repository root as a directory URL, usable as a base with `new URL()`.
 * @throws When no parent directory holds the marker.
 */
export function repositoryRoot(): URL {
	let directory = dirname(fileURLToPath(import.meta.url));
	for (;;) {
		if (existsSync(join(directory, MARKER))) return pathToFileURL(`${directory}/`);
		const parent = dirname(directory);
		if (parent === directory) {
			throw new Error(`repository root not found above ${fileURLToPath(import.meta.url)}`);
		}
		directory = parent;
	}
}
