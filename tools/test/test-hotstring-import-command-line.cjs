// tools/test/test-hotstring-import-command-line.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Command Line Gate
 * DESCRIPTION:
 * `npm run migrate` runs the shared import library (gated by
 * test-hotstring-import.cjs) over files, and edits personal_hotstrings.toml.
 *
 * WHAT IS CHECKED:
 * 1. Command line: the edit of personal_hotstrings.toml keeps every other
 *    line, replaces single-line rows and refuses multi-line ones, the default
 *    path per OS follows app_dirs.toml, and undo restores the backup only
 *    while the file is still the one the import wrote.
 * 2. Installed tools: the command line finds the same tools as the drivers'
 *    windows over _shared/tests/corpus/import_detection/cases.json.
 * 3. One file, two reports: an AutoHotkey script with hotstrings and remaps
 *    gets both, in the shared library and on the command line.
 *
 * USAGE: npm run test:hotstring-import-command-line
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { shared } = require('../lib/paths.cjs');
const { folderName } = require('./lib/app-dirs.cjs');
const Loader = require('../lib/hotstrings/hotstring-import.cjs');
const File = require('../lib/hotstrings/hotstring-import-file.cjs');
const Migrate = require('../migrate/migrate.cjs');
const { loadCjsModule } = require('../lib/host/load-cjs-module.cjs');
const { same, fakeResult } = require('./lib/hotstring-import-check.cjs');
const TOML = loadCjsModule(shared('ui', 'vendor', 'smol-toml.js'));

const { Import, Remap } = Loader.loadAll();
const catalogue = require(shared('hotstrings', 'data', 'import_sources.json'));
const XDG_FOLDER = folderName('linux');
let checks = 0;

// ====================================
// ======= 1/ Command-line file layer =
// ====================================

const original = [
	'# hand comment',
	'[_meta]',
	'description = "Personal"',
	'delay = 0.2',
	'sections_order = ["personal"]',
	'[_meta.sections]',
	'personal = "Personnel"',
	'[_meta.section_delays]',
	'personal = 0.5',
	'[[personal]]',
	'"btw" = { output = "by the way!", is_word = true, auto_expand = false, is_case_sensitive = false, final_result = false }',
	'# keep me',
	'"long" = { output = "a", is_word = true,',
	'  auto_expand = false, is_case_sensitive = false, final_result = false }',
	''
].join('\n');
const fileModel = File.readModel(original);
same(
	fileModel.sections.map((section) => [section.name, section.description, section.entries.length]),
	[['personal', 'Personnel', 2]]
);
const filePlan = Import.plan(
	[
		fakeResult([
			['btw', 'by the way'],
			['omw', 'on my way', 'Travel']
		])
	],
	fileModel,
	{ defaultCategory: 'Imported' }
);
filePlan.groups[0].rows[0].resolution = Import.RESOLUTION.REPLACE;
const fileApplied = Import.apply(filePlan, fileModel);
const edited = File.editText(original, fileApplied.changes, Import);
File.verify(edited, fileApplied.data);
for (const kept of [
	'# hand comment',
	'delay = 0.2',
	'[_meta.section_delays]',
	'personal = 0.5',
	'# keep me',
	'  auto_expand = false, is_case_sensitive = false, final_result = false }'
])
	assert.ok(edited.split('\n').includes(kept), `the edit lost the line ${kept}`);
assert.ok(!edited.includes('by the way!'), 'the replaced row is still there');
const reread = File.readModel(edited);
same(
	reread.sections.map((section) => [
		section.name,
		section.description,
		section.entries.map((entry) => entry.trigger).sort()
	]),
	[
		['personal', 'Personnel', ['btw', 'long']],
		['travel', 'Travel', ['omw']]
	]
);
assert.equal(
	TOML.parse(edited)._meta.section_delays.personal,
	0.5,
	'a [_meta] sub-table kept its rows'
);
const multiPlan = Import.plan([fakeResult([['long', 'b']])], fileModel, {
	defaultCategory: 'Imported'
});
multiPlan.groups[0].rows[0].resolution = Import.RESOLUTION.REPLACE;
assert.throws(
	() => File.editText(original, Import.apply(multiPlan, fileModel).changes, Import),
	/spans several lines/
);
const fresh = File.editText(
	'',
	Import.apply(
		Import.plan([fakeResult([['a1', 'x']])], { sections: [] }, { defaultCategory: 'Imported' }),
		{ sections: [] }
	).changes,
	Import
);
same(
	File.readModel(fresh).sections.map((section) => section.name),
	['imported'],
	'a new file gets its [_meta]'
);

const home = '/srv/ada';
assert.equal(
	File.personalFile({ platform: 'linux', env: {}, home }),
	`/srv/ada/.config/${XDG_FOLDER}/hotstrings/personal_hotstrings.toml`
);
assert.equal(
	File.personalFile({ platform: 'linux', env: { XDG_CONFIG_HOME: '/x' }, home }),
	`/x/${XDG_FOLDER}/hotstrings/personal_hotstrings.toml`
);
assert.equal(
	File.personalFile({ platform: 'darwin', env: {}, home: '/nonexistent-home' }),
	`/nonexistent-home/.config/${XDG_FOLDER}/hotstrings/personal_hotstrings.toml`
);
assert.equal(
	File.personalFile({
		platform: 'win32',
		env: { LOCALAPPDATA: 'C:\\Users\\Ada\\AppData\\Local' },
		home: 'C:\\Users\\Ada'
	}),
	`C:\\Users\\Ada\\AppData\\Local\\${folderName('windows')}\\config\\hotstrings\\personal_hotstrings.toml`
);

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'hotstring-import-'));
try {
	const target = path.join(scratch, 'personal_hotstrings.toml');
	fs.writeFileSync(target, original);
	const written = File.writeImport(target, original, edited, new Date('2026-12-21T10:00:00Z'));
	assert.equal(path.basename(written.backup), 'personal_hotstrings.backup-20261221-100000.toml');
	assert.equal(fs.readFileSync(written.backup, 'utf8'), original);
	File.undo(target);
	assert.equal(fs.readFileSync(target, 'utf8'), original, 'undo restores the file');
	File.writeImport(target, original, edited, new Date('2026-12-21T10:00:01Z'));
	fs.appendFileSync(target, '# edited after the import\n');
	assert.throws(
		() => File.undo(target),
		/changed after the import/,
		'undo never overwrites a later edit'
	);
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}
checks++;

// ====================================
// ======= 2/ Installed tools =========
// ====================================

// The drivers replay the same cases (import_detection_contract.lua, and
// test_import_detection.ahk); the command line names each match of a pattern,
// they name its folder.
const detectionCases = JSON.parse(
	fs.readFileSync(shared('tests', 'corpus', 'import_detection', 'cases.json'), 'utf8')
).cases;
for (const system of ['windows', 'macos', 'linux'])
	assert.ok(
		detectionCases.filter((entry) => entry.system === system).length >= 2,
		`${system}: the detection corpus holds its cases`
	);
for (const entry of detectionCases) {
	const paths = entry.system === 'windows' ? path.win32 : path.posix;
	const known = (candidate) =>
		entry.paths.some((one) => one === candidate || one.startsWith(candidate + paths.sep));
	const found = File.detectInstalled(catalogue, {
		platform: { windows: 'win32', macos: 'darwin', linux: 'linux' }[entry.system],
		env: entry.env,
		home: entry.env.HOME || '',
		exists: known,
		list: (folder) =>
			entry.paths
				.filter((one) => one.startsWith(folder + paths.sep))
				.map((one) => one.slice(folder.length + 1).split(paths.sep)[0])
	});
	const chosen = new Map(
		found.map((one) => {
			const expected = entry.expected.find((row) => row.id === one.id);
			const isMatch = expected && paths.dirname(one.path) === expected.path;
			return [one.id, isMatch ? paths.dirname(one.path) : one.path];
		})
	);
	same(
		[...chosen].map(([id, where]) => ({ id, path: where })),
		entry.expected,
		`${entry.id}: installed tools`
	);
}
checks++;

// ====================================
// ======= 3/ One file, two reports ===
// ====================================

const script = [
	'#Requires AutoHotkey v2.0',
	'::btw::by the way',
	'CapsLock::Esc',
	'^j::Send "x"',
	':*:sig::Camille'
].join('\n');
const ahk = (text, name = 'mine.ahk') =>
	Import.makeSource(name, [{ path: name, bytes: new TextEncoder().encode(text) }]);
const reportsOf = (source) => Remap.reports(source, Import.detect(source), Import.catalogueEntry);
same(
	reportsOf(ahk(script)),
	{ hotstrings: 'autohotkey', remaps: 'autohotkey_remaps' },
	'a script holding both gets both reports'
);
same(reportsOf(ahk('CapsLock::Esc\n')), { hotstrings: null, remaps: 'autohotkey_remaps' });
same(reportsOf(ahk('::btw::by the way\n')), { hotstrings: 'autohotkey', remaps: null });
same(reportsOf(ahk('nothing here\n', 'notes.bin')), { hotstrings: null, remaps: null });
// Two tools that merely share an extension never both claim a file.
same(Remap.reports(ahk('CapsLock::Esc\n'), [{ id: 'csv', score: 0.1 }], Import.catalogueEntry), {
	hotstrings: null,
	remaps: 'autohotkey_remaps'
});

const both = fs.mkdtempSync(path.join(os.tmpdir(), 'hotstring-import-both-'));
try {
	fs.writeFileSync(path.join(both, 'mine.ahk'), script);
	const printed = [];
	const code = Migrate.main(
		[path.join(both, 'mine.ahk'), `--target=${path.join(both, 'personal_hotstrings.toml')}`],
		(line) => printed.push(line)
	);
	const output = printed.join('\n');
	assert.equal(code, 0);
	assert.match(output, /\+ btw → "by the way"/, 'the command line previews the hotstrings');
	assert.match(output, /✓ caps_lock \(remap\)/, 'and reports the remaps of the same script');
	assert.match(output, /✗ j \(shortcut\)/);
} finally {
	fs.rmSync(both, { recursive: true, force: true });
}
checks++;

console.log(`ok - hotstring import command line: ${checks} checks`);
