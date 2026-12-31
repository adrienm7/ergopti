// tools/ci/security/shipped-av-surface.cjs

/**
 * ==============================================================================
 * MODULE: Shipped Files Antivirus Heuristics Gate
 * DESCRIPTION:
 * Scans every file the Windows bundle, the macOS app and the Linux packages
 * ship, and every tracked text file of the repository for an encoded
 * executable, against {tools.ci}/security/shipped-av-surface.json: the patterns
 * antivirus heuristics read as a dropper or a loader (an executable encoded
 * in text, PowerShell download-and-run, encoded commands, runtime C#
 * compilation, hidden PowerShell windows, script-host objects, eval of
 * decoded text, character-code obfuscation, script-host file types, and an
 * executable staged in a temporary folder).
 *
 * FEATURES & RATIONALE:
 * 1. Real file lists: the Windows list is build_static_bundle.py --list (the
 *    bundle's own resolver), the macOS list is macos-bundle-payload.cjs (the
 *    app's only stager), and the Linux list replays the copy_tree calls and
 *    the XKB helper arrays of build-linux-driver.sh over the tracked files,
 *    as copy-tracked-tree.cjs copies them.
 * 2. Ratchet: a rule fails on any occurrence outside its allow-list, and an
 *    allow-list entry names one file, its exact count and why; a count that
 *    grows fails, and one that drops fails until the entry is lowered, so no
 *    exception outlives its reason.
 * 3. Born from a field report: a user's scanner quarantined the extracted
 *    Windows bundle because a generated JavaScript file carried the layout
 *    installer as base64 (GT:JS.ScareCrow.3). Ergoptia.exe's own resource
 *    surface stays with {tools.ci}/security/windows-exe-av-surface.cjs.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { execFileSync, spawnSync } = require('node:child_process');
const { expandShell } = require('../runner/paths-env.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const POLICY_PATH = path.join(__dirname, 'shipped-av-surface.json');

// Executable magic numbers: PE (MZ), ELF, Mach-O 32/64 in both byte orders, and
// fat Mach-O (CA FE BA BE, also a Java class: neither belongs in a text file).
const MAGICS = [
	['pe', [0x4d, 0x5a]],
	['elf', [0x7f, 0x45, 0x4c, 0x46]],
	['macho', [0xfe, 0xed, 0xfa, 0xce]],
	['macho', [0xfe, 0xed, 0xfa, 0xcf]],
	['macho', [0xce, 0xfa, 0xed, 0xfe]],
	['macho', [0xcf, 0xfa, 0xed, 0xfe]],
	['macho', [0xca, 0xfe, 0xba, 0xbe]]
];
// A base64 run long enough to carry a header (12 bytes).
const BASE64_RUN = /[A-Za-z0-9+/]{16,}/g;
// A hex run of at least 32 bytes, plain or 0x-prefixed comma lists.
const HEX_RUN = /\b(?:[0-9a-fA-F]{2}){32,}\b/g;
const HEX_ARRAY = /(?:0x[0-9a-fA-F]{1,2}\s*,\s*){8,}/g;
const DECIMAL_ARRAY = /(?:\b\d{1,3}\s*,\s*){8,}/g;
// The PE DOS stub sentence, plain and in each base64 alignment. Built at run
// time, so this file does not carry the signature it looks for.
const DOS_SENTENCE = ['This program', 'cannot be run', 'in DOS mode'].join(' ');
const DOS_STUB = [
	DOS_SENTENCE,
	...[0, 1, 2].map((shift) => {
		const encoded = Buffer.from('\0'.repeat(shift) + DOS_SENTENCE).toString('base64');
		// Drop the characters that mix in the padding and the incomplete tail.
		return encoded.slice(Math.ceil((shift * 4) / 3), encoded.length - 4);
	})
];

/** Whether bytes start with an executable magic; the kind or null. */
function magicOf(bytes) {
	for (const [kind, magic] of MAGICS)
		if (bytes.length >= magic.length && magic.every((value, index) => bytes[index] === value))
			if (kind !== 'pe' || (bytes.length >= 4 && bytes[3] === 0x00))
				// A bare « MZ » prefix is two bytes: a PE also carries its header size word.
				return kind;
	return null;
}

/**
 * The executables encoded in a text: base64 runs, hex runs and byte arrays
 * whose first bytes are an executable header, and the PE DOS stub sentence.
 * @param {string} text
 * @returns {string[]} One description per occurrence.
 */
function embeddedExecutables(text) {
	const found = [];
	for (const match of text.matchAll(BASE64_RUN)) {
		const kind = magicOf(Buffer.from(match[0].slice(0, 16), 'base64'));
		if (kind) found.push(`${kind} as base64 at ${match.index}`);
	}
	for (const match of text.matchAll(HEX_RUN)) {
		const kind = magicOf(Buffer.from(match[0].slice(0, 16), 'hex'));
		if (kind) found.push(`${kind} as hex at ${match.index}`);
	}
	for (const [regex, base] of [
		[HEX_ARRAY, 16],
		[DECIMAL_ARRAY, 10]
	])
		for (const match of text.matchAll(regex)) {
			const bytes = match[0]
				.split(',')
				.map((value) => value.trim())
				.filter(Boolean)
				.slice(0, 8)
				.map((value) => parseInt(value, base));
			const kind = magicOf(bytes);
			if (kind) found.push(`${kind} as a byte array at ${match.index}`);
		}
	for (const sentence of DOS_STUB) {
		let at = text.indexOf(sentence);
		while (at >= 0) {
			found.push(`the PE DOS stub sentence at ${at}`);
			at = text.indexOf(sentence, at + 1);
		}
	}
	return found;
}

/**
 * The executables staged in a temporary folder: one line naming a temporary
 * folder and an executable or script file name.
 * @param {string} text
 * @returns {string[]}
 */
function tempStaging(text, rule) {
	const temp = new RegExp(rule.temp, 'i');
	const executable = new RegExp(rule.executable, 'i');
	const found = [];
	text.split('\n').forEach((line, index) => {
		if (temp.test(line) && executable.test(line)) found.push(`line ${index + 1}`);
	});
	return found;
}

/**
 * Validates the policy.
 * @param {object} policy
 * @returns {object} The same policy.
 * @throws {Error} When a rule or an allow-list entry is malformed.
 */
function validatePolicy(policy) {
	if (!policy || policy.schema !== 1 || !Array.isArray(policy.rules))
		throw new Error('shipped-av-surface.json must declare schema 1 and rules.');
	const ids = new Set();
	for (const rule of policy.rules) {
		if (typeof rule.id !== 'string' || ids.has(rule.id)) throw new Error(`rule id ${rule.id}`);
		ids.add(rule.id);
		if (!['embedded', 'pattern', 'temp_staging', 'file_type'].includes(rule.kind))
			throw new Error(`${rule.id}: unknown kind ${rule.kind}`);
		if (!['shipped', 'tracked'].includes(rule.scope))
			throw new Error(`${rule.id}: scope must be shipped or tracked`);
		if (typeof rule.why !== 'string' || rule.why.length < 20)
			throw new Error(`${rule.id}: why the heuristics flag it is required`);
		if (rule.kind === 'pattern') new RegExp(rule.pattern, 'gi');
		if (rule.kind === 'file_type') new RegExp(rule.extensions, 'i');
		if (rule.kind === 'temp_staging') {
			new RegExp(rule.temp, 'i');
			new RegExp(rule.executable, 'i');
		}
		for (const entry of rule.allow || []) {
			if (typeof entry.path !== 'string' || !Number.isInteger(entry.count) || entry.count < 1)
				throw new Error(`${rule.id}: an allow-list entry needs a path and a positive count`);
			if (typeof entry.reason !== 'string' || entry.reason.length < 20)
				throw new Error(`${rule.id}: ${entry.path} needs a reason`);
		}
	}
	return policy;
}

/**
 * The occurrences of one rule in one file.
 * @param {object} rule
 * @param {string} file Repository-relative path.
 * @param {string|null} text Its text, or null for a binary file.
 * @returns {string[]}
 */
function occurrences(rule, file, text) {
	if (rule.kind === 'file_type') return new RegExp(rule.extensions, 'i').test(file) ? [file] : [];
	if (text === null) return [];
	if (rule.files && !new RegExp(rule.files, 'i').test(file)) return [];
	if (rule.kind === 'embedded') return embeddedExecutables(text);
	if (rule.kind === 'temp_staging') return tempStaging(text, rule);
	return [...text.matchAll(new RegExp(rule.pattern, 'gi'))].map((match) => `at ${match.index}`);
}

/**
 * Checks files against the policy.
 * @param {object} policy
 * @param {{shipped: string[], tracked: string[]}} lists Repository-relative paths.
 * @param {function(string): (string|null)} readText A file's text, null when binary.
 * @returns {{errors: string[], counts: Object<string, Object<string, number>>}}
 */
function check(policy, lists, readText) {
	validatePolicy(policy);
	const errors = [];
	const counts = {};
	const texts = new Map();
	const textOf = (file) => {
		if (!texts.has(file)) texts.set(file, readText(file));
		return texts.get(file);
	};
	for (const rule of policy.rules) {
		const allowed = new Map((rule.allow || []).map((entry) => [entry.path, entry.count]));
		const seen = {};
		for (const file of lists[rule.scope]) {
			const found = occurrences(rule, file, textOf(file));
			if (found.length === 0) continue;
			seen[file] = found.length;
			const limit = allowed.get(file);
			if (limit === undefined)
				errors.push(`${rule.id}: ${file} (${found.slice(0, 3).join('; ')}) — ${rule.why}`);
			else if (found.length > limit)
				errors.push(`${rule.id}: ${file} has ${found.length} occurrences, allowed ${limit}`);
		}
		for (const [file, limit] of allowed) {
			const count = seen[file] || 0;
			if (count < limit)
				errors.push(
					`${rule.id}: ${file} now has ${count} occurrences; lower its allow-list entry from ${limit}`
				);
		}
		counts[rule.id] = seen;
	}
	return { errors, counts };
}

// ==========================================
// ======= File lists of the packages =======
// ==========================================

/** The tracked files of the repository, or of some paths. */
function tracked(root, paths = []) {
	return execFileSync('git', ['-C', root, 'ls-files', '-z', '--', ...paths], {
		encoding: 'utf8',
		maxBuffer: 1 << 28
	})
		.split('\0')
		.filter(Boolean);
}

/** The Windows bundle: build_static_bundle.py --list, the bundle's own resolver. */
function windowsFiles(root) {
	const builder = path.join(
		root,
		repoPaths.expand('{tools.build}'),
		'release/build_static_bundle.py'
	);
	// python3 first (ubuntu CI), then the Windows launcher and python; a
	// candidate counts once --version runs (Windows' Store alias does not).
	const python = [
		['python3', []],
		['py', ['-3']],
		['python', []]
	].find(
		([command, prefix]) =>
			spawnSync(command, [...prefix, '--version'], { encoding: 'utf8' }).status === 0
	);
	if (!python)
		throw new Error('Python 3 is required to list the Windows bundle (build_static_bundle.py).');
	const [command, prefix] = python;
	const run = spawnSync(command, [...prefix, builder, '--list', '--repo-root', root], {
		encoding: 'utf8',
		maxBuffer: 1 << 28
	});
	if (run.status !== 0) throw new Error(`build_static_bundle.py --list: ${run.stderr}`);
	return JSON.parse(run.stdout).files.map((file) => file.source);
}

/** The macOS app: the stager's own payload resolution. */
function macosFiles(root) {
	const Payload = require(
		path.join(root, repoPaths.expand('{tools.build}'), 'macos/macos-bundle-payload.cjs')
	);
	const manifest = Payload.loadManifest(root);
	return Payload.resolvePayload(manifest, Payload.trackedFiles(root, manifest)).files.map(
		(file) => file.source
	);
}

/**
 * The Linux bundle: the copy_tree calls of build-linux-driver.sh replayed over
 * the tracked files (copy-tracked-tree.cjs semantics), and the XKB helper files
 * xkb_helpers.sh stages.
 */
function linuxFiles(root) {
	const script = expandShell(
		fs.readFileSync(
			path.join(root, repoPaths.expand('{tools.build}'), 'linux/build-linux-driver.sh'),
			'utf8'
		)
	).replace(/\\\n/g, ' ');
	const variables = {
		LINUX_SRC: repoPaths.rel('ergoptia.linux'),
		SHARED_SRC: repoPaths.rel('ergoptia.shared'),
		REPO_ROOT: ''
	};
	for (const [name, value] of Object.entries(variables)) {
		if (name === 'REPO_ROOT') continue;
		if (!script.includes(`${name}="\${REPO_ROOT}/${value}"`))
			throw new Error(`build-linux-driver.sh no longer sets ${name} to ${value}`);
	}
	const files = [];
	const calls = [...script.matchAll(/^copy_tree "\$\{(\w+)\}\/?([^"]*)" "[^"]*"(.*)$/gm)];
	if (calls.length === 0) throw new Error('build-linux-driver.sh has no copy_tree call');
	for (const [, variable, rest, options] of calls) {
		if (!(variable in variables)) throw new Error(`copy_tree from unknown \${${variable}}`);
		const source = [variables[variable], rest.replace(/\/$/, '')].filter(Boolean).join('/');
		const excludes = [...options.matchAll(/--exclude\s+(\S+)/g)].map((match) => match[1]);
		for (const file of tracked(root, [source])) {
			const relative = file.slice(source.length + 1);
			if (excludes.some((excluded) => relative === excluded || relative.startsWith(`${excluded}/`)))
				continue;
			files.push(file);
		}
	}
	const helpers = fs.readFileSync(
		path.join(root, repoPaths.expand('{ergoptia.linux}'), 'install', 'xkb_helpers.sh'),
		'utf8'
	);
	// The checkout folders the helpers copy from, through the paths manifest.
	for (const [array, folder] of [
		['XKB_HELPERS_DATA_FILES', repoPaths.rel('ergopti.linux.xkb_generation', 'data')],
		['XKB_HELPERS_INSTALLER_FILES', repoPaths.rel('ergopti.linux.xkb_installation')]
	]) {
		const declared = new RegExp(`${array}=\\(([^)]*)\\)`).exec(helpers);
		if (!declared) throw new Error(`xkb_helpers.sh declares no ${array}`);
		for (const name of declared[1].match(/[^\s"']+/g) || []) files.push(`${folder}/${name}`);
	}
	return files;
}

/**
 * Every shipped file (the union of the three packages) and every tracked file.
 * @param {string} [root]
 * @returns {{shipped: string[], tracked: string[], packages: Object<string, string[]>}}
 */
function fileLists(root = ROOT) {
	const packages = {
		windows: windowsFiles(root),
		// The AutoHotkey sources compiled into Ergoptia.exe (the tests folders
		// stay out, as windows-exe-av-surface.cjs readSourceFiles reads them).
		windows_script: tracked(root, [repoPaths.expand('{ergoptia.windows}')]).filter(
			(file) => file.endsWith('.ahk') && !file.split('/').includes('tests')
		),
		macos: macosFiles(root),
		linux: linuxFiles(root)
	};
	const shipped = [...new Set(Object.values(packages).flat())].sort();
	return { shipped, tracked: tracked(root), packages };
}

/**
 * AutoHotkey source as Ahk2Exe compiles it: without its comments, which never
 * reach Ergoptia.exe (a comment explaining why a pattern is avoided must
 * not count as the pattern).
 * @param {string} text
 * @returns {string}
 */
function stripAhkComments(text) {
	let inBlock = false;
	return text
		.split('\n')
		.map((line) => {
			const trimmed = line.trim();
			if (inBlock) {
				if (trimmed.startsWith('*/')) inBlock = false;
				return '';
			}
			if (trimmed.startsWith('/*')) {
				inBlock = !trimmed.includes('*/');
				return '';
			}
			// A line comment starts at « ; » preceded by whitespace or the line start.
			return line.replace(/(^|\s);.*$/, '$1');
		})
		.join('\n');
}

/** A file's text (AutoHotkey without comments), or null when it holds a NUL byte. */
function readText(root, file) {
	let bytes;
	try {
		bytes = fs.readFileSync(path.join(root, file));
	} catch (error) {
		if (error.code === 'ENOENT') return null;
		throw error;
	}
	if (bytes.includes(0)) return null;
	const text = bytes.toString('latin1');
	return file.endsWith('.ahk') ? stripAhkComments(text) : text;
}

/** Runs the gate on this checkout. */
function main() {
	const policy = require('../../lib/repo-paths.cjs').readData(POLICY_PATH);
	const lists = fileLists(ROOT);
	const { errors, counts } = check(policy, lists, (file) => readText(ROOT, file));
	for (const [id, files] of Object.entries(counts))
		console.log(`  ${id}: ${Object.keys(files).length} file(s) allowed`);
	if (errors.length > 0) {
		console.error(`[FAIL] shipped antivirus surface:\n  ${errors.join('\n  ')}`);
		process.exit(1);
	}
	console.log(
		`[OK] shipped antivirus surface: ${lists.shipped.length} shipped files (Windows ${lists.packages.windows.length}, macOS ${lists.packages.macos.length}, Linux ${lists.packages.linux.length}) and ${lists.tracked.length} tracked files`
	);
}

if (require.main === module) main();

module.exports = {
	POLICY_PATH,
	embeddedExecutables,
	magicOf,
	validatePolicy,
	occurrences,
	check,
	fileLists,
	windowsFiles,
	macosFiles,
	linuxFiles,
	readText,
	stripAhkComments
};
