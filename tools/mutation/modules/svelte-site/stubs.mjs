// tools/mutation/modules/svelte-site/stubs.mjs

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, Resolution
 * DESCRIPTION:
 * Which module answers an import of the site: a stub of the test, a stand-in
 * for `$app` and `$env`, a build alias, or the file itself. The Node hook and
 * the browser bundle ask the same questions here.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import { HARNESS, aliased, siteFile, splitQuery } from './paths.mjs';
import { kindOf, toSource } from './values.mjs';

const APP = {
	'$app/environment': 'environment.js',
	'$app/navigation': 'navigation.js',
	'$app/paths': 'paths.js',
	'$app/state': 'state.svelte.js'
};

/**
 * The stubs of a test, under the names imports resolve to.
 * @param {Record<string, unknown>} stubs As openSite() takes them.
 * @returns {Map<string, unknown>} A file of the site is named by its absolute
 *   path, and anything else by its specifier.
 */
export function namedStubs(stubs) {
	return new Map(
		Object.entries(stubs).map(([name, stub]) => {
			if (/^(?:#lib|lib|routes|static|content)\//.test(name)) {
				const file = siteFile(name);
				// A folder named `_…` is written by a build, which a test does not run.
				if (!/\/_/.test(name) && !fs.existsSync(splitQuery(file)[0]))
					throw new Error(`Stub of no file: ${name}`);
				return [file, stub];
			}
			return [name, stub];
		})
	);
}

/**
 * The file that answers an import the tools cannot resolve by themselves.
 * @param {string} specifier The import, without its query.
 * @returns {string | undefined} An absolute path, or undefined for an ordinary import.
 */
export function specialFile(specifier) {
	if (APP[specifier]) return path.join(HARNESS, 'app', APP[specifier]);
	if (specifier.startsWith('$app/'))
		throw new Error(`${specifier} has no stand-in: give openSite() a stub of it`);
	return aliased(specifier);
}

/**
 * The module of `$env/…`, whose names are the variables the test sets.
 * @param {string} specifier The import.
 * @param {Record<string, string>} env The variables.
 * @returns {string | undefined} Its source, or undefined for another import.
 */
export function envModule(specifier, env) {
	if (specifier.startsWith('$env/dynamic/')) return `export const env = ${JSON.stringify(env)};`;
	if (!specifier.startsWith('$env/static/')) return undefined;
	return Object.entries(env)
		.map(([name, value]) => `export const ${name} = ${JSON.stringify(value)};`)
		.join('\n');
}

/**
 * The source of a stub, and how to compile it.
 * @param {unknown} stub A module's source, svelteStub(), componentStub(), or its exports.
 * @param {string | null} table An expression that gives the exports in this
 *   process, or null to write their source for a page.
 * @returns {{code: string, svelte: boolean}} The module.
 */
export function stubModule(stub, table) {
	if (typeof stub === 'string') return { code: stub, svelte: false };
	if (kindOf(stub) === 'svelte') return { code: stub.source, svelte: true };
	const names = Object.keys(stub);
	const value = (name) => (table ? `${table}[${JSON.stringify(name)}]` : toSource(stub[name]));
	const lines = names.map((name, index) => `const value${index} = ${value(name)};`);
	const list = names.map((name, index) => `value${index} as ${name}`).join(', ');
	return { code: `${lines.join('')}export { ${list} };`, svelte: false };
}

/**
 * The file a stub is written in: like no other, and never read as the file it stands for.
 * @param {string} key The name the stub is resolved by.
 * @param {boolean} svelte Whether it is a component.
 * @returns {string} A file name.
 */
export const stubName = (key, svelte) =>
	[encodeURIComponent(key), 'stub', svelte && 'svelte'].filter(Boolean).join('.');

/**
 * The exports of a stub for this process, its recorders made functions.
 * @param {unknown} stub As stubModule() takes it.
 * @param {(value: object) => Function} record Makes the function of a recorder.
 * @returns {unknown} The exports.
 */
export function liveStub(stub, record) {
	if (typeof stub === 'string' || kindOf(stub)) return stub;
	return Object.fromEntries(
		Object.entries(stub).map(([name, value]) => [
			name,
			kindOf(value) === 'recorder' ? record(value) : value
		])
	);
}
