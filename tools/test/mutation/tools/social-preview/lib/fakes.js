// tools/test/mutation/tools/social-preview/lib/fakes.js

/**
 * ==============================================================================
 * MODULE: Social Preview Mutation Fakes
 * DESCRIPTION:
 * Loads the social preview's sources with a fake layout reader and fake asset
 * files, so the tests depend on no font, logo or style sheet and write nothing.
 * ==============================================================================
 */

import { createHash } from 'node:crypto';
import fs from 'node:fs';
import { createRequire, registerHooks } from 'node:module';
import path from 'node:path';

const require = createRequire(import.meta.url);

/** The folder of the sources under test. */
export const SOURCES = path.resolve(import.meta.dirname, '../../../../../social-preview');

/** Requires one source by its file name. */
export const source = (name) => require(path.join(SOURCES, name));

/**
 * A short SHA-256 of a text.
 * @param {string} text
 * @returns {string}
 */
export const digest = (text) => createHash('sha256').update(text).digest('hex').slice(0, 16);

const KEYVIZ = `
export const parseKeylayout = (xml) => ({ keys: globalThis.fakeKeys(xml) });
export const deadKeyText = (terminator) => 'dead:' + terminator;
`;

/** Makes `@ergopti/keyviz` answer from `globalThis.fakeKeys`. */
export function fakeKeyviz() {
	registerHooks({
		resolve(specifier, context, next) {
			if (specifier === '@ergopti/keyviz')
				return { url: 'data:text/javascript,' + encodeURIComponent(KEYVIZ), shortCircuit: true };
			return next(specifier, context);
		}
	});
}

/** Every key types its code's last letter, in lower case. */
export const everyKey = () =>
	new Proxy(
		{},
		{ get: (_, code) => ({ base: { kind: 'char', text: String(code).at(-1).toLowerCase() } }) }
	);

/**
 * Answers the reads of some files with fake contents, for one test.
 * @param {import('node:test').TestContext} t
 * @param {Record<string, string>} files File name ending to content.
 * @returns {string[]} The paths asked for, as they come.
 */
export function fakeFiles(t, files) {
	const read = fs.readFileSync;
	const seen = [];
	t.mock.method(fs, 'readFileSync', (file, encoding) => {
		const name = Object.keys(files).find((ending) => String(file).endsWith(ending));
		if (name === undefined) return read(file, encoding);
		seen.push(String(file));
		return encoding ? files[name] : Buffer.from(files[name]);
	});
	return seen;
}
