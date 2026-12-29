// tools/test/mutation/tools/mutation-ahk/lib/wine-script.js

/**
 * ==============================================================================
 * MODULE: One AutoHotkey Script Under Wine
 * DESCRIPTION:
 * Runs a script the tool wrote, in a folder of its own, and gives back what it said
 * and the files it left. Only AutoHotkey itself can tell that such a script works.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import { after } from 'node:test';

import { runScript } from '../../../../../mutation/ahk-process.cjs';
import wine from '../../../../lib/wine-host.cjs';
import { inFolder, writeFiles } from './suite.js';

const LIMIT_MS = 20000;
let session = null;
// The scripts of one test file share a desktop: opening it costs more than running them.
after(() => session?.dispose());

/** Why this host cannot run AutoHotkey, or false: a test then says it was not run. */
export const skip = wine.unavailable() ?? false;

// Nobody would close the window of an error: it is said, and the script ends.
const QUIET = [
	'#Requires AutoHotkey v2.0',
	'#Warn All, StdOut',
	'OnError((Raised, *) => (FileOpen("*", "w").Write("raised: " . Raised.Message), ExitApp(1)))',
	''
].join('\n');

/**
 * Runs a script.
 * @param {(folder: string) => {script: string, files?: object, env?: object}} write Told the
 *   folder it runs in, gives its text and what stands beside it.
 * @param {(folder: string, output: string) => T} read Reads what it left.
 * @returns {Promise<T>}
 * @template T
 */
export const runAhk = (write, read) =>
	inFolder(async (folder) => {
		session ??= wine.openSession(1);
		const { script, files = {}, env = {} } = write(folder);
		const runner = path.join(folder, 'script.ahk');
		writeFiles(folder, { ...files, 'script.ahk': script.replace('%QUIET%', () => QUIET) });
		const deadline = Date.now() + LIMIT_MS;
		const { end, output } = await runScript(session, session.desktops[0], runner, {
			dir: session.root,
			env,
			stop: () => (Date.now() > deadline ? 'limit' : null)
		});
		return read(folder, `${end === 'exit' ? '' : `${end}: `}${output}`);
	});

/** The files of a folder whose name starts so, as their texts. */
export const textsOf = (folder, start) =>
	fs
		.readdirSync(folder)
		.filter((name) => name.startsWith(start))
		.map((name) => fs.readFileSync(path.join(folder, name), 'utf8'));

/** The names of the folders a script made: what it can still say when it writes no file. */
export const foldersOf = (folder) =>
	fs
		.readdirSync(folder, { withFileTypes: true })
		.filter((entry) => entry.isDirectory() && entry.name !== 'unit')
		.map(({ name }) => name);
