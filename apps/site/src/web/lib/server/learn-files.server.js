// apps/site/src/web/lib/server/learn-files.server.js

/**
 * ==============================================================================
 * MODULE: Learn Files
 * DESCRIPTION:
 * The files of the repository an article shows: a line `::file{name="…"}` of its
 * Markdown prints the file itself at build time, under its name. The example a
 * reader copies is the one the tests run, so it cannot grow old.
 * ==============================================================================
 */

import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import files from '../../content/learn/files.json';
import { repoPaths } from './driver-files.server.js';
import { escape } from './learn-keyboards.server.js';

/** The id of a folder at the start of a path, which the reader has no use for. */
const FOLDER_ID = /^\{[^}]+\}\//;
/** A blank line would end the block of HTML, as Markdown reads it. */
const BLANK_LINE = /(?<=\n)\n/g;
const LINE_FEED = '&#10;';

/**
 * One file of the repository, as it stands.
 * @param {string} name Its id in files.json.
 * @returns {string} A figure: the file's name, then its text.
 */
export function learnFile(name) {
	const path = files[name];
	if (!path) throw new Error(`learn: files.json has no file ${name}`);
	const text = readFileSync(resolve(repoPaths.REPO_ROOT, repoPaths.expand(path)), 'utf8').trimEnd();
	const shown = escape(text).replace(BLANK_LINE, LINE_FEED);
	const title = escape(path.replace(FOLDER_ID, ''));
	return `<figure><figcaption><code>${title}</code></figcaption><pre><code>${shown}</code></pre></figure>\n`;
}
