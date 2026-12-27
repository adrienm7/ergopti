// tools/test/mutation/tools/diagnostics/lib/apple-shortcuts-bridge.js

/**
 * ==============================================================================
 * MODULE: Shortcuts Probe Fake Native Bridge
 * DESCRIPTION:
 * Loads the discovery probe on a recording bridge. The script is compiled under
 * its real file name, so that coverage sees which of its lines a test ran.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';

import repoPaths from '../../../../../lib/repo-paths.cjs';

const FILE = path.join(
	repoPaths.abs('tools'),
	'diagnostics',
	'apple_shortcuts_probe',
	'discover.js'
);

export const UTF8 = 4;
export const ADMITTED = ['--native-permission-status', '0'];

/**
 * @param {object} [options]
 * @param {() => *} [options.census] What each call of the native catalogue answers.
 * @param {object} [options.bridge] Members added to or replacing the ObjC bridge.
 * @param {(text: string) => *} [options.encode] Native UTF-8 encoding of a string.
 */
export function load({ census = () => [], bridge = {}, encode } = {}) {
	const seen = { markers: [], imports: [], applications: [], censuses: 0 };
	const bytes = (text) => ({ length: Buffer.byteLength(text, 'utf8'), text });
	const context = vm.createContext({
		ObjC: { import: (name) => seen.imports.push(name) },
		Application: (id) => {
			seen.applications.push(id);
			return { shortcuts: () => census(seen.censuses++) };
		},
		$: {
			NSUTF8StringEncoding: UTF8,
			NSFileHandle: {
				fileHandleWithStandardError: { writeData: (data) => seen.markers.push(data.text) }
			},
			NSString: {
				stringWithString: (text) => ({
					dataUsingEncoding: (encoding) => {
						if (encoding !== UTF8) return null;
						return encode && !text.startsWith('ASCP:') ? encode(text) : bytes(text);
					}
				})
			},
			...bridge
		}
	});
	vm.runInContext(fs.readFileSync(FILE, 'utf8'), context, { filename: FILE });
	return { context, seen };
}

/** A shortcut as the native catalogue describes it. */
export const shortcut = (id, name = 'n', accepts = false) => ({
	id: () => id,
	name: () => name,
	acceptsInput: () => accepts
});
