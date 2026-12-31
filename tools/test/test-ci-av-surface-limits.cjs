// tools/test/test-ci-av-surface-limits.cjs

/**
 * ==============================================================================
 * MODULE: Shipped Antivirus Surface Limit Tests
 * DESCRIPTION:
 * Holds each executable header the gate recognizes, what it reports for each
 * occurrence, every policy it refuses and the files it takes for the Linux
 * bundle, on planted texts and a planted checkout.
 *
 * ROOT CAUSE ENCODED:
 * The fixtures covered one header of each family and the repository's own
 * policy, so a header, a refusal or a package file could be lost unseen.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Gate = require('../ci/security/shipped-av-surface.cjs');
const { rel } = require('../lib/repo-paths.cjs');
const { plantedRepo } = require('./lib/planted-repo.cjs');
const { assertSilentImport } = require('./lib/silent-import.cjs');

// The first bytes of each executable format, as their specifications give them.
const MAGICS = Object.entries({
	pe: ['4d5a9000'],
	elf: ['7f454c46'],
	macho: ['feedface', 'feedfacf', 'cefaedfe', 'cffaedfe', 'cafebabe']
}).flatMap(([kind, headers]) => headers.map((hex) => [kind, [...Buffer.from(hex, 'hex')]]));
const SENTENCE = ['This program', 'cannot be run', 'in DOS mode'].join(' ');

function eachHeaderIsKnownInEachSpelling() {
	for (const [kind, magic] of MAGICS) {
		const bytes = [...magic, ...Array(32).fill(1)];
		assert.equal(Gate.magicOf(magic), kind, String(magic));
		for (let at = 0; at < magic.length; at++) {
			const other = [...magic];
			other[at] ^= 0x10;
			// The two bytes after « MZ » decide only the fourth.
			if (kind === 'pe' && at === 2) continue;
			assert.equal(Gate.magicOf(other), null, String(other));
		}
		assert.equal(Gate.magicOf(magic.slice(0, -1)), null, `short ${magic}`);
		const base64 = Buffer.from(bytes).toString('base64');
		assert.deepEqual(Gate.embeddedExecutables(`x "${base64}"`), [`${kind} as base64 at 3`]);
		const hex = Buffer.from(bytes).toString('hex');
		assert.deepEqual(Gate.embeddedExecutables(`x ${hex}`), [`${kind} as hex at 2`]);
		const array = bytes.slice(0, 9).map((b) => `0x${b.toString(16)}`);
		assert.deepEqual(Gate.embeddedExecutables(`v=[${array.join(', ')}, 1]`), [
			`${kind} as a byte array at 3`
		]);
		assert.deepEqual(Gate.embeddedExecutables(`v=[${bytes.slice(0, 9).join(' ,')},1]`), [
			`${kind} as a byte array at 3`
		]);
	}
	assert.equal(Gate.magicOf([0x4d, 0x5a, 0x90, 0x01]), null, 'a bare « MZ » prefix');
	assert.equal(Gate.magicOf([0x4d, 0x5a]), null);
	assert.deepEqual(Gate.embeddedExecutables(`a ${SENTENCE} b ${SENTENCE}`), [
		'the PE DOS stub sentence at 2',
		`the PE DOS stub sentence at ${2 + SENTENCE.length + 3}`
	]);
	for (let shift = 0; shift < 3; shift++) {
		const encoded = Buffer.from(`${'x'.repeat(shift)}${SENTENCE}xyz`).toString('base64');
		// The match starts past the characters shared with what precedes the sentence.
		assert.deepEqual(Gate.embeddedExecutables(encoded), [
			`the PE DOS stub sentence at ${[0, 2, 3][shift]}`
		]);
		// The last character every encoding of the sentence shares must be there.
		const alone = Buffer.from(`${'x'.repeat(shift)}${SENTENCE}`).toString('base64');
		const cut = alone.slice(0, alone.length - 5);
		assert.deepEqual(Gate.embeddedExecutables(`${cut}!`), [], `shift ${shift}`);
	}
	const parts = ['This program', 'cannot be run', 'in DOS mode', 'This program cannot be run '];
	for (const part of parts) assert.deepEqual(Gate.embeddedExecutables(part), [], part);
}

const why = 'heuristics flag this as a dropper';
const rule = (more) => ({ id: 'r', kind: 'pattern', scope: 'shipped', why, pattern: 'x', ...more });
const policy = (...rules) => ({ schema: 1, rules });
const entry = { path: 'a', count: 1, reason: 'kept for the installer test' };

function aMalformedPolicyIsRefused() {
	const refused = (given, message) =>
		assert.throws(() => Gate.validatePolicy(given), message, JSON.stringify(given));
	const shape = /must declare schema 1 and rules\./;
	for (const given of [null, { schema: 2, rules: [] }, { schema: 1, rules: {} }, { rules: [] }])
		refused(given, shape);
	refused(policy(rule({ id: 1 })), /^Error: rule id 1$/);
	refused(policy(rule(), rule()), /^Error: rule id r$/);
	refused(policy(rule({ kind: 'other' })), /r: unknown kind other/);
	refused(policy(rule({ scope: 'all' })), /r: scope must be shipped or tracked/);
	for (const text of [undefined, 'x'.repeat(19)])
		refused(policy(rule({ why: text })), /r: why the heuristics flag it is required/);
	for (const given of [
		rule({ pattern: '(' }),
		rule({ kind: 'file_type', extensions: '(' }),
		rule({ kind: 'temp_staging', temp: '(', executable: 'x' }),
		rule({ kind: 'temp_staging', temp: 'x', executable: '(' })
	])
		refused(policy(given), SyntaxError);
	for (const allow of [
		{ ...entry, path: 1 },
		{ ...entry, count: 1.5 },
		{ ...entry, count: 0 }
	])
		refused(policy(rule({ allow: [allow] })), /needs a path and a positive count/);
	for (const reason of [undefined, 'x'.repeat(19)])
		refused(policy(rule({ allow: [{ ...entry, reason }] })), /r: a needs a reason/);
	const invalid = { schema: 2, rules: [] };
	assert.throws(
		() => Gate.check(invalid, { shipped: [], tracked: [] }, () => ''),
		shape,
		'a check runs on a valid policy only'
	);
	const whole = policy(
		rule({ why: 'x'.repeat(20), allow: [{ ...entry, reason: 'x'.repeat(20) }] }),
		rule({ id: 's', kind: 'embedded', scope: 'tracked' })
	);
	assert.equal(Gate.validatePolicy(whole), whole);
}

function theErrorsCountEachOccurrence() {
	const texts = { a: 'x x x x', b: 'x', c: null };
	const reads = [];
	const run = (rules, files = ['a', 'b', 'c']) =>
		Gate.check(policy(...rules), { shipped: files, tracked: [] }, (file) => {
			reads.push(file);
			return texts[file];
		});
	const two = run([rule(), rule({ id: 's', allow: [{ ...entry, count: 3 }] })]);
	assert.deepEqual(reads, ['a', 'b', 'c'], 'each file is read once');
	assert.deepEqual(two.errors, [
		`r: a (at 0; at 2; at 4) — ${why}`,
		`r: b (at 0) — ${why}`,
		's: a has 4 occurrences, allowed 3',
		`s: b (at 0) — ${why}`
	]);
	assert.deepEqual(two.counts, { r: { a: 4, b: 1 }, s: { a: 4, b: 1 } });
	assert.deepEqual(run([rule({ allow: [{ ...entry, count: 4 }] })], ['a']).errors, []);
	assert.deepEqual(run([rule({ allow: [{ ...entry, count: 5 }] })], ['a']).errors, [
		'r: a now has 4 occurrences; lower its allow-list entry from 5'
	]);
	assert.deepEqual(Gate.occurrences(rule({ files: 'A$' }), 'x/a', 'x'), ['at 0']);
	assert.deepEqual(Gate.occurrences(rule({ files: 'b$' }), 'x/a', 'x'), []);
	assert.deepEqual(Gate.occurrences(rule({ pattern: 'X' }), 'a', 'x'), ['at 0']);
	const staging = rule({ kind: 'temp_staging', temp: 'TEMP', executable: 'EXE' });
	assert.deepEqual(Gate.occurrences(staging, 'a', 'temp\ntemp a.exe\na.exe'), ['line 2']);
	const type = rule({ kind: 'file_type', extensions: 'VBS$' });
	assert.deepEqual(Gate.occurrences(type, 'a.vbs', null), ['a.vbs']);
	assert.deepEqual(Gate.occurrences(type, 'a.vbsx', 'x'), []);
}

function scriptsAreReadAsTheyCompile(root) {
	const script = [
		'a ; comment',
		'; comment',
		'b;kept',
		'/*',
		'hidden',
		'*/',
		'/* one line */',
		'c',
		'  /*',
		'hidden',
		'  */',
		'd'
	].join('\n');
	const compiled = ['a ', '', 'b;kept', '', '', '', '', 'c', '', '', '', 'd'].join('\n');
	assert.equal(Gate.stripAhkComments(script), compiled);
	fs.writeFileSync(path.join(root, 'a.ahk'), script);
	fs.writeFileSync(path.join(root, 'a.txt'), script);
	fs.writeFileSync(path.join(root, 'binary'), Buffer.from([0x41, 0, 0x42]));
	assert.equal(Gate.readText(root, 'a.ahk'), compiled);
	assert.equal(Gate.readText(root, 'a.txt'), script);
	assert.equal(Gate.readText(root, 'binary'), null);
	assert.equal(Gate.readText(root, 'absent'), null);
	assert.throws(() => Gate.readText(root, '.'), /EISDIR/);
}

const LINUX = rel('ergoptia.linux');
const SHARED = rel('ergoptia.shared');
const BUILD = [
	`LINUX_SRC="\${REPO_ROOT}/${LINUX}"`,
	`SHARED_SRC="\${REPO_ROOT}/${SHARED}"`,
	'copy_tree "${LINUX_SRC}" "out" --exclude tests\\',
	'--exclude keep.lua',
	'copy_tree "${SHARED_SRC}/core/" "out/core" --exclude left.lua',
	'copy_tree "${REPO_ROOT}/extra" "out/extra"',
	''
].join('\n');
const HELPERS = `XKB_HELPERS_INSTALLER_FILES=(c.py\n d.py)\nXKB_HELPERS_DATA_FILES=("a.json" 'b.json')\n`;

/** The Linux bundle is what the build copies from the tracked files. */
function theLinuxBundleIsReadFromItsScripts(root) {
	const { git, write, commit } = plantedRepo(root);
	git('init', '-q');
	const build = `${rel('tools.build')}/linux/build-linux-driver.sh`;
	const helpers = `${LINUX}/install/xkb_helpers.sh`;
	write(build, BUILD);
	write(helpers, HELPERS);
	for (const file of ['main.lua', 'keep.lua', 'keep.lua.d/x.lua', 'tests/t.lua', 'testsuite.lua'])
		write(`${LINUX}/${file}`, '\n');
	write(`${SHARED}/core/core.lua`, '\n');
	write(`${SHARED}/other.lua`, '\n');
	write(`${SHARED}/core/left.lua`, '\n');
	write('extra/x.lua', '\n');
	commit('bundle');
	const data = rel('ergopti.linux.xkb_generation', 'data');
	const installer = rel('ergopti.linux.xkb_installation');
	assert.deepEqual(
		Gate.linuxFiles(root).sort(),
		[
			...[`${LINUX}/install/xkb_helpers.sh`, `${LINUX}/keep.lua.d/x.lua`, `${LINUX}/main.lua`],
			`${LINUX}/testsuite.lua`,
			`${SHARED}/core/core.lua`,
			`${data}/a.json`,
			`${data}/b.json`,
			`${installer}/c.py`,
			`${installer}/d.py`,
			'extra/x.lua'
		].sort()
	);
	const refused = (file, text, message) => {
		write(file, text);
		assert.throws(() => Gate.linuxFiles(root), message);
		write(build, BUILD);
		write(helpers, HELPERS);
	};
	refused(build, BUILD.replace('SHARED_SRC=', 'OTHER='), /no longer sets SHARED_SRC to /);
	refused(build, BUILD.replace('LINUX_SRC="', 'LINUX_SRC="x'), /no longer sets LINUX_SRC to /);
	refused(build, BUILD.replace(/^copy_tree.*\n/gm, ''), /has no copy_tree call/);
	refused(build, `${BUILD}copy_tree "\${OTHER}" "x"\n`, /copy_tree from unknown \$\{OTHER\}/);
	refused(helpers, 'XKB_HELPERS_DATA_FILES=()\n', /declares no XKB_HELPERS_INSTALLER_FILES/);
}

const SCRIPT = require.resolve('../ci/security/shipped-av-surface.cjs');

/** A POSIX script standing for an interpreter, answering the builder's file list. */
function interpreter(name, prefix) {
	const only = prefix ? `[ "$1" = "${prefix}" ] || exit 1\n` : '';
	return `#!/bin/sh\n${only}echo '{"files":[{"source":"by-${name}"}]}'\n`;
}

/** The Windows bundle is listed by its builder, run with whichever Python is there. */
function theWindowsBundleNeedsItsBuilder(root) {
	const builder = path.join(root, rel('tools.build'), 'release/build_static_bundle.py');
	fs.mkdirSync(path.dirname(builder), { recursive: true });
	fs.writeFileSync(builder, 'import sys\nsys.exit("no bundle here")\n');
	assert.throws(() => Gate.windowsFiles(root), /build_static_bundle\.py --list: no bundle here/);
	// Windows starts no shell script as an interpreter.
	if (process.platform === 'win32') return;
	const bin = path.join(root, 'bin');
	const listed = (commands) => {
		fs.rmSync(bin, { recursive: true, force: true });
		fs.mkdirSync(bin);
		for (const [name, prefix] of commands)
			fs.writeFileSync(path.join(bin, name), interpreter(name, prefix), { mode: 0o755 });
		const inherited = process.env.PATH;
		process.env.PATH = bin;
		try {
			return Gate.windowsFiles(root);
		} finally {
			process.env.PATH = inherited;
		}
	};
	assert.deepEqual(listed([['py', '-3']]), ['by-py']);
	assert.deepEqual(listed([['python', '']]), ['by-python']);
	assert.throws(() => listed([]), /Python 3 is required to list the Windows bundle/);
}

/** The command on this checkout, then with a policy the checkout does not satisfy. */
function theCommandPassesOrNamesTheFiles(root) {
	const passed = spawnSync(process.execPath, [SCRIPT], { encoding: 'utf8' });
	assert.equal(passed.status, 0, passed.stderr);
	for (const { id } of JSON.parse(fs.readFileSync(Gate.POLICY_PATH, 'utf8')).rules)
		assert.match(passed.stdout, new RegExp(`^  ${id}: \\d+ file\\(s\\) allowed$`, 'm'));
	const counted =
		/^\[OK\] shipped antivirus surface: [1-9]\d* shipped files \(Windows [1-9]\d*, macOS [1-9]\d*, Linux [1-9]\d*\) and [1-9]\d* tracked files$/m;
	assert.match(passed.stdout, counted);
	const stub = path.join(root, 'policy.cjs');
	// One single finding is enough to fail.
	const only = { id: 'strict', kind: 'file_type', extensions: '^README\\.md$', scope: 'tracked' };
	const strict = policy(rule(only));
	fs.writeFileSync(
		stub,
		`const fs = require('node:fs');
const read = fs.readFileSync;
fs.readFileSync = (file, ...more) =>
	file === ${JSON.stringify(Gate.POLICY_PATH)}
		? ${JSON.stringify(JSON.stringify(strict))}
		: read(file, ...more);
`
	);
	const failed = spawnSync(process.execPath, ['--require', stub, SCRIPT], {
		encoding: 'utf8',
		maxBuffer: 1 << 26
	});
	assert.equal(failed.status, 1);
	const expected = `[FAIL] shipped antivirus surface:\n  strict: README.md (README.md) — ${why}\n`;
	assert.equal(failed.stderr, expected);
	assert.doesNotMatch(failed.stdout, /\[OK\]/);
}

const root = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'av-surface-'));
try {
	eachHeaderIsKnownInEachSpelling();
	aMalformedPolicyIsRefused();
	theErrorsCountEachOccurrence();
	scriptsAreReadAsTheyCompile(root);
	theLinuxBundleIsReadFromItsScripts(root);
	theWindowsBundleNeedsItsBuilder(root);
	theCommandPassesOrNamesTheFiles(root);
	assertSilentImport(SCRIPT);
	console.log('PASS shipped antivirus surface: its headers, its refusals and its file lists');
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}
