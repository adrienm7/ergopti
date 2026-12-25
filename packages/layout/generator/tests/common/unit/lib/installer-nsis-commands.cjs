// packages/layout/generator/tests/common/unit/lib/installer-nsis-commands.cjs

/**
 * ==============================================================================
 * MODULE: NSIS Instructions For Installer Tests
 * DESCRIPTION:
 * The instructions installer.cjs emits, with the meaning the NSIS reference
 * gives them, grouped by what they touch. Any other instruction is absent here,
 * so the interpreter refuses it.
 * ==============================================================================
 */

'use strict';

const { toInt } = require('./installer-nsis-values.cjs');

const hive = (token) => {
	if (token !== 'HKLM' && token !== 'HKCU') throw new Error(`nsis: unknown root ${token}`);
	return token;
};

/** Strings, numbers, messages and system calls. */
function valueCommands(rt) {
	const { text, set } = rt;
	const changeCase = (word, [out, source, mode]) => {
		rt.need('StrFunc.nsh');
		if (!rt.libraries.has(word)) throw new Error(`nsis: ${word} is not declared`);
		if ((word === '${UnStrCase}') !== rt.uninstall)
			throw new Error(`nsis: ${word} on the wrong side`);
		if (mode !== 'U') throw new Error(`nsis: unknown case ${mode}`);
		set(out, text(source).toUpperCase());
	};
	return {
		StrCpy([out, source, length = '', start = '']) {
			const value = text(source);
			const from = toInt(text(start));
			const rest = value.slice(from < 0 ? Math.max(0, value.length + from) : from);
			set(out, text(length) === '' ? rest : rest.slice(0, toInt(text(length))));
		},
		Push: ([source]) => rt.stack.push(text(source)),
		Pop([out]) {
			if (rt.stack.length === 0) rt.errors = true;
			set(out, rt.stack.pop() ?? '');
		},
		Exch(args) {
			if (args.length !== 0 || rt.stack.length < 2) throw new Error(`nsis: unknown Exch ${args}`);
			rt.stack.push(...rt.stack.splice(-2).reverse());
		},
		StrLen: ([out, source]) => set(out, text(source).length),
		IntOp([out, a, op, b]) {
			if (op !== '+') throw new Error(`nsis: unknown IntOp ${op}`);
			set(out, toInt(text(a)) + toInt(text(b)));
		},
		IntFmt([out, format, source]) {
			const match = /^%0(\d)([xX])$/.exec(text(format));
			if (!match) throw new Error(`nsis: unknown format ${format}`);
			const hex = toInt(text(source)).toString(16).padStart(Number(match[1]), '0');
			set(out, match[2] === 'X' ? hex.toUpperCase() : hex);
		},
		'System::Call'([call]) {
			const match = /^input::InstallLayoutOrTip\(w "([^"]*)", i (\d+)\) i \.r0$/.exec(text(call));
			if (!match) throw new Error(`nsis: unknown system call ${call}`);
			rt.host.profileCalls.push({ profile: match[1], flags: Number(match[2]) });
			rt.vars[0] = String(rt.host.profileResult);
		},
		MessageBox([flags, message]) {
			if (flags !== 'MB_ICONSTOP') throw new Error(`nsis: unknown MessageBox ${flags}`);
			rt.host.messages.push(text(message));
		},
		DetailPrint: ([message]) => rt.host.printed.push(text(message)),
		ClearErrors: () => (rt.errors = false),
		'${StrCase}': (args) => changeCase('${StrCase}', args),
		'${UnStrCase}': (args) => changeCase('${UnStrCase}', args)
	};
}

/** Registry reads, enumerations, writes and deletes in the current view. */
function registryCommands(rt) {
	const { text, set } = rt;
	const registry = rt.host.registry;
	const found = (out, value) => {
		if (value === undefined) rt.errors = true;
		set(out, value ?? '');
	};
	const write = (type, [root, path, name, data]) => {
		const value = type === 'REG_DWORD' ? toInt(text(data)) : text(data);
		registry.write(hive(root), text(path), text(name), value, type, rt.view);
	};
	const enumerate = (list, [out, root, path, index]) =>
		found(out, registry[list](hive(root), text(path), rt.view)[toInt(text(index))]);
	return {
		SetRegView: ([bits]) => (rt.view = toInt(bits)),
		ReadRegStr: ([out, root, path, name]) =>
			found(out, registry.read(hive(root), text(path), text(name), rt.view)),
		EnumRegKey: (args) => enumerate('subkeys', args),
		EnumRegValue: (args) => enumerate('valueNames', args),
		WriteRegStr: (args) => write('REG_SZ', args),
		WriteRegExpandStr: (args) => write('REG_EXPAND_SZ', args),
		WriteRegDWORD: (args) => write('REG_DWORD', args),
		DeleteRegValue: ([root, path, name]) =>
			registry.deleteValue(hive(root), text(path), text(name), rt.view),
		DeleteRegKey: ([root, path]) => registry.deleteKey(hive(root), text(path), rt.view)
	};
}

/** Copies, deletes and folders, through redirection. */
function fileCommands(rt) {
	const { text, real } = rt;
	const files = rt.host.files;
	return {
		SetOutPath([path]) {
			rt.vars.OUTDIR = text(path);
			files.mkdir(real(rt.vars.OUTDIR));
		},
		File([option, source]) {
			const name = /^\/oname=(.+)$/.exec(option);
			const bytes = rt.payload[source];
			if (!name || !bytes) throw new Error(`nsis: File cannot pack ${option} ${source}`);
			const target = `${rt.vars.OUTDIR}\\${text(name[1])}`;
			// As the script names it, before redirection.
			rt.host.copies.push(target);
			files.put(real(target), bytes);
		},
		CopyFiles([option, source, target]) {
			if (option !== '/SILENT') throw new Error(`nsis: unknown CopyFiles ${option}`);
			const bytes = files.get(real(text(source)));
			if (!bytes) rt.errors = true;
			else files.put(real(text(target)), bytes);
		},
		WriteUninstaller([path]) {
			const target = real(text(path));
			if (!files.hasDir(target.slice(0, target.lastIndexOf('\\')))) rt.errors = true;
			else files.put(target, 'uninstaller');
		},
		Delete: (args) => deleteFile(rt, args),
		RMDir: ([path]) => files.rmdir(real(text(path)))
	};
}

function deleteFile(rt, args) {
	const later = args[0] === '/REBOOTOK';
	if (args.length !== (later ? 2 : 1)) throw new Error(`nsis: unknown Delete ${args}`);
	const path = rt.real(rt.text(args[args.length - 1]));
	// NSIS opens without delete sharing: a file still open here cannot be deleted.
	const open = rt.handles.some((file) => file.open && file.path === path.toLowerCase());
	if (!open && !rt.host.locked.has(path)) rt.host.files.remove(path);
	else if (later) rt.host.pendingDeletes.push(path);
	else rt.errors = true;
}

/** Reading files: line by line, and as an INI file. */
function readCommands(rt) {
	const { text, set } = rt;
	const content = (path) => rt.host.files.get(rt.real(text(path)))?.toString('utf16le');
	const handle = (token) => rt.handles[toInt(text(token)) - 1];
	return {
		FileOpen([out, path, mode]) {
			if (mode !== 'r') throw new Error(`nsis: unknown FileOpen mode ${mode}`);
			const whole = content(path)?.replace(/^\ufeff/, '');
			if (whole === undefined) {
				rt.errors = true;
				set(out, '');
				return;
			}
			const lines = whole.match(/[^\n]*\n|[^\n]+$/g) ?? [];
			rt.handles.push({ path: rt.real(text(path)).toLowerCase(), lines, open: true });
			set(out, rt.handles.length);
		},
		FileReadUTF16LE([token, out]) {
			const file = handle(token);
			const line = file?.open ? file.lines.shift() : undefined;
			if (line === undefined) rt.errors = true;
			set(out, line ?? '');
		},
		FileClose([token]) {
			const file = handle(token);
			if (!file?.open) throw new Error('nsis: closing a file that is not open');
			file.open = false;
		},
		ReadINIStr([out, path, section, key]) {
			const value = iniValue(content(path) ?? '', text(section), text(key));
			if (value === undefined) rt.errors = true;
			set(out, value ?? '');
		}
	};
}

/** A value as Windows reads it: names ignore case, blanks and one pair of quotes are dropped. */
function iniValue(content, section, key) {
	let inside = false;
	for (const line of content.replace(/^\ufeff/, '').split(/\r?\n/)) {
		const header = /^\s*\[(.*)\]\s*$/.exec(line);
		if (header) inside = header[1].toLowerCase() === section.toLowerCase();
		const eq = line.indexOf('=');
		if (inside && eq > 0 && line.slice(0, eq).trim().toLowerCase() === key.toLowerCase())
			return line
				.slice(eq + 1)
				.trim()
				.replace(/^(["'])(.*)\1$/, '$2');
	}
	return undefined;
}

/** Turning System32 redirection off and on again. */
function redirectionCommands(rt) {
	const redirect = (on) => () => {
		rt.need('x64.nsh');
		rt.redirected = on;
	};
	return {
		'${DisableX64FSRedirection}': redirect(false),
		'${EnableX64FSRedirection}': redirect(true)
	};
}

/** Every instruction, bound to one run. */
const commandsFor = (rt) => ({
	...valueCommands(rt),
	...registryCommands(rt),
	...fileCommands(rt),
	...readCommands(rt),
	...redirectionCommands(rt)
});

module.exports = { commandsFor };
