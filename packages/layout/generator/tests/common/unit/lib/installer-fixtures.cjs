// packages/layout/generator/tests/common/unit/lib/installer-fixtures.cjs

/**
 * ==============================================================================
 * MODULE: Installer Test Fixtures
 * DESCRIPTION:
 * The in-memory Windows the installer scripts run on (a registry with 32 and
 * 64-bit views, a file system, a record of input profile calls and messages)
 * and the builders of the scenarios; installer-nsis.cjs runs the scripts.
 * ==============================================================================
 */

'use strict';

const LAYOUTS = 'SYSTEM\\CurrentControlSet\\Control\\Keyboard Layouts';
const UNINSTALL = 'Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall';
const { tokenize, split, run } = require('./installer-nsis.cjs');
const { WINDIR } = require('./installer-nsis-values.cjs');

// ===================================
// ===== 1) The In-Memory Machine ====
// ===================================

/** The registry: hives, case-blind names and the 32-bit view of HKLM\\Software on 64-bit Windows. */
function memoryRegistry(wide) {
	const keys = new Map();
	const low = (text) => text.toLowerCase();

	const keyPath = (hive, path, view) => {
		if (view === 64 && !wide) throw new Error('nsis: 64-bit registry view on 32-bit Windows');
		let full = path.replace(/\\+$/, '');
		if (wide && view === 32 && hive === 'HKLM')
			full = full.replace(/^software(?=\\|$)/i, 'Software\\WOW6432Node');
		return `${hive}\\${full}`;
	};
	const open = (full) => keys.get(low(full));
	const create = (full) => {
		const parts = full.split('\\');
		for (let n = 1; n <= parts.length; n++) {
			const path = parts.slice(0, n).join('\\');
			if (!open(path)) keys.set(low(path), { path, values: new Map() });
		}
		return open(full);
	};

	const registry = {
		write(hive, path, name, data, type = 'REG_SZ', view = wide ? 64 : 32) {
			create(keyPath(hive, path, view)).values.set(low(name), { name, data, type });
		},
		entry(hive, path, name, view = wide ? 64 : 32) {
			return open(keyPath(hive, path, view))?.values.get(low(name));
		},
		/** A value's data, or undefined when the key or the value is absent. */
		read(hive, path, name, view) {
			return this.entry(hive, path, name, view)?.data;
		},
		/** A key's values as {name: data}, or undefined when the key is absent. */
		values(hive, path, view = wide ? 64 : 32) {
			const key = open(keyPath(hive, path, view));
			return key && Object.fromEntries([...key.values.values()].map((v) => [v.name, v.data]));
		},
		valueNames(hive, path, view) {
			return [...(open(keyPath(hive, path, view))?.values.values() ?? [])].map((v) => v.name);
		},
		subkeys(hive, path, view = wide ? 64 : 32) {
			const prefix = `${low(keyPath(hive, path, view))}\\`;
			return [...keys]
				.filter(([k]) => k.startsWith(prefix) && !k.slice(prefix.length).includes('\\'))
				.map(([, key]) => key.path.slice(prefix.length));
		},
		deleteValue(hive, path, name, view) {
			open(keyPath(hive, path, view))?.values.delete(low(name));
		},
		deleteKey(hive, path, view) {
			const full = low(keyPath(hive, path, view));
			for (const k of [...keys.keys()]) if (k === full || k.startsWith(`${full}\\`)) keys.delete(k);
		},
		snapshot() {
			return [...keys.values()]
				.map((key) => [key.path, [...key.values.values()].map((v) => [v.name, v.data, v.type])])
				.sort();
		}
	};

	return registry;
}

/** The file system, names compared without case. */
function memoryFiles() {
	const files = new Map();
	const dirs = new Set();
	const low = (text) => text.toLowerCase();

	const parent = (path) => path.slice(0, path.lastIndexOf('\\'));
	const fileSystem = {
		mkdir(path) {
			const parts = path.split('\\');
			for (let n = 1; n <= parts.length; n++) dirs.add(low(parts.slice(0, n).join('\\')));
		},
		put(path, bytes) {
			this.mkdir(parent(path));
			files.set(low(path), { path, bytes: Buffer.from(bytes) });
		},
		get: (path) => files.get(low(path))?.bytes,
		text: (path) => files.get(low(path))?.bytes.toString(),
		exists: (path) => files.has(low(path)) || dirs.has(low(path)),
		hasDir: (path) => dirs.has(low(path)),
		remove: (path) => files.delete(low(path)),
		rmdir(path) {
			const prefix = `${low(path)}\\`;
			if (![...files.keys(), ...dirs].some((k) => k.startsWith(prefix))) dirs.delete(low(path));
		},
		/** Every file under a folder, as sorted paths. */
		under(folder) {
			const prefix = `${low(folder)}\\`;
			return [...files]
				.filter(([k]) => k.startsWith(prefix))
				.map(([, f]) => f.path)
				.sort();
		}
	};
	return fileSystem;
}

/** A Windows machine: `arch` is x86, x64 or arm64. */
function machine({ arch = 'x64', windows = 10, profileResult = 1 } = {}) {
	const wide = arch !== 'x86';
	const files = memoryFiles();
	files.mkdir(`${WINDIR}\\System32`);

	return {
		arch,
		wide,
		windows,
		profileResult,
		registry: memoryRegistry(wide),
		files,
		programFiles: wide ? 'C:\\Program Files (x86)' : 'C:\\Program Files',
		profileCalls: [],
		copies: [],
		messages: [],
		printed: [],
		locked: new Set(),
		pendingDeletes: []
	};
}

// =====================================
// ===== 2) Scenario Builders ==========
// =====================================

/** Registers an installed layout under a KLID; omit a field to leave its value out. */
function addLayout(host, klid, { file = 'other.dll', id } = {}) {
	const path = `${LAYOUTS}\\${klid}`;
	host.registry.write('HKLM', path, 'Layout Text', 'Another layout');
	if (file !== null) host.registry.write('HKLM', path, 'Layout File', file);
	if (id !== undefined) host.registry.write('HKLM', path, 'Layout Id', id);
}

/** The KLID key and the uninstall entry's values of one install, or undefined. */
const layoutKey = (host, klid) => host.registry.values('HKLM', `${LAYOUTS}\\${klid}`);
const uninstallKey = (host, dll) =>
	host.registry.values('HKLM', `${UNINSTALL}\\Ergopti_kbd_${dll}`);

const PACKAGE = 'C:\\pkg';
const ARCHS = ['x86', 'wow64', 'x64', 'arm64'];
const GOOD = { dll_name: 'ergopti', lcid: '040c', layout_text: 'Ergopti', company: 'ACME Ltd' };

const iniText = (values) =>
	`[layout]\r\ndll_name=${values.dll_name}\r\nlcid=${values.lcid}\r\nlayout_text=${values.layout_text}\r\ncompany=${values.company}\r\n`;
const utf16 = (text) => Buffer.from(`\ufeff${text}`, 'utf16le');

/** A machine with the downloaded package: layout.ini and the four DLLs beside the installer. */
function packaged({ values = {}, ini, without = [], ...options } = {}) {
	const host = machine(options);
	const all = { ...GOOD, ...values };
	host.files.mkdir(PACKAGE);
	if (ini !== null) host.files.put(`${PACKAGE}\\layout.ini`, utf16(ini ?? iniText(all)));
	for (const arch of ARCHS)
		if (!without.includes(arch))
			host.files.put(`${PACKAGE}\\${arch}\\${all.dll_name}.dll`, `image ${arch}`);
	return host;
}
const installPackage = (script, host) => run(script, host, { exedir: PACKAGE });
const installDir = (host, dll = 'ergopti') =>
	`${host.programFiles}\\Ergopti\\Keyboard layouts\\${dll}`;
const uninstallPackage = (script, host) =>
	run(script, host, { uninstall: true, instdir: installDir(host) });
const record = (host, klid) =>
	host.registry.write('HKLM', `${UNINSTALL}\\Ergopti_kbd_ergopti`, 'KLID', klid);

// What layout.ini may hold at its limits, each accepted by the checks of .onInit.
const ACCEPTED = [
	['a one-letter file name', { dll_name: 'a' }],
	['an eight-character file name with digits', { dll_name: 'z9012345' }],
	['another language', { lcid: '0809' }],
	['a language of hexadecimal letters', { lcid: 'abcf' }],
	['one-character names', { layout_text: 'A', company: 'B' }],
	['64-character names', { layout_text: 'x'.repeat(64), company: 'y'.repeat(64) }],
	['names holding dollars and accents', { layout_text: 'Bépo $x $DLL', company: '$0 Ω' }]
];

/** The generic installer's script and its two sides, run from the package. */
const stubRunner = (SCRIPT) => ({
	SCRIPT,
	install: (host) => installPackage(SCRIPT, host),
	uninstall: (host) => uninstallPackage(SCRIPT, host)
});

module.exports = {
	ACCEPTED,
	stubRunner,
	PACKAGE,
	ARCHS,
	GOOD,
	iniText,
	utf16,
	packaged,
	installDir,
	record,
	LAYOUTS,
	UNINSTALL,
	machine,
	run,
	tokenize,
	split,
	addLayout,
	layoutKey,
	uninstallKey
};
