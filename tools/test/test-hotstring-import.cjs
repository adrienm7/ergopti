// tools/test/test-hotstring-import.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Gate
 * DESCRIPTION:
 * The shared import library (_shared/ui/hotstring_import/) is the one parser
 * the personal hotstrings editor runs on Windows, macOS and Linux and the
 * `npm run migrate` command line runs under Node. This gate loads it as the
 * page does (hotstring-import.cjs) and replays the corpus.
 *
 * WHAT IS CHECKED:
 * 1. Corpus: every folder of _shared/tests/corpus/hotstring_import/<format>/
 *    is detected as that format (or assigned to it in chosen.json, as a user
 *    assigns a plain CSV) and parses to its expected.json (items, skipped
 *    records, warnings, look-alikes). A child of input/ named *.d is zipped
 *    first, so the archive path is covered without a binary fixture.
 * 2. Coverage: every registered format has a corpus folder and a catalogue
 *    row; every catalogue row has a reader of its kind. The remap readers
 *    replay _shared/tests/corpus/remap_import/<format>/ and the judge keeps
 *    Ergoptia's tap-hold rules (catalogue keys, hold picker, nav layer).
 * 3. Plan: new, duplicate and conflict rows, the three resolutions, category
 *    reuse by folded name, conflicts inside one import; revert() takes the
 *    whole import back and never a row the user edited since.
 * 4. Round trip: an applied plan rendered the drivers' way parses back as
 *    TOML to the same entries.
 * 5. Diagnostics: the report of an unknown file names its structure and none
 *    of its values.
 * 6. Command line: the edit of personal_hotstrings.toml keeps every other
 *    line, replaces single-line rows and refuses multi-line ones, the default
 *    path per OS follows app_dirs.toml, and undo restores the backup only
 *    while the file is still the one the import wrote.
 * 7. Installed tools: the command line finds the same tools as the drivers'
 *    windows over _shared/tests/corpus/import_detection/cases.json.
 * 8. One file, two reports: an AutoHotkey script with hotstrings and remaps
 *    gets both, in the shared library and on the command line.
 * 9. One load order: the editor page loads exactly the loader's scripts, in
 *    its order, so the drivers and the command line run the same code.
 *
 * USAGE: npm run test:hotstring-import [-- --update]
 *   --update rewrites expected.json from the current readers; review the diff.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { shared } = require('../lib/paths.cjs');
const Loader = require('../lib/hotstring-import.cjs');
const { loadCjsModule } = require('../lib/load-cjs-module.cjs');
const TOML = loadCjsModule(shared('ui', 'vendor', 'smol-toml.js'));
const fflate = loadCjsModule(shared('ui', 'vendor', 'fflate.umd.js'));

const CORPUS = shared('tests', 'corpus', 'hotstring_import');
const UPDATE = process.argv.includes('--update');
const { Import, Remap, catalog: remapCatalog } = Loader.loadAll();
const REMAP_CORPUS = shared('tests', 'corpus', 'remap_import');
const plain = (value) => JSON.parse(JSON.stringify(value));
// The library runs in its own vm realm: compare values, not prototypes.
const same = (actual, expected, message) =>
	assert.deepEqual(plain(actual), plain(expected), message);
let checks = 0;

// ====================================
// ======= 1/ Corpus ==================
// ====================================

/** Builds the sources of a corpus folder's input/. */
function corpusSources(folder) {
	const input = path.join(folder, 'input');
	return fs
		.readdirSync(input)
		.sort()
		.map((child) => {
			const absolute = path.join(input, child);
			if (child.endsWith('.d')) {
				const { entries } = Loader.readEntries(absolute);
				const archive = fflate.zipSync(
					Object.fromEntries(entries.map((entry) => [entry.path, entry.bytes]))
				);
				const name = child.slice(0, -2);
				return Import.makeSource(name, [{ path: name, bytes: archive }]);
			}
			const { name, entries } = Loader.readEntries(absolute);
			return Import.makeSource(name, entries);
		});
}

/** The comparable shape of a parse result. */
function summary(result) {
	return {
		format: result.format,
		items: result.items.map((item) => ({
			trigger: item.trigger,
			output: item.output,
			template: item.template,
			flags: item.flags,
			category: item.category,
			lookalikes: item.lookalikes,
			where: item.where
		})),
		skipped: result.skipped,
		warnings: result.warnings
	};
}

const corpusFormats = fs
	.readdirSync(CORPUS)
	.filter((name) => fs.statSync(path.join(CORPUS, name)).isDirectory());
for (const formatId of corpusFormats) {
	const folder = path.join(CORPUS, formatId);
	// chosen.json names the sources a user must assign by hand (a TextExpander
	// CSV is a plain CSV until the user says where it comes from).
	const chosenFile = path.join(folder, 'chosen.json');
	const chosen = fs.existsSync(chosenFile) ? JSON.parse(fs.readFileSync(chosenFile, 'utf8')) : {};
	const results = corpusSources(folder).map((source) => {
		if (chosen[source.name]) {
			assert.equal(chosen[source.name], formatId, `${formatId}: chosen.json names another format`);
			return { source: source.name, ...summary(Import.parse(source, formatId)) };
		}
		const detected = Import.detect(source)[0];
		assert.ok(detected, `${formatId}: ${source.name} is not detected`);
		assert.equal(
			detected.id,
			formatId,
			`${formatId}: ${source.name} is detected as ${detected.id}`
		);
		return { source: source.name, ...summary(Import.parse(source)) };
	});
	const expectedFile = path.join(folder, 'expected.json');
	if (UPDATE) fs.writeFileSync(expectedFile, JSON.stringify(results, null, '\t') + '\n');
	same(
		plain(results),
		JSON.parse(fs.readFileSync(expectedFile, 'utf8')),
		`${formatId}: parse differs from expected.json`
	);
	checks++;
}

// ====================================
// ======= 2/ Coverage ================
// ====================================

const catalogue = require(shared('hotstrings', 'data', 'import_sources.json'));
for (const format of Import.formats) {
	assert.ok(corpusFormats.includes(format.id), `${format.id}: no corpus folder`);
	assert.ok(
		catalogue.sources.some((row) => row.id === format.id),
		`${format.id}: no catalogue row`
	);
}
for (const row of catalogue.sources.filter((row) => row.kind === 'hotstrings'))
	assert.ok(
		Import.formats.some((format) => format.id === row.id),
		`${row.id}: catalogue row without a reader`
	);
for (const row of catalogue.sources.filter((row) => row.kind === 'shortcuts'))
	assert.ok(
		Remap.formats.some((format) => format.id === row.id),
		`${row.id}: catalogue row without a remap reader`
	);
for (const format of Remap.formats)
	assert.ok(
		catalogue.sources.some((row) => row.id === format.id && row.kind === 'shortcuts'),
		`${format.id}: no catalogue row`
	);
checks++;

// Remaps: every corpus folder is detected as its format and judged as its
// expected.json says (what maps, the settings, the reason of the rest).
const remapFolders = fs
	.readdirSync(REMAP_CORPUS)
	.filter((name) => fs.statSync(path.join(REMAP_CORPUS, name)).isDirectory());
for (const format of Remap.formats)
	assert.ok(remapFolders.includes(format.id), `${format.id}: no remap corpus folder`);
for (const formatId of remapFolders) {
	const { name, entries } = Loader.readEntries(path.join(REMAP_CORPUS, formatId, 'input'));
	const source = Import.makeSource(name, entries);
	const detected = Remap.detect(source)[0];
	assert.ok(
		detected && detected.id === formatId,
		`${formatId}: remap file detected as ${detected && detected.id}`
	);
	const report = Remap.parse(source, remapCatalog);
	const result = { items: report.items, fragment: Remap.fragment(report.items) };
	const expectedFile = path.join(REMAP_CORPUS, formatId, 'expected.json');
	if (UPDATE) fs.writeFileSync(expectedFile, JSON.stringify(result, null, '\t') + '\n');
	same(
		result,
		JSON.parse(fs.readFileSync(expectedFile, 'utf8')),
		`${formatId}: remap report differs from expected.json`
	);
}
// The judge holds Ergoptia's rules: a letter never gets a tap-hold, the nav
// layer is the only layer, and a modifier outside the hold picker is refused.
const judged = (item) => Remap.judge(Object.assign({ where: '' }, item), remapCatalog);
assert.equal(
	judged({ key: 'a', tap: 'a', hold: { modifiers: ['shift'] }, kind: 'tap_hold' }).reason,
	'key_not_in_catalog'
);
assert.equal(
	judged({ key: 'space', tap: 'space', hold: { layer: 'symbols' }, kind: 'tap_hold' }).reason,
	'layer_not_available'
);
assert.equal(
	judged({ key: 'caps_lock', tap: 'escape', hold: { modifiers: ['hyper'] }, kind: 'tap_hold' })
		.reason,
	'hold_not_available'
);
same(
	judged({
		key: 'caps_lock',
		tap: 'escape',
		hold: { modifiers: ['shift', 'ctrl'] },
		kind: 'tap_hold'
	}).setting,
	{
		tap_action: 'escape',
		hold_modifier: 'ctrl+shift'
	}
);
checks++;

// ====================================
// ======= 3/ Plan ====================
// ====================================

const fakeResult = (items) => ({
	format: 'csv',
	source: 'test.csv',
	skipped: [],
	warnings: [],
	items: items.map(([trigger, output, category]) => ({
		trigger,
		output,
		template: false,
		flags: { is_word: true, auto_expand: false, is_case_sensitive: false, final_result: false },
		category: category ? [category] : [],
		label: '',
		where: '',
		lookalikes: []
	}))
});
const model = {
	sections: [
		{
			name: 'personal',
			description: 'Personnel',
			entries: [{ trigger: 'btw', output: 'by the way', is_word: true }]
		},
		{
			name: 'cafe',
			description: 'Café',
			entries: [{ trigger: 'cf', output: 'coffee', is_word: true }]
		}
	]
};
const planned = Import.plan(
	[
		fakeResult([
			['btw', 'by the way'],
			['cf', 'cafe au lait', 'CAFE'],
			['new1', 'first', 'Work / Mail'],
			['dup', 'one'],
			['dup', 'two']
		])
	],
	model,
	{ defaultCategory: 'Imported' }
);
const statuses = planned.groups[0].rows.map((row) => [
	row.item.trigger,
	row.status,
	row.against,
	row.category.existing
]);
same(statuses, [
	['btw', 'duplicate', 'existing', null],
	['cf', 'conflict', 'existing', 'cafe'],
	['new1', 'new', null, null],
	['dup', 'new', null, null],
	['dup', 'conflict', 'import', null]
]);
assert.throws(() => Import.plan([], model, {}), /default category/);
const keepAll = Import.apply(planned, model);
same(keepAll.summary, { added: 2, replaced: 0, renamed: 0, kept: 3, categories: 2 });
same(plain(keepAll.undo), plain(model), 'the undo snapshot is the model before the import');
assert.equal(model.sections.length, 2, 'apply() never mutates the model it is given');
planned.groups[0].rows[1].resolution = Import.RESOLUTION.REPLACE;
planned.groups[0].rows[4].resolution = Import.RESOLUTION.RENAME;
const resolved = Import.apply(planned, model);
same(resolved.summary, { added: 2, replaced: 1, renamed: 1, kept: 1, categories: 2 });
const all = resolved.data.sections.flatMap((section) =>
	section.entries.map((entry) => [section.name, entry.trigger, entry.output])
);
same(all.sort(), [
	['cafe', 'cf', 'cafe au lait'],
	['imported', 'dup', 'one'],
	['imported', 'dup2', 'two'],
	['personal', 'btw', 'by the way'],
	['work_mail', 'new1', 'first']
]);
checks++;

// Undo: revert() takes the import back from the model as the user left it.
const reverted = Import.revert(resolved.data, resolved.changes);
assert.equal(reverted.edited, 0);
const canonical = (data) =>
	data.sections
		.filter((section) => section.entries.length)
		.map((section) => [
			section.name,
			section.entries.map((entry) => [entry.trigger, entry.output]).sort()
		])
		.sort();
same(canonical(reverted.data), canonical(model), 'revert() restores the model before the import');
assert.equal(
	reverted.data.sections.length,
	2,
	'revert() removes the categories the import created'
);
const touched = JSON.parse(JSON.stringify(resolved.data));
touched.sections.find((section) => section.name === 'work_mail').entries[0].output =
	'edited by the user';
const partly = Import.revert(touched, resolved.changes);
assert.equal(partly.edited, 1, 'a row edited after the import is counted');
assert.ok(
	partly.data.sections.some((section) =>
		section.entries.some((entry) => entry.output === 'edited by the user')
	),
	'revert() never takes back a row the user edited'
);
checks++;

// Advice: duplicates to clean up and triggers that fire at the wrong time,
// each with the magic-key trigger to consider instead.
{
	const instant = (trigger, output) => ({ trigger, output, auto: true });
	const word = (trigger, output) => ({ trigger, output, auto: false });
	const result = fakeResult([]);
	result.items = [
		word('the', 'THE'),
		instant('pourq', 'pourquoi'),
		instant('q', 'quick'),
		word('hi1', 'Hello.'),
		word('hi2', 'hello'),
		word('cf2', 'coffee'),
		word('ok★', 'fine')
	].map((row) => ({
		trigger: row.trigger,
		output: row.output,
		template: false,
		flags: {
			is_word: !row.auto,
			auto_expand: row.auto,
			is_case_sensitive: false,
			final_result: false
		},
		category: [],
		label: '',
		where: '',
		lookalikes: []
	}));
	const advice = Import.advise(
		Import.plan([result], model, { defaultCategory: 'Imported' }),
		model
	);
	const byCode = (code) => plain(advice.filter((entry) => entry.code === code));
	same(byCode('common_word'), [
		{ code: 'common_word', triggers: ['the'], word: 'the', suggestion: 'the★' }
	]);
	same(
		byCode('prefix_of_word').map((entry) => entry.triggers),
		[['pourq']]
	);
	same(
		byCode('short_instant').map((entry) => entry.triggers),
		[['q']]
	);
	same(byCode('same_text'), [{ code: 'same_text', triggers: ['cf', 'cf2'], output: 'coffee' }]);
	same(
		byCode('near_duplicate').map((entry) => entry.triggers.sort()),
		[['hi1', 'hi2']]
	);
	assert.ok(
		!advice.some((entry) => entry.triggers.includes('ok★')),
		'a magic-key trigger needs no advice'
	);
	assert.ok(
		!advice.some((entry) => entry.triggers.includes('hi1') && entry.code === 'common_word')
	);
}
checks++;

// ====================================
// ======= 4/ Round trip ==============
// ====================================

const espanso = Import.parse(corpusSources(path.join(CORPUS, 'espanso'))[0]);
const tripped = Import.apply(
	Import.plan([espanso], { sections: [] }, { defaultCategory: 'Imported' }),
	{ sections: [] }
).data;
const text = tripped.sections
	.map((section) => [`[[${section.name}]]`, ...section.entries.map(Import.renderEntry)].join('\n'))
	.join('\n');
const parsed = TOML.parse(text);
for (const section of tripped.sections) {
	const table = parsed[section.name][0];
	for (const entry of section.entries) {
		const read = table[entry.trigger];
		assert.ok(read, `round trip lost ${entry.trigger}`);
		const enter = entry.template ? '{enter}' : '{Enter}';
		const tab = entry.template ? '{tab}' : '{Tab}';
		assert.equal(
			read.output,
			entry.output.replace(/\n/g, enter).replace(/\t/g, tab),
			`round trip changed ${entry.trigger}`
		);
		assert.equal(read.template === true, entry.template === true);
		for (const flag of ['is_word', 'auto_expand', 'is_case_sensitive', 'final_result'])
			assert.equal(read[flag], entry[flag]);
	}
}
checks++;

// ====================================
// ======= 5/ Diagnostics =============
// ====================================

const secret = 'TOP-SECRET-VALUE';
const unknown = Import.makeSource('mystery.json', [
	{
		path: 'mystery.json',
		bytes: new TextEncoder().encode(JSON.stringify({ library: [{ short: 'zz', long: secret }] }))
	}
]);
const diagnostic = Import.parse(unknown);
assert.equal(diagnostic.format, null);
assert.ok(!JSON.stringify(diagnostic).includes(secret), 'the diagnostic carries a value');
assert.ok(!JSON.stringify(diagnostic).includes('"zz"'), 'the diagnostic carries a value');
same(diagnostic.diagnostic.files[0].keys, [
	'$.library:array',
	'$.library[]',
	'$.library[].short:string',
	'$.library[].long:string'
]);
checks++;

// ====================================
// ======= 6/ Command-line file layer =
// ====================================

const File = require('../lib/hotstring-import-file.cjs');
const os = require('node:os');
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
	'/srv/ada/.config/ergoptia/hotstrings/personal_hotstrings.toml'
);
assert.equal(
	File.personalFile({ platform: 'linux', env: { XDG_CONFIG_HOME: '/x' }, home }),
	'/x/ergoptia/hotstrings/personal_hotstrings.toml'
);
assert.equal(
	File.personalFile({ platform: 'darwin', env: {}, home: '/nonexistent-home' }),
	'/nonexistent-home/.config/ergoptia/hotstrings/personal_hotstrings.toml'
);
assert.equal(
	File.personalFile({
		platform: 'win32',
		env: { LOCALAPPDATA: 'C:\\Users\\Ada\\AppData\\Local' },
		home: 'C:\\Users\\Ada'
	}),
	'C:\\Users\\Ada\\AppData\\Local\\Ergoptia\\config\\hotstrings\\personal_hotstrings.toml'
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
// ======= 7/ Installed tools =========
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
// ======= 8/ One file, two reports ===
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

const Migrate = require('../migrate/migrate.cjs');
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

// ====================================
// ======= 9/ One load order ==========
// ====================================

const page = fs.readFileSync(shared('ui', 'hotstring_editor', 'index.html'), 'utf8');
const loaded = [...page.matchAll(/<script src="\.\.\/([^"?]+)/g)].map((match) => match[1]);
const imported = loaded.filter((script) => Loader.scripts().includes(script));
same(imported, Loader.scripts(), 'the editor loads the import scripts in another order');
checks++;

console.log(
	`ok - hotstring import: ${corpusFormats.length} formats in the corpus, ${checks} checks`
);
