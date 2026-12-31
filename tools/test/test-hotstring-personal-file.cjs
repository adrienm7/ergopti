// tools/test/test-hotstring-personal-file.cjs

/**
 * ==============================================================================
 * MODULE: Test — Personal File of the Phones' Editor
 * DESCRIPTION:
 * Replays the cases of the computers' editor (personal_editor_preservation.json)
 * on the JavaScript the page of the phones writes the file with, then the two
 * writers of a phone: what the keyboard adds while the page is open stays.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const fs = require('node:fs');
const path = require('node:path');
const { parse } = require('smol-toml');

const ROOT = path.join(__dirname, '..', '..');
const UI = path.join(ROOT, 'apps/ergoptia/src/common/ui/hotstring_editor');
const CASES = path.join(ROOT, 'packages/features/hotstrings/tests/common/unit');

// The page loads these scripts one after the other: they share their names.
const scripts = ['personal_toml.js', 'personal_shown.js', 'personal_file.js'].map((name) =>
	fs.readFileSync(path.join(UI, name), 'utf8')
);
const { file, toml } = new Function(
	`${scripts.join('\n')}\nreturn { file: PERSONAL_FILE, toml: PERSONAL_TOML };`
)();

const readJson = (name) => JSON.parse(fs.readFileSync(name, 'utf8'));
const { vectors } = readJson(path.join(CASES, 'personal_editor_preservation.json'));
const { adds, vectors: exchanges } = readJson(path.join(CASES, 'phone_exchange.cases.json'));
const { vectors: readers } = readJson(
	path.join(ROOT, 'apps/ergoptia/src/common/tests/corpus/toml/hotstring_reader_vectors.json')
);
const { keys } = readJson(
	path.join(ROOT, 'apps/ergoptia/src/common/shortcuts/data/actions/send_keys.json')
);
const SPELLINGS = Object.fromEntries(
	keys.flatMap((key) => [key.id, ...key.aliases].map((name) => [name, key.ahk]))
);

/** What another reader makes of a file: a judge that shares nothing with ours. */
const decoded = (text) => JSON.parse(JSON.stringify(parse(text.replace(/^\ufeff/, ''))));

/** Whether that other reader refuses it. */
function isRefused(text) {
	try {
		decoded(text);
		return false;
	} catch {
		return true;
	}
}

/** The value at « words.1.hello »: lists are counted from one, as in the shared cases. */
const at = (root, place) =>
	place
		.split('.')
		.reduce((node, name) => (Array.isArray(node) ? node[Number(name) - 1] : node[name]), root);

let count = 0;
function it(name, run) {
	run();
	count++;
	console.log(`ok - ${name}`);
}

assert.ok(vectors.length >= 25);
for (const vector of vectors)
	it(vector.name, () => {
		const result = file.write(vector.source ?? null, vector.model, SPELLINGS);
		if (vector.refusal) return assert.deepStrictEqual(result, { refusal: vector.refusal });
		assert.strictEqual(result.refusal, undefined);
		for (const text of vector.contains ?? [])
			assert.ok(result.text.includes(text), `${text}\n${result.text}`);
		for (const text of vector.absent ?? []) assert.ok(!result.text.includes(text), result.text);
		if ('ends_with_newline' in vector)
			assert.strictEqual(result.text.endsWith('\n'), vector.ends_with_newline);
		const root = decoded(result.text);
		for (const [place, value] of Object.entries(vector.decoded ?? {}))
			assert.deepStrictEqual(at(root, place), value, place);
		for (const place of vector.arrays ?? []) assert.ok(Array.isArray(at(root, place)), place);
	});

it('a save that changes nothing changes no sign of the file', () => {
	const base =
		'\ufeff# Mine.\r\n[_meta]\r\nsections_order = ["b", "-", "a"] # kept\r\n\r\n[_meta.sections]\r\n"a" = "A"\r\n"b" = "B"\r\n\r\n[[a]]\r\n  "x" = { output = \'X\' }   # x\r\n\r\n[[b]]\r\n"y" = "Y"\r\n';
	assert.deepStrictEqual(file.write(base, file.read(base), SPELLINGS), { text: base });
});

it('a new one stays where the page put it, between two others', () => {
	const base = '[[a]]\n"x" = { output = "X" } # x\n# About z.\n"z" = { output = "Z" }\n';
	const model = file.read(base);
	model.sections.a.entries.splice(1, 0, { trigger: 'y', output: 'Y' });
	const { text } = file.write(base, model, SPELLINGS);
	assert.deepStrictEqual(Object.keys(decoded(text).a[0]), ['x', 'y', 'z']);
	assert.ok(text.includes('# About z.\n"z" = { output = "Z" }\n'), text);
});

it('one put before all the others comes first', () => {
	const base = '[[a]]\n"x" = { output = "X" }\n';
	const model = file.read(base);
	model.sections.a.entries.unshift({ trigger: 'w', output: 'W' });
	assert.deepStrictEqual(Object.keys(decoded(file.write(base, model, SPELLINGS).text).a[0]), [
		'w',
		'x'
	]);
});

it('one renamed or moved to another section keeps its comment and its unknown fields', () => {
	const base = '[[a]]\n"x" = { output = "X", future = 1.0 } # x\n"y" = { output = "Y" }\n[[b]]\n';
	const model = file.read(base);
	const [moved] = model.sections.a.entries.splice(0, 1);
	model.sections.b.entries.push({
		...moved,
		trigger: 'z',
		_origin: { section: 'a', trigger: 'x' }
	});
	const { text } = file.write(base, model, SPELLINGS);
	assert.match(text, /\[\[b\]\]\n"z" = \{ output = "X",.* future = 1\.0 \} # x\n/);
	assert.deepStrictEqual(Object.keys(decoded(text).a[0]), ['y']);
});

it('two that exchange their abbreviations keep their own comments', () => {
	const base = '[[a]]\n"x" = { output = "X" } # first\n"y" = { output = "Y" } # second\n';
	const model = file.read(base);
	const [x, y] = model.sections.a.entries;
	model.sections.a.entries = [
		{ ...x, trigger: 'y', _origin: { section: 'a', trigger: 'x' } },
		{ ...y, trigger: 'x', _origin: { section: 'a', trigger: 'y' } }
	];
	const { text } = file.write(base, model, SPELLINGS);
	assert.match(text, /"y" = \{ output = "X".*# first\n"x" = \{ output = "Y".*# second\n/);
});

it('a file that is no TOML is refused', () => {
	for (const text of [
		'[[a]]\n"x" = { output = "X\n',
		'[a\n',
		'x = 1\nx = 2\n',
		'[a]\n[a]\n',
		'x = nothing\n',
		'"\\q" = 1\n'
	]) {
		assert.strictEqual(file.read(text), null, text);
		assert.deepStrictEqual(file.write(text, { sections_order: [], sections: {} }, SPELLINGS), {
			refusal: 'malformed-personal-source'
		});
	}
});

it('a file is refused exactly when it is no TOML', () => {
	const texts = [...exchanges, ...adds, ...readers].map(({ text }) => text);
	assert.ok(texts.length > 100);
	for (const text of texts) assert.strictEqual(file.read(text) === null, isRefused(text), text);
});

it('the page shows the hotstrings a phone types from the same file', () => {
	for (const { id, text, entries } of exchanges.filter((vector) => !vector.damaged)) {
		const model = file.read(text);
		// A line left out alone is no TOML: the page says the file cannot be edited.
		if (!model) continue;
		const triggers = Object.values(model.sections).flatMap((section) =>
			section.entries.map((e) => e.trigger)
		);
		for (const entry of entries)
			assert.ok(triggers.includes(entry.trigger), `${id}: ${entry.trigger}`);
	}
});

it('what the keyboard adds while the page is open stays, with what the page changed', () => {
	let joined = 0;
	for (const { id, text, entry, file: now } of adds.filter((each) => each.file)) {
		const model = file.read(text);
		if (!model) continue;
		model.sections.page = {
			description: 'Page',
			entries: [{ trigger: 'page', output: 'from the page' }]
		};
		model.sections_order.push('page');
		const all = file.joined(text, now, model);
		assert.ok(all, id);
		const { text: saved, refusal } = file.write(now, all, SPELLINGS);
		assert.strictEqual(refusal, undefined, id);
		const triggers = Object.values(file.read(saved).sections).flatMap((s) =>
			s.entries.map((e) => e.trigger)
		);
		assert.ok(triggers.includes('page') && triggers.includes(entry.trigger), id);
		joined++;
	}
	assert.ok(joined > 14, String(joined));
});

it('what the page deleted stays deleted when the keyboard adds another', () => {
	const base = '[[a]]\n"x" = { output = "X" }\n';
	const now = `${base}"y" = { output = "Y" }\n`;
	const model = { sections_order: ['a'], sections: { a: { description: 'a', entries: [] } } };
	const { text } = file.write(now, file.joined(base, now, model), SPELLINGS);
	assert.deepStrictEqual(Object.keys(decoded(text).a[0]), ['y']);
});

it('another change than an addition asks the page to read the file again', () => {
	const base = '[[a]]\n"x" = { output = "X" }\n';
	const model = file.read(base);
	for (const now of ['[[a]]\n"x" = { output = "Z" }\n', '[[a]]\n', '', '[[a]]\n"x" = {\n'])
		assert.strictEqual(file.joined(base, now, model), null, now);
});

it('every spelling of a value is read as another reader reads it', () => {
	const text =
		'a = 0x1F\nb = 1_000\nc = -2.5e3\nd = """\none \\\n   two"\n"""\ne = \'\'\'\nx\\y\'\'\'\nf = [1, [2, 3], # c\n "z",]\ng.h."i j" = true\n"\\u00e9\\U0001F600" = "\\t"\n';
	const mine = Object.fromEntries(
		toml.records(text).map((record) => [record.path.join('.'), record.value])
	);
	const { g, ...rest } = decoded(text);
	assert.deepStrictEqual(mine, { ...rest, 'g.h.i j': g.h['i j'] });
});

console.log(`personal file of the phones' editor: ${count} checks passed`);
