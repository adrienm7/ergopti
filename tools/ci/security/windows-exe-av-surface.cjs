// tools/ci/security/windows-exe-av-surface.cjs

/**
 * ==============================================================================
 * MODULE: Ergoptia.exe Antivirus Surface Gate
 * DESCRIPTION:
 * Reads the compiled script and the runtime bundle out of a built
 * Ergoptia.exe and checks them against windows-exe-av-surface.json.
 * Corporate proxies and antivirus engines read the same bytes: v1.0.4 was
 * blocked after an inline PowerShell P/Invoke clipboard stage reached the
 * plain-text compiled script. The gate keeps such stages out and stops the
 * remaining PowerShell launch patterns from growing unnoticed.
 *
 * FEATURES & RATIONALE:
 * 1. Real artifact: the PE resource tree is parsed, so the check sees what
 *    Ahk2Exe embedded (comments stripped), not the source tree.
 * 2. Forbidden patterns fail on a single occurrence; ceilings fail when
 *    exceeded and ask for a lower ceiling when the count drops.
 * 3. Reported script counts are printed without gating here: the compiled
 *    script has lost its file boundaries, so {tools.test}/test-windows-exe-av-surface.cjs
 *    gates them site by site from the sources against windows-exe-av-sites.json.
 *    Ledgered bundle patterns are gated here site by site: every occurrence is
 *    named by its bundle member and owner, with the member's reason, in that
 *    ledger, so a new site fails and a removed one asks for its entry to go.
 * 4. Every count of every pattern family is also returned and can be recorded
 *    as JSON (--record) together with the exe hash, and broken down by bundle
 *    member or by source file (--breakdown, --sources) for report-only
 *    triage. The ceilings in the policy are these counts at the last
 *    measurement, so any growth of the string surface fails the build.
 * ==============================================================================
 */

'use strict';
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const { app } = require('../../lib/product/identifiers.cjs');
const { restoreKeys } = require('../../lib/product/bundle-key-template.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const { compareKnownDebt, withOrdinals } = require('../../test/lib/known-debt.cjs');

const POLICY_PATH = path.join(__dirname, 'windows-exe-av-surface.json');
const SITES_PATH = path.join(__dirname, 'windows-exe-av-sites.json');
const MANIFEST_PATH = repoPaths.abs('tools.build', 'windows/windows_bundle_manifest.json');
const RT_RCDATA = 10;
const SCRIPT_RESOURCE = 1;
const BUNDLE_RESOURCE = 'BUILD\\STATIC_BUNDLE.ZIP';
const IMAGE_DIRECTORY_RESOURCE = 2;
const IMAGE_DIRECTORY_SECURITY = 4;
// Bundle members scanned as text; binaries are covered by their own builds.
const TEXT_MEMBER =
	/\.(ps1|psm1|ahk|ah2|js|cjs|mjs|html|htm|css|json|toml|tsv|txt|md|lua|vbs|cmd|bat)$/i;

/**
 * Parses the parts of a PE image this gate reads.
 * @param {Buffer} image The executable bytes.
 * @returns {{signed: boolean, resources: Map<string, Buffer>}} Resources keyed
 *   by "type/name" with numeric ids as decimal strings.
 */
function parsePe(image) {
	if (image.length < 0x40 || image.readUInt16LE(0) !== 0x5a4d) throw new Error('Not an MZ image.');
	const pe = image.readUInt32LE(0x3c);
	if (pe + 24 > image.length || image.readUInt32LE(pe) !== 0x00004550)
		throw new Error('Missing PE signature.');
	const sectionCount = image.readUInt16LE(pe + 6);
	const optionalSize = image.readUInt16LE(pe + 20);
	const optional = pe + 24;
	const magic = image.readUInt16LE(optional);
	if (magic !== 0x10b && magic !== 0x20b)
		throw new Error(`Unknown optional header magic ${magic}.`);
	const directories = optional + (magic === 0x20b ? 112 : 96);
	const directory = (index) => ({
		rva: image.readUInt32LE(directories + index * 8),
		size: image.readUInt32LE(directories + index * 8 + 4)
	});
	const sections = [];
	for (let index = 0; index < sectionCount; index += 1) {
		const at = optional + optionalSize + index * 40;
		sections.push({
			va: image.readUInt32LE(at + 12),
			virtualSize: image.readUInt32LE(at + 8),
			rawSize: image.readUInt32LE(at + 16),
			rawPointer: image.readUInt32LE(at + 20)
		});
	}
	const offsetOf = (rva) => {
		for (const section of sections) {
			const span = Math.max(section.virtualSize, section.rawSize);
			if (rva >= section.va && rva < section.va + span)
				return rva - section.va + section.rawPointer;
		}
		throw new Error(`RVA 0x${rva.toString(16)} is outside every section.`);
	};
	const resources = new Map();
	const root = directory(IMAGE_DIRECTORY_RESOURCE);
	if (root.rva !== 0) {
		const base = offsetOf(root.rva);
		const nameOf = (raw) => {
			if ((raw & 0x80000000) === 0) return String(raw);
			const at = base + (raw & 0x7fffffff);
			return image.toString('utf16le', at + 2, at + 2 + image.readUInt16LE(at) * 2);
		};
		const walk = (at, trail, depth) => {
			if (depth > 3) throw new Error('Resource tree is deeper than type/name/language.');
			const count = image.readUInt16LE(at + 12) + image.readUInt16LE(at + 14);
			for (let index = 0; index < count; index += 1) {
				const name = nameOf(image.readUInt32LE(at + 16 + index * 8));
				const target = image.readUInt32LE(at + 20 + index * 8);
				if (target & 0x80000000) {
					walk(base + (target & 0x7fffffff), [...trail, name], depth + 1);
				} else {
					const entry = base + target;
					const start = offsetOf(image.readUInt32LE(entry));
					const key = trail.slice(0, 2).join('/');
					if (resources.has(key)) throw new Error(`Resource ${key} has more than one language.`);
					resources.set(key, image.subarray(start, start + image.readUInt32LE(entry + 4)));
				}
			}
		};
		walk(base, [], 1);
	}
	return { signed: directory(IMAGE_DIRECTORY_SECURITY).size > 0, resources };
}

/**
 * Lists the members of a ZIP archive with their inflated bytes.
 * @param {Buffer} archive The archive bytes.
 * @returns {Array<{name: string, data: Buffer}>}
 */
function readZip(archive) {
	let end = -1;
	for (let at = archive.length - 22; at >= Math.max(0, archive.length - 65557); at -= 1) {
		if (archive.readUInt32LE(at) === 0x06054b50) {
			end = at;
			break;
		}
	}
	if (end < 0) throw new Error('The bundle has no ZIP end-of-central-directory record.');
	const count = archive.readUInt16LE(end + 10);
	let at = archive.readUInt32LE(end + 16);
	const members = [];
	for (let index = 0; index < count; index += 1) {
		if (archive.readUInt32LE(at) !== 0x02014b50) throw new Error('Corrupt ZIP central directory.');
		const method = archive.readUInt16LE(at + 10);
		const packed = archive.readUInt32LE(at + 20);
		const nameLength = archive.readUInt16LE(at + 28);
		const extraLength = archive.readUInt16LE(at + 30);
		const commentLength = archive.readUInt16LE(at + 32);
		const local = archive.readUInt32LE(at + 42);
		const name = archive.toString('utf8', at + 46, at + 46 + nameLength);
		at += 46 + nameLength + extraLength + commentLength;
		if (name.endsWith('/')) continue;
		const dataAt = local + 30 + archive.readUInt16LE(local + 26) + archive.readUInt16LE(local + 28);
		const raw = archive.subarray(dataAt, dataAt + packed);
		if (method !== 0 && method !== 8)
			throw new Error(`Unsupported ZIP method ${method} for ${name}.`);
		members.push({ name, data: method === 8 ? zlib.inflateRawSync(raw) : Buffer.from(raw) });
	}
	return members;
}

function count(text, pattern) {
	return (text.match(new RegExp(pattern, 'gi')) ?? []).length;
}

/**
 * Lists every pattern of a policy section with its id, in report order.
 * @param {object} section A policy section.
 * @returns {Array<[string, string]>} Pairs of id and pattern.
 */
function sectionPatterns(section) {
	return [
		...Object.entries(section.forbidden ?? {}),
		...Object.entries(section.ceilings ?? {}).map(([id, ceiling]) => [id, ceiling.pattern]),
		...Object.entries(section.reported ?? {}),
		...Object.entries(section.ledgered ?? {})
	];
}

/**
 * Counts every pattern of a policy section in one text.
 * @param {string} text The scanned text.
 * @param {object} section Its policy section.
 * @returns {Object<string, number>} Count per pattern id.
 */
function countSection(text, section) {
	return Object.fromEntries(
		sectionPatterns(section).map(([id, pattern]) => [id, count(text, pattern)])
	);
}

/**
 * Breaks the counts of a policy section down by file, largest first.
 * @param {Array<{name: string, text: string}>} files The scanned files.
 * @param {object} section Its policy section.
 * @param {number} [top] How many files to keep per pattern id.
 * @returns {Object<string, Array<[string, number]>>} Files with a hit per id.
 */
function breakdownFiles(files, section, top = 8) {
	const result = {};
	for (const [id, pattern] of sectionPatterns(section)) {
		const hits = files
			.map((file) => [file.name, count(file.text, pattern)])
			.filter(([, found]) => found > 0)
			.sort((left, right) => right[1] - left[1] || left[0].localeCompare(right[0]));
		if (hits.length > 0) result[id] = hits.slice(0, top);
	}
	return result;
}

/**
 * Reads the shipped AutoHotkey sources of a Windows driver folder for the
 * script breakdown. The compiled script drops file boundaries, so this is a
 * source-side approximation; the tests folders are skipped.
 * @param {string} directory The windows driver folder.
 * @returns {Array<{name: string, text: string}>}
 */
function readSourceFiles(directory) {
	const files = [];
	const walk = (current) => {
		for (const entry of fs.readdirSync(current, { withFileTypes: true })) {
			const full = path.join(current, entry.name);
			if (entry.isDirectory()) {
				if (entry.name !== 'tests') walk(full);
			} else if (entry.name.toLowerCase().endsWith('.ahk')) {
				files.push({
					name: path.relative(directory, full).split(path.sep).join('/'),
					text: fs.readFileSync(full, 'utf8')
				});
			}
		}
	};
	walk(directory);
	return files;
}

/**
 * Strips what Ahk2Exe leaves out of the compiled script: comments and
 * #Include lines. A block comment may close at the end of its opening line
 * (a one-line doc block), and a line comment needs whitespace before its semicolon.
 * @param {string} text AutoHotkey source.
 * @returns {string} The code, line structure kept.
 */
function stripAhkComments(text) {
	return text
		.replace(/^\s*\/\*[\s\S]*?(?:^\s*\*\/|\*\/[ \t]*$)/gm, '')
		.split('\n')
		.map((line) => (/^\s*#Include\b/i.test(line) ? '' : line.replace(/(^|\s);.*$/, '')))
		.join('\n');
}

const AHK_KEYWORDS = /^(if|while|for|loop|switch|catch|return|until|else|try|throw|not|and|or)$/i;
const AHK_DEFINITION = /^\s*(?:static\s+)?([A-Za-z_]\w*)\s*\((.*?)\)\s*(\{|=>|$)/;
const AHK_HOTKEY = /^\s*([^\s;"'(]+?)::/;
const AHK_GLOBAL = /^global\s+([A-Za-z_]\w*)/i;

/**
 * Names every occurrence of a pattern in AutoHotkey sources by its file and
 * its owner: the enclosing function, hotkey, #HotIf criterion or top-level
 * global, read lexically from the nearest preceding definition. Comments are
 * stripped first, as Ahk2Exe does, so a site is code the compiled script holds.
 * @param {Array<{name: string, text: string}>} files The scanned sources.
 * @param {string} pattern A policy pattern (case-insensitive).
 * @returns {string[]} One "file owner" identity per occurrence, in source order.
 */
function ahkPatternSites(files, pattern) {
	const sites = [];
	for (const file of files) {
		const lines = stripAhkComments(file.text).split('\n');
		let owner = '(top level)';
		lines.forEach((line, index) => {
			let site = null;
			let match;
			if (/^\s*#HotIf\b/i.test(line)) site = '#HotIf';
			else if ((match = line.match(AHK_GLOBAL))) {
				owner = '(top level)';
				site = `global ${match[1]}`;
			} else if ((match = line.match(AHK_HOTKEY))) owner = `hotkey ${match[1]}`;
			else if (
				(match = line.match(AHK_DEFINITION)) &&
				!AHK_KEYWORDS.test(match[1]) &&
				(match[3] !== '' || /^\s*\{/.test(lines[index + 1] ?? ''))
			)
				owner = match[1];
			for (let hit = count(line, pattern); hit > 0; hit -= 1)
				sites.push(`${file.name} ${site ?? owner}`);
		});
	}
	return sites;
}

const PS_FUNCTION = /^\s*function\s+([\w-]+)/i;
const TOML_TABLE = /^\s*(\[\[?[^\]]+\]\]?)\s*(?:#.*)?$/;

/**
 * Names every occurrence of a pattern in a line-structured member by the
 * nearest preceding owner line, "(top level)" before the first one.
 * @param {string} text The member text.
 * @param {string} pattern A policy pattern (case-insensitive).
 * @param {(line: string) => (string|undefined)} ownerOf The owner a line opens.
 * @returns {string[]} One owner per occurrence, in text order.
 */
function lineOwners(text, pattern, ownerOf) {
	const owners = [];
	let owner = '(top level)';
	for (const line of text.split('\n')) {
		owner = ownerOf(line) ?? owner;
		for (let hit = count(line, pattern); hit > 0; hit -= 1) owners.push(owner);
	}
	return owners;
}

/**
 * Names every occurrence of a pattern in a JSON member by the path of the key
 * or string that holds it: keys joined by "/", an array element that is an
 * object with a string id named by that id, any other element by its array.
 * @param {string} text The member text.
 * @param {string} pattern A policy pattern (case-insensitive).
 * @returns {string[]} One path per occurrence, in document order.
 */
function jsonOwners(text, pattern) {
	const owners = [];
	const push = (trail, found) => {
		for (let hit = found; hit > 0; hit -= 1) owners.push(trail.join('/') || '(root)');
	};
	const walk = (value, trail) => {
		if (typeof value === 'string') push(trail, count(value, pattern));
		else if (Array.isArray(value))
			for (const item of value)
				walk(
					item,
					item && typeof item === 'object' && typeof item.id === 'string'
						? [...trail, item.id]
						: trail
				);
		else if (value && typeof value === 'object')
			for (const [key, item] of Object.entries(value)) {
				push([...trail, key], count(key, pattern));
				walk(item, [...trail, key]);
			}
	};
	walk(JSON.parse(text), []);
	return owners;
}

/**
 * Names every occurrence of a pattern in the text members of the bundle by
 * the member and its owner: the PowerShell function, the TOML table, the JSON
 * path, or "(top level)" for any other member. Members ship verbatim, so
 * comments count. Every occurrence must get an owner: a member whose decoded
 * JSON hides a match the raw text holds (an escaped spelling) is refused.
 * @param {Array<{name: string, text: string}>} members The text members.
 * @param {string} pattern A policy pattern (case-insensitive).
 * @returns {string[]} One "member owner" identity per occurrence.
 */
function bundlePatternSites(members, pattern) {
	const sites = [];
	for (const member of members) {
		const owners = /\.json$/i.test(member.name)
			? jsonOwners(member.text, pattern)
			: /\.psm?1$/i.test(member.name)
				? lineOwners(member.text, pattern, (line) => line.match(PS_FUNCTION)?.[1])
				: /\.toml$/i.test(member.name)
					? lineOwners(member.text, pattern, (line) => line.match(TOML_TABLE)?.[1])
					: lineOwners(member.text, pattern, () => undefined);
		const found = count(member.text, pattern);
		if (owners.length !== found)
			throw new Error(
				`${member.name}: ${found} occurrence(s) of /${pattern}/i but ${owners.length} named`
			);
		for (const owner of owners) sites.push(`${member.name} ${owner}`);
	}
	return sites;
}

/**
 * Reads one pattern family of the site ledger into identities with reasons. A
 * file's repository folder is written as its id of the paths manifest.
 * @param {Object<string, {reason: string, sites: string[]}>} family Files of one pattern.
 * @returns {Object<string, string>} "file owner[ #n]" to its file's reason.
 */
function familySites(family) {
	const admitted = {};
	for (const [template, entry] of Object.entries(family ?? {})) {
		const file = repoPaths.expand(template);
		if (!entry || typeof entry.reason !== 'string' || entry.reason.trim() === '')
			throw new Error(`${file} needs the reason it holds the pattern.`);
		if (!Array.isArray(entry.sites) || entry.sites.length === 0)
			throw new Error(`${file} lists no site.`);
		for (const site of entry.sites) {
			const identity = `${file} ${site}`;
			if (Object.hasOwn(admitted, identity)) throw new Error(`${identity} is listed twice.`);
			admitted[identity] = entry.reason;
		}
	}
	return admitted;
}

/**
 * Validates the site ledger against the policy: every reported script pattern
 * and every ledgered bundle pattern has a family, and no family is orphaned.
 * @param {object} ledger Parsed windows-exe-av-sites.json.
 * @param {object} policy The validated policy.
 * @returns {object} The same ledger.
 */
function validateSiteLedger(ledger, policy) {
	if (!ledger || ledger.schema !== 1 || !ledger.script || !ledger.bundle)
		throw new Error('windows-exe-av-sites.json must declare schema 1, script and bundle.');
	for (const [label, expected] of [
		['script', policy.script.reported],
		['bundle', policy.bundle.ledgered]
	]) {
		const want = Object.keys(expected ?? {}).sort();
		const have = Object.keys(ledger[label]).sort();
		if (want.join() !== have.join())
			throw new Error(
				`windows-exe-av-sites.json ${label} names ${have.join(', ') || 'nothing'}; the policy needs ${want.join(', ') || 'nothing'}.`
			);
		for (const family of Object.values(ledger[label])) familySites(family);
	}
	return ledger;
}

/**
 * Checks the ledgered patterns of the bundle site by site.
 * @param {Array<{name: string, text: string}>} members The text members.
 * @param {object} section The bundle policy section.
 * @param {object} ledger The validated site ledger.
 * @returns {{errors: string[], notes: string[]}}
 */
function checkBundleSites(members, section, ledger) {
	const errors = [];
	const notes = [];
	for (const [id, pattern] of Object.entries(section.ledgered ?? {})) {
		const sites = withOrdinals(bundlePatternSites(members, pattern));
		const { added, fixed } = compareKnownDebt(sites, familySites(ledger.bundle[id]));
		for (const site of added)
			errors.push(
				`bundle: ${id} new site ${site}; name it with its reason in windows-exe-av-sites.json`
			);
		for (const site of fixed)
			errors.push(`bundle: ${id} site ${site} is gone; drop it from windows-exe-av-sites.json`);
		notes.push(`bundle: ${id} = ${sites.length} (named site by site)`);
	}
	return { errors, notes };
}

/**
 * Checks one scanned text against a policy section.
 * @param {string} label "script" or "bundle".
 * @param {string} text The scanned text.
 * @param {object} section Its policy section.
 * @returns {{errors: string[], notes: string[]}}
 */
function checkSection(label, text, section) {
	const errors = [];
	const notes = [];
	for (const [id, pattern] of Object.entries(section.forbidden ?? {})) {
		const found = count(text, pattern);
		if (found > 0) errors.push(`${label}: forbidden ${id} (/${pattern}/i) occurs ${found} time(s)`);
	}
	for (const [id, { pattern, max }] of Object.entries(section.ceilings ?? {})) {
		const found = count(text, pattern);
		if (found > max)
			errors.push(`${label}: ${id} (/${pattern}/i) occurs ${found} times, ceiling ${max}`);
		else if (found < max)
			notes.push(`${label}: ${id} dropped to ${found}; lower its ceiling from ${max}`);
		else notes.push(`${label}: ${id} = ${found}`);
	}
	for (const [id, pattern] of Object.entries(section.reported ?? {}))
		notes.push(`${label}: ${id} = ${count(text, pattern)} (reported, gated from the sources)`);
	return { errors, notes };
}

/**
 * Validates the shape of the policy before any count is trusted.
 * @param {object} policy Parsed windows-exe-av-surface.json.
 * @returns {object} The same policy.
 */
function validatePolicy(policy) {
	if (!policy || policy.schema !== 1 || !policy.script || !policy.bundle)
		throw new Error('windows-exe-av-surface.json must declare schema 1, script and bundle.');
	for (const section of [policy.script, policy.bundle]) {
		for (const key of Object.keys(section))
			if (!['forbidden', 'ceilings', 'reported', 'ledgered'].includes(key))
				throw new Error(`Unknown policy key ${key}.`);
		for (const pattern of [
			...Object.values(section.forbidden ?? {}),
			...Object.values(section.reported ?? {}),
			...Object.values(section.ledgered ?? {}),
			...Object.values(section.ceilings ?? {}).map((ceiling) => ceiling.pattern)
		])
			new RegExp(pattern, 'gi');
		for (const ceiling of Object.values(section.ceilings ?? {}))
			if (!Number.isSafeInteger(ceiling.max) || ceiling.max < 0)
				throw new Error('Every ceiling needs a non-negative integer max.');
	}
	return policy;
}

/**
 * Scans a built Ergoptia.exe.
 * @param {Buffer} image The executable bytes.
 * @param {object} [policy] The policy; defaults to the tracked JSON.
 * @param {object} [ledger] The site ledger; defaults to the tracked JSON.
 * @param {object} [manifest] The bundle's manifest; defaults to the tracked JSON.
 * @returns {{errors: string[], notes: string[]}}
 */
function scanExecutable(
	image,
	policy = JSON.parse(fs.readFileSync(POLICY_PATH, 'utf8')),
	ledger = JSON.parse(fs.readFileSync(SITES_PATH, 'utf8')),
	manifest = JSON.parse(fs.readFileSync(MANIFEST_PATH, 'utf8'))
) {
	validatePolicy(policy);
	validateSiteLedger(ledger, policy);
	const { signed, resources } = parsePe(image);
	const script = resources.get(`${RT_RCDATA}/${SCRIPT_RESOURCE}`);
	const bundle = resources.get(`${RT_RCDATA}/${BUNDLE_RESOURCE}`);
	if (!script) throw new Error('The exe has no compiled script resource (RCDATA 1).');
	if (!bundle) throw new Error(`The exe has no ${BUNDLE_RESOURCE} resource.`);
	const members = restoreKeys(readZip(bundle), manifest)
		.filter((member) => TEXT_MEMBER.test(member.name))
		.map((member) => ({ name: member.name, text: member.data.toString('utf8') }));
	const bundleText = members.map((member) => member.text).join('\n');
	const scriptText = script.toString('utf8');
	const scriptResult = checkSection('script', scriptText, policy.script);
	const bundleResult = checkSection('bundle', bundleText, policy.bundle);
	const sitesResult = checkBundleSites(members, policy.bundle, ledger);
	return {
		counts: {
			script: countSection(scriptText, policy.script),
			bundle: countSection(bundleText, policy.bundle)
		},
		bundleBreakdown: breakdownFiles(members, policy.bundle),
		signed,
		errors: [...scriptResult.errors, ...bundleResult.errors, ...sitesResult.errors],
		notes: [
			`authenticode: ${signed ? 'present' : 'absent'}`,
			...scriptResult.notes,
			...bundleResult.notes,
			...sitesResult.notes
		]
	};
}

module.exports = {
	parsePe,
	readZip,
	checkSection,
	countSection,
	breakdownFiles,
	readSourceFiles,
	stripAhkComments,
	ahkPatternSites,
	bundlePatternSites,
	familySites,
	validateSiteLedger,
	checkBundleSites,
	validatePolicy,
	scanExecutable,
	POLICY_PATH,
	SITES_PATH,
	TEXT_MEMBER
};

/**
 * Formats a per-file breakdown for the console.
 * @param {string} label "bundle" or "sources".
 * @param {Object<string, Array<[string, number]>>} breakdown Files per id.
 * @returns {string[]} Output lines.
 */
function formatBreakdown(label, breakdown) {
	return Object.entries(breakdown).flatMap(([id, files]) => [
		`${label} breakdown ${id}:`,
		...files.map(([name, found]) => `  ${String(found).padStart(5)}  ${name}`)
	]);
}

if (require.main === module) {
	const args = process.argv.slice(2);
	const option = (name) => {
		const at = args.indexOf(name);
		if (at < 0) return undefined;
		const [, value] = args.splice(at, 2);
		if (value === undefined) throw new Error(`${name} needs a value.`);
		return value;
	};
	const recordPath = option('--record');
	const sitesPath = option('--sites');
	const sourcesPath = option('--sources');
	const breakdown = args.includes('--breakdown');
	const positional = args.filter((arg) => arg !== '--breakdown');
	if (positional.length !== 1) {
		process.stderr.write(
			repoPaths.expand(
				'Usage: node {tools.ci}/security/windows-exe-av-surface.cjs [--breakdown] [--sources <windows dir>] '
			) + `[--sites <sites.json>] [--record <counts.json>] <${app.exe}>\n`
		);
		process.exit(2);
	}
	const image = fs.readFileSync(positional[0]);
	const result = scanExecutable(
		image,
		undefined,
		JSON.parse(fs.readFileSync(sitesPath ?? SITES_PATH, 'utf8'))
	);
	for (const note of result.notes) process.stdout.write(`${note}\n`);
	if (breakdown) {
		for (const line of formatBreakdown('bundle', result.bundleBreakdown))
			process.stdout.write(`${line}\n`);
		if (sourcesPath) {
			const policy = JSON.parse(fs.readFileSync(POLICY_PATH, 'utf8'));
			const files = readSourceFiles(sourcesPath);
			for (const line of formatBreakdown('sources', breakdownFiles(files, policy.script)))
				process.stdout.write(`${line}\n`);
		}
	}
	if (recordPath) {
		const record = {
			schema: 1,
			sha256: crypto.createHash('sha256').update(image).digest('hex'),
			bytes: image.length,
			authenticode: result.signed,
			script: result.counts.script,
			bundle: result.counts.bundle
		};
		fs.writeFileSync(recordPath, `${JSON.stringify(record, null, '\t')}\n`);
	}
	for (const error of result.errors) process.stderr.write(`ERROR ${error}\n`);
	process.exit(result.errors.length === 0 ? 0 : 1);
}
