// packages/features/hotstrings/web/tests/web/unit/repository_root.ts

/**
 * Locates the repository from a test, for the fixtures the package does not
 * own (Ergopti's shared hotstring corpus and its demo extension).
 *
 * The package normally sits at `<repository>/packages/features/hotstrings/web`,
 * this file three folders below it, so a fixed climb would reach the root.
 * Mutation testing copies the package into `.stryker-tmp/sandbox-*`, where
 * that fixed depth is wrong; the sandbox still lives inside the repository, so
 * walking up to a repository marker finds the same fixtures there.
 */

import { existsSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

/** A file every checkout of the repository holds, used to recognize its root. */
const MARKER = join('manifest', 'paths.json');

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

/** The manifest ids of the repository folders, resolved to repository-relative paths. */
function manifestPaths(): Record<string, string> {
	const manifest = JSON.parse(readFileSync(new URL(MARKER, repositoryRoot()), 'utf8')) as {
		roots: Record<string, string>;
		anchors: Record<string, string>;
	};
	const raw: Record<string, string> = { ...manifest.roots, ...manifest.anchors };
	const resolve = (id: string, chain: string[]): string => {
		const value = raw[id];
		if (value === undefined) throw new Error(`unknown repository path id "${id}"`);
		if (chain.includes(id)) throw new Error(`repository path cycle at "${id}"`);
		return value.replace(/\{([\w.]+)\}/g, (_, ref: string) => resolve(ref, [...chain, id]));
	};
	return Object.fromEntries(Object.keys(raw).map((id) => [id, resolve(id, [])]));
}

/**
 * A repository file or folder as a URL, located from its manifest/paths.json id
 * so a moved folder needs no edit here.
 * @param id A root or anchor id of the paths manifest, such as "docs".
 * @param rest The path below that folder; end it with "/" for a folder base.
 * @throws When the id is unknown.
 */
export function repositoryPath(id: string, rest: string): URL {
	const folder = manifestPaths()[id];
	if (folder === undefined) throw new Error(`unknown repository path id "${id}"`);
	return new URL(`${folder}/${rest}`, repositoryRoot());
}
