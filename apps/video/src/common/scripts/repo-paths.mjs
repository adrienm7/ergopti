// apps/video/src/common/scripts/repo-paths.mjs
//
// The repository's path resolver (manifest/paths.json) for this independent
// project. It has its own package.json, so `#paths` does not resolve from
// here: a marker walk finds the repository root, and a require anchored at
// the root package.json reads its `#paths` import, the same resolver every
// repository tool uses. A folder move then needs no edit here.

import { existsSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const MANIFEST_REL = 'manifest/paths.json';

/**
 * Walks up from this script to the first folder holding the paths manifest.
 * @returns {string} Absolute repository root.
 */
function findRepoRoot() {
	let dir = dirname(fileURLToPath(import.meta.url));
	for (;;) {
		if (existsSync(join(dir, MANIFEST_REL))) return dir;
		const parent = dirname(dir);
		if (parent === dir)
			throw new Error(`No ${MANIFEST_REL} above ${fileURLToPath(import.meta.url)}.`);
		dir = parent;
	}
}

const rootRequire = createRequire(join(findRepoRoot(), 'package.json'));

/** `{ REPO_ROOT, rel, abs, expand, ids }` of the repository `#paths` resolver. */
export const repoPaths = rootRequire('#paths');

/** The product names of manifest/products.json (`#products`), so no name is typed here. */
export const products = rootRequire('#products');
