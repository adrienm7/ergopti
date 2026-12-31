// tools/test/test-ci-network-retry.cjs

/**
 * ==============================================================================
 * TEST MODULE: Downloads Of The Workflows Survive A Short Outage
 * DESCRIPTION:
 * On 2026-12-27 a hosted Mac could not resolve github.com for about three minutes.
 * The only git fetch of its build step had one attempt: the release run stopped there.
 * Two publishing steps also took any failure of Git for « the branch does not exist »
 * and started an empty one. On 2026-12-31 Google cut the download of a phone's image:
 * sdkmanager had one attempt too, and the tests of that Android never began.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('#paths');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');

const HELPER = 'retry-network.sh';
const SCRIPT = path.join(repoPaths.abs('tools.ci'), 'runner', HELPER);
const SDK = 'install-android-sdk.sh';

// Reads that keep one command of their own, by the file and what tells the line.
const OWN = [
	// Its own three attempts, which also ask between them what the clone still lacks.
	['ci.yml', 'git fetch --prune --filter=blob:none "${unshallow[@]}" --tags origin']
];
const READS = /\bgit\s(?:-C\s+(?:"[^"]*"|\S+)\s+)?(?:fetch|clone|pull|ls-remote)\s/;

/** The lines of a text that hold this and are no comment. */
const linesOf = (text, what) =>
	text.split('\n').filter((line) => what.test(line) && !/^\s*(?:#|echo\b)/.test(line));
/** The lines of a workflow that read from a Git host. */
const readsOf = (text) => linesOf(text, READS);

// 1/ Every one goes through the helper, or is a known one.
const folder = `${repoPaths.rel('github')}/`;
const files = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z', '--', folder]).filter((name) =>
	name.endsWith('.yml')
);
const used = new Set();
let read = 0;
for (const file of files)
	for (const line of readsOf(fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8'))) {
		read++;
		const own = OWN.find(([name, text]) => file.endsWith(`/${name}`) && line.includes(text));
		if (own) used.add(own);
		else assert.ok(line.includes(HELPER), `${file} reads with one attempt:${line}`);
		assert.doesNotMatch(
			line,
			/\bif\s+(?!git fetch --prune)[^\n]*\bgit\b/,
			`${file} takes an outage for an answer:${line}`
		);
	}
assert.ok(read > OWN.length, 'the workflows read from Git hosts');
assert.equal(used.size, OWN.length, 'an exception that no line needs any more');

// The packages of Android have a script, which only the helper runs.
let installs = 0;
for (const file of files) {
	const text = fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8');
	assert.deepEqual(linesOf(text, /\bsdkmanager\b/), [], `${file} downloads by itself: use ${SDK}`);
	for (const line of linesOf(text, new RegExp(SDK.replace('.', '\\.')))) {
		installs++;
		assert.match(line, new RegExp(`${HELPER} \\S*${SDK} `), `${file} has one attempt:${line}`);
	}
}
assert.ok(installs > 0, 'the workflows install packages of Android');
assert.deepEqual(linesOf('# sdkmanager\n\t"$tools/sdkmanager" --install a', /\bsdkmanager\b/), [
	'\t"$tools/sdkmanager" --install a'
]);

assert.deepEqual(
	readsOf(
		'# git fetch a\n\tgit fetch a\n\techo "git clone b"\n\tgit -C "$x" fetch b\n\tgit push c'
	),
	['\tgit fetch a', '\tgit -C "$x" fetch b']
);

// 2/ The helper: a command that fails a given number of times, and a sleep that only
// says how long. The fakes go first in bash's own PATH, which Git for Windows rewrites.
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'retry-network-'));
try {
	const calls = path.join(scratch, 'calls.txt');
	const program = (name, body) =>
		fs.writeFileSync(path.join(scratch, name), `#!/usr/bin/env bash\n${body}\n`, { mode: 0o755 });
	program('sleep', 'echo "sleep $*" >> "$CALLS"');
	program(
		'reach',
		'echo "reach${*:+ $*}" >> "$CALLS"\n' +
			'[ "$(grep -c "^reach" "$CALLS")" -gt "$FAILURES" ] || exit 128\necho answer'
	);
	const FIRST =
		'FAKE="$FAKE_BIN"; if command -v cygpath >/dev/null 2>&1; then FAKE="$(cygpath -u "$FAKE_BIN")"; fi; ' +
		'PATH="$FAKE:$PATH"; exec bash "$0" "$@"';
	const run = (failures, ...args) => {
		fs.writeFileSync(calls, '');
		const done = spawnSync(
			bashExecutable(),
			['--noprofile', '--norc', '-c', FIRST, SCRIPT, ...args],
			{
				encoding: 'utf8',
				env: { ...process.env, FAKE_BIN: scratch, CALLS: calls, FAILURES: String(failures) }
			}
		);
		assert.equal(done.error, undefined);
		return { ...done, calls: fs.readFileSync(calls, 'utf8').trim().split('\n') };
	};

	const once = run(0, 'reach', 'a b', 'c');
	assert.deepEqual([once.status, once.stdout, once.stderr], [0, 'answer\n', '']);
	assert.deepEqual(once.calls, ['reach a b c']);

	const third = run(2, 'reach');
	assert.deepEqual([third.status, third.stdout], [0, 'answer\n'], 'only the answer is printed');
	assert.deepEqual(third.calls, ['reach', 'sleep 15', 'reach', 'sleep 30', 'reach']);
	assert.equal(third.stderr.match(/::warning::reach failed with status 128/g).length, 2);

	const never = run(9, 'reach');
	assert.equal(never.status, 128, 'the status of the command');
	assert.deepEqual(
		never.calls.filter((call) => call.startsWith('sleep')),
		['sleep 15', 'sleep 30', 'sleep 60', 'sleep 120'],
		'longer than the outage of three minutes'
	);
	assert.equal(never.calls.filter((call) => call === 'reach').length, 5);
	assert.match(never.stderr, /::error::reach failed 5 times, last with status 128/);
	assert.equal(run(0).status, 64, 'no command');

	// 3/ The packages of Android: a manager that leaves half an archive when it is cut.
	const home = path.join(scratch, 'sdk');
	const bin = path.join(home, 'cmdline-tools', 'latest', 'bin');
	fs.mkdirSync(bin, { recursive: true });
	const manager =
		'#!/usr/bin/env bash\n[ "$1" = --install ] || exit 0\nshift\n' +
		'half="$ANDROID_HOME/.downloadIntermediates/image.zip"\n' +
		'echo "manager $*$([ -e "$half" ] && echo " with half")" >> "$CALLS"\n' +
		'mkdir -p "$ANDROID_HOME/.downloadIntermediates" && touch "$half"\n' +
		'[ "$(grep -c "^manager" "$CALLS")" -gt "$FAILURES" ] || exit 1\n' +
		'[ -z "${FORGETS:-}" ] || exit 0\n' +
		'for one in "$@"; do mkdir -p "$ANDROID_HOME/${one//;//}" && touch "$ANDROID_HOME/${one//;//}/package.xml"; done\n';
	fs.writeFileSync(path.join(bin, 'sdkmanager'), manager, { mode: 0o755 });
	const install = (failures, env = {}) => {
		for (const name of ['tools', 'image'])
			fs.rmSync(path.join(home, name), { recursive: true, force: true });
		Object.assign(process.env, { ANDROID_HOME: home, FORGETS: '', ...env });
		return run(failures, path.join(path.dirname(SCRIPT), SDK), 'tools', 'image;android-26');
	};
	const said = 'manager tools image;android-26';
	const cut = install(1);
	assert.equal(cut.status, 0, cut.stderr);
	assert.deepEqual(cut.calls, [said, 'sleep 15', said], 'no attempt meets what the last one left');
	assert.equal(install(9).status, 1, 'a lasting refusal stays red');
	const lost = install(0, { FORGETS: 'yes' });
	assert.equal(lost.status, 1, 'a manager that says yes and installs nothing');
	assert.match(lost.stderr, /::error::tools is not installed/);
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}

console.log(
	`[OK] ${read} Git reads and ${installs} installs of Android in the workflows survive a short outage.`
);
