// tools/test/svelte-site/support/site-keyboard-loader.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard Loader
 * DESCRIPTION:
 * Loads the site's keyboard module under Node with its real data files, over a
 * network that answers from the repository and fails when the test says so.
 * ==============================================================================
 */

import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { ROOT, WEB, loadSite } from './site-routes-loader.mjs';
import repoPaths from '../../../lib/repo-paths.cjs';

const json = (path) => ({ default: JSON.parse(readFileSync(resolve(ROOT, path), 'utf8')) });
const paths = json('manifest/paths.json');
const { publicRoot } = await loadSite('lib/publicRoot.js');

/** Where each public folder the module reads is in the repository. */
const FOLDERS = [
	[publicRoot(paths.default, 'layouts.registry'), repoPaths.rel('layouts.registry')],
	[publicRoot(paths.default, 'layouts.reference'), repoPaths.rel('layouts.reference')],
	[publicRoot(paths.default, 'lab.ui').replace(/\/ui$/, ''), repoPaths.rel('ergoptia.shared')]
];

/** The repository's file at a public address. */
function fileAt(address) {
	const found = FOLDERS.find(([url]) => address.startsWith(`${url}/`));
	if (!found) throw new Error(`No public folder holds ${address}`);
	return resolve(ROOT, found[1], address.slice(found[0].length + 1));
}

/**
 * Loads a fresh keyboard module.
 * @returns {Promise<{keyboard: object, requests: string[], failing: Map<string, number|Error>}>}
 *   The module, the addresses it asked for, and the failures by end of address:
 *   an HTTP status, or the error the request rejects with.
 */
export async function loadKeyboard() {
	const requests = [];
	const failing = new Map();
	globalThis.fetch = async (address) => {
		requests.push(address);
		const failure = [...failing].find(([end]) => address.endsWith(end))?.[1];
		if (failure instanceof Error) throw failure;
		if (failure) return new Response('<h1>Not here</h1>', { status: failure });
		return new Response(readFileSync(fileAt(address), 'utf8'));
	};
	const keyboard = await loadSite('lib/keyboard/siteKeyboard.js', {
		'$app/paths': { asset: (address) => address },
		'#lib/keyboard/data/characterFrequencies.json': json(
			`${WEB}/lib/keyboard/data/characterFrequencies.json`
		),
		'#manifest/paths.json': paths,
		'#manifest/products.json': json('manifest/products.json')
	});
	return { keyboard, requests, failing };
}
