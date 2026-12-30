// tools/test/test-format-versions.cjs

/**
 * ==============================================================================
 * MODULE: Versioned Formats Gate
 * DESCRIPTION:
 * Proves each rule of format-versions.cjs on planted formats, then checks
 * manifest/formats.json, the files it covers and the shapes recorded in
 * manifest/format-shapes.json. With --record it records the shapes the rules
 * allow, and still refuses a change that breaks a reader.
 *
 * ROOT CAUSE ENCODED:
 * A catalog could lose or retype a field without a word: a reader of another
 * version, a published package or a file a user kept, failed on its own later.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const toml = require('smol-toml');
const Formats = require('../lib/modules/format-versions.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const REGISTER = path.join(ROOT, 'manifest', 'formats.json');
const RECORD = path.join(ROOT, 'manifest', 'format-shapes.json');

/** Whether a file is one a pattern names: « * » within a folder, « ** » across them. */
function match(pattern, file) {
	const source = repoPaths
		.expand(pattern)
		.split(/(\*\*|\*)/)
		.map((part) =>
			part === '**' ? '.*' : part === '*' ? '[^/]*' : part.replace(/[.+?^${}()|[\]\\]/g, '\\$&')
		)
		.join('');
	return new RegExp(`^${source}$`).test(file);
}

// ----- Every rule, on planted formats -----
const planted = (documents, fields = {}) => [
	{
		schema: 1,
		formats: [{ id: 'demo', files: ['a/*.json'], version: 1, ...fields }],
		unversioned: []
	},
	{
		files: Object.keys(documents),
		match: (pattern, file) => file.startsWith(pattern.slice(0, 2)),
		read: (file) => documents[file]
	}
];
const recorded = (document, version = 1) => ({
	demo: { version, shape: Formats.shapeOf([document]) }
});
const run = (documents, fields, record) =>
	Formats.check(...planted(documents, fields), record).problems.join('\n');
const v1 = { schema_version: 1, rows: [{ id: 'x', count: 2 }] };
const file = (document) => ({ 'a/one.json': document });

assert.equal(run(file(v1), {}, recorded(v1)), '');
assert.match(run(file(v1), {}, {}), /not recorded/);
assert.match(
	run(file({ ...v1, rows: [{ id: 'x', count: 2, note: '' }] }), {}, recorded(v1)),
	/shape moved/
);
const gone = { schema_version: 1, rows: [{ id: 'x' }] };
assert.match(
	run(file(gone), {}, recorded(v1)),
	/reader of version 1 breaks \(rows\[\]\.count is gone/
);
const retyped = { schema_version: 1, rows: [{ id: 'x', count: '2' }] };
assert.match(run(file(retyped), {}, recorded(v1)), /rows\[\]\.count now holds a string/);
// Recording never hides a break: the old shape stays until the version moves.
assert.deepEqual(
	Formats.check(...planted(file(gone)), recorded(v1)).record.demo,
	recorded(v1).demo
);
assert.match(
	run(file(gone), { version: 2 }, recorded(v1)),
	/migration to version 2 is not written/
);
const written = { version: 2, migrations: { 2: 'A reader takes a missing count as zero.' } };
assert.match(run(file(gone), written, recorded(v1)), /run npm run formats:record/);
const moved = Formats.check(...planted(file(gone), written), recorded(v1)).record;
assert.equal(run(file(gone), written, moved), '');
assert.match(run(file(gone), {}, moved), /older than the recorded 2/);
assert.match(run(file(v1), { field: 'schema_version', version: 3 }, {}), /says schema_version 1/);
assert.match(run(file(v1), { version: 0 }, {}), /whole number from 1/);
assert.match(run(file(v1), { colour: 1 }, {}), /unknown field colour/);
assert.match(run(file(v1), { ...written, migrations: { 2: 'short' } }, {}), /must say what/);
assert.match(
	run(file(v1), { ...written, version: 3 }, {}),
	/migration to version 3 is not written/
);
assert.match(run({ ...file(v1), 'b/two.json': {} }, {}, recorded(v1)), /b\/two\.json: no format/);
for (const id of ['Demo', 'a--b', '-a', '', undefined])
	assert.match(run(file(v1), { id }, {}), /id must be kebab-case/, String(id));
for (const none of [[], 'a/*.json', undefined])
	assert.match(run(file(v1), { files: none }, {}), /files are expected/);
for (const version of [1, 3])
	assert.match(
		run(
			file(v1),
			{ ...written, migrations: { ...written.migrations, [version]: 'x'.repeat(20) } },
			{}
		),
		/names a version the format never had/
	);
{
	const [register, tree] = planted(file(v1));
	register.formats.push({ ...register.formats[0], files: ['b/*.json'] });
	const text = Formats.check(register, tree, recorded(v1)).problems.join('\n');
	assert.equal(text, 'format « demo »: id must be unique', 'the second one claims no file');
}
// A date of a TOML file is no table, and no text either.
assert.deepEqual(Formats.shapeOf([toml.parse('day = 2026-01-02')]), { day: ['date'] });
{
	const [register, tree] = planted(file(v1));
	register.unversioned.push({ files: ['a/*.json'], reason: 'covered by both lists on purpose' });
	assert.match(Formats.check(register, tree, recorded(v1)).problems.join(), /covered twice/);
	register.unversioned = [{ files: ['z/*'], reason: 'none' }];
	const text = Formats.check(register, tree, recorded(v1)).problems.join();
	assert.match(text, /a reason is expected/);
	assert.match(text, /matches no file/);
	assert.match(
		Formats.check({ ...register, formats: [] }, tree, recorded(v1)).problems.join(),
		/recorded format « demo » is not in the register/
	);
	assert.match(Formats.check({ schema: 2 }, tree, {}).problems.join(), /schema 1/);
}
// A strict reader refuses a field it does not know.
const wider = { ...v1, note: '' };
assert.match(run(file(wider), { strict: true }, recorded(v1)), /breaks \(note is new/);
assert.equal(run(file(v1), { strict: true }, recorded(v1)), '');
assert.deepEqual(
	Formats.readTables(
		'CREATE TABLE IF NOT EXISTS raw_a (\n\tid INTEGER NOT NULL, -- TEXT\n\tword TEXT,\n\tPRIMARY KEY (id)\n);\n' +
			'CREATE TABLE IF NOT EXISTS sum_b (\n\tid INTEGER\n);\n',
		'raw_'
	),
	{ raw_a: { id: 0, word: '' } }
);
// A table keyed by data gains entries without changing shape, and stays so.
const words = (count) => ({
	words: Object.fromEntries(Array.from({ length: count }, (_, i) => [`w${i}`, i]))
});
const keyed = { data_keys: ['words'] };
const dictionary = { demo: { version: 1, shape: Formats.shapeOf([words(20)], ['words']) } };
assert.deepEqual(dictionary.demo.shape, { words: ['table'], 'words.*': ['number'] });
assert.equal(run(file(words(3)), keyed, dictionary), '');
assert.match(run(file(words(3)), {}, recorded(words(20))), /words\.w10 is gone/);
assert.deepEqual(Object.keys(Formats.shapeOf([{ keys: { 'a b': 1 } }])), ['keys', 'keys.*']);

// The type of each field, as its reader tells it, in the order of the paths.
assert.deepEqual(
	Object.entries(Formats.shapeOf([{ b: null, a: new Date(0), c: [], d: {} }, { a: 'x' }])),
	[
		['a', ['date', 'string']],
		['b', ['null']],
		['c', ['list']],
		['d', ['table']]
	]
);
// A table recorded by its fields stays so, whatever its keys look like now.
assert.deepEqual(
	Formats.shapeOf([{ t: { 'a b': 1 } }], [], { t: ['table'], 't.name': ['string'] }),
	{
		t: ['table'],
		't.a b': ['number']
	}
);

// ----- What each refusal says, whole -----
const said = (fields) => run(file(v1), fields, recorded(v1)).split('\n');
const where = 'format « demo »: ';
for (const [fields, problem] of [
	[{ colour: 1, shape: 2 }, 'unknown field colour, shape'],
	[{ files: [] }, 'files are expected'],
	[{ files: 'a/*.json' }, 'files are expected']
])
	assert.ok(said(fields).includes(where + problem), problem);
for (const id of ['Demo', 'a--b', 'a_b'])
	assert.ok(said({ id }).includes(`format « ${id} »: id must be kebab-case`), id);
assert.ok(said({ id: undefined }).includes('format « undefined »: id must be kebab-case'));
const never = `${where}a migration names a version the format never had`;
const told = (version) => ({ [version]: 'x'.repeat(20) });
assert.ok(said({ version: 2, migrations: { ...told(2), ...told(3) } }).includes(never));
assert.ok(said({ version: 2, migrations: { ...told(2), ...told(1) } }).includes(never));
assert.deepEqual(said({ version: 2, migrations: told(2) }), [
	`${where}its shape moved; run npm run formats:record`
]);
assert.match(
	said({ version: 2, migrations: { 2: 'x'.repeat(19) } }).join(),
	/must say what a reader/
);
// A faulty entry is judged no further: its files are not even claimed.
assert.deepEqual(said({ version: 0 }), [
	`${where}version must be a whole number from 1`,
	'a/one.json: no format of manifest/formats.json covers this file'
]);

const many = (count) => Object.fromEntries(Array.from({ length: count }, (_, i) => [`f${i}`, i]));
const advice = 'Raise the version and write its migration (recipe change-a-format.md)';
const broken = (count) => run(file({ kept: 1 }), {}, recorded({ kept: 1, ...many(count) }));
const lost = 'f0 is gone; f1 is gone; f2 is gone';
assert.equal(broken(3), `${where}a reader of version 1 breaks (${lost}). ${advice}`);
assert.equal(broken(4), `${where}a reader of version 1 breaks (${lost}; 1 more). ${advice}`);
assert.equal(broken(5), `${where}a reader of version 1 breaks (${lost}; 2 more). ${advice}`);

// ----- What is recorded, and what a refused change leaves as it was -----
const kept = (document, fields, record) =>
	Formats.check(...planted(file(document), fields), record).record.demo;
const grown = { ...v1, note: '' };
assert.deepEqual(kept(v1, {}, {}), recorded(v1).demo, 'a new format is recorded');
assert.deepEqual(kept(grown, {}, recorded(v1)), recorded(grown).demo, 'and so is a new field');
for (const [version, record] of [
	[1, recorded(v1, 2)],
	[2, recorded(v1)]
])
	assert.deepEqual(kept(grown, { version }, record), record.demo, `version ${version}`);

// ----- The register as a whole -----
{
	const [register, tree] = planted(file(v1));
	const problems = (more) =>
		Formats.check({ ...register, ...more }, tree, recorded(v1)).problems.join('\n');
	const reason = (length) => ({
		formats: [],
		unversioned: [{ files: ['a/*', 'z/*'], reason: 'x'.repeat(length) }]
	});
	assert.match(problems(reason(19)), /^unversioned a\/\*, z\/\*: a reason is expected$/m);
	assert.doesNotMatch(problems(reason(20)), /a reason is expected/);
	assert.match(problems(reason(20)), /^unversioned a\/\*, z\/\*: z\/\* matches no file$/m);
	const twice = problems({ formats: [register.formats[0], register.formats[0]] });
	assert.equal(twice, `${where}id must be unique`);
	assert.match(
		problems({ unversioned: [{ files: ['a/*'], reason: 'x'.repeat(20) }] }),
		/^a\/one\.json: covered twice, by format « demo » and unversioned a\/\*$/m
	);
	const refused = 'schema 1 with formats and unversioned lists expected';
	for (const more of [{ schema: 2 }, { formats: {} }, { unversioned: undefined }])
		assert.equal(problems(more), refused);
}

// ----- The register -----
const files = execFileSync('git', ['ls-files', '-co', '--exclude-standard', '--', 'packages'], {
	cwd: ROOT,
	encoding: 'utf8',
	maxBuffer: 1 << 28
})
	.split('\n')
	.filter(
		(name) =>
			/\/catalog\/.*(?:\.(?:json|toml)|\/schema\.sql)$/.test(name) &&
			!/\/catalog\/(?:module|package|competitors(?:\.\w+)?)\.json$/.test(name) &&
			fs.existsSync(path.join(ROOT, name))
	);
assert.ok(files.length > 100, 'the catalogs were found');
const register = JSON.parse(fs.readFileSync(REGISTER, 'utf8'));
const record = fs.existsSync(RECORD) ? JSON.parse(fs.readFileSync(RECORD, 'utf8')).formats : {};
const read = (name) => {
	const text = fs.readFileSync(path.join(ROOT, name), 'utf8');
	// The metrics journal holds the raw rows; every other table is computed from them.
	if (name.endsWith('.sql')) return Formats.readTables(text, 'events_');
	return name.endsWith('.toml') ? toml.parse(text) : JSON.parse(text);
};
let result = Formats.check(register, { files, match, read }, record);
if (process.argv.includes('--record')) {
	const description =
		'Written by test-format-versions.cjs --record: the field paths of each version of a format, with the types they hold. Do not edit by hand.';
	fs.writeFileSync(
		RECORD,
		`${JSON.stringify({ _comment: description, formats: result.record }, null, '\t')}\n`
	);
	execFileSync('npx', ['prettier', '--write', RECORD], { cwd: ROOT, stdio: 'ignore' });
	result = Formats.check(register, { files, match, read }, result.record);
}

// The layout source has its own reader, which must know the registered version.
const source = register.formats.find((format) => format.id === 'layout-source');
const model = fs.readFileSync(
	repoPaths.abs('packages', 'layout/editor/src/common/layout_composer/source_model.js'),
	'utf8'
);
const known = /\bconst VERSION = (\d+);/.exec(model);
assert.ok(known, 'the layout source model declares the version it reads');
if (Number(known[1]) !== source.version)
	result.problems.push(
		`format « layout-source »: its model reads version ${known[1]}, the register says ${source.version}`
	);

// So does the metrics journal: each ledger states the version of the catalog.
const journal = register.formats.find((format) => format.id === 'metrics-journal');
const stated = read(
	repoPaths.rel('metrics', 'catalog', 'common', 'ledger_rows.json')
).ledger_version;
if (stated !== journal.version)
	result.problems.push(
		`format « metrics-journal »: a ledger states version ${stated}, the register says ${journal.version}`
	);

if (result.problems.length > 0) {
	for (const problem of result.problems) console.error(`FAIL ${problem}`);
	process.exit(1);
}
console.log(
	`versioned formats: ok (${register.formats.length} formats over ${files.length} files; every rule proven on planted formats)`
);
