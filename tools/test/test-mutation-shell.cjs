// tools/test/test-mutation-shell.cjs

/**
 * ==============================================================================
 * MODULE: Shell Mutation Lane Test
 * DESCRIPTION:
 * States which mutants the shell lister makes of a script, then runs the lane
 * on a planted repository: which checks judge a script, what kills a mutant,
 * and what a check can no longer reach on the machine.
 *
 * FEATURES & RATIONALE:
 * 1. The lane needs a normal user and unprivileged mount namespaces. Where a
 *    host has neither, this test states that the lane refuses to start.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { listShellMutants } = require('../mutation/shell-mutants.cjs');
const { openShellLane } = require('../mutation/shell-lane.cjs');
const { applyMutant } = require('../mutation/mutants.cjs');
const { withScratchRepository } = require('./lib/scratch-repository.cjs');

const SAMPLE = `#!/usr/bin/env bash
# if [ "$a" = b ]; then exit 1; fi
set -euo pipefail
note='if [ -f x ] || exit 1'
cat <<'END'
if true; then exit 3; fi
END
if [ "\${1:-none}" = "go" ] && [ -f "$2" ]; then
	echo "a && b $(test -n "$2" && echo yes)"
	exit 0
fi
while ! grep -q x file; do break; done
case "$1" in
	stop|halt) return 1 ;;
	*) continue ;;
esac
run_it || true
`;

/** Every mutant of a sample holding each construct, and none from its text. */
function listed() {
	const found = listShellMutants(SAMPLE).map(
		(m) => `${m.line} ${m.operator}: ${m.original} => ${m.replacement}`
	);
	assert.deepEqual(found, [
		'3 strictness: -euo pipefail => -uo pipefail',
		'3 strictness: -euo pipefail => -eo pipefail',
		'3 strictness: -euo pipefail => -eu',
		"4 statement: note='if [ -f x ] || exit 1' => :",
		'8 negate: if  => if ! ',
		'8 default: none => ',
		'8 comparison: = => !=',
		'8 logic: && => ||',
		'8 file test: [ -f "$2" ] => true',
		'8 file test: [ -f "$2" ] => false',
		'9 statement: echo "a && b $(test -n "$2" && echo yes)" => :',
		'9 comparison: -n => -z',
		'9 logic: && => ||',
		'10 status: exit 0 => exit 1',
		'12 negate: while !  => while ',
		'12 jump: break => continue',
		'14 pattern: stop|halt => __never__',
		'14 status: return 1 => return 0',
		'15 jump: continue => break',
		'17 statement: run_it || true => :',
		'17 guard:  || true => ',
		'17 logic: || => &&'
	]);
}

const SCRIPT = `#!/usr/bin/env bash
set -eu
if [ "\${1:-}" = "greet" ]; then
	echo hello
fi
exit 0
`;

/** A check that runs the script, one that reads it, one that is red anyway. */
const CHECKS = {
	'checks/test-run.sh': `#!/usr/bin/env bash
set -eu
# An assignment keeps the status of the script.
said="$(bash install.sh greet)"
[ "$said" = hello ]
# The machine is out of reach, and the check is not root.
[ "$(id -u)" != 0 ]
! touch /home/.mutation-probe 2>/dev/null
# No system bus, systemd or user session socket.
[ ! -e /run/systemd ]
[ ! -e /run/dbus ]
[ ! -e /run/user ]
# No network but its own loopback, which answers.
[ "$(tail -n +3 /proc/net/dev | cut -d: -f1 | tr -d ' ')" = lo ]
python3 -c 'import socket as s; a=s.create_server(("127.0.0.1", 0)); s.create_connection(a.getsockname())'
# It cannot reach the process measuring it.
! kill -0 MEASURING 2>/dev/null
[ ! -e /proc/MEASURING ]
# The shared folders are its own.
[ ! -e MARKER ]
echo left > /tmp/.mutation-left
status=0; systemctl daemon-reload 2>/dev/null || status=$?
[ "$status" = 126 ]
# Units planted in a root of its own are only read.
mkdir /tmp/own-root
status=0; systemctl --root=/tmp/own-root is-enabled none.service >/dev/null 2>&1 || status=$?
[ "$status" != 126 ]
`,
	'checks/test-read.cjs': `require('node:assert')(require('node:fs').readFileSync('install.sh','utf8').includes('greet'));\n`,
	'checks/test-red.sh': '# install.sh\nexit 1\n'
};

/** The lane on a planted repository, or its refusal. */
async function lane(repo) {
	repo.write('install.sh', SCRIPT);
	const marker = path.join(os.tmpdir(), `shell-lane-marker-${process.pid}`);
	fs.writeFileSync(marker, '');
	for (const [file, text] of Object.entries(CHECKS))
		repo.write(file, text.replace('MARKER', marker).replace(/MEASURING/g, String(process.pid)));
	repo.commit('planted');
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'shell-lane-'));
	const printed = [];
	const { log } = console;
	try {
		const root = path.join(base, 'w0');
		fs.cpSync(repo.root, root, { recursive: true });
		fs.rmSync(path.join(root, '.git'), { recursive: true });
		const options = {
			tree: repo.root,
			files: ['install.sh', ...Object.keys(CHECKS)],
			roots: [root],
			tests: (file) => file.startsWith('checks/'),
			mutated: ['install.sh'],
			each: async (items, job) => {
				for (const item of items) await job(item, 0);
			}
		};
		if (process.platform !== 'linux' || process.getuid() === 0) {
			await assert.rejects(openShellLane(options), /the shell lane runs as a normal user on Linux/);
			return 'refused';
		}
		console.log = (line) => printed.push(line);
		let opened;
		try {
			opened = await openShellLane(options);
		} catch (error) {
			assert.match(error.message, /needs unprivileged namespaces/);
			return 'refused';
		} finally {
			console.log = log;
		}
		assert.deepEqual(printed, [
			'  red without any mutant, left out: checks/test-red.sh',
			'  install.sh: 1 check(s) run it'
		]);
		assert.deepEqual(opened.select(['install.sh']), ['checks/test-run.sh']);
		assert.deepEqual(opened.loads([SCRIPT, 'if then']), [true, false]);
		const states = {};
		for (const mutant of listShellMutants(SCRIPT)) {
			fs.writeFileSync(path.join(root, 'install.sh'), applyMutant(SCRIPT, mutant));
			const { state } = await opened.judge(0, ['checks/test-run.sh'], undefined, {
				...mutant,
				file: 'install.sh',
				source: SCRIPT
			});
			states[`${mutant.operator} ${mutant.original} => ${mutant.replacement}`] = state;
			assert.equal(fs.readFileSync(path.join(root, 'install.sh'), 'utf8'), SCRIPT, 'restored');
		}
		assert.equal(states['comparison = => !='], 'killed');
		assert.equal(states['status exit 0 => exit 1'], 'killed');
		assert.equal(states['strictness -eu => -e'], 'survived');
		assert.equal(fs.existsSync('/tmp/.mutation-left'), false, "a check's /tmp stays its own");
		return 'ran';
	} finally {
		console.log = log;
		fs.rmSync(marker, { force: true });
		fs.rmSync(base, { recursive: true, force: true });
	}
}

// A promise that never settles would otherwise let this process end green.
process.exitCode = 1;

(async () => {
	listed();
	const outcome = await withScratchRepository(async (repo) => {
		repo.outcome = await lane(repo);
		console.log(`mutation shell lane: ok (lane ${repo.outcome})`);
	});
	assert.equal(outcome, undefined);
	process.exitCode = 0;
})().catch((error) => {
	console.error(error);
});
