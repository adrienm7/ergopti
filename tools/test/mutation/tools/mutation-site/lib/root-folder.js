// tools/test/mutation/tools/mutation-site/lib/root-folder.js

/**
 * ==============================================================================
 * MODULE: A Folder Inside The Repository
 * DESCRIPTION:
 * The harness names a file from the root of the repository and leaves out what stands
 * elsewhere or below a hidden folder: its tests write in one of the folder Git
 * ignores for reports, removed once they are done.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import { after } from 'node:test';

import { ROOT } from '../../../../../mutation/modules/svelte-site/paths.mjs';
import { writeFiles } from '../../mutation-ahk/lib/suite.js';

const REPORTS = path.join(ROOT, 'reports');

/** Makes the folder of one test file, with these files in it. */
export function rootFolder(files = {}) {
	fs.mkdirSync(REPORTS, { recursive: true });
	const folder = fs.mkdtempSync(path.join(REPORTS, 'site-harness-'));
	after(() => fs.rmSync(folder, { recursive: true, force: true }));
	writeFiles(folder, files);
	return folder;
}
