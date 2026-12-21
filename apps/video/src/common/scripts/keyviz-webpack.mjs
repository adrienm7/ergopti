// apps/video/src/common/scripts/keyviz-webpack.mjs
//
// Resolves @ergopti/keyviz for the film's bundle. The video is a project of
// its own, outside the repository's workspaces, so the package is not in its
// node_modules: each entry its package.json `exports` declares becomes a
// webpack alias of its file, so the film imports keyviz by name, as the site
// does, and a renamed entry needs no edit here. remotion.config.ts (the
// studio) and every bundle() call (renders, stills, posters, GIFs) apply it.

import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { repoPaths } from './repo-paths.mjs';

const PACKAGE = repoPaths.abs('keyviz');
const manifest = JSON.parse(readFileSync(join(PACKAGE, 'package.json'), 'utf8'));

/** Exact-match aliases of the package's entries: « name » and « name/subpath ». */
const ALIASES = Object.fromEntries(
	Object.entries(manifest.exports).map(([entry, file]) => [
		`${entry === '.' ? manifest.name : `${manifest.name}/${entry.slice(2)}`}$`,
		join(PACKAGE, file)
	])
);

/**
 * Adds the keyviz aliases to a Remotion webpack configuration.
 * @param {import('webpack').Configuration} config
 * @returns {import('webpack').Configuration}
 */
export function keyvizWebpack(config) {
	return {
		...config,
		resolve: { ...config.resolve, alias: { ...(config.resolve?.alias ?? {}), ...ALIASES } }
	};
}
