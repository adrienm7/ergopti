// tools/test/mutation/tools/maintainer-scaffolds/scaffold-lib.test.cjs

/**
 * ==============================================================================
 * MODULE: Scaffold Helpers Mutation Suite
 * DESCRIPTION:
 * On temporary folders and a three-locale catalogue: where a new key lands,
 * what is refused, what the writer formats, how arguments are read and how a
 * refusal is reported. Also the new:locale-key command built on them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');

const lib = require('../../../../maintainer/scaffold-lib.cjs');
const localeKey = require('../../../../maintainer/new-locale-key.cjs');
const { fakeProcess, load, until } = require('../lib/load.cjs');
const { ROOT, scaffold } = require('./scaffold-harness.cjs');

const locale = (code) => `${lib.LOCALES_REL}/${code}.json`;
const json = (value) => `${JSON.stringify(value, null, '\t')}\n`;
const CATALOGUE = { 'menu.a.one': '1', 'menu.a.two': '2', 'menu.b.one': '3', 'tray.x': '4' };

const texts = () => ({
	[lib.ORDER_REL]: JSON.stringify({ order: ['en', 'zz', 'fr', 'de'] }),
	[locale('en')]: json(CATALOGUE),
	[locale('zz')]: json(CATALOGUE),
	[locale('fr')]: json(CATALOGUE),
	[locale('de')]: json(CATALOGUE),
	[lib.ALLOWLIST_REL]: json({ entries: { old: { reason: 'brand' } } })
});

/**
 * A temporary folder removed with the test.
 * @param {import('node:test').TestContext} t
 * @param {Record<string, string>} [files]
 * @returns {string}
 */
function folder(t, files = {}) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-scaffold-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	for (const [rel, text] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(root, rel)), { recursive: true });
		fs.writeFileSync(path.join(root, rel), text, 'utf8');
	}
	return root;
}

test('the shared paths name the catalogue, its order and the allowlist', () => {
	assert.match(lib.LOCALES_REL, /i18n\/locales$/);
	assert.match(lib.ORDER_REL, /i18n\/catalog\/common\/locale_order\.json$/);
	assert.match(lib.ALLOWLIST_REL, /baselines\/locale-identical-to-english-allowlist\.json$/);
	assert.equal(lib.PENDING, 'pending-translation');
});

test('the texts of the named files are read, accents kept', (t) => {
	const root = folder(t, { 'a/b.txt': 'é', 'c.txt': '' });
	assert.deepEqual(lib.readTexts(root, ['a/b.txt', 'c.txt']), { 'a/b.txt': 'é', 'c.txt': '' });
});

test('a key plan reads the order, every locale of it and the allowlist', (t) => {
	const root = folder(t, { [lib.ORDER_REL]: '{"order":["en","fr"],"note":"é"}' });
	assert.deepEqual(lib.localeInputs(root), [
		lib.ORDER_REL,
		locale('en'),
		locale('fr'),
		lib.ALLOWLIST_REL
	]);
});

test('a key lands after the last of its closest siblings, else last', () => {
	const keys = Object.keys(CATALOGUE);
	const after = (key) => {
		const out = Object.keys(lib.insertKey(CATALOGUE, keys, key, 'v'));
		return out[out.indexOf(key) - 1];
	};
	assert.equal(after('menu.a.three'), 'menu.a.two');
	assert.equal(after('menu.c'), 'menu.b.one');
	assert.equal(after('menu.a.one.sub'), 'menu.a.one');
	assert.equal(after('other.key'), 'tray.x');
	assert.equal(after('tray.y'), 'tray.x');
	const made = lib.insertKey({ 'a.b': '1', 'c.d': '2' }, ['a.b', 'c.d'], 'e.f', 'v');
	assert.deepEqual(Object.entries(made), [
		['a.b', '1'],
		['c.d', '2'],
		['e.f', 'v']
	]);
});

test('a locale without the closest sibling still gets the key, last', () => {
	const made = lib.insertKey({ 'a.b': '1' }, ['a.b', 'c.d'], 'c.e', 'v');
	assert.deepEqual(Object.entries(made), [
		['a.b', '1'],
		['c.e', 'v']
	]);
});

test('a key of a new group goes after keys en.json does not have', () => {
	const made = lib.insertKey({ 'a.b': '1', 'z.z': '2' }, ['a.b'], 'e.f', 'v');
	assert.deepEqual(Object.keys(made), ['a.b', 'z.z', 'e.f']);
});

test('each locale gets the key, pending everywhere but English and French', () => {
	const files = lib.planLocaleKeys(texts(), [
		{ key: 'menu.a.new_1', en: 'New', fr: 'Neuf' },
		{ key: 'menu.a.new_2', en: 'Two', fr: 'Deux' }
	]);
	assert.deepEqual(
		Object.keys(files).sort(),
		[lib.ALLOWLIST_REL, ...['de', 'en', 'fr', 'zz'].map(locale)].sort()
	);
	const expected = (first, second) => {
		const entries = Object.entries(CATALOGUE);
		entries.splice(2, 0, ['menu.a.new_1', first], ['menu.a.new_2', second]);
		return json(Object.fromEntries(entries));
	};
	assert.equal(files[locale('en')], expected('New', 'Two'));
	assert.equal(files[locale('fr')], expected('Neuf', 'Deux'));
	assert.equal(files[locale('de')], expected('New', 'Two'));
	assert.equal(files[locale('zz')], expected('New', 'Two'));
	const pending = { reason: 'pending-translation', locales: ['de', 'zz'] };
	assert.equal(
		files[lib.ALLOWLIST_REL],
		json({
			entries: {
				old: { reason: 'brand' },
				'menu.a.new_1': pending,
				'menu.a.new_2': pending
			}
		})
	);
});

test('a malformed or existing key, or a text missing or untranslated, is refused', () => {
	const refused = (entry, message) =>
		assert.throws(
			() => lib.planLocaleKeys(texts(), [{ en: 'A', fr: 'B', key: 'menu.z', ...entry }]),
			{ message }
		);
	for (const key of ['menu', 'Menu.a', 'menu.a b', ' menu.a', 'menu.a ', 'menu..a', 'menu.a.'])
		refused(
			{ key },
			`key « ${key} »: write dotted lowercase snake_case, such as menu.section.label`
		);
	refused({ key: 'menu.a.one' }, 'key « menu.a.one » already exists in en.json');
	for (const bad of ['', '  ', undefined, true]) {
		refused({ en: bad }, 'key « menu.z »: give its English text (a locale value is never empty)');
		refused({ fr: bad }, 'key « menu.z »: give its French text (a locale value is never empty)');
	}
	refused({ fr: 'A' }, 'key « menu.z »: the French text equals the English one; translate it');
});

test('the writer formats what Prettier formats and leaves the rest as planned', async (t) => {
	const root = folder(t, {
		'.prettierignore': 'skip/\n',
		'styled/.prettierrc': '{ "useTabs": true, "singleQuote": true }'
	});
	await lib.writeFiles(root, {
		'styled/a.js': 'const a="é";',
		'bare/b.json': '{"a":1,\n"b":2}',
		'skip/c.json': '{"a":1}',
		'deep/er/d.unknown': 'x  =  1'
	});
	const read = (rel) => fs.readFileSync(path.join(root, rel), 'utf8');
	assert.equal(read('styled/a.js'), "const a = 'é';\n");
	assert.equal(read('bare/b.json'), '{ "a": 1, "b": 2 }\n');
	assert.equal(read('skip/c.json'), '{"a":1}');
	assert.equal(read('deep/er/d.unknown'), 'x  =  1');
});

test('options take the next word, flags none, other words stay in order', () => {
	assert.deepEqual(lib.parseArgs(['a', '--en', 'x', '--word', 'b', '--fr', '--y'], ['word']), {
		options: { en: 'x', word: true, fr: '--y' },
		words: ['a', 'b']
	});
	assert.deepEqual(lib.parseArgs(['-x', '--a', '1']), { options: { a: '1' }, words: ['-x'] });
	assert.throws(() => lib.parseArgs(['--en']), { message: '--en needs a value' });
});

test('a refusal is printed under the command name and fails the process', async () => {
	const proc = fakeProcess();
	const { exports, errors } = load('maintainer/scaffold-lib.cjs', { process: proc });
	let ran = false;
	exports.run('new:ok', () => (ran = true));
	await new Promise((resolve) => setImmediate(resolve));
	assert.equal(ran, true);
	assert.deepEqual([proc.exitCode, errors], [undefined, []]);
	exports.run('new:bad', () => {
		throw new Error('no');
	});
	await until(() => errors.length);
	assert.deepEqual(errors, [['new:bad: no']]);
	assert.equal(proc.exitCode, 1);
});

test('new:locale-key writes every locale and counts them', async () => {
	const run = scaffold('new-locale-key.cjs', {
		argv: ['menu.a.new', '--en', 'New', '--fr', 'Neuf'],
		texts: texts()
	});
	assert.deepEqual(
		run.runs.map((r) => r.label),
		['new:locale-key']
	);
	await run.runs[0].main();
	const planned = localeKey.plan(texts(), { key: 'menu.a.new', en: 'New', fr: 'Neuf' });
	assert.deepEqual(run.reads, [
		['locales', ROOT],
		[ROOT, ['locale-input']]
	]);
	assert.deepEqual(run.written, [[ROOT, planned]]);
	assert.equal(JSON.parse(planned[locale('fr')])['menu.a.new'], 'Neuf');
	assert.deepEqual(run.logs, [
		['added menu.a.new to 4 locales; the other translations are pending (npm run i18n:missing).'],
		['Read the key from code in the same change, then run npm run gen.']
	]);
});

test('new:locale-key without exactly one key says how to call it', async () => {
	for (const argv of [[], ['a.b', 'c.d']]) {
		const run = scaffold('new-locale-key.cjs', { argv, texts: texts() });
		await assert.rejects(run.runs[0].main(), {
			message: 'usage: npm run new:locale-key -- <key> --en "<English>" --fr "<French>"'
		});
		assert.deepEqual(run.written, []);
	}
	assert.deepEqual(scaffold('new-locale-key.cjs', { isMain: false }).runs, []);
});
