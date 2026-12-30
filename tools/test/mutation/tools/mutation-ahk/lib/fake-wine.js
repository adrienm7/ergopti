// tools/test/mutation/tools/mutation-ahk/lib/fake-wine.js

/**
 * ==============================================================================
 * MODULE: A Stand-In For Wine
 * DESCRIPTION:
 * A command named `wine` that plays a few lines of JavaScript in place of an
 * AutoHotkey script: what the tool gives a process, and what it makes of its end,
 * then shows on any Linux host.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';

import { inFolder } from './suite.js';

/** Why no stand-in can run here, or false: the tool reads the processes of Linux. */
export const skip = process.platform !== 'linux' && 'the lane runs Wine on Linux hosts only';

const PLAYER = `#!${process.execPath}
const fs = require('node:fs');
const path = require('node:path');
const [ahk, option, runner, ...args] = process.argv.slice(2);
const unix = (file) => file.replace(/^Z:/, '').replaceAll('\\\\', '/');
const given = (name) => unix(args.find((arg) => arg.startsWith(name + '=')).slice(name.length + 1));
const text = (file) => fs.readFileSync(file, 'utf8');
const wait = () => setInterval(() => {}, 1000);
`;

/**
 * Gives some work a session whose scripts play some lines of JavaScript.
 * @param {string} play The lines: \`ahk\`, \`option\`, \`runner\`, \`args\`, \`given(option)\`,
 *   \`unix(path)\`, \`text(file)\` and \`wait()\` are theirs.
 * @param {(session: object, folder: string) => Promise<T>} work
 * @returns {Promise<T>}
 * @template T
 */
export const withWine = (play, work) =>
	inFolder(async (folder) => {
		const root = path.join(folder, 'session');
		const bin = path.join(folder, 'bin');
		for (const made of [root, bin]) fs.mkdirSync(made);
		fs.writeFileSync(path.join(bin, 'wine'), PLAYER + play, { mode: 0o755 });
		const stopped = [];
		const desktop = { env: { PATH: bin, WINEPREFIX: path.join(folder, 'prefix-1') } };
		const session = {
			root,
			ahk: 'the-ahk.exe',
			desktops: [desktop],
			stopped,
			stop: (one) => stopped.push(one),
			dispose: () => {}
		};
		return work(session, folder);
	});

/** Runs some work with a clock that only moves when it is told to. */
export async function withClock(work) {
	const { now } = Date;
	const clock = { ms: now() };
	Date.now = () => clock.ms;
	try {
		return await work(clock);
	} finally {
		Date.now = now;
	}
}
