// packages/layout/generator/tests/common/unit/lib/build-fixtures.cjs

/**
 * ==============================================================================
 * MODULE: Fake LLVM Toolchain
 * DESCRIPTION:
 * Stands in for clang, llvm-rc and lld-link: shell scripts in a directory of
 * their own, the only one on PATH while a test runs. Each script writes down its
 * arguments and working directory, then answers as the test asks.
 *
 * FEATURES & RATIONALE:
 * 1. Hermetic: the installed toolchain is never reached, so a test sees the same
 *    tools on a machine with LLVM and on one without.
 * 2. The temporary directory of the system is one the test owns, so what the
 *    build leaves behind is visible.
 * 3. POSIX only: Windows starts no script by a bare name without a shell, only
 *    an .exe, and the package holds none.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

// The reason a test gives where a script cannot stand in for a tool.
const NO_FAKE_TOOLS =
	process.platform === 'win32' &&
	'Windows starts only an .exe by its bare name without a shell: a script cannot stand in for a tool';

const TEMP_VARIABLES = ['TMPDIR', 'TMP', 'TEMP'];

// What each tool does when it works: the compiler and the resource compiler
// write their output with the name of their input, the linker requires both and
// writes an image naming the object it linked. The sources are kept, since the
// build removes its directory.
const WORKING = {
	clang: `cp ./*.c ./*.rc ./*.def "$SEEN" || exit 90
while [ "$1" != -o ]; do shift; done
printf 'object %s' "$2" > "$2"`,
	'llvm-rc': `[ -f "$5" ] || exit 91
printf 'resource' > "$4"`,
	'lld-link': `for argument in "$@"; do
	case "$argument" in
		/out:*) out="\${argument#/out:}" ;;
		*.obj) object="$argument" ;;
		*.res) [ -f "$argument" ] || exit 92 ;;
		/def:*) [ -f "\${argument#/def:}" ] || exit 93 ;;
	esac
done
{ printf 'image\\377 of '; cat "$object"; } > "$out"`
};

const quote = (text) => `'${text.replaceAll("'", "'\\''")}'`;

/**
 * Runs `body` with the fake tools alone on PATH.
 * @param {Object<string, string|null>} changes - A tool's shell commands in place
 *   of the working ones, or null for a tool that is not installed. They can read
 *   $BUILDS, the temporary directory, and $AWAY, an empty directory beside it.
 * @param {function} body - Receives {temp, calls, seen, left}: the temporary
 *   directory, the recorded calls, the sources the compiler saw by file name, and
 *   the entries left in the temporary directory.
 */
function withFakeTools(changes, body) {
	const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'fake-llvm-')));
	const directory = (name) => {
		const full = path.join(root, name);
		fs.mkdirSync(full);
		return full;
	};
	const bin = directory('bin');
	const seen = directory('seen');
	const temp = directory('temp');
	const away = directory('away');
	const log = path.join(root, 'calls.txt');
	fs.writeFileSync(log, '');
	for (const [tool, commands] of Object.entries({ ...WORKING, ...changes })) {
		if (commands === null) continue;
		const script = `#!/bin/sh
PATH=${quote(process.env.PATH)}
SEEN=${quote(seen)}
BUILDS=${quote(temp)}
AWAY=${quote(away)}
{
	printf 'tool %s\\n' ${quote(tool)}
	printf 'cwd %s\\n' "$(pwd -P)"
	for argument in "$@"; do printf 'arg %s\\n' "$argument"; done
} >> ${quote(log)}
${commands}
`;
		fs.writeFileSync(path.join(bin, tool), script, { mode: 0o755 });
	}
	const names = ['PATH', ...TEMP_VARIABLES];
	const saved = names.map((name) => [name, process.env[name]]);
	process.env.PATH = bin;
	for (const name of TEMP_VARIABLES) process.env[name] = temp;
	try {
		return body({
			temp,
			calls: () => readCalls(fs.readFileSync(log, 'utf8')),
			seen: () =>
				Object.fromEntries(
					fs.readdirSync(seen).map((name) => [name, fs.readFileSync(path.join(seen, name), 'utf8')])
				),
			left: () => fs.readdirSync(temp)
		});
	} finally {
		for (const [name, value] of saved)
			if (value === undefined) delete process.env[name];
			else process.env[name] = value;
		fs.rmSync(root, { recursive: true, force: true });
	}
}

/** The recorded calls, in order: {tool, cwd, args}. */
function readCalls(text) {
	const calls = [];
	for (const line of text.split('\n').slice(0, -1)) {
		const [, kind, value] = line.match(/^(tool|cwd|arg) (.*)$/);
		if (kind === 'tool') calls.push({ tool: value, cwd: null, args: [] });
		else if (kind === 'cwd') calls.at(-1).cwd = value;
		else calls.at(-1).args.push(value);
	}
	return calls;
}

module.exports = { NO_FAKE_TOOLS, withFakeTools };
