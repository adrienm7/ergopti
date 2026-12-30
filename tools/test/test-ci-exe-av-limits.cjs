// tools/test/test-ci-exe-av-limits.cjs

/**
 * ==============================================================================
 * MODULE: Executable Surface Limit Tests
 * DESCRIPTION:
 * Feeds the executable surface gate images, bundles, policies and ledgers it
 * must refuse, and runs its command.
 *
 * ROOT CAUSE ENCODED:
 * The gate was tested on well formed planted images, so a truncated or foreign
 * one could be read as an empty, clean executable.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Gate = require('../ci/security/windows-exe-av-surface.cjs');
const { pe, zip } = require('./fixtures/planted-pe.cjs');
const { pythonExecutable } = require('../lib/host/python.cjs');
const { restoreKeys } = require('../lib/product/bundle-key-template.cjs');
const { assertSilentImport } = require('./lib/silent-import.cjs');

const SCRIPT = require.resolve('../ci/security/windows-exe-av-surface.cjs');
const OPTIONAL = 0x58;
const DIRECTORIES = OPTIONAL + 112;
const SECTION = OPTIONAL + 240;
const RSRC = 0x400;

const image = () => pe([[1, Buffer.from('code')]]);
/** A copy of the planted image with one change. */
function changed(change, from = image()) {
	const copy = Buffer.from(from);
	change(copy);
	return copy;
}

function aForeignImageIsRefused() {
	for (const short of [Buffer.alloc(0), Buffer.from('MZ'), image().subarray(0, 0x3f)])
		assert.throws(() => Gate.parsePe(short), /^Error: Not an MZ image\.$/, String(short.length));
	assert.throws(() => Gate.parsePe(changed((b) => b.writeUInt16LE(0x4d5a, 0))), /Not an MZ/);
	const least = Buffer.alloc(0x48);
	least.writeUInt16LE(0x5a4d, 0);
	least.writeUInt32LE(0x40 - 24, 0x3c);
	least.writeUInt32LE(0x00004550, 0x40 - 24);
	assert.throws(() => Gate.parsePe(least), /Unknown optional header magic 0\./);
	const missing = /^Error: Missing PE signature\.$/;
	for (const at of [0x49 - 24, 0x1000])
		assert.throws(() => Gate.parsePe(changed((b) => b.writeUInt32LE(at, 0x3c), least)), missing);
	assert.throws(() => Gate.parsePe(changed((b) => b.writeUInt32LE(1, 0x40))), missing);
	assert.throws(
		() => Gate.parsePe(changed((b) => b.writeUInt16LE(0x30b, OPTIONAL))),
		/^Error: Unknown optional header magic 779\.$/
	);
}

function a32BitImageIsReadAtItsOwnOffsets() {
	const narrow = changed((b) => {
		b.writeUInt16LE(0x10b, OPTIONAL);
		// PE32 keeps its data directories sixteen bytes earlier.
		b.copy(b, OPTIONAL + 96, DIRECTORIES, DIRECTORIES + 16 * 8);
		b.fill(0, OPTIONAL + 96 + 16 * 8, SECTION);
	});
	assert.equal(Gate.parsePe(narrow).resources.get('10/1').toString(), 'code');
}

function theResourceTreeIsBounded() {
	const root = () => RSRC;
	const none = changed((b) => b.writeUInt32LE(0, DIRECTORIES + 2 * 8));
	assert.equal(Gate.parsePe(none).resources.size, 0);
	const outside = changed((b) => b.writeUInt32LE(0x999000, DIRECTORIES + 2 * 8));
	assert.throws(() => Gate.parsePe(outside), /RVA 0x999000 is outside every section\./);
	// The last byte of the section is inside it, the next one is not.
	const size = image().readUInt32LE(SECTION + 8);
	const past = changed((b) => b.writeUInt32LE(0x1000 + size, DIRECTORIES + 2 * 8));
	assert.throws(() => Gate.parsePe(past), /outside every section/);
	// A language directory that points back at itself never ends.
	const loop = changed((b) => {
		const type = root() + (b.readUInt32LE(root() + 20) & 0x7fffffff);
		const language = RSRC + (b.readUInt32LE(type + 20) & 0x7fffffff);
		b.writeUInt32LE((0x80000000 | (language - RSRC)) >>> 0, language + 20);
	});
	assert.throws(() => Gate.parsePe(loop), /deeper than type\/name\/language/);
	const twice = pe([
		[1, Buffer.from('a')],
		[1, Buffer.from('b')]
	]);
	assert.throws(() => Gate.parsePe(twice), /Resource 10\/1 has more than one language\./);
}

/** A ZIP of stored and directory members with every optional field in use. */
function storedZip() {
	const local = Buffer.alloc(30);
	local.writeUInt32LE(0x04034b50, 0);
	local.writeUInt16LE(1, 26);
	local.writeUInt16LE(3, 28);
	const data = Buffer.from('hi');
	const localEntry = Buffer.concat([local, Buffer.from('a'), Buffer.alloc(3), data]);
	const central = (name, offset) => {
		const header = Buffer.alloc(46);
		header.writeUInt32LE(0x02014b50, 0);
		header.writeUInt32LE(data.length, 20);
		header.writeUInt16LE(Buffer.byteLength(name), 28);
		header.writeUInt16LE(5, 30);
		header.writeUInt16LE(7, 32);
		header.writeUInt32LE(offset, 42);
		return Buffer.concat([header, Buffer.from(name), Buffer.alloc(12)]);
	};
	const directory = Buffer.concat([central('d/', 0), central('a', 0)]);
	const end = Buffer.alloc(22);
	end.writeUInt32LE(0x06054b50, 0);
	end.writeUInt16LE(2, 10);
	end.writeUInt32LE(localEntry.length, 16);
	return Buffer.concat([localEntry, directory, end]);
}

function aBundleIsReadOrRefused() {
	assert.deepEqual(
		Gate.readZip(storedZip()).map(({ name, data }) => [name, data.toString()]),
		[['a', 'hi']]
	);
	const empty = zip([]);
	assert.equal(empty.length, 22);
	assert.deepEqual(Gate.readZip(empty), []);
	// The end record may carry the longest comment the format allows.
	const commented = Buffer.concat([empty, Buffer.alloc(65535)]);
	assert.deepEqual(Gate.readZip(commented), []);
	const none = /^Error: The bundle has no ZIP end-of-central-directory record\.$/;
	for (const archive of [
		Buffer.alloc(21),
		Buffer.alloc(100),
		Buffer.concat([commented, Buffer.alloc(1)])
	])
		assert.throws(() => Gate.readZip(archive), none, String(archive.length));
	const one = zip([['a', 'x']]);
	const at = one.readUInt32LE(one.length - 22 + 16);
	assert.throws(
		() => Gate.readZip(changed((b) => b.writeUInt32LE(1, at), one)),
		/^Error: Corrupt ZIP central directory\.$/
	);
	assert.throws(
		() => Gate.readZip(changed((b) => b.writeUInt16LE(1, at + 10), one)),
		/^Error: Unsupported ZIP method 1 for a\.$/
	);
}

const ledgerOf = (family) => ({ schema: 1, script: {}, bundle: { x: family } });
const policyOf = (more = {}) => ({
	schema: 1,
	script: {},
	bundle: { ledgered: { x: 'a' } },
	...more
});

function aPolicyAndItsLedgerAreClosed() {
	const ledger = /must declare schema 1, script and bundle\./;
	for (const given of [null, { schema: 2 }, { schema: 1, bundle: {} }, { schema: 1, script: {} }])
		assert.throws(() => Gate.validateSiteLedger(given, policyOf()), ledger, JSON.stringify(given));
	for (const policy of [null, { schema: 2 }, { schema: 1, bundle: {} }, { schema: 1, script: {} }])
		assert.throws(() => Gate.validatePolicy(policy), ledger, JSON.stringify(policy));
	assert.throws(
		() => Gate.validatePolicy(policyOf({ script: { other: {} } })),
		/Unknown policy key/
	);
	for (const max of [-1, 1.5, '1'])
		assert.throws(
			() => Gate.validatePolicy(policyOf({ script: { ceilings: { c: { pattern: 'a', max } } } })),
			/non-negative integer max/
		);
	for (const section of ['forbidden', 'reported', 'ledgered'])
		assert.throws(
			() => Gate.validatePolicy(policyOf({ script: { [section]: { p: '(' } } })),
			SyntaxError
		);
	const site = { reason: 'why', sites: ['(top level)'] };
	assert.deepEqual(Gate.familySites({ f: site }), { 'f (top level)': 'why' });
	for (const [family, message] of [
		[{ f: null }, /f needs the reason/],
		[{ f: { ...site, reason: ' ' } }, /f needs the reason/],
		[{ f: { ...site, reason: 1 } }, /f needs the reason/],
		[{ f: { ...site, sites: 'x' } }, /f lists no site\./],
		[{ f: { ...site, sites: [] } }, /f lists no site\./],
		[{ f: { ...site, sites: ['a', 'a'] } }, /f a is listed twice\./]
	])
		assert.throws(() => Gate.familySites(family), message);
	assert.ok(Gate.validateSiteLedger(ledgerOf({}), policyOf()));
	assert.throws(
		() => Gate.validateSiteLedger({ ...ledgerOf({}), bundle: {} }, policyOf()),
		/bundle names nothing; the policy needs x\./
	);
	assert.throws(
		() => Gate.validateSiteLedger(ledgerOf({}), policyOf({ bundle: {} })),
		/bundle names x; the policy needs nothing\./
	);
}

function sitesAreNamedByTheirOwner() {
	assert.deepEqual(
		Gate.bundlePatternSites([{ name: 'a.json', text: '"SendInput"' }], 'SendInput'),
		['a.json (root)']
	);
	assert.throws(
		() => Gate.bundlePatternSites([{ name: 'a.json', text: '"Send\\u0049nput" ' }], 'SendInput'),
		/a\.json/
	);
	const files = [{ name: 'a.ahk', text: 'global x := "SendInput"\nSendInput\n' }];
	assert.deepEqual(Gate.ahkPatternSites(files, 'SendInput'), [
		'a.ahk global x',
		'a.ahk (top level)'
	]);
}

/** Offsets and sizes that only a second or an uneven section reveals. */
function everySectionIsRead() {
	const bare = changed((b) => b.writeUInt32LE(0, DIRECTORIES + 2 * 8));
	// A section table may be the last thing in the file.
	assert.equal(Gate.parsePe(bare.subarray(0, SECTION + 40)).resources.size, 0);
	const second = changed((b) => {
		b.writeUInt16LE(2, 0x46);
		b.copy(b, SECTION + 40, SECTION, SECTION + 40);
		b.fill(0, SECTION, SECTION + 40);
	});
	assert.equal(Gate.parsePe(second).resources.get('10/1').toString(), 'code');
	// Either size alone spans the section.
	for (const field of [8, 16]) {
		const one = changed((b) => b.writeUInt32LE(0, SECTION + field));
		assert.equal(Gate.parsePe(one).resources.get('10/1').toString(), 'code', String(field));
	}
	// A header that begins inside the file and ends outside it is missing.
	const cut = Buffer.alloc(0x48);
	cut.writeUInt16LE(0x5a4d, 0);
	cut.writeUInt32LE(0x3c + 4, 0x3c);
	cut.writeUInt32LE(0x00004550, 0x3c + 4);
	assert.throws(() => Gate.parsePe(cut), /^Error: Missing PE signature\.$/);
	const headerless = Buffer.alloc(0x40);
	headerless.writeUInt16LE(0x5a4d, 0);
	assert.throws(() => Gate.parsePe(headerless), /^Error: Missing PE signature\.$/);
	const signed = changed((b) => b.writeUInt32LE(1, DIRECTORIES + 4 * 8 + 4));
	assert.equal(Gate.parsePe(signed).signed, true);
	const named = Gate.parsePe(pe([['A.B', Buffer.from('z')]]));
	assert.deepEqual([...named.resources.keys()], ['10/A.B']);
	// A fourth level is refused even when it holds nothing.
	const deep = changed(
		(b) => {
			const type = RSRC + (b.readUInt32LE(RSRC + 20) & 0x7fffffff);
			const language = RSRC + (b.readUInt32LE(type + 20) & 0x7fffffff);
			const empty = b.length - 16;
			b.writeUInt32LE((0x80000000 | (empty - RSRC)) >>> 0, language + 20);
		},
		Buffer.concat([image(), Buffer.alloc(16)])
	);
	assert.throws(() => Gate.parsePe(deep), /deeper than type\/name\/language/);
}

function theCountsSayWhereTheyStand() {
	const section = {
		ceilings: { low: { pattern: 'a', max: 2 }, full: { pattern: 'b', max: 1 } },
		reported: { seen: 'c' }
	};
	assert.deepEqual(Gate.checkSection('script', 'a b c c', section), {
		errors: [],
		notes: [
			'script: low dropped to 1; lower its ceiling from 2',
			'script: full = 1',
			'script: seen = 2 (reported, gated from the sources)'
		]
	});
	const files = Array.from({ length: 9 }, (_, index) => ({
		name: `f${index}`,
		text: 'a'.repeat(index + 1)
	}));
	files.push({ name: 'none', text: '' });
	const breakdown = Gate.breakdownFiles(files, { reported: { a: 'a', z: 'z' } });
	assert.deepEqual(Object.keys(breakdown), ['a']);
	assert.deepEqual(
		breakdown.a.map(([name]) => name),
		['f8', 'f7', 'f6', 'f5', 'f4', 'f3', 'f2', 'f1']
	);
	assert.deepEqual(Gate.breakdownFiles(files.slice(-1), { reported: { a: 'a' } }), {});
	const members = [
		{ name: 'a.json', text: '[null, "q", {"id": 5, "k": "q q"}, {"id": "n", "k": "q"}]' },
		{ name: 'b.txt', text: '[table]\nq\n' }
	];
	assert.deepEqual(Gate.bundlePatternSites(members, 'q'), [
		'a.json (root)',
		'a.json k',
		'a.json k',
		'a.json n/k',
		'b.txt (top level)'
	]);
	const site = { reason: 'why', sites: ['(top level)'] };
	assert.deepEqual(
		Gate.checkBundleSites(
			[{ name: 'b.txt', text: 'q' }],
			{ ledgered: { x: 'q' } },
			{ bundle: { x: { 'b.txt': site } } }
		),
		{ errors: [], notes: ['bundle: x = 1 (named site by site)'] }
	);
	assert.throws(
		() => Gate.validateSiteLedger(ledgerOf({ f: null }), policyOf()),
		/f needs the reason/
	);
	assert.throws(
		() => Gate.validatePolicy(policyOf({ script: { ceilings: { c: { pattern: '(', max: 1 } } } })),
		SyntaxError
	);
}

function aScanNeedsBothResourcesAndBothDocuments() {
	const policy = {
		schema: 1,
		script: {},
		bundle: { ceilings: { joined: { pattern: 'powershell', max: 0 } } }
	};
	const ledger = { schema: 1, script: {}, bundle: {} };
	const bundle = [
		'BUILD\\STATIC_BUNDLE.ZIP',
		zip([
			['a.txt', 'power'],
			['b.txt', 'shell']
		])
	];
	const whole = pe([bundle, [1, Buffer.from('; code\n')]]);
	const clean = Gate.scanExecutable(whole, policy, ledger);
	assert.deepEqual(clean.errors, []);
	assert.equal(clean.notes[0], 'authenticode: absent');
	const signed = pe([bundle, [1, Buffer.from('; code\n')]], { signed: true });
	assert.equal(Gate.scanExecutable(signed, policy, ledger).notes[0], 'authenticode: present');
	assert.throws(
		() => Gate.scanExecutable(pe([bundle]), policy, ledger),
		/no compiled script resource \(RCDATA 1\)\./
	);
	assert.throws(() => Gate.scanExecutable(whole, { schema: 2 }, ledger), /must declare schema 1/);
	assert.throws(() => Gate.scanExecutable(whole, policy, { schema: 2 }), /must declare schema 1/);
}

/**
 * The interface texts ship without the keys they share. The Windows build of
 * 2026-12-30 stopped on the first one, which is no JSON in the archive.
 */
function textsShippedWithoutTheirKeysAreReadWhole(work) {
	const repo = path.join(work, 'repo');
	const write = (rel, content) => {
		const at = path.join(repo, rel);
		fs.mkdirSync(path.dirname(at), { recursive: true });
		fs.writeFileSync(at, content);
	};
	const manifest = {
		schema_version: 1,
		include: [{ source: 'app', dest: 'shipped' }],
		exclude: [],
		not_shipped: [],
		required: [],
		key_template: { template: 'app/texts/de.json', globs: ['app/texts/*.json'], why: 'w' }
	};
	write('tools/build/windows_bundle_manifest.json', JSON.stringify(manifest));
	const texts = {
		'de.json': '{\n\t"send.keys": "Tasten",\n\t"b.c": "zwei: \\"x\\": y"\n}\n',
		'en.json': '{\n\t"send.keys": "SendInput",\n\t"b.c": ""\n}\n',
		'fr.json': '{\n\t"send.keys": "é 😀",\n\t"d": "trois",\n\t"e": "SendInput"\n}\n'
	};
	for (const [name, text] of Object.entries(texts)) write(`app/texts/${name}`, text);
	const output = path.join(work, 'keyless.zip');
	const builder = path.join(__dirname, '..', 'build', 'build_static_bundle.py');
	const built = spawnSync(pythonExecutable(), [builder, '--repo-root', repo, '--output', output], {
		encoding: 'utf8'
	});
	assert.equal(built.status, 0, built.stdout + built.stderr);
	const archive = fs.readFileSync(output);
	const members = Gate.readZip(archive);
	const keyless = members.find(({ name }) => name === 'shipped/texts/fr.json');
	assert.throws(() => JSON.parse(keyless.data.toString('utf8')), SyntaxError);
	assert.deepEqual(
		Object.fromEntries(
			restoreKeys(members, manifest).map(({ name, data }) => [name, data.toString('utf8')])
		),
		Object.fromEntries(Object.entries(texts).map(([name, text]) => [`shipped/texts/${name}`, text]))
	);

	const policy = {
		schema: 1,
		script: {},
		bundle: { ledgered: { api: 'SendInput' }, reported: { key: 'send\\.keys' } }
	};
	const reason = 'a word of the interface';
	const ledger = {
		schema: 1,
		script: {},
		bundle: {
			api: {
				'shipped/texts/en.json': { reason, sites: ['send.keys'] },
				'shipped/texts/fr.json': { reason, sites: ['e'] }
			}
		}
	};
	const image = pe([
		['BUILD\\STATIC_BUNDLE.ZIP', archive],
		[1, Buffer.from('; code\n')]
	]);
	const scanned = Gate.scanExecutable(image, policy, ledger, manifest);
	assert.deepEqual(scanned.errors, []);
	assert.deepEqual(scanned.counts.bundle, { key: 3, api: 2 }, 'the keys count as installed');

	const damaged = members.map((member) =>
		member === keyless ? { name: member.name, data: Buffer.from('{\n"é",\n"b"\n') } : member
	);
	assert.throws(
		() => restoreKeys(damaged, manifest),
		/shipped\/texts\/fr\.json is not JSON once its keys are back/
	);
	assert.throws(
		() => restoreKeys(members.slice(1), manifest),
		/its keys are in one shipped template, not 0\./
	);
	const { key_template: _, ...plain } = manifest;
	assert.equal(restoreKeys(members, plain), members, 'a manifest without the rule changes nothing');
}

/** The command on a planted image whose ledger names no site. */
function theCommandReportsAndRecords(work) {
	const exe = pe([
		['BUILD\\STATIC_BUNDLE.ZIP', zip([['vendor/a.ps1', 'powershell']])],
		[1, Buffer.from('; code\n')]
	]);
	const tracked = JSON.parse(fs.readFileSync(Gate.SITES_PATH, 'utf8'));
	const empty = {
		...tracked,
		bundle: Object.fromEntries(Object.keys(tracked.bundle).map((id) => [id, {}]))
	};
	const file = (name, content) => {
		const at = path.join(work, name);
		fs.writeFileSync(at, content);
		return at;
	};
	const target = file('a.exe', exe);
	const sites = file('sites.json', JSON.stringify(empty));
	const run = (...args) => spawnSync(process.execPath, [SCRIPT, ...args], { encoding: 'utf8' });
	const expected = Gate.scanExecutable(exe, undefined, empty);
	const record = path.join(work, 'record.json');
	const done = run('--sites', sites, '--record', record, target);
	assert.equal(done.status, expected.errors.length ? 1 : 0, done.stderr);
	assert.equal(done.stdout, expected.notes.map((note) => `${note}\n`).join(''));
	assert.equal(done.stderr, expected.errors.map((error) => `ERROR ${error}\n`).join(''));
	const written = fs.readFileSync(record, 'utf8');
	const value = {
		schema: 1,
		sha256: crypto.createHash('sha256').update(exe).digest('hex'),
		bytes: exe.length,
		authenticode: false,
		script: expected.counts.script,
		bundle: expected.counts.bundle
	};
	assert.equal(written, `${JSON.stringify(value, null, '\t')}\n`);
	const sources = path.join(work, 'windows');
	fs.mkdirSync(path.join(sources, 'tests'), { recursive: true });
	fs.writeFileSync(path.join(sources, 'x.AHK'), 'GetKeyState\n');
	fs.writeFileSync(path.join(sources, 'tests', 't.ahk'), 'GetKeyState\n');
	const detailed = run('--breakdown', '--sources', sources, '--sites', sites, target);
	assert.equal(detailed.status, done.status);
	assert.match(
		detailed.stdout,
		/^bundle breakdown powershell_mentions:\n {6}1 {2}vendor\/a\.ps1$/m
	);
	assert.match(detailed.stdout, /^sources breakdown key_state_polling:\n {6}1 {2}x\.AHK\n/m);
	assert.doesNotMatch(detailed.stdout, /t\.ahk/);
	assert.doesNotMatch(run('--sites', sites, target).stdout, /breakdown/);
	const unsourced = run('--breakdown', '--sites', sites, target);
	assert.equal(unsourced.status, done.status);
	assert.equal(unsourced.stderr, done.stderr);
	assert.doesNotMatch(unsourced.stdout, /sources breakdown/);
	assert.equal(run('--sites', sites, target).stderr, done.stderr);
	for (const args of [[], [target, target]]) {
		const usage = run(...args);
		assert.equal(usage.status, 2);
		assert.match(usage.stderr, /^Usage: node tools\/ci\/security\/windows-exe-av-surface\.cjs /);
	}
	for (const option of ['--record', '--sites', '--sources']) {
		const refused = run(target, option);
		assert.equal(refused.status, 1);
		assert.match(refused.stderr, new RegExp(`${option} needs a value\\.`));
	}
	assertSilentImport(SCRIPT);
}

const work = fs.mkdtempSync(path.join(os.tmpdir(), 'exe-av-'));
try {
	aForeignImageIsRefused();
	a32BitImageIsReadAtItsOwnOffsets();
	theResourceTreeIsBounded();
	aBundleIsReadOrRefused();
	aPolicyAndItsLedgerAreClosed();
	sitesAreNamedByTheirOwner();
	everySectionIsRead();
	theCountsSayWhereTheyStand();
	aScanNeedsBothResourcesAndBothDocuments();
	textsShippedWithoutTheirKeysAreReadWhole(work);
	theCommandReportsAndRecords(work);
	console.log('PASS executable surface: what it refuses, and what its command writes');
} finally {
	fs.rmSync(work, { recursive: true, force: true });
}
