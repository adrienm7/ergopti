// packages/layout/generator/tests/windows/unit/installer-stub-install.test.cjs

/**
 * ==============================================================================
 * MODULE: Generic Layout Installer Install Tests
 * DESCRIPTION:
 * A whole install and uninstall of the generic installer, the recorded KLID
 * range and the file-name length.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const Installer = require('../../../src/windows/kbd-dll/installer.cjs');
const Nsis = require('../../common/unit/lib/installer-fixtures.cjs');

const { ACCEPTED, PACKAGE, packaged, installDir, record, GOOD } = Nsis;
const { install, uninstall } = Nsis.stubRunner(Installer.emitStubNsis());

// ===================================
// ===== 2) Installing ===============
// ===================================

const IMAGES = [
	['x86', 'image x86', undefined],
	['x64', 'image x64', 'image wow64'],
	['arm64', 'image arm64', 'image wow64']
];

for (const [arch, native, wow] of IMAGES)
	test(`the package installs on ${arch} and uninstalls cleanly`, () => {
		const host = packaged({ arch });
		const outcome = install(host);
		assert.equal(outcome.aborted, false);
		assert.equal(outcome.redirected, true);
		assert.equal(host.files.text('C:\\Windows\\System32\\ergopti.dll'), native);
		assert.equal(host.files.text('C:\\Windows\\SysWOW64\\ergopti.dll'), wow);
		const dir = installDir(host);
		assert.equal(outcome.vars.OUTDIR, dir, 'the installer does not stay in a system folder');
		assert.equal(host.files.text(`${dir}\\uninstall.exe`), 'uninstaller');
		assert.deepEqual(
			host.files.get(`${dir}\\layout.ini`),
			host.files.get(`${PACKAGE}\\layout.ini`)
		);
		assert.deepEqual(Nsis.layoutKey(host, 'a001040c'), {
			'Layout File': 'ergopti.dll',
			'Layout Text': 'Ergopti',
			'Layout Display Name': '@%SystemRoot%\\system32\\ergopti.dll,-1000',
			'Layout Id': '0001'
		});
		assert.deepEqual(Nsis.uninstallKey(host, 'ergopti'), {
			DisplayName: 'Ergopti',
			Publisher: 'ACME Ltd',
			UninstallString: `"${dir}\\uninstall.exe"`,
			KLID: 'a001040c',
			NoModify: 1,
			NoRepair: 1
		});
		assert.deepEqual(host.profileCalls, [{ profile: '040C:a001040c', flags: 0 }]);
		assert.deepEqual(host.messages, []);

		host.profileCalls.length = 0;
		const removal = uninstall(host);
		assert.equal(removal.aborted, false);
		assert.equal(removal.redirected, true);
		assert.deepEqual(host.profileCalls, [{ profile: '040C:a001040c', flags: 1 }]);
		assert.equal(Nsis.layoutKey(host, 'a001040c'), undefined);
		assert.equal(Nsis.uninstallKey(host, 'ergopti'), undefined);
		assert.deepEqual(host.files.under('C:\\Windows'), []);
		assert.equal(host.files.exists(dir), false);
	});

for (const [name, values] of ACCEPTED)
	test(`a layout.ini with ${name} is installed`, () => {
		const all = { ...GOOD, ...values };
		const host = packaged({ values });
		assert.equal(install(host).aborted, false);
		const klid = `a001${all.lcid}`;
		assert.equal(Nsis.layoutKey(host, klid)['Layout File'], `${all.dll_name}.dll`);
		assert.equal(Nsis.layoutKey(host, klid)['Layout Text'], all.layout_text);
		assert.equal(Nsis.uninstallKey(host, all.dll_name).Publisher, all.company);
		assert.deepEqual(host.profileCalls, [
			{ profile: `${all.lcid.toUpperCase()}:${klid}`, flags: 0 }
		]);
	});

test('an upgrade keeps the recorded KLID, whatever is free below it', () => {
	for (const klid of ['a001040c', 'a00a040c', 'a0ff040c']) {
		const host = packaged();
		record(host, klid);
		assert.equal(install(host).aborted, false, klid);
		assert.equal(Nsis.layoutKey(host, klid)['Layout File'], 'ergopti.dll', klid);
		assert.equal(Nsis.uninstallKey(host, 'ergopti').KLID, klid);
	}
});

const OUT_OF_RANGE = [
	['index 00', 'a000040c'],
	['another first letter', 'b001040c'],
	['an upper-case prefix', 'A001040c'],
	['another language', 'a0010409'],
	['an upper-case index', 'a00A040c'],
	['an index that is not hexadecimal', 'a00g040c'],
	['seven characters', 'a001040'],
	['nine characters', 'a001040c0'],
	['a Windows layout', '0000040c']
];
const RANGE_MESSAGE = 'The recorded keyboard layout identifier is out of range.';

for (const [name, klid] of OUT_OF_RANGE) {
	test(`an install over a recorded KLID with ${name} is refused`, () => {
		const host = packaged();
		record(host, klid);
		const before = host.registry.snapshot();
		assert.equal(install(host).aborted, true);
		assert.deepEqual(host.messages, [RANGE_MESSAGE]);
		assert.deepEqual(host.registry.snapshot(), before);
		assert.deepEqual(host.files.under('C:\\Windows'), []);
		assert.deepEqual(host.profileCalls, []);
	});

	test(`an uninstall of a recorded KLID with ${name} deletes nothing`, () => {
		const host = packaged();
		assert.equal(install(host).aborted, false);
		record(host, klid);
		Nsis.addLayout(host, klid);
		const before = host.registry.snapshot();
		const files = host.files.under('C:\\');
		host.profileCalls.length = 0;
		assert.equal(uninstall(host).aborted, true);
		assert.deepEqual(host.messages, [RANGE_MESSAGE]);
		assert.deepEqual(host.registry.snapshot(), before);
		assert.deepEqual(host.files.under('C:\\'), files);
		assert.deepEqual(host.profileCalls, []);
	});
}

test('a nine-character file name is refused before the install', () => {
	const host = packaged({ values: { dll_name: 'abcdefghi' } });
	assert.equal(install(host).abortedIn, '.onInit');
	assert.deepEqual(host.messages, ['layout.ini names no valid layout file.']);
});
for (const [name, preload, left] of [
	['the only Preload entry', [['1', 'd0010409']], {}],
	[
		'one of two Preload entries',
		[
			['1', '0000040c'],
			['2', 'd0010409']
		],
		{ 1: '0000040c' }
	]
])
	test(`an uninstall removes the substitute named by ${name}`, () => {
		const host = packaged();
		assert.equal(install(host).aborted, false);
		const substitutes = 'Keyboard Layout\\Substitutes';
		host.registry.write('HKCU', substitutes, 'd0010409', 'a001040c');
		for (const [value, data] of preload)
			host.registry.write('HKCU', 'Keyboard Layout\\Preload', value, data);
		assert.equal(uninstall(host).aborted, false);
		assert.deepEqual(host.registry.values('HKCU', substitutes), {});
		assert.deepEqual(host.registry.values('HKCU', 'Keyboard Layout\\Preload'), left);
	});

test('an uninstall removes every substitute that names the layout, and no other', () => {
	const host = packaged();
	assert.equal(install(host).aborted, false);
	const substitutes = 'Keyboard Layout\\Substitutes';
	const preload = 'Keyboard Layout\\Preload';
	for (const [name, klid] of [
		['0000040c', '00000409'],
		['d0010409', 'a001040c'],
		['d0020409', 'a001040c']
	])
		host.registry.write('HKCU', substitutes, name, klid);
	// More entries stay in Preload than substitutes: its index must not carry over.
	for (const [i, name] of ['0000040c', '00000407', '00000410', 'd0010409', 'd0020409'].entries())
		host.registry.write('HKCU', preload, `${i + 1}`, name);
	assert.equal(uninstall(host).aborted, false);
	assert.deepEqual(host.registry.values('HKCU', substitutes), { '0000040c': '00000409' });
	assert.deepEqual(host.registry.values('HKCU', preload), {
		1: '0000040c',
		2: '00000407',
		3: '00000410'
	});
});
