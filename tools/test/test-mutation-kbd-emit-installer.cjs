// tools/test/test-mutation-kbd-emit-installer.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout Installer Script Test
 * DESCRIPTION:
 * The exact NSIS script of a layout installer for a model whose names hold
 * quotes and « $ », every file it places removed again, and the script NSIS
 * accepts without a warning; the refused names; the comments and the compiled
 * bytes of the generic installer against the shipped one; and the makensis
 * calls, stood in for, with what is said when it is missing, refuses a script
 * or is another release.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { windowsBuild } = require('../lib/layouts/generator.cjs');
const { loadWithTools } = require('./lib/mutation-kbd-emit-spawn.cjs');
const { FULL_NSIS } = require('./lib/mutation-kbd-emit-golden-nsis.cjs');
const { fullModel, minimalModel } = require('./lib/mutation-kbd-emit-model.cjs');
const StubCodegen = require('../codegen/layouts/codegen-kbd-setup-stub-js.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const GENERATOR = repoPaths.rel('generator', 'src', 'windows', 'kbd-dll', 'installer.cjs');
const Installer = windowsBuild('installer.cjs');

const ARCHES = ['x86', 'wow64', 'x64', 'arm64'];
const images = () => Object.fromEntries(ARCHES.map((arch) => [arch, Buffer.from(`${arch} image`)]));

// --- A layout's own installer ---

const script = Installer.emitNsis(fullModel(), { output: 'full-setup.exe' });
assert.equal(script, FULL_NSIS);
// Every file a Section places is deleted by the uninstaller, in both system folders.
for (const folder of ['System32', 'SysWOW64'])
	assert.ok(script.includes(`Delete /REBOOTOK "$WINDIR\\${folder}\\small1.dll"`), folder);

// The publisher defaults to Ergopti and the language is written in capitals.
const mini = Installer.emitNsis({ ...minimalModel(), lcid: '0c0c' }, { output: 'a "b" $c.exe' });
assert.ok(mini.includes('"Publisher" "Ergopti"\n'));
assert.ok(mini.includes('InstallLayoutOrTip(w "0C0C:$KLID", i 0)'));
assert.ok(mini.includes('StrCpy $KLID "a0$10c0c"'));
assert.ok(mini.includes('OutFile "a $\\"b$\\" $$c.exe"\n'));

// A control character or a missing name is refused, with the field it is in.
for (const bad of ['\u0000', 'a\nb', '\u001f', 7])
	assert.throws(
		() => Installer.emitNsis({ ...minimalModel(), company: bad }, { output: 'x.exe' }),
		{ message: 'kbd_installer_text: company' }
	);
for (const output of ['a\tb', undefined])
	assert.throws(() => Installer.emitNsis(minimalModel(), { output }), {
		message: 'kbd_installer_text: output'
	});
assert.ok(Installer.emitNsis(minimalModel(), { output: ' ~é.exe' }).includes('OutFile " ~é.exe"'));
assert.throws(
	() => Installer.emitNsis({ ...minimalModel(), dll_name: 'x y' }, { output: 'x.exe' }),
	/kbd_dll_name/
);

// --- makensis stood in for ---

const fine = (stdout) => ({ status: 0, stdout, stderr: '' });
const gone = { error: new Error('spawn ENOENT'), status: null };

/** An installer module whose makensis gives `version` and then compiles with `compiled`. */
function standIn(version, compiled = () => undefined) {
	return loadWithTools('installer.cjs', (tool, args, options) =>
		args[0] === '-VERSION' ? version : compiled(args, options)
	);
}

let tools = standIn(fine(' v3.10-2\n'));
assert.equal(tools.module.makensisAvailable(), true);
assert.equal(tools.module.makensisVersion(), 'v3.10-2');
assert.deepEqual(
	tools.calls.map((call) => [call.tool, call.args, call.options]),
	[
		['makensis', ['-VERSION'], undefined],
		['makensis', ['-VERSION'], { encoding: 'utf8' }]
	]
);
assert.equal(standIn(gone).module.makensisAvailable(), false);
assert.throws(() => standIn(gone).module.makensisVersion(), {
	message: 'kbd_installer_tool: spawn ENOENT'
});
assert.throws(() => standIn({ status: 1 }).module.makensisVersion(), {
	message: 'kbd_installer_tool: makensis -VERSION failed'
});

// The generic installer is only built with the release its bytes are pinned to.
assert.equal(Installer.STUB_MAKENSIS_VERSION, 'v3.10-2');
tools = standIn(fine('v3.09\n'));
assert.throws(() => tools.module.buildStub(), {
	message:
		'kbd_installer_version: makensis v3.09 builds other bytes than the pinned v3.10-2; ' +
		'build the stub with that release, or move the pin (installer.cjs ' +
		'STUB_MAKENSIS_VERSION) and regenerate with npm run codegen:kbd-setup-stub:js'
});
assert.equal(tools.calls.length, 1, 'nothing is compiled');

/** A compile that records its folder's files and writes the installer `file`. */
function writing(file, seen) {
	return (args, options) => {
		seen.cwd = options.cwd;
		seen.options = options;
		seen.args = args;
		for (const entry of fs.readdirSync(options.cwd, { recursive: true })) {
			const full = path.join(options.cwd, entry);
			if (fs.statSync(full).isFile())
				seen.files[entry.split(path.sep).join('/')] = fs.readFileSync(full, 'utf8');
		}
		fs.writeFileSync(path.join(options.cwd, file), `built ${file}`);
	};
}

/** Checks the one compile call of a build, and that its folder is gone. */
function compiledIn(seen, prefix, source) {
	assert.deepEqual(seen.args, ['-V2', '-INPUTCHARSET', 'UTF8', source]);
	assert.equal(seen.options.encoding, 'utf8');
	assert.equal(seen.options.env.LC_ALL, 'C.UTF-8');
	assert.equal(seen.options.env.PATH, process.env.PATH);
	assert.match(path.basename(seen.cwd), prefix);
	assert.ok(!fs.existsSync(seen.cwd), 'the temporary folder is removed');
}

let seen = { files: {} };
const stubbed = standIn(fine('v3.10-2\n'), writing(Installer.STUB_FILE, seen)).module.buildStub();
assert.equal(stubbed.script, Installer.emitStubNsis());
assert.equal(stubbed.file, 'ergopti-layout-setup.exe');
assert.equal(String(stubbed.bytes), 'built ergopti-layout-setup.exe');
assert.deepEqual(seen.files, { 'stub.nsi': stubbed.script });
compiledIn(seen, /^kbd-stub-/, 'stub.nsi');

seen = { files: {} };
const layout = standIn(undefined, writing('mini-setup.exe', seen)).module.buildInstaller(
	minimalModel(),
	images()
);
assert.equal(layout.file, 'mini-setup.exe');
assert.equal(layout.script, Installer.emitNsis(minimalModel(), { output: 'mini-setup.exe' }));
assert.equal(String(layout.bytes), 'built mini-setup.exe');
assert.deepEqual(seen.files, {
	'installer.nsi': layout.script,
	'x86/mini.dll': 'x86 image',
	'wow64/mini.dll': 'wow64 image',
	'x64/mini.dll': 'x64 image',
	'arm64/mini.dll': 'arm64 image'
});
compiledIn(seen, /^kbd-installer-/, 'installer.nsi');

for (const arch of ARCHES) {
	tools = standIn(undefined);
	const partial = images();
	delete partial[arch];
	assert.throws(() => tools.module.buildInstaller(minimalModel(), partial), {
		message: `kbd_installer_image: ${arch}`
	});
	assert.equal(tools.calls.length, 0);
}

// A missing or refusing compiler is said, with the end of what it printed.
for (const [result, message] of [
	[gone, 'kbd_installer_tool: spawn ENOENT'],
	[
		{ status: 1, stdout: `  ${'a'.repeat(3000)}`, stderr: 'bad line 3\n ' },
		`kbd_installer_build: ${'a'.repeat(1990)}bad line 3`
	]
]) {
	let cwd;
	tools = standIn(undefined, (args, options) => {
		cwd = options.cwd;
		return result;
	});
	assert.throws(() => tools.module.buildInstaller(minimalModel(), images()), { message });
	assert.ok(!fs.existsSync(cwd), 'the temporary folder is removed');
}

// --- With the real makensis ---

assert.ok(
	Installer.makensisAvailable(),
	'makensis is required (tools/ci/runner/ubuntu_apt.py nsis)'
);
// NSIS reads the names with quotes and « $ » and builds the installer.
assert.equal(Installer.buildInstaller(fullModel(), images()).file, 'small1-setup.exe');
// The shipped generic installer is the reviewed one: the script still compiles to it.
assert.ok(
	Installer.buildStub().bytes.equals(fs.readFileSync(StubCodegen.stubPath())),
	'the generic installer script no longer builds the shipped file'
);
// What the compiler does not read: the comments of the generic script.
const stub = Installer.emitStubNsis();
const side = (name) => [
	`; ${name} side: $OK is 1 when every character of $TEXTIN is in $ALLOWED, $R3 its length.`,
	'; It works in $R3 to $R9: a caller takes its own values after the call.',
	'; Reads $FOLDER\\layout.ini and refuses any file but the exact one layoutIni writes.',
	"; Refuses a KLID out of this installer's range a001<LCID> to a0ff<LCID>."
];
assert.deepEqual(
	stub.split('\n').filter((line) => line.startsWith(';')),
	[
		`; Generated by ${GENERATOR} (emitStubNsis); edit the generator instead.`,
		...side('Install'),
		...side('Uninstall'),
		'; The first free KLID a0nn<LCID>: no installed layout may use it.',
		'; A Layout Id one above every installed one, so no two layouts share it.',
		'; Removes the values of a current-user list whose data is $R0.'
	]
);
assert.ok(stub.endsWith('\tRMDir "$INSTDIR"\nSectionEnd\n'));

// NSIS defaults make these lines change no byte today; they are stated all the same.
const HEADER = String.raw`Unicode true
ManifestDPIAware true
!include "LogicLib.nsh"
!include "x64.nsh"
!include "WinVer.nsh"
!include "FileFunc.nsh"
!include "StrFunc.nsh"
@{StrCase}
@{UnStrCase}
Name "Ergopti keyboard layout"
OutFile "ergopti-layout-setup.exe"
RequestExecutionLevel admin
ShowInstDetails show
ShowUninstDetails show
Var KLID`.replaceAll('@{', '$' + '{');
assert.ok(stub.includes(`\n${HEADER}\nVar LAYOUTID\n`), 'the header of the generic script');
assert.ok(stub.includes('\nPage instfiles\nUninstPage uninstConfirm\nUninstPage instfiles\n\n'));

// What other modules read from this one.
assert.equal(Installer.LAYOUTS_KEY, 'SYSTEM\\CurrentControlSet\\Control\\Keyboard Layouts');
assert.deepEqual([...Installer.STUB_INI_KEYS], ['dll_name', 'lcid', 'layout_text', 'company']);
assert.equal(Installer.layoutIni(minimalModel())[0], 0xff);

console.log('[OK] kbd installer script: text, names, makensis calls and the shipped stub');
