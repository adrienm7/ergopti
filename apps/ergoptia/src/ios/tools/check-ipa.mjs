/**
 * ==============================================================================
 * MODULE: iOS Package Check
 * DESCRIPTION:
 * Says what is wrong with an .ipa made for someone to sign themselves: it must
 * hold the app and its keyboard for a real device, the data the keyboard reads,
 * the files of the languages when it is offline, and nothing else.
 *
 * FEATURES & RATIONALE:
 * 1. The tools that sign with a free account (AltStore, SideStore) ask Apple for
 *    the rights they read in the signature already there. Without it the app and
 *    the keyboard would share no folder, and nobody would be told.
 * 2. It reads the files itself, so that a package a Mac built is checked on any
 *    system.
 * 3. What it carries has a budget: a light application stays light, and the offline
 *    one holds each file once.
 * 4. Everything beside the programs is compared with what the build wrote, byte for
 *    byte: a model, which is always a download of its own, has no place here.
 *
 * USAGE: node check-ipa.mjs <file.ipa>   (after make-resources.mjs)
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { parse } from 'plist';
import unzipper from 'unzipper';
import repoPaths from '#paths';
import { APP_BUILD, APP_GROUP, APP_ID, APP_VERSION, KEYBOARD_ID } from './app-names.mjs';
import { ICON } from './make-icon.mjs';

const APP = 'Payload/App.app/';
const KEYBOARD = `${APP}PlugIns/Keyboard.appex/`;
/** What make-resources.mjs and language-files.mjs write, and of it what the keyboard carries; the second is empty in a light one. */
const OUT = path.join(repoPaths.abs('ergoptia.ios'), 'out');
const CARRIED = 'carried';
/**
 * The most each may weigh once packed, in bytes: what every application carries (182 KB at the end of 2026), and the
 * files of every language of an offline one (21.7 MB). The offline one once held them twice, as they come and prepared.
 */
const MOST = { [CARRIED]: 220_000, 'language-files': 25_000_000 };

/** What a bundle may hold beside its program and its data; the rest is a leftover of the build or of the tests. */
const USUAL =
	/^(?:Info\.plist|PkgInfo|PrivacyInfo\.xcprivacy|_CodeSignature\/CodeResources|Assets\.car|AppIcon[^/]*\.png)$/;

/** The numbers of Mach-O and of its signature, from Apple's <mach-o/loader.h>, <mach-o/nlist.h> and <kern/cs_blobs.h>. */
const MACHO = {
	magic: 0xfeedfacf,
	header: 32,
	arm64: 0x0100000c,
	symbols: 0x2,
	signature: 0x1d,
	version: 0x32,
	iOS: 2,
	symbolSize: 16,
	debug: 0xe0,
	place: 0x0e
};
const SIGNATURE = { magic: 0xfade0cc0, entitlements: 0xfade7171, header: 12, entry: 8 };
/** The names Swift gives what a program defines. */
const SWIFT_NAME = /^_\$s/;
/**
 * The one symbol Apple's strip adds to a program it left without a local one, so that no call has
 * the number zero (misc/strip.c of cctools, « hack_5614542 »). It is an N_OPT, and says nothing of ours.
 */
const STRIPPED = { name: 'radr://5614542', type: 0x3c };
/** How many of the symbols left a fault names. */
const NAMED = 5;
const EXECUTABLE = 0o111;

/** The rights written in a signature, or null. */
function entitlementsOf(signature) {
	if (signature.readUInt32BE(0) !== SIGNATURE.magic) return null;
	for (let at = 0; at < signature.readUInt32BE(8); at += 1) {
		const start = signature.readUInt32BE(SIGNATURE.header + at * SIGNATURE.entry + 4);
		if (signature.readUInt32BE(start) !== SIGNATURE.entitlements) continue;
		const end = start + signature.readUInt32BE(start + 4);
		return parse(signature.toString('utf8', start + 8, end));
	}
	return null;
}

/**
 * Reads what a program says of itself.
 * @param {Buffer} program A 64-bit Mach-O file.
 * @returns {{processor: number, platform: number|null, entitlements: object|null, symbols: string[]}}
 *   With the symbols that only serve to debug it, or that name what is ours.
 */
function readProgram(program) {
	if (program.length < MACHO.header || program.readUInt32LE(0) !== MACHO.magic)
		throw new Error('not a 64-bit program');
	const read = {
		...{ processor: program.readUInt32LE(4), platform: null, entitlements: null, symbols: [] }
	};
	let at = MACHO.header;
	for (let left = program.readUInt32LE(16); left > 0; left -= 1) {
		const [command, size, first, second, third] = [0, 4, 8, 12, 16].map((offset) =>
			at + offset + 4 <= program.length ? program.readUInt32LE(at + offset) : 0
		);
		if (size === 0) throw new Error('a program cut short');
		if (command === MACHO.version) read.platform = first;
		if (command === MACHO.signature)
			read.entitlements = entitlementsOf(program.subarray(first, first + second));
		if (command === MACHO.symbols)
			for (let index = 0; index < second; index += 1) {
				const symbol = first + index * MACHO.symbolSize;
				const type = program[symbol + 4];
				const start = third + program.readUInt32LE(symbol);
				const name = program.toString('latin1', start, program.indexOf(0, start));
				const isDebug = (type & MACHO.debug) !== 0;
				const isOurs = (type & MACHO.place) !== 0 && SWIFT_NAME.test(name);
				const isStripped = name === STRIPPED.name && type === STRIPPED.type;
				if ((isDebug || isOurs) && !isStripped) read.symbols.push(name);
			}
		at += size;
	}
	return read;
}

/** Every file of a folder, by its path in it. */
function filesOf(folder) {
	return fs
		.readdirSync(folder, { recursive: true, withFileTypes: true })
		.filter((entry) => entry.isFile())
		.map((entry) =>
			path.relative(folder, path.join(entry.parentPath, entry.name)).split(path.sep).join('/')
		);
}

/** Says which folder of data weighs more once packed than it may. */
function heavyOf(entries, most) {
	const weightOf = (data) =>
		[...entries]
			.filter(([name]) => name.startsWith(`${KEYBOARD}${data}/`))
			.reduce((sum, [, { compressedSize }]) => sum + compressedSize, 0);
	return Object.entries(most)
		.map(([data, limit]) => ({ data, limit, weight: weightOf(data) }))
		.filter(({ limit, weight }) => weight > limit)
		.map(({ data, limit, weight }) => `${data}: ${weight} bytes once packed, more than ${limit}`);
}

/**
 * Says what is wrong with a package.
 * @param {string} file The .ipa.
 * @param {string} out The folder of the build, which holds the folders of the data the keyboard must hold.
 * @param {Record<string, number>} [most] The most each folder of data may weigh once packed.
 * @returns {Promise<string[]>} One line for each fault, none when it is right.
 */
export async function faultsOf(file, out, most = MOST) {
	const faults = [];
	const expect = (isTrue, fault) => isTrue || faults.push(fault);
	const { files } = await unzipper.Open.file(file);
	const entries = new Map(
		files.filter(({ type }) => type === 'File').map((entry) => [entry.path, entry])
	);
	const left = new Set(entries.keys());

	const bundles = [
		{ folder: APP, program: 'App', id: APP_ID },
		{ folder: KEYBOARD, program: 'Keyboard', id: KEYBOARD_ID }
	];
	for (const { folder, program, id } of bundles) {
		const [info, code] = ['Info.plist', program].map((name) => entries.get(`${folder}${name}`));
		if (!info || !code) {
			faults.push(`${folder}: no ${info ? program : 'Info.plist'}`);
			continue;
		}
		const says = parse((await info.buffer()).toString('utf8'));
		const wanted = {
			CFBundleIdentifier: id,
			CFBundleExecutable: program,
			CFBundleShortVersionString: APP_VERSION,
			CFBundleVersion: APP_BUILD,
			AppGroup: APP_GROUP
		};
		for (const [key, value] of Object.entries(wanted))
			expect(says[key] === value, `${folder}Info.plist: ${key} is ${says[key]}, not ${value}`);
		if (folder === KEYBOARD)
			expect(
				says.NSExtension?.NSExtensionPointIdentifier === 'com.apple.keyboard-service',
				`${folder}: not a keyboard`
			);
		else {
			const icon = says.CFBundleIcons?.CFBundlePrimaryIcon?.CFBundleIconName;
			expect(icon === ICON && entries.has(`${folder}Assets.car`), `${folder}: no icon`);
		}

		const read = readProgram(await code.buffer());
		expect(read.processor === MACHO.arm64, `${folder}${program}: not for arm64`);
		expect(read.platform === MACHO.iOS, `${folder}${program}: not for a real device`);
		const { length } = read.symbols;
		const some = read.symbols.slice(0, NAMED).join(', ');
		expect(length === 0, `${folder}${program}: ${length} symbols left: ${some}`);
		// The high half holds the rights of the file, as Unix writes them.
		const rights = code.externalFileAttributes >>> 16;
		expect((rights & EXECUTABLE) !== 0, `${folder}${program}: not executable`);
		const groups = { 'com.apple.security.application-groups': [APP_GROUP] };
		const found = JSON.stringify(read.entitlements);
		expect(found === JSON.stringify(groups), `${folder}${program}: its signature asks ${found}`);

		left.delete(`${folder}${program}`);
		for (const name of left)
			if (name.startsWith(folder) && USUAL.test(name.slice(folder.length))) left.delete(name);
	}

	expect(filesOf(path.join(out, CARRIED)).length > 0, `${out}: no data to compare`);
	faults.push(...heavyOf(entries, most));
	for (const name of Object.keys(most).flatMap((folder) =>
		filesOf(path.join(out, folder)).map((file) => `${folder}/${file}`)
	)) {
		const entry = entries.get(`${KEYBOARD}${name}`);
		const isSame = entry && (await entry.buffer()).equals(fs.readFileSync(path.join(out, name)));
		expect(isSame, `${name}: ${entry ? 'not as the build wrote it' : 'missing'}`);
		left.delete(`${KEYBOARD}${name}`);
	}
	for (const name of left) faults.push(`${name}: has no place here`);
	return faults;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
	const [file] = process.argv.slice(2);
	if (!file) throw new Error('usage: check-ipa.mjs <file.ipa>');
	const faults = await faultsOf(file, OUT);
	for (const fault of faults) console.error(fault);
	if (faults.length > 0) process.exitCode = 1;
	else console.log(`${path.basename(file)}: the app, its keyboard and its data, nothing else.`);
}
