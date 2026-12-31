// tools/test/test-hotstring-personal-file.cjs

/**
 * ==============================================================================
 * MODULE: Test — Personal File of the Phones' Editor
 * DESCRIPTION:
 * Replays the cases of the computers' editor (personal_editor_preservation.json)
 * on the JavaScript the page of the phones writes the file with, then the two
 * writers of a phone: what the keyboard adds while the page is open stays. The
 * host between the page and the phone comes last, with a phone that answers late.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const fs = require('node:fs');
const path = require('node:path');
const { parse } = require('smol-toml');

const repoPaths = require('../lib/repo-paths.cjs');

const SCRIPTS = repoPaths.abs('ergoptia.shared', 'ui', 'hotstring_editor', 'personal_file');
const CASES = repoPaths.abs('hotstrings', 'tests', 'common', 'unit');

// The page loads these scripts one after the other: they share their names.
const scripts = ['toml.js', 'shown.js', 'file.js', 'host.js'].map((name) =>
	fs.readFileSync(path.join(SCRIPTS, name), 'utf8')
);
const { file, toml, hosts } = new Function(
	`${scripts.join('\n')}\nreturn { file: PERSONAL_FILE, toml: PERSONAL_TOML, hosts: PERSONAL_HOST };`
)();

const readJson = (name) => JSON.parse(fs.readFileSync(name, 'utf8'));
const { vectors } = readJson(path.join(CASES, 'personal_editor_preservation.json'));
const { adds, vectors: exchanges } = readJson(path.join(CASES, 'phone_exchange.cases.json'));
const { vectors: readers } = readJson(
	repoPaths.abs('ergoptia.shared', 'tests', 'corpus', 'toml', 'hotstring_reader_vectors.json')
);
const { keys } = readJson(
	repoPaths.abs('ergoptia.shared', 'shortcuts', 'data', 'actions', 'send_keys.json')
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

/** A page and a phone around the host. The phone answers when the test says so, and writes only over the file named. */
function opened(text) {
	const page = { data: null, refusals: 0, refreshes: 0 };
	const phone = { text, asked: [], other: [] };
	const host = hosts.make(
		{
			show: (data) => (page.data = data),
			refresh: (data) => {
				page.data = data;
				page.refreshes++;
			},
			refuse: () => page.refusals++
		},
		(action, sent) => (action === 'save' ? phone.asked : phone.other).push(sent)
	);
	const isOpen = host.open({ text, spellings: SPELLINGS, star: '★' });
	/** The page saves all it shows, after a change. */
	const save = (change = () => {}) => {
		change(page.data.sections);
		host.receive('save', {
			sections_order: page.data.sections.map(({ name }) => name),
			sections: Object.fromEntries(
				page.data.sections.map(({ name, ...section }) => [name, structuredClone(section)])
			)
		});
	};
	const answer = () => {
		const { base, text: written } = phone.asked.shift();
		if (base !== phone.text) return host.answer({ saved: false, now: phone.text });
		phone.text = written;
		return host.answer({ saved: true });
	};
	return { page, phone, host, isOpen, save, answer };
}
const HELD =
	'[_meta]\nsections_order = ["a"]\n\n[_meta.sections]\n"a" = "A"\n\n[[a]]\n"x" = { output = "X" } # first\n';
const addition = (name) => (sections) =>
	sections[0].entries.push({ trigger: name, output: name, origin_id: `new:${name}` });
const triggersOf = (text) => Object.keys(decoded(text).a[0]);

it('the page opens with its rows, and nothing is saved again without a change', () => {
	const { page, phone, isOpen, save, answer } = opened(HELD);
	assert.ok(isOpen);
	assert.strictEqual(page.data.star, '★');
	assert.strictEqual(page.data.row_identity, true);
	assert.strictEqual(page.data.spellings, undefined);
	assert.deepStrictEqual(
		page.data.sections[0].entries.map((entry) => [entry.origin_id, entry.trigger]),
		[['row:1', 'x']]
	);
	save();
	answer();
	assert.deepStrictEqual([phone.text, page.refreshes, page.refusals], [HELD, 0, 0]);
});

it('a phone without a file opens an empty page, and a file that is no TOML opens none', () => {
	const { page, isOpen } = opened(null);
	assert.ok(isOpen);
	assert.deepStrictEqual(page.data.sections, []);
	const damaged = opened('[[a]]\n"x" = {\n');
	assert.deepStrictEqual([damaged.isOpen, damaged.page.data], [false, null]);
});

it('a row renamed twice keeps its comment', () => {
	const { phone, save, answer } = opened(HELD);
	for (const name of ['y', 'z']) {
		save((sections) => (sections[0].entries[0].trigger = name));
		answer();
	}
	assert.match(phone.text, /"z" = \{ output = "X".*# first/);
});

it('an addition of the keyboard is shown, then stays through the next save', () => {
	const { page, phone, save, answer } = opened(HELD);
	phone.text += '"k" = { output = "K" }\n';
	save(addition('p'));
	answer();
	answer();
	assert.deepStrictEqual(triggersOf(phone.text).sort(), ['k', 'p', 'x']);
	assert.strictEqual(page.refreshes, 1);
	assert.ok(page.data.sections[0].entries.some(({ trigger }) => trigger === 'k'));
	save(addition('q'));
	answer();
	assert.deepStrictEqual(triggersOf(phone.text).sort(), ['k', 'p', 'q', 'x']);
	assert.deepStrictEqual([page.refreshes, page.refusals], [1, 0]);
});

it('saves asked while the phone writes lose neither the newest nor what the keyboard added', () => {
	const { page, phone, save, answer } = opened(HELD);
	save(addition('p'));
	phone.text += '"k" = { output = "K" }\n';
	save(addition('q'));
	save(addition('r'));
	assert.strictEqual(phone.asked.length, 1, 'one at a time');
	answer();
	save(addition('s'));
	while (phone.asked.length) answer();
	assert.deepStrictEqual(triggersOf(phone.text).sort(), ['k', 'p', 'q', 'r', 's', 'x']);
	assert.deepStrictEqual([page.refreshes, page.refusals], [1, 0]);
});

it('a save the phone refuses, or over a file changed otherwise, says it and shows the file', () => {
	const { page, phone, host, save, answer } = opened(HELD);
	save(addition('p'));
	phone.asked.shift();
	host.answer({ saved: false });
	assert.deepStrictEqual([page.refusals, page.refreshes], [1, 1]);
	assert.strictEqual(page.data.sections[0].entries.length, 1);
	phone.text = '[[a]]\n"x" = { output = "other" }\n';
	save(addition('p'));
	answer();
	assert.deepStrictEqual([page.refusals, page.refreshes], [2, 2]);
	assert.strictEqual(page.data.sections[0].entries[0].output, 'other');
	save((sections) => (sections[0].entries[0].trigger = ''));
	assert.deepStrictEqual([page.refusals, phone.asked.length], [3, 0]);
	const damaged = '[[a]]\n"x" = {\n';
	phone.text = damaged;
	save(addition('p'));
	answer();
	assert.deepStrictEqual([page.refusals, page.refreshes, phone.text], [4, 3, damaged]);
});

it('what is not a save goes to the phone as it is', () => {
	const { phone, host } = opened(HELD);
	host.receive('export_file', { name: 'a.json', content: '{}' });
	assert.deepStrictEqual(phone.other, [{ name: 'a.json', content: '{}' }]);
});

console.log(`personal file of the phones' editor: ${count} checks passed`);
