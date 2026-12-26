// tools/mutation/modules/svelte-site/paths.mjs

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, Paths
 * DESCRIPTION:
 * Where the site is and how a test names one of its files. Everything is
 * resolved from this copy of the repository, so a run inside a Stryker sandbox
 * reads the sandbox's mutated sources.
 * ==============================================================================
 */

import fs from 'node:fs';
import { findPackageJSON } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import repoPaths from '#paths';
import islands from '../../../build/build-site-islands.cjs';

/** The root of this copy of the repository. */
export const ROOT = fs.realpathSync(repoPaths.REPO_ROOT);
/** The site's source folder (SvelteKit's `src`). */
export const SITE = path.join(ROOT, repoPaths.rel('site'));
/** The folder of this harness. */
export const HARNESS = path.dirname(fileURLToPath(import.meta.url));
/** The name the `$app/paths` stand-in gives SvelteKit's router, which its package does not export. */
export const KIT_ROUTING = '#kit-routing';
/** The file that name stands for. */
export const KIT_ROUTING_FILE = path.join(
	path.dirname(findPackageJSON('@sveltejs/kit', import.meta.url)),
	'src',
	'utils',
	'routing.js'
);
/** The files Vite serves by address: its own image and font types, and the site's assetsInclude. */
export const ASSET =
	/\.(?:png|jpe?g|gif|svg|ico|webp|avif|woff2?|ttf|otf|mp4|webm|zip|toml|keylayout|kbe|exe|ahk)$/;
/** The folder of the site's package.json, whose imports leave it: Vite follows them, Node refuses. */
const PACKAGE = path.dirname(findPackageJSON('.', path.join(SITE, 'app.html')));
/** The folders and packages the site's files name with a `#` or a build alias. */
const ALIASES = Object.entries({
	...Object.fromEntries(
		Object.entries(JSON.parse(fs.readFileSync(path.join(PACKAGE, 'package.json'), 'utf8')).imports)
			// A target that names a package is Node's to resolve.
			.filter(([, target]) => target.startsWith('./'))
			.map(([name, target]) => [
				name.replace(/\/\*$/, ''),
				path.join(PACKAGE, target.replace(/\/\*$/, ''))
			])
	),
	...islands.aliases()
});

/**
 * Splits a specifier into its file part and its query.
 * @param {string} specifier For example `./a.html?raw`.
 * @returns {[string, string]} The file part, and the query with its `?`, or ''.
 */
export function splitQuery(specifier) {
	const at = specifier.indexOf('?');
	return at < 0 ? [specifier, ''] : [specifier.slice(0, at), specifier.slice(at)];
}

/**
 * Whether a file belongs to the site's sources.
 * @param {string} file An absolute path.
 * @returns {boolean} True inside the site's source folder.
 */
export function inSite(file) {
	return file.startsWith(SITE + path.sep);
}

/**
 * The absolute file a test names. `#lib/x` and `lib/x` are the same file.
 * @param {string} name A path from the site's source folder, or an absolute path.
 * @returns {string} The absolute path, with the query the name carries.
 */
export function siteFile(name) {
	const [file, query] = splitQuery(name.replace(/^#lib\//, 'lib/'));
	return path.resolve(SITE, file) + query;
}

/**
 * The target of a name that only the site's files use.
 * @param {string} specifier An import specifier without its query.
 * @returns {string | undefined} The absolute path, or undefined when no alias applies.
 */
export function aliased(specifier) {
	for (const [name, target] of ALIASES) {
		if (specifier === name) return target;
		if (specifier.startsWith(`${name}/`)) return path.join(target, specifier.slice(name.length));
	}
	return undefined;
}

/**
 * The address a file imported with `?url` (or an image) is given: stable from
 * one copy of the repository to the next.
 * @param {string} file An absolute path.
 * @returns {string} For example `/@site/apps/site/src/web/lib/images/a.jpg`.
 */
export function fileAddress(file) {
	const posix = file.split(path.sep).join('/');
	const inModules = posix.lastIndexOf('/node_modules/');
	if (inModules >= 0) return `/@site${posix.slice(inModules)}`;
	return `/@site/${path.relative(ROOT, file).split(path.sep).join('/')}`;
}
