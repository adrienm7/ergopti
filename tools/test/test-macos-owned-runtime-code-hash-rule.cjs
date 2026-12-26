// tools/test/test-macos-owned-runtime-code-hash-rule.cjs

/**
 * ==============================================================================
 * MODULE: macOS Owned Runtime Admission Rules
 * DESCRIPTION:
 * The published installer helper carries one SHA-256 code directory per slice.
 * OwnedRuntimePublisherSignature.codeDirectoryHashes admits one or two
 * distinct hashes; every launcher source that reads a code's directory hashes
 * must go through it, so the install path and the helper's own report path
 * cannot drift apart again. Its file is one every helper roster compiles.
 *
 * What the launcher and the administrator helper ask of the system (whose code
 * runs, which folder belongs to root, who signed a program) is passed in small
 * structs, so a test can answer in the system's place. Those structs are in the
 * shipped program too: no shipped line may give one another answer than its
 * default, or an admission check would be skipped where it matters.
 *
 * ROOT CAUSE ENCODED:
 * Field report 2026-11-05: the launcher's install check was relaxed to one
 * hash, but OwnedVirtualHIDDaemonReportStageOwner.admitImage, compiled into
 * the helper, still read kSecCodeInfoCdHashes itself and required exactly
 * two, so the helper's report path refused the published helper. The shared
 * rule then lived in OwnedRuntimeInstallMainOperation.swift, which no helper
 * roster compiles, and the signed artifact no longer built (remap runtime
 * build 42524447885).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '..', '..');
const SOURCES = 'apps/ergoptia/src/macos/launcher/Sources/ErgoptiPlus';
const OWNER = 'OwnedRuntimePublisherIdentity.swift';
let checks = 0;

function check(name, run) {
	run();
	checks += 1;
	console.log(`ok ${checks} - ${name}`);
}

const sources = fs
	.readdirSync(path.join(ROOT, SOURCES))
	.filter((name) => name.endsWith('.swift'))
	.map((name) => ({ name, text: fs.readFileSync(path.join(ROOT, SOURCES, name), 'utf8') }));

check('the launcher sources are present', () => {
	assert.ok(sources.length > 20, 'the Swift source inventory must not be empty');
	assert.ok(sources.some((source) => source.name === OWNER));
});

check('only the admission rule reads the code directory hashes', () => {
	const readers = sources
		.filter((source) => source.text.includes('kSecCodeInfoCdHashes'))
		.map((source) => source.name);
	assert.deepEqual(readers, [OWNER]);
});

check('the admission rule accepts one or two hashes', () => {
	const owner = sources.find((source) => source.name === OWNER).text;
	assert.match(owner, /static func codeDirectoryHashes\(_ fields: \[String: Any\]\) -> \[Data\]\?/);
	assert.match(owner, /\(1\.\.\.2\)\.contains\(hashes\.count\)/);
});

check("the helper's report path admits its image through the same rule", () => {
	const stage = sources.find(
		(source) => source.name === 'OwnedVirtualHIDDaemonReportStageOwner.swift'
	);
	assert.ok(stage, 'the report stage owner must exist');
	const start = stage.text.indexOf('private func admitImage() -> Bool {');
	assert.ok(start >= 0, 'admitImage must exist');
	const body = stage.text.slice(start, stage.text.indexOf('\n\t}\n', start));
	assert.match(body, /OwnedRuntimePublisherSignature\.codeDirectoryHashes\(info\)/);
	assert.doesNotMatch(body, /hashes\.count == 2/);
});

check('the admission rule is compiled into every installer helper roster', () => {
	const build = fs.readFileSync(
		path.join(ROOT, 'tools/build/owned_runtime_product_build.py'),
		'utf8'
	);
	for (const roster of ['HELPER_SOURCES', 'VALIDATOR_SOURCES']) {
		const start = build.indexOf(`${roster} = (`);
		assert.ok(start >= 0, `${roster} must exist`);
		const body = build.slice(start, build.indexOf('\n)', start));
		assert.ok(body.includes(`SWIFT + "${OWNER}"`), `${roster} must compile ${OWNER}`);
	}
});

/** The structs and functions through which a test answers for the system. */
const REPLACEABLE = [
	'BridgeSystem',
	'Installation',
	'OwnedRuntimeCoreSite',
	'OwnedRuntimeHelperSite',
	'OwnedVHDReportSystem',
	'Preferences',
	'Program',
	'Session',
	'Signatures',
	'StoppedGuardianSystem',
	'Surroundings',
	'System',
	'SystemAnswers',
	'Vendor'
];
/** The launcher's shared lease names its own publisher: the one value given to a struct in the shipped code. */
const NAMED_PUBLISHER =
	'OwnedRuntimeHelperSite(publisher: { OwnedRuntimePublisherIdentity.currentLauncher() })';
/** Calls whose admission is an argument, and the labels only a test may write. */
const REPLACEABLE_CALLS = [
	[/\bstarted\.start\(|\bSuspendedImageProxyRelay\(\)\.start\(/g, ['admission']],
	[/\bOwnedRuntimeCoreLaunchctl\.run\(/g, ['by']],
	[/(?<!func )\bsystemCode\(/g, ['owner', 'signed']],
	[/(?<!func )\badmitted\(/g, ['signed']]
];

/** The text without the comments and the blocks compiled for the test programs only. */
function shipped(text) {
	return text
		.replace(/^[ \t]*#if ERGOPTI_GUARDIAN_TEST_SUPPORT\n[\s\S]*?^[ \t]*#endif$/gm, '')
		.replace(/\/\*[\s\S]*?\*\//g, '')
		.replace(/(^|[\s;{}])\/\/.*$/gm, '$1');
}

/** The text between a parenthesis and the one that closes it. */
function argumentsAt(text, open) {
	let depth = 0;
	for (let index = open; index < text.length; index += 1) {
		if (text[index] === '(') depth += 1;
		if (text[index] === ')') depth -= 1;
		if (depth === 0) return text.slice(open + 1, index);
	}
	throw new Error('unbalanced parentheses in a Swift source');
}

/** The bodies of the replaceable structs, by name. */
function replaceableStructs(text) {
	const pattern = new RegExp(`^(\\t*)struct (${REPLACEABLE.join('|')})\\b[^\\n]*\\{\\n`, 'gm');
	return [...text.matchAll(pattern)].map((match) => {
		const start = match.index + match[0].length;
		const end = text.indexOf(`\n${match[1]}}\n`, start);
		assert.ok(end > start, `struct ${match[2]} must end`);
		return {
			name: match[2],
			indentation: match[1],
			start: match.index,
			end,
			body: text.slice(start, end)
		};
	});
}

/** The names of the values a replaceable struct holds, without the variables of its closures. */
function heldNames({ body, indentation }) {
	const members = body.split('\n').filter((line) => line.startsWith(`${indentation}\tvar `));
	return members.flatMap((line) =>
		[...line.matchAll(/^\t+var (\w+)|, (\w+) = /g)].map((match) => match[1] ?? match[2])
	);
}

/** Every shipped line of one source that answers for the system. */
function replacedAdmissions(source, held) {
	const text = shipped(source).replaceAll(NAMED_PUBLISHER, 'OwnedRuntimeHelperSite()');
	const structs = replaceableStructs(text);
	const outside = (index) => !structs.some(({ start, end }) => index > start && index < end);
	const found = [];
	const names = REPLACEABLE.join('|');
	for (const match of text.matchAll(new RegExp(`\\b(?:${names})\\(`, 'g'))) {
		const given = argumentsAt(text, match.index + match[0].length - 1);
		if (given.trim() !== '') found.push(`${match[0]}${given})`);
	}
	for (const match of text.matchAll(/(?<!self|super)\.init\(/g)) {
		const given = argumentsAt(text, match.index + match[0].length - 1);
		const label = /^\s*(\w+):/.exec(given)?.[1];
		if (held.has(label)) found.push(`.init(${given})`);
	}
	// A value kept in a variable could be changed before it is used.
	const constructed = new RegExp(`\\bvar \\w+[^=\\n]*= (?:\\w+\\.)*(?:${names})\\(\\)`, 'g');
	for (const match of text.matchAll(constructed)) if (outside(match.index)) found.push(match[0]);
	const bound = new Set(
		[...text.matchAll(new RegExp(`\\b(\\w+): (?:\\w+\\.)*(?:${names})\\b`, 'g'))].map(
			(match) => match[1]
		)
	);
	for (const name of bound) {
		const copied = new RegExp(`\\bvar \\w+ = (?:\\w+\\.)*${name}\\s*(?=$|[;,])`, 'gm');
		for (const match of text.matchAll(copied)) found.push(match[0]);
	}
	const changed = new RegExp(`: inout (?:\\w+\\.)*(?:${names})\\b`, 'g');
	for (const match of text.matchAll(changed)) found.push(match[0]);
	for (const [call, labels] of REPLACEABLE_CALLS) {
		for (const match of text.matchAll(call)) {
			const given = argumentsAt(text, match.index + match[0].length - 1);
			for (const label of labels) {
				if (new RegExp(`(?:^|[\\s,])${label}: `).test(given)) found.push(`${match[0]}${label}:`);
			}
		}
	}
	return found;
}

const held = new Set(
	sources.flatMap((source) => replaceableStructs(shipped(source.text)).flatMap(heldNames))
);

check('every replaceable struct and call is still where this check looks', () => {
	const declared = new Set(
		sources.flatMap((source) => replaceableStructs(shipped(source.text)).map(({ name }) => name))
	);
	assert.deepEqual([...declared].sort(), REPLACEABLE);
	for (const name of ['publisher', 'admission', 'protected', 'users', 'leaf']) {
		assert.ok(held.has(name), `${name} must be one of the replaceable answers`);
	}
	for (const [call] of REPLACEABLE_CALLS) {
		assert.ok(
			sources.some((source) => [...shipped(source.text).matchAll(call)].length > 0),
			`${call} must match a shipped call`
		);
	}
	const named = sources.filter((source) => source.text.includes(NAMED_PUBLISHER));
	assert.deepEqual(
		named.map((source) => source.name),
		['OwnedRuntimeServiceLifecycleLock.swift']
	);
});

check('no shipped line answers for the system in an admission', () => {
	for (const source of sources) {
		assert.deepEqual(replacedAdmissions(source.text, held), [], source.name);
	}
});

check('each way to answer for the system is refused', () => {
	const refused = [
		'let site = OwnedRuntimeHelperSite(protected: false)',
		'let site = OwnedRuntimeHelperSite(\n\tpublisher: { nil })',
		'run(arguments: [], by: OwnedRuntimeCoreLaunchctl.Program(admission: { _, _ in }))',
		'try OwnedRuntimeCoreLaunchctl.run(arguments: list, by: .init(admission: { _, _ in }))',
		'try OwnedRuntimeCoreLaunchctl.run(arguments: list, by: other)',
		'let outcome = started.start(path: path, pause: {}, admission: { _ in true })',
		'let outcome = SuspendedImageProxyRelay().start(path: path, pause: {}, admission: yes)',
		'try systemCode(path: path, descriptor: 3, owner: 501)',
		'guard admitted(path, signed: { _ in true }) else { return }',
		'var site = OwnedRuntimeHelperSite()',
		'var system: OwnedVHDReportSystem = OwnedVHDReportSystem()',
		'func run(_ site: OwnedRuntimeHelperSite) {\n\tvar other = site\n}',
		'func change(_ site: inout OwnedRuntimeHelperSite) {}',
		'acquire(.init(users: { (0, 0) }))'
	];
	for (const text of refused) assert.notDeepEqual(replacedAdmissions(text, held), [], text);
	const accepted = [
		`static func acquireShared(_ site: OwnedRuntimeHelperSite = ${NAMED_PUBLISHER}) {}`,
		'static func run(by program: Program = Program()) throws { try start(program.path) }',
		'signatures: OwnedRuntimeInstallOwner.Signatures = .init()) -> Bool {',
		'results.append(.init(status: status, error: closeError))',
		'#if ERGOPTI_GUARDIAN_TEST_SUPPORT\nlet site = OwnedRuntimeHelperSite(protected: false)\n#endif',
		'// OwnedRuntimeHelperSite(protected: false) is for a test'
	];
	for (const text of accepted) assert.deepEqual(replacedAdmissions(text, held), [], text);
});

console.log(`# passed: ${checks}/${checks}`);
