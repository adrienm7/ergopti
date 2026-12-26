// tools/test/tools-codegen/t-z/unicode-names.test.cjs

/**
 * ==============================================================================
 * MODULE: Unicode Names Codegen Behaviour Tests
 * DESCRIPTION:
 * Generates a table from small fixture UCD files and reads it back with the
 * layout editor's own decoder. The script pins the digests of the vendored
 * files, so the fixtures are answered with those digests while they are read.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const {
	REPO,
	repoPaths,
	withTree,
	runScript,
	runAfterRequire,
	read,
	put
} = require('../helpers/script-tree.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/hotstrings/codegen-unicode-names.cjs`;
const FILES = ['UnicodeNames-17.0.0.txt', 'NameAliases-17.0.0.txt', 'Blocks-17.0.0.txt'];
const OUTPUT = repoPaths.rel('editor', '_generated', 'layout_editor', 'unicode_names.js');
const DECODER = path.join(
	REPO,
	repoPaths.rel('ergoptia.shared'),
	'ui/layout_editor/unicode_names.js'
);
const sha = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');

// ==========================================
// ==========================================
// ======= 1/ Fixtures =====================
// ==========================================
// ==========================================

// Forty distinct words push the word indices past one base-32 digit.
const MANY = Array.from({ length: 40 }, (_, i) => `W${String(i).padStart(2, '0')}`);
const EXPLICIT = [
	[0x41, 'LATIN CAPITAL A'],
	[0x42, 'LATIN CAPITAL B'],
	[0x62, 'LATIN SMALL B'],
	...MANY.map((word, i) => [0x100 + i, word]),
	[0x1f600, `GRINNING FACE ${MANY[39]} ${MANY[0]}`]
];
const NAMES = [
	...EXPLICIT.slice(0, -1).map(([p, n]) => `${p.toString(16).toUpperCase().padStart(4, '0')};${n}`),
	'3400..3402;CJK UNIFIED IDEOGRAPH-*',
	'AC00..AC01;HANGUL SYLLABLE *',
	'18800..18802;TANGUT COMPONENT#001',
	'1F600;GRINNING FACE W39 W00'
].join('\n');
const ALIASES = '0000;NULL;control\n0041;FIRST LETTER;figment\n';
const BLOCKS = '0000..007F; Basic Latin\n10000..1007F; Linear B Syllabary\n';

const fixtures = (over = {}) => ({
	[FILES[0]]: over.names ?? NAMES + '\n\n',
	[FILES[1]]: over.aliases ?? ALIASES,
	[FILES[2]]: over.blocks ?? BLOCKS
});

/**
 * Requires a copy of the script whose vendored files are the fixtures, their
 * digests answered with the pinned ones of the real files.
 */
function withFixtures(over, body) {
	const files = {};
	const pinned = new Map();
	for (const [name, content] of Object.entries(fixtures(over))) {
		files[`${repoPath('{tools.codegen}')}/unicode/${name}`] = content;
		pinned.set(
			sha(content),
			sha(fs.readFileSync(path.join(REPO, `${repoPath('{tools.codegen}')}/unicode`, name)))
		);
	}
	withTree({ copy: [SCRIPT], files }, (root) => {
		const real = crypto.createHash;
		crypto.createHash = (algorithm) => {
			const hash = real(algorithm);
			return {
				update(bytes) {
					hash.update(bytes);
					return this;
				},
				digest(format) {
					const actual = hash.digest(format);
					return pinned.get(actual) || actual;
				}
			};
		};
		try {
			body(require(path.join(root, SCRIPT)), root);
		} finally {
			crypto.createHash = real;
		}
	});
}

/** Loads a generated table with the page's decoder. */
function decoder(source) {
	const context = vm.createContext({});
	vm.runInContext(source, context);
	vm.runInContext(fs.readFileSync(DECODER, 'utf8'), context);
	return vm.runInContext('UnicodeNames', context);
}

const plain = (value) => JSON.parse(JSON.stringify(value));

// ==========================================
// ==========================================
// ======= 2/ Table ========================
// ==========================================
// ==========================================

test('every name, rule, alias and block of the sources decodes back', () => {
	withFixtures({}, (codegen) => {
		const names = decoder(codegen.buildSource());
		for (const [point, name] of EXPLICIT) assert.equal(names.nameOf(point), name, String(point));
		assert.equal(names.nameOf(0x3400), 'CJK UNIFIED IDEOGRAPH-3400');
		assert.equal(names.nameOf(0x3402), 'CJK UNIFIED IDEOGRAPH-3402');
		assert.equal(names.nameOf(0x3403), null);
		assert.equal(names.nameOf(0xac01), 'HANGUL SYLLABLE GAG');
		assert.equal(names.nameOf(0x18800), 'TANGUT COMPONENT001');
		assert.equal(names.nameOf(0x18802), 'TANGUT COMPONENT003');
		assert.equal(names.nameOf(0), 'NULL');
		assert.deepEqual(plain(names.aliasesOf(0x41)), [{ alias: 'FIRST LETTER', type: 'figment' }]);
		assert.equal(names.blockOf(0x41), 'Basic Latin');
		assert.equal(names.blockOf(0x10001), 'Linear B Syllabary');
		assert.equal(names.version(), codegen.UNICODE_VERSION);
	});
});

test('words are listed by frequency then alphabetically, each once', () => {
	withFixtures({ names: '0041;ZED BEE\n0042;ZED AY\n0043;ZED BEE AY CEE\n' }, (codegen) => {
		const data = codegen.buildData();
		assert.equal(data.words, 'ZED AY BEE CEE');
		assert.deepEqual(data.rules, []);
		assert.equal(decoder(codegen.buildSource()).nameOf(0x43), 'ZED BEE AY CEE');
	});
});

test('algorithmic runs are kept as rules with their prefix and counter', () => {
	withFixtures({}, (codegen) => {
		assert.deepEqual(codegen.buildData().rules, [
			[0x3400, 0x3402, 'hex', 'CJK UNIFIED IDEOGRAPH-'],
			[0xac00, 0xac01, 'hangul'],
			[0x18800, 0x18802, 'decimal', 'TANGUT COMPONENT', '001']
		]);
	});
});

test('the generated file is a script of one global, deterministic and LF only', () => {
	withFixtures({}, (codegen) => {
		const source = codegen.buildSource();
		assert.equal(source, codegen.buildSource());
		assert.ok(source.endsWith('};\n'));
		assert.ok(!source.includes('\r'));
		assert.ok(source.startsWith(`// ${OUTPUT}\n`));
		for (const file of FILES)
			assert.ok(
				source.includes(`\n// Source: ${repoPath('{tools.codegen}')}/unicode/${file}\n`),
				file
			);
		const context = vm.createContext({});
		vm.runInContext(source, context);
		assert.deepEqual(plain(Object.keys(context.UNICODE_NAMES_DATA)), [
			'version',
			'words',
			'names',
			'rules',
			'aliases',
			'blocks'
		]);
		assert.deepEqual(plain(context.UNICODE_NAMES_DATA), plain(codegen.buildData()));
	});
});

// ==========================================
// ==========================================
// ======= 3/ Refusals =====================
// ==========================================
// ==========================================

for (const [name, over, message] of [
	[
		'an unknown run rule',
		{ names: '0041..0042;LETTERS\n' },
		/^unknown name rule 0041\.\.0042;LETTERS$/
	],
	['a counter with trailing text', { names: '0041..0042;X#01A\n' }, /^unknown name rule /],
	['names out of order', { names: '0042;B\n0041;A\n' }, /^names out of order at 41$/],
	['a repeated code point', { names: '0041;B\n0041;A\n' }, /^names out of order at 41$/],
	['a short code point', { names: '41;A\n' }, /^bad code point 41$/],
	['a long code point', { names: '0000041;A\n' }, /^bad code point 0000041$/],
	['a lower-case code point', { names: '004a;J\n' }, /^bad code point 004a$/],
	['a bad end of range', { names: '0041..00ZZ;X-*\n' }, /^bad code point 00ZZ$/],
	['a bad alias code point', { aliases: 'xx;A;control\n' }, /^bad code point xx$/],
	['a block line without a range', { blocks: 'Basic Latin\n' }, /^bad block line Basic Latin$/],
	['a block line with a prefix', { blocks: 'x 0000..007F; Basic\n' }, /^bad block line /],
	['a block line without a name', { blocks: '0000..007F; \n' }, /^bad block line /]
]) {
	test(`${name} is refused`, () => {
		withFixtures(over, (codegen) => {
			assert.throws(() => codegen.buildData(), { message });
		});
	});
}

test('a vendored file that changed is refused by its digest', () => {
	const files = {};
	for (const [name, content] of Object.entries(fixtures()))
		files[`${repoPath('{tools.codegen}')}/unicode/${name}`] = content;
	withTree({ copy: [SCRIPT], files }, (root) => {
		const codegen = require(path.join(root, SCRIPT));
		assert.throws(() => codegen.buildData(), {
			message: new RegExp(
				`^UnicodeNames-17\\.0\\.0\\.txt: sha256 ${sha(NAMES + '\n\n')} does not match the pinned [0-9a-f]{64}$`
			)
		});
	});
});

// ==========================================
// ==========================================
// ======= 4/ Writing ======================
// ==========================================
// ==========================================

test('the command line writes the table of the vendored files; requiring does not', () => {
	const copy = [SCRIPT, ...FILES.map((name) => `${repoPath('{tools.codegen}')}/unicode/${name}`)];
	withTree({ copy }, (root) => {
		const run = runAfterRequire(root, SCRIPT, OUTPUT);
		assert.ok(run.stdout.includes(`codegen:unicode-names — wrote ${path.join(root, OUTPUT)}\n`));
		assert.match(run.stdout, /^codegen:unicode-names — generating/);
		assert.equal(read(root, OUTPUT), read(REPO, OUTPUT));
	});
});
