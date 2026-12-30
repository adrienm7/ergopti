// tools/test/mutation/tools/maintainer-moves/lib/asked-windows.js

/**
 * ==============================================================================
 * MODULE: The Windows A Command Would Open
 * DESCRIPTION:
 * On Windows each program a script starts can flash a console window. No other system
 * shows it, so what the script asks of Node is noted instead.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';

const NOTING = `const processes = require('node:child_process');
const { spawnSync } = processes;
processes.spawnSync = (command, args, options) => {
	const line = JSON.stringify([command, args[0], options?.windowsHide]);
	require('node:fs').appendFileSync(process.env.ASKED_WINDOWS, line + '\\n');
	return spawnSync(command, args, options);
};
`;

/**
 * Notes the programs a command of a repository starts.
 * @param {object} repo A repository of repo.js.
 * @returns {{env: object, hidden: (subcommand: string) => boolean[]}} What the command is to run
 *   with, and whether each Git started for a subcommand was to show no window.
 */
export function askedWindows(repo) {
	const preload = path.join(repo.base, 'noting.cjs');
	const log = path.join(repo.base, 'windows.log');
	fs.writeFileSync(preload, NOTING);
	fs.writeFileSync(log, '');
	const options = [repo.env.NODE_OPTIONS, `--require=${JSON.stringify(preload)}`];
	return {
		env: { NODE_OPTIONS: options.filter(Boolean).join(' '), ASKED_WINDOWS: log },
		hidden: (subcommand) =>
			fs
				.readFileSync(log, 'utf8')
				.split('\n')
				.filter(Boolean)
				.map((line) => JSON.parse(line))
				.filter(([command, first]) => command === 'git' && first === subcommand)
				.map(([, , windowsHide]) => windowsHide)
	};
}
