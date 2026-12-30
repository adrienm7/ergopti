// tools/test/tools-codegen/m-s/readme-ports-requirements.test.cjs

/**
 * ==============================================================================
 * MODULE: Competitors, FileSystem Port and Requirement Table Generator Behaviour
 * DESCRIPTION:
 * Three small writers: what they read, what they refuse, and that their check
 * modes never edit. Each runs in a throwaway tree on fixtures.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { REPO, sandbox } = require('../helpers/script-tree-lua.cjs');
const ports = require('../../../codegen/app/codegen-file-system-ports.cjs');

// ===================================
// ===================================
// ======= 1/ FileSystem ports =======
// ===================================
// ===================================

const spec = (contracts, capabilities) =>
	`local M = {}\n\nM.CONTRACTS = {\n${contracts}}\n\nM.CAPABILITIES = {\n${capabilities}}\n\nreturn M\n`;
const group = (name, methods) =>
	`\t${name} = {\n${methods.map((m) => `\t\t${m} = "(path) -> x",\n`).join('')}\t},\n`;
const SPEC = spec(
	group('Other', ['nope']) + group('FileSystem', ['write', 'read']),
	group('Zed', ['b', 'a']) + group('Atomic', ['replace']).replace(/,\n$/, '\n')
);

test('method names are read per group and sorted', () => {
	assert.deepEqual(ports.parseSpec(SPEC), {
		contract: ['read', 'write'],
		capabilities: { Zed: ['a', 'b'], Atomic: ['replace'] }
	});
});

test('a spec the parser cannot read fails', () => {
	const good = group('FileSystem', ['read']);
	const table = [
		['M.CAPABILITIES = {\n}\n', /ports\.lua has no CONTRACTS table/],
		[`M.CONTRACTS = {\n${good}}\n`, /ports\.lua has no CAPABILITIES table/],
		[spec(group('Other', ['a']), group('A', ['b'])), /has no FileSystem contract/],
		[spec(good, group('Empty', [])), /Empty declares no method/],
		[spec(group('FileSystem', []), group('A', ['b'])), /FileSystem declares no method/]
	];
	for (const [text, reason] of table) assert.throws(() => ports.parseSpec(text), reason, text);
});

test('the AHK table lists the contract and the sorted capabilities', () => {
	const ahk = ports.render(ports.parseSpec(SPEC));
	assert.ok(ahk.startsWith('\uFEFF; _generated/file_system_ports.ahk\n'));
	assert.ok(
		ahk.endsWith(
			'global FILE_SYSTEM_PORT_CONTRACT := ["read", "write"]\n\n' +
				'global FILE_SYSTEM_PORT_CAPABILITIES := Map(\n' +
				'\t"Atomic", ["replace"],\n\t"Zed", ["a", "b"]\n)\n'
		),
		ahk
	);
});

test('running the port generator writes the Windows table from the spec', (t) => {
	const script = 'app/codegen-file-system-ports.cjs';
	const target = `${repoPath('{ergoptia.windows}')}/_generated/file_system_ports.ahk`;
	const box = sandbox(t, [script], {
		[`${repoPath('{ergoptia.shared}')}/core/fs/engine/ports.lua`]: SPEC,
		[`${repoPath('{ergoptia.windows}')}/_generated/.keep`]: ''
	});
	assert.equal(box.require(script).TARGET, box.abs(target));
	assert.equal(box.exists(target), false, 'requiring writes nothing');
	assert.equal(box.run(script).status, 0);
	assert.equal(box.read(target), ports.render(ports.parseSpec(SPEC)));
});

// ===================================
// ===================================
// ======= 2/ Competitors README =====
// ===================================
// ===================================

const README = 'repository/codegen-competitors-readme.cjs';
const BEGIN = '<!-- competitors:begin (generated from competitors.json) -->';
const END = '<!-- competitors:end -->';

const moduleFile = (dir, name) => ({
	dir,
	module: name,
	file: {
		competitors: [
			{
				id: name,
				product: {
					name: `Tool ${name}`,
					url: 'https://example.org/t',
					version: '1.0',
					checked: '2026-01-02',
					platforms: ['linux'],
					price: 'free'
				},
				features: [],
				better: [],
				taken: [],
				differences: []
			}
		]
	}
});

/**
 * A tree whose registry is a fixture list; rendering and formatting stay real.
 * Only the repository scan is replaced, over the real module's other exports.
 */
function readmeTree(t, readmes) {
	const modules = Object.keys(readmes).map((dir) => moduleFile(dir, path.posix.basename(dir)));
	const files = {
		[`${repoPath('{tools.lib}')}/site/competitors/competitors_real.cjs`]: fs.readFileSync(
			path.join(REPO, `${repoPath('{tools.lib}')}/site/competitors/competitors.cjs`)
		),
		'.prettierrc': '{ "proseWrap": "always", "printWidth": 30 }\n',
		'fixture.json': JSON.stringify(modules)
	};
	for (const [dir, text] of Object.entries(readmes)) files[`${dir}/README.md`] = text;
	const box = sandbox(t, [README], files);
	box.write(
		`${repoPath('{tools.lib}')}/site/competitors/competitors.cjs`,
		`const fs = require('node:fs');
const path = require('node:path');
module.exports = {
	...require('./competitors_real.cjs'),
	loadCompetitors: (root) => JSON.parse(fs.readFileSync(path.join(root, 'fixture.json'), 'utf8'))
};
`
	);
	return box;
}

const STALE = `# Title\n\n*   hand written sentence that is long enough to wrap\n\n${BEGIN}\nold\n${END}\n\ntail\n`;

test('only the marked section is regenerated, then formatted by the repository rules', async (t) => {
	const box = readmeTree(t, { [`${repoPath('{packages}')}/a`]: STALE });
	const [item] = await box.require(README).expectedReadmes(box.root);
	assert.equal(item.rel, `${repoPath('{packages}')}/a/README.md`);
	assert.equal(item.current, STALE);
	assert.ok(item.expected.startsWith('# Title\n\n- hand written sentence that\n'), item.expected);
	assert.ok(item.expected.includes('**[Tool'), item.expected);
	assert.ok(!item.expected.includes('old\n'));
	assert.ok(item.expected.endsWith(`${END}\n\ntail\n`));
});

test('a README without its markers is named', async (t) => {
	const box = readmeTree(t, { [`${repoPath('{packages}')}/a`]: '# no markers\n' });
	await assert.rejects(
		box.require(README).expectedReadmes(box.root),
		/packages\/a\/README\.md: the README must hold/
	);
	const result = box.run(README);
	assert.equal(result.status, 1);
	assert.match(
		result.stderr,
		new RegExp(String.raw`^${repoPath('{packages}')}/a/README\.md: the README must hold`)
	);
});

test('--check lists every stale README without writing; a run rewrites them', (t) => {
	const box = readmeTree(t, {
		[`${repoPath('{packages}')}/a`]: STALE,
		[`${repoPath('{packages}')}/b`]: STALE
	});
	const stale = box.run(README, '--check');
	assert.equal(stale.status, 1);
	assert.match(
		stale.stderr,
		new RegExp(
			String.raw`stale Competitors section in:\n {2}${repoPath('{packages}')}/a/README\.md\n {2}${repoPath('{packages}')}/b/README\.md\nrun node ${repoPath('{tools.codegen}')}/repository/codegen-competitors-readme\.cjs`
		)
	);
	assert.equal(box.read(`${repoPath('{packages}')}/a/README.md`), STALE);
	assert.equal(box.run(README).stdout.trim(), 'rewrote 2 README(s)');
	assert.notEqual(box.read(`${repoPath('{packages}')}/b/README.md`), STALE);
	const current = box.run(README, '--check');
	assert.equal(current.status, 0, current.stderr);
	assert.equal(current.stdout.trim(), 'competitors README sections are current');
	assert.equal(box.run(README).stdout.trim(), 'rewrote 0 README(s)');
});

// ===================================
// ===================================
// ======= 3/ Requirement table ======
// ===================================
// ===================================

const REQUIREMENTS = 'settings/codegen-feature-requirements.cjs';
const FEATURES = `${repoPath('{ergoptia.shared}')}/settings/data/features`;
const TABLE = `${repoPath('{ergoptia.docs}')}/design/feature-requirements.md`;

const requirementsTree = (t, table) =>
	sandbox(t, [REQUIREMENTS], {
		[`${FEATURES}/manifest.toml`]:
			'[[features.demo]]\nid = "one"\nrequires = { macos = ["tool"], linux = [], windows = [] }\n',
		[`${FEATURES}/requirements.toml`]:
			'[drivers]\n[requirements.tool]\nkind = "program"\nsummary = "A tool"\n',
		[`${repoPath('{ergoptia.macos}')}/keyboard/engine/runtime/generator.lua`]: '',
		...(table === undefined
			? { [`${repoPath('{ergoptia.docs}')}/design/.keep`]: '' }
			: { [TABLE]: table })
	});

test('the command writes the table of the declarations', (t) => {
	const box = requirementsTree(t);
	const result = box.run(REQUIREMENTS);
	assert.equal(result.status, 0, result.stderr);
	assert.equal(result.stdout.trim(), `Wrote ${TABLE}.`);
	assert.match(box.read(TABLE), /\| `demo\.one` +\| `tool` +\| — +\| — +\|/);
});

test('--check fails on a missing or stale table and never edits it', (t) => {
	for (const table of [undefined, 'old\n']) {
		const box = requirementsTree(t, table);
		const result = box.run(REQUIREMENTS, '--check');
		assert.equal(result.status, 1, String(table));
		assert.equal(
			result.stderr.trim(),
			`${TABLE} is stale: run node ${repoPath('{tools.codegen}')}/settings/codegen-feature-requirements.cjs`
		);
		if (table === undefined) assert.equal(box.exists(TABLE), false);
		else assert.equal(box.read(TABLE), table);
	}
});

test('--check accepts the table the command wrote', (t) => {
	const box = requirementsTree(t);
	assert.equal(box.run(REQUIREMENTS).status, 0);
	const result = box.run(REQUIREMENTS, '--check');
	assert.equal(result.status, 0, result.stderr);
	assert.equal(result.stdout.trim(), `${TABLE} is up to date.`);
});
