// tools/test/shipped_shell/lib/moved_script.cjs

/**
 * ==============================================================================
 * MODULE: Moved Shell Script
 * DESCRIPTION:
 * A shipped script names its system programs by their absolute path. This copies
 * one with those folders moved below a case's own folder, where each program is a
 * small stand-in, so nothing it does can reach the machine that runs the test.
 *
 * A stand-in notes its arguments, then runs the case's hook for that call
 * (« hooks/<program>.<n> » for the nth call, « hooks/<program> » for every call)
 * before its own body: a hook may answer in its place, fail, or change a file at
 * the exact moment the script would meet it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { bashExecutable } = require('../../../lib/host/git-bash.cjs');

// Not the end of a longer path, as in « $root/bin/uv ».
const SYSTEM_FOLDERS = /(?<![\w})])\/(?:usr\/libexec|usr\/sbin|usr\/bin|bin)\//g;

/** Quotes a text for a shell. */
const quote = (text) => `'${String(text).replaceAll("'", "'\\''")}'`;

/** The text of a script whose system programs are looked for in one folder. */
function movedText(file, tools) {
	const [first, ...rest] = fs.readFileSync(file, 'utf8').split('\n');
	return [first, rest.join('\n').replace(SYSTEM_FOLDERS, () => `${tools}/`)].join('\n');
}

/**
 * Opens the stand-ins of one case.
 * @param {string} base The case's own folder.
 * @returns {{tools: string, stub: Function, hook: Function, calls: Function}}
 */
function openStandIns(base) {
	const tools = path.join(base, 'tools');
	const hooks = path.join(base, 'hooks');
	const log = path.join(base, 'log');
	for (const folder of [tools, hooks, log]) fs.mkdirSync(folder, { recursive: true });
	return {
		tools,
		/** Writes one stand-in; without a body it runs the real program of that name. */
		stub(program, body = `exec ${program} "$@"`) {
			const at = quote(path.join(log, program));
			const hook = quote(path.join(hooks, program));
			const text = [
				'#!/bin/bash',
				'PATH=/usr/bin:/bin',
				`printf '%s\\0' "$@" >> ${at}; printf '\\n\\0' >> ${at}`,
				`printf . >> ${at}.count; call=$(stat -c %s ${at}.count)`,
				`for hook in ${hook}."$call" ${hook}; do [ ! -f "$hook" ] || . "$hook"; done`,
				body
			];
			fs.writeFileSync(path.join(tools, program), `${text.join('\n')}\n`, { mode: 0o755 });
		},
		/** Plants what one call of a program does before its own body. */
		hook(program, body, call) {
			fs.writeFileSync(path.join(hooks, call ? `${program}.${call}` : program), `${body}\n`);
		},
		/** The arguments of every call of a program, in order. */
		calls(program) {
			const file = path.join(log, program);
			if (!fs.existsSync(file)) return [];
			const calls = fs.readFileSync(file, 'utf8').split('\n\0').slice(0, -1);
			return calls.map((call) => call.split('\0').slice(0, -1));
		}
	};
}

/** A path as a record of the scripts spells it. */
const spelled = (file) =>
	spawnSync(bashExecutable(), ['-c', 'printf %q "$1"', 'x', file], { encoding: 'utf8' }).stdout;

module.exports = { spelled, movedText, openStandIns, quote };
