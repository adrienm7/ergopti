// tools/test/tools-codegen/m-s/migrate-report.test.cjs

/**
 * ==============================================================================
 * MODULE: Migrate Command Line Report
 * DESCRIPTION:
 * The preview is what a user reads before writing: the usage, the format list,
 * one line per imported, skipped or unsupported row, and the structure of a
 * file no reader recognizes, each compared whole.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const { main } = require(require('#paths').abs('tools', 'migrate', 'migrate.cjs'));

const SOURCES = {
	'base.yml': [
		'matches:',
		'  - regex: ":r(\\\\d)"',
		'    replace: "x"',
		'  - trigger: ":sig"',
		'    replace: "Regards"',
		'  - trigger: ":f"',
		'    replace: "x"',
		'    form: "a"',
		'  - image_path: /a.png',
		'    trigger: ":img"',
		''
	].join('\n'),
	'junk.bin': 'just words\n',
	'karabiner.json': JSON.stringify({
		profiles: [
			{
				name: 'D',
				complex_modifications: {
					rules: [
						{
							manipulators: [
								{ type: 'basic', from: { any: 'key_code' }, to: [{ key_code: 'a' }] },
								{ type: 'basic', from: { key_code: 'a' }, to: [{ shell_command: 'ls' }] }
							]
						}
					]
				}
			}
		]
	})
};

/** Runs main over the named sources written in a private folder. */
function migrate(t, names, argv = [], files = {}) {
	const dir = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-migrate-report-')));
	t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
	for (const [name, content] of Object.entries({ ...SOURCES, ...files }))
		fs.writeFileSync(path.join(dir, name), content);
	const target = path.join(dir, 'personal.toml');
	const lines = [];
	const given = names.map((name) => path.join(dir, name));
	const code = main([...given, ...argv, `--target=${target}`], (line) => lines.push(line));
	assert.equal(code, 0);
	return { dir, target, text: lines.join('\n') };
}

test('the preview lists imported, skipped, unsupported and unrecognized content', (t) => {
	const { target, text } = migrate(t, ['base.yml', 'junk.bin', 'karabiner.json']);
	assert.equal(
		text,
		[
			'',
			"karabiner.json — remaps (karabiner): nothing is written; tap_hold.toml belongs to the drivers' writers.",
			'  ✗ ? (remap) → cannot: key_not_in_catalog  karabiner.json#rule1.1',
			'  ✗ a (macro) → cannot: macro  karabiner.json#rule1.2',
			'',
			'The application has no equivalent for these remaps.',
			'',
			'base.yml — Espanso',
			'  + :sig → "Regards"  #Imported (new category)',
			'  - skipped (regex): ?  base.yml#1',
			'  - skipped (form): :f  base.yml#3',
			'  - skipped (image): :img  base.yml#4',
			'',
			'junk.bin: format not recognized. Structure only (no values):',
			JSON.stringify(
				{
					files: [
						{
							extension: 'bin',
							bytes: 11,
							kind: 'text',
							lines: 1,
							columns: [1],
							delimiter: '","'
						}
					]
				},
				null,
				2
			),
			'',
			'1 new, 0 replaced, 0 renamed, 0 kept as they are, 1 new categories.',
			`Preview only: add --write to import into ${target}.`
		].join('\n')
	);
});

test('only a conflicting or switched-off row shows what will happen to it', (t) => {
	const first = 'matches:\n  - trigger: ":sig"\n    replace: "Old"\n';
	const written = migrate(t, ['old.yml'], ['--write'], { 'old.yml': first });
	const kept = fs.readFileSync(written.target, 'utf8');
	const again =
		'matches:\n  - trigger: ":sig"\n    replace: "Regards"\n  - trigger: ":n"\n    replace: "N"\n';
	const { text } = migrate(t, ['base.yml'], ['--on-conflict=rename'], {
		'base.yml': again,
		'personal.toml': kept
	});
	assert.match(text, /^ {2}! :sig → "Regards" {2}#Imported \(new category\) {2}\[rename\]$/m);
	assert.match(text, /^ {2}\+ :n → "N" {2}#Imported \(new category\)$/m);
	assert.match(text, /^1 new, 0 replaced, 1 renamed, 0 kept as they are, 1 new categories\.$/m);
	const same = migrate(t, ['old.yml'], [], { 'old.yml': first, 'personal.toml': kept });
	assert.match(same.text, /^ {2}= :sig → "Old" {2}#old$/m);
	assert.match(
		same.text,
		/^0 new, 0 replaced, 0 renamed, 1 kept as they are, 0 new categories\.$/m
	);
});

test('the usage is the header text without its comment frame', (t) => {
	const lines = [];
	main(['--help'], (line) => lines.push(line));
	const header = fs.readFileSync(require('#paths').abs('tools', 'migrate', 'migrate.cjs'), 'utf8');
	const usage = header
		.split('USAGE:')[1]
		.split(' * ====')[0]
		.split('\n')
		.map((line) => line.slice(line.startsWith(' * ') ? 3 : 2))
		.join('\n');
	assert.equal(lines.join('\n'), usage);
});

test('--formats pads every identifier to the same column', () => {
	const lines = [];
	main(['--formats'], (line) => lines.push(line));
	for (const line of lines) assert.match(line, /^(?=.{26} \S)[a-z0-9_]+ +/, line);
});

test('a disabled entry is marked off and a skipped one shows what stopped it', (t) => {
	const combos = JSON.stringify({
		fileFormatVersion: 7,
		groups: [],
		combos: [{ keyword: ':off', snippet: 'disabled', enabled: false, name: 'x' }]
	});
	const { text } = migrate(t, ['combos.json', 'detail.yml'], [], {
		'combos.json': combos,
		'detail.yml': 'matches:\n  - trigger: ":u"\n    replace: "{{nope}}"\n'
	});
	assert.match(text, /^ {2}\+ :off → "disabled" {2}#Imported \(new category\) {2}\[off\]$/m);
	assert.match(
		text,
		/^ {2}- skipped \(unsupported_variable\): :u {2}detail\.yml#1 {2}\{\{nope\}\}$/m
	);
});

test('asking to replace leaves an identical entry as it is', (t) => {
	const first = 'matches:\n  - trigger: ":sig"\n    replace: "Old"\n';
	const written = migrate(t, ['old.yml'], ['--write'], { 'old.yml': first });
	const { text } = migrate(t, ['old.yml'], ['--on-conflict=replace'], {
		'old.yml': first,
		'personal.toml': fs.readFileSync(written.target, 'utf8')
	});
	assert.match(text, /^0 new, 0 replaced, 0 renamed, 1 kept as they are, 0 new categories\.$/m);
});

test('a rewrite that does not verify leaves no file behind', (t) => {
	const { REPO_ROOT, expand } = require('#paths');
	const File = require(
		path.join(REPO_ROOT, expand('{tools.lib}'), 'hotstrings/hotstring-import-file.cjs')
	);
	t.mock.method(File, 'verify', () => {
		throw new Error('the rewrite differs from the plan');
	});
	let target = '';
	assert.throws(
		() => {
			target = migrate(t, ['base.yml'], ['--write']).target;
		},
		{ message: 'the rewrite differs from the plan' }
	);
	assert.equal(File.verify.mock.callCount(), 1);
	assert.equal(target, '');
});

test('--format without a value leaves each source to be recognized', (t) => {
	assert.equal(migrate(t, ['base.yml'], ['--format']).text.split('\n')[1], 'base.yml — Espanso');
});
