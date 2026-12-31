// tools/test/test-linux-elf-needed-closure.cjs

/**
 * ==============================================================================
 * MODULE: Linux AppImage Needed-Library Closure
 * DESCRIPTION:
 * Pins {tools.build}/linux/check-elf-needed-closure.cjs: every library a bundled ELF
 * file needs is in the image or on the documented recipient list, an unbundled
 * dependency fails, and the build and the install job both run the check.
 *
 * FEATURES & RATIONALE:
 * 1. Real ELF files: a gcc-built executable needing a shared library is checked
 *    with the real readelf, bundled (passes) and then removed from the tree
 *    (fails, naming the library). Without gcc that control is reported skipped.
 * 2. The recipient list is data with a reason per group; its glibc baseline is
 *    the ceiling the symbol-version check enforces, and musl is documented as
 *    unsupported.
 * 3. Fixtures allocate with os.tmpdir() and never assume TMPDIR.
 * ==============================================================================
 */

'use strict';

const { REPO_ROOT: ROOT, expand: repoPath, abs: repoAbs } = require('#paths');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync, spawnSync } = require('node:child_process');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const Closure = require('../build/linux/check-elf-needed-closure.cjs');
const Ceiling = require('../build/linux/check-elf-glibc-ceiling.cjs');

const read = (relative) => readSpelled(path.join(ROOT, relative));
const data = JSON.parse(fs.readFileSync(Closure.RECIPIENT_LIBRARIES, 'utf8'));
const recipient = Closure.recipientLibraries(data);
let passed = 0;
let skipped = 0;

// 1. Parsing.
const DYNAMIC = [
	'Dynamic section at offset 0x2d98 contains 28 entries:',
	'  Tag        Type                         Name/Value',
	' 0x0000000000000001 (NEEDED)             Shared library: [libayatana-indicator3.so.7]',
	' 0x0000000000000001 (NEEDED)             Shared library: [libc.so.6]',
	' 0x000000000000000e (SONAME)             Library soname: [libayatana-appindicator3.so.1]',
	' 0x000000000000001d (RUNPATH)            Library runpath: [$ORIGIN]'
].join('\n');
assert.deepEqual(Closure.parseDynamic(DYNAMIC), {
	needed: ['libayatana-indicator3.so.7', 'libc.so.6'],
	soname: 'libayatana-appindicator3.so.1'
});
assert.deepEqual(Closure.parseDynamic(' (NEEDED) Shared library: [libc.so.6]bad]'), {
	needed: ['libc.so.6]bad'],
	soname: null
});
assert.throws(() => Closure.parseDynamic(' (NEEDED) Shared library: [broken'), /unreadable/);
passed++;

// 2. The recipient list.
assert.equal(
	data.baseline.glibc,
	Ceiling.GLIBC_CEILING,
	'the documented baseline is the enforced ceiling'
);
assert.equal(data.baseline.reference_image, Ceiling.OLDEST_LTS_IMAGE);
assert.match(data.baseline.musl, /unsupported/);
assert.match(data.baseline.musl, /startup\.linux_appimage_musl_body/);
assert.ok(recipient.has('libc.so.6') && recipient.has('ld-linux-x86-64.so.2'));
assert.ok(recipient.has('libgtk-3.so.0') && recipient.has('libstdc++.so.6'));
assert.ok(!recipient.has('libcurl.so.4'), "curl is bundled, never the recipient's");
assert.ok(!recipient.has('libselinux.so.1'));
assert.throws(
	() =>
		Closure.recipientLibraries({ version: 1, groups: [{ id: 'x', reason: 'short', sonames: [] }] }),
	/reason/
);
assert.throws(
	() =>
		Closure.recipientLibraries({
			version: 1,
			groups: [{ id: 'x', reason: 'r'.repeat(50), sonames: ['liba.so.1', 'liba.so.1'] }]
		}),
	/twice/
);
for (const invalid of [
	{ prefixes: [''] },
	{ prefixes: [null] },
	{ prefixes: 'lib' },
	{ sonames: [''] },
	{ sonames: [null] },
	{ sonames: 'libx.so' }
]) {
	assert.throws(
		() =>
			Closure.recipientLibraries({
				version: 1,
				groups: [{ id: 'invalid', reason: 'r'.repeat(50), ...invalid }]
			}),
		/recipient library/
	);
}
passed++;

// 3. The check over a tree, with injected readelf output.
function tree(files) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-needed-'));
	for (const [name, content] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(root, name)), { recursive: true });
		fs.writeFileSync(path.join(root, name), content);
	}
	return root;
}
const ELF = Buffer.alloc(18);
Buffer.from([0x7f, 0x45, 0x4c, 0x46, 2, 1]).copy(ELF);
ELF.writeUInt16LE(3, 16); // ET_DYN
const dynamics = {
	'usr/bin/luajit':
		' (NEEDED) Shared library: [libc.so.6]\n (NEEDED) Shared library: [libluv.so.1]',
	'usr/lib/libluv.so.1.0':
		' (SONAME) Library soname: [libluv.so.1]\n (NEEDED) Shared library: [libc.so.6]'
};
const good = tree({
	'usr/bin/luajit': ELF,
	'usr/lib/libluv.so.1.0': ELF,
	'usr/lib/ergopti/x.lua': 'x'
});
const injected = (file) => dynamics[path.relative(good, file).split(path.sep).join('/')];
let result = Closure.checkClosure([good], injected, recipient);
assert.equal(result.checked.length, 2);
assert.deepEqual(
	result.violations.map((entry) => entry.needed),
	['libluv.so.1'],
	'an internal SONAME does not create a filesystem entry'
);
fs.symlinkSync('libluv.so.1.0', path.join(good, 'usr/lib/libluv.so.1'));
result = Closure.checkClosure([good], injected, recipient);
assert.deepEqual(result.violations, [], 'a real bundled SONAME symlink resolves');
dynamics['usr/bin/luajit'] += '\n (NEEDED) Shared library: [libselinux.so.1]';
result = Closure.checkClosure([good], injected, recipient);
assert.deepEqual(
	result.violations.map((v) => [path.basename(v.path), v.needed]),
	[['luajit', 'libselinux.so.1']],
	'an unbundled dependency that is not on the recipient list fails'
);
assert.equal(Closure.checkClosure([tree({ 'a.txt': 'x' })], injected, recipient).checked.length, 0);
if (process.platform === 'linux') {
	for (const kind of ['text', 'dangling', 'external']) {
		const image = tree({ 'usr/bin/program': ELF });
		const lib = path.join(image, 'usr/lib/libprivate.so.1');
		fs.mkdirSync(path.dirname(lib), { recursive: true });
		if (kind === 'text') fs.writeFileSync(lib, 'not a shared library');
		else if (kind === 'dangling') fs.symlinkSync('missing.so', lib);
		else {
			const foreign = tree({ 'outside.so': ELF });
			fs.symlinkSync(path.join(foreign, 'outside.so'), lib);
		}
		const checked = Closure.checkClosure(
			[image],
			() => ' (NEEDED) Shared library: [libprivate.so.1]',
			recipient
		);
		assert.deepEqual(
			checked.violations.map((entry) => entry.needed),
			['libprivate.so.1'],
			`${kind} does not provide a bundled library`
		);
	}
	const image = tree({ 'usr/bin/program': ELF, 'usr/lib/actual.so': ELF });
	fs.symlinkSync('actual.so', path.join(image, 'usr/lib/libprivate.so.1'));
	const checked = Closure.checkClosure(
		[image],
		(file) =>
			path.basename(file) === 'program' ? ' (NEEDED) Shared library: [libprivate.so.1]' : '',
		recipient
	);
	assert.deepEqual(checked.violations, [], 'a bundled symlink to a bundled ELF remains valid');
}

// The network runtime's curl closure needs the GLib closure the stager leaves
// to the recipient (recipient_dependencies); the first hosted build refused it.
const network = tree({ 'usr/bin/curl': ELF, 'usr/lib/libp11-kit.so.0': ELF });
const networkDynamics = {
	'usr/bin/curl': ' (NEEDED) Shared library: [libz.so.1]\n (NEEDED) Shared library: [libc.so.6]',
	'usr/lib/libp11-kit.so.0':
		' (SONAME) Library soname: [libp11-kit.so.0]\n (NEEDED) Shared library: [libffi.so.8]'
};
result = Closure.checkClosure(
	[network],
	(file) => networkDynamics[path.relative(network, file).split(path.sep).join('/')],
	recipient
);
assert.equal(result.checked.length, 2);
assert.deepEqual(result.violations, [], "the stager's GLib closure is on the recipient list");
passed++;

// 4. Real ELF files and the real readelf.
const gcc = spawnSync('gcc', ['--version'], { encoding: 'utf8' });
const readelf = spawnSync('readelf', ['--version'], { encoding: 'utf8' });
if (gcc.status === 0 && readelf.status === 0) {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-needed-real-'));
	const source = (name, text) => fs.writeFileSync(path.join(work, name), text);
	source('lib.c', 'int ergopti_answer(void) { return 42; }\n');
	source(
		'main.c',
		'int ergopti_answer(void);\nint main(void) { return ergopti_answer() == 42 ? 0 : 1; }\n'
	);
	execFileSync('gcc', [
		'-shared',
		'-fPIC',
		'-Wl,-soname,libergoptifixture.so.7',
		'-o',
		path.join(work, 'libergoptifixture.so.7'),
		path.join(work, 'lib.c')
	]);
	execFileSync('gcc', [
		'-o',
		path.join(work, 'main'),
		path.join(work, 'main.c'),
		'-L' + work,
		'-l:libergoptifixture.so.7'
	]);
	const image = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-needed-image-'));
	fs.mkdirSync(path.join(image, 'usr/bin'), { recursive: true });
	fs.mkdirSync(path.join(image, 'usr/lib'), { recursive: true });
	fs.copyFileSync(path.join(work, 'main'), path.join(image, 'usr/bin/main'));
	fs.copyFileSync(
		path.join(work, 'libergoptifixture.so.7'),
		path.join(image, 'usr/lib/libergoptifixture.so.7')
	);
	const readDynamic = (file) =>
		execFileSync('readelf', ['--dynamic', '--wide', file], {
			encoding: 'utf8',
			env: { ...process.env, LC_ALL: 'C' }
		});
	const bracketLibrary = path.join(work, 'libbracket.so');
	execFileSync('gcc', [
		'-shared',
		'-fPIC',
		'-Wl,-soname,libc.so.6]bad',
		'-o',
		bracketLibrary,
		path.join(work, 'lib.c')
	]);
	execFileSync('gcc', [
		'-o',
		path.join(work, 'bracket-main'),
		path.join(work, 'main.c'),
		'-L' + work,
		'-l:libbracket.so'
	]);
	const bracketImage = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-needed-bracket-'));
	fs.copyFileSync(path.join(work, 'bracket-main'), path.join(bracketImage, 'program'));
	assert.deepEqual(
		Closure.checkClosure([bracketImage], readDynamic, recipient).violations.map(
			(entry) => entry.needed
		),
		['libc.so.6]bad'],
		'a real ELF dependency is not truncated into a recipient library'
	);
	let real = Closure.checkClosure([image], readDynamic, recipient);
	assert.deepEqual(real.violations, [], 'a bundled library resolves in a real executable');
	fs.renameSync(
		path.join(image, 'usr/lib/libergoptifixture.so.7'),
		path.join(image, 'usr/lib/renamed.so')
	);
	real = Closure.checkClosure([image], readDynamic, recipient);
	assert.deepEqual(
		real.violations.map((entry) => entry.needed),
		['libergoptifixture.so.7'],
		'a real ELF SONAME alone cannot stand in for the library pathname'
	);
	fs.symlinkSync('renamed.so', path.join(image, 'usr/lib/libergoptifixture.so.7'));
	real = Closure.checkClosure([image], readDynamic, recipient);
	assert.deepEqual(real.violations, [], 'the actual alias supplies the required pathname');
	fs.rmSync(path.join(image, 'usr/lib/libergoptifixture.so.7'));
	real = Closure.checkClosure([image], readDynamic, recipient);
	assert.deepEqual(
		real.violations.map((v) => v.needed),
		['libergoptifixture.so.7'],
		'the same executable fails once its library is left out of the image'
	);
	// An ELF executable with the needed filename is not a loadable library.
	source('pretend.c', 'int main(void) { return 0; }\n');
	execFileSync('gcc', [
		'-no-pie',
		'-o',
		path.join(image, 'usr/lib/libergoptifixture.so.7'),
		path.join(work, 'pretend.c')
	]);
	real = Closure.checkClosure([image], readDynamic, recipient);
	assert.ok(
		real.violations.some((entry) => entry.needed === 'libergoptifixture.so.7'),
		'an ET_EXEC binary cannot provide a shared library'
	);
	fs.unlinkSync(path.join(image, 'usr/lib/libergoptifixture.so.7'));
	execFileSync('gcc', [
		'-fPIE',
		'-pie',
		'-o',
		path.join(image, 'usr/lib/libergoptifixture.so.7'),
		path.join(work, 'pretend.c')
	]);
	real = Closure.checkClosure([image], readDynamic, recipient);
	assert.ok(
		real.violations.some((entry) => entry.needed === 'libergoptifixture.so.7'),
		'a PIE executable cannot provide a shared library'
	);
	fs.unlinkSync(path.join(image, 'usr/lib/libergoptifixture.so.7'));
	const cli = spawnSync(
		process.execPath,
		[repoAbs('tools.build', 'linux/check-elf-needed-closure.cjs'), image],
		{ encoding: 'utf8' }
	);
	assert.equal(cli.status, 1);
	assert.match(cli.stderr, /libergoptifixture\.so\.7/);
	passed++;
} else {
	skipped++;
	console.log('[SKIP] real ELF control: gcc or readelf is not installed here.');
}

// 5. Wiring: the build and the install job run the check.
const builder = read(repoPath('{tools.build}/linux/appimage/build-linux-appimage.sh'));
assert.match(builder, /\nnode "\$SCRIPT_DIR\/\.\.\/check-elf-needed-closure\.cjs" "\$APPDIR"\n/);
assert.ok(
	builder.indexOf('check-elf-glibc-ceiling.cjs" "$APPDIR"') <
		builder.indexOf('check-elf-needed-closure.cjs" "$APPDIR"'),
	'the closure check follows the symbol-version check'
);
const workflow = read(repoPath('{github.workflows}/ci-linux.yml'));
assert.ok(
	workflow.includes(
		repoPath('node {tools.build}/linux/check-elf-needed-closure.cjs squashfs-root pkg')
	),
	'the install job checks the extracted image and the packages'
);
assert.ok(
	workflow.includes(
		repoPath('bash {tools.build}/linux/appimage/appimage-distro-sweep.sh "$(find pkg -name')
	),
	'the install job launches the image on the distribution matrix, Alpine refusal included'
);
assert.match(
	read(repoPath('{tools.build}/linux/appimage/appimage-distro-sweep.sh')),
	/alpine:latest/
);
const readme = read(repoPath('{ergoptia.linux}/README.md'));
assert.match(
	readme,
	/linux_appimage_recipient_libraries\.json/,
	'the README names the recipient list'
);
passed++;

console.log(`[OK] AppImage needed-library closure: ${passed} group(s) passed, ${skipped} skipped.`);
