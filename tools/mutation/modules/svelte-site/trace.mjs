// tools/mutation/modules/svelte-site/trace.mjs

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, File Trace
 * DESCRIPTION:
 * Loaded before a test by run-tests.mjs (`--import`), in the run without a
 * mutant: writes which files of the site the test's process used, whether it
 * imported them, bundled them for a page or read them for a vm context.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import { registerHooks, syncBuiltinESMExports } from 'node:module';
import { fileURLToPath } from 'node:url';
import { ROOT, inSite } from './paths.mjs';

const used = new Set();

/** Notes a file of the site. */
const note = (file) => {
	const name = file instanceof URL ? fileURLToPath(file) : file;
	if (typeof name !== 'string') return;
	const absolute = path.resolve(name);
	if (inSite(absolute)) used.add(path.relative(ROOT, absolute));
};
globalThis.__siteTrace = note;

registerHooks({
	load(url, context, next) {
		if (url.startsWith('file:')) note(new URL(url));
		return next(url, context);
	}
});
for (const [holder, name] of [
	[fs, 'readFileSync'],
	[fs, 'readFile'],
	[fs, 'createReadStream'],
	[fs, 'copyFileSync'],
	[fs, 'cpSync'],
	[fs.promises, 'readFile']
]) {
	const original = holder[name];
	holder[name] = function (file, ...rest) {
		note(file);
		return original.call(this, file, ...rest);
	};
}
syncBuiltinESMExports();

const write = fs.writeFileSync;
process.on('exit', () => {
	write(path.join(process.env.SITE_TRACE_FOLDER, `${process.pid}.json`), JSON.stringify([...used]));
});
