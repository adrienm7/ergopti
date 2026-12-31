// tools/test/mutation/tools/modules/text-readers.test.js

/**
 * ==============================================================================
 * MODULE: Text Readers Tests
 * DESCRIPTION:
 * The small readers other tools trust with a text ({tools.lib}): closed-json.cjs,
 * text/locale-set.cjs, text/name-tokens.cjs, quality/system-folder-code.cjs, and the
 * recipes of site/site-content.cjs.
 *
 * ROOT CAUSE ENCODED:
 * A receipt that writes a field twice, a name inside a string taken for code or an
 * index without a recipe all read as a sound file.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import closed from '../../../../lib/closed-json.cjs';
import driverFiles from '../../../../lib/drivers/driver-files.cjs';
import translation from '../../../../lib/modules/readme-translation.cjs';
import code from '../../../../lib/quality/system-folder-code.cjs';
import Catalog from '../../../../lib/language-file-catalog.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import site from '../../../../lib/site/site-content.cjs';
import tokens from '../../../../lib/text/name-tokens.cjs';
import { load } from '../lib/load-source.js';

const { trackedUnder } = driverFiles;

test('a field written twice in one object is refused, however it is spelled', () => {
	const sound = '{ "a" : { "a": [ "a", "b\\"a:" ] }, "b\\\\" :1, "": {} }';
	assert.deepEqual(closed.parseClosedJson(sound), JSON.parse(sound));
	for (const twice of ['{"a":1,"a":2}', '{"x":{"a":1,"\\u0061"\n:2}}', '{"\\"":1,"\\"":2}'])
		assert.throws(() => closed.parseClosedJson(twice), { message: 'Duplicate JSON field.' });
	assert.equal(closed.parseClosedJson('"a"'), 'a', 'a text that ends the file');
	assert.throws(() => closed.parseClosedJson('{'), SyntaxError);
});

test('the list of the languages holds each one once', () => {
	const read = (order) =>
		load(repoPaths.rel('tools.lib', 'text/locale-set.cjs'), {
			fakes: { fs: { readFileSync: () => JSON.stringify({ order }) } }
		}).exports;
	assert.deepEqual({ ...read(['en', 'fr']) }, { LOCALE_CODES: ['en', 'fr'], LOCALE_COUNT: 2 });
	for (const order of [undefined, 'en', [], ['en', 'fr', 'en']])
		assert.throws(() => read(order), {
			message: 'locale_order.json must list each shipped locale once'
		});
});

test('a name is told by what stands around it', () => {
	/** The kind of « zork » in a line. */
	const kind = (line, extension = '.js') =>
		tokens.classifyToken(line, line.indexOf('zork'), 'zork'.length, extension);
	for (const [line, expected] of [
		['open(a/zork)', 'path'],
		['"zork"', 'quoted'],
		['a <zork> b', 'placeholder'],
		['(zork|b)', 'alternation'],
		['f(zork)', 'identifier'],
		['zork', 'identifier'],
		['let zork = "x";', 'identifier'],
		['log("the zork is", 1)', 'string'],
		["log('it\\'s zork is')", 'string'],
		['log("a", zork + 1)', 'identifier'],
		['log("// a", zork + 1)', 'identifier'],
		['f(); // the zork is', 'prose'],
		[' * the zork is', 'prose'],
		['a * zork + 1', 'identifier']
	])
		assert.equal(kind(line), expected, line);
	assert.equal(kind('x := 1 ; the zork is', '.ahk'), 'prose');
	assert.equal(kind('; the zork is', '.ahk'), 'prose');
	assert.equal(kind('x;zork is', '.ahk'), 'identifier', 'a semicolon glued to the code');
	assert.equal(kind('the zork is', '.md'), 'prose');
	assert.equal(kind('; the zork is', '.xyz'), 'identifier', 'a language with no known comment');
});

test('a comment left open hides the rest of the file, as it does for its compiler', () => {
	const file = path.posix.join(repoPaths.rel('packages'), 'a/b/src/android/A.java');
	const list = '{ "a", "b", "c", "d", "e" }';
	assert.equal(code.systemOf(file), 'android');
	assert.deepEqual(code.findings(file, `/* x */ ${list}`).lists, [['a', 'b', 'c', 'd', 'e']]);
	assert.deepEqual(code.findings(file, `/* x ${list}`).lists, []);
	assert.deepEqual(code.findings(file, `// x ${list}`).lists, []);
});

test('an index lists recipes that are there', () => {
	const files = {
		'r/README.md': '# R\n\n- [One](one.md): the first.\n- [Two](two.md)\n',
		'r/one.md': '# One\n\nDo it.\n',
		'r/two.md': '# Two\n\nDo that.\n\n## Then\n\nMore.\n'
	};
	const read = (kept) => (file) => (kept(file) ? (files[file] ?? null) : null);
	const all = site.recipes(
		'r',
		read(() => true)
	);
	assert.deepEqual(
		all.map(({ name, source, title, summary }) => [name, source, title, summary]),
		[
			['one', 'r/one.md', 'One', 'Do it.'],
			['two', 'r/two.md', 'Two', 'Do that.']
		]
	);
	assert.throws(
		() =>
			site.recipes(
				'r',
				read((file) => file !== 'r/two.md')
			),
		{
			message: 'r/two.md: missing'
		}
	);
	for (const empty of [() => null, () => '# R\n'])
		assert.throws(() => site.recipes('r', empty), { message: 'r/README.md: lists no recipe' });
});

test('a translation is stamped only when each of its parts holds a print', () => {
	const english = site.readmeParts('# x\n\nIt works.\n\n## Use\n\nRun it.\n', 'README.md');
	const mark = (print) => `<!-- translates: ${print} -->\n\n`;
	const page = (first, second) => `# x\n\n${first}Tout va.\n\n## Usage\n\n${second}Lancez.\n`;
	const stamped = translation.stampReadme(english, page(mark('00'), mark('11')), 'README.fr.md');
	const parts = [
		{ heading: '', markdown: 'It works.' },
		{ heading: 'Use', markdown: 'Run it.' }
	];
	assert.equal(stamped, page(...parts.map((part) => mark(translation.printOf(part)))));
	for (const [text, count] of [
		[page('', ''), 0],
		[page('', mark('11')), 1]
	])
		assert.throws(() => translation.stampReadme(english, text, 'README.fr.md'), {
			message: `README.fr.md: ${count} prints, where README.md has 2 parts`
		});
});

test('the whole repository lists each file once, the tests of the packages included', () => {
	const files = trackedUnder(['.']);
	assert.equal(new Set(files).size, files.length);
	assert.ok(files.includes(repoPaths.rel('tools.lib', 'closed-json.cjs')));
	assert.ok(files.some((file) => file.startsWith(`${repoPaths.rel('packages')}/`)));
});

test('the address of the downloads is read only when the assets are written from it', () => {
	const sources = (assets) =>
		load(repoPaths.rel('tools.lib', 'features/phone-network.cjs'), {
			fakes: {
				fs: {
					readdirSync: () => ['deep/Door.java', 'Door.swift'],
					readFileSync: (file) => (file.endsWith('.json') ? '{ "name": "1.2.3" }' : assets)
				}
			}
		}).exports.readPhoneSources();
	const none = sources('no address');
	const list = `"${Catalog.addressOf(Catalog.loadPolicy())}"`;
	assert.equal(none.downloads, `no address\n\n${list}`, 'the list of the files is always read');
	assert.equal(none.version, '1.2.3');
	assert.deepEqual([...none.android.keys(), ...none.ios.keys()], ['Door', 'Door']);
	const id = 'release_download';
	assert.equal(sources(id).downloads, `${id}\n"${repoPaths.manifest[id]}"\n${list}`);
});

test('an article quotes no layout the library lost, nor a pair a dead key hides', () => {
	const { exports } = load(repoPaths.rel('tools.lib', 'site/site-keyboard-facts.cjs'), {
		fakes: { fs: { readFileSync: () => '{ "layouts": [] }' } },
		extra: ';module.exports = { putTyped, putSameFinger, SAME_FINGER, TYPED_IMPORTS };'
	});
	assert.throws(() => exports.putTyped(() => {}, {}), {
		message: `the layout library has no ${exports.TYPED_IMPORTS[0]}`
	});
	const [corpus, counts] = Object.entries(exports.SAME_FINGER)[0];
	const ids = Object.values(exports.SAME_FINGER).flatMap(Object.keys);
	const engine = (row) => ({
		libraryLayouts: () => ids.map((id) => ({ id, rows: { A: ['a'], B: row } })),
		metricDigits: () => 1,
		bigramMatrix: () => ({
			pairs: [
				{ events: ['roll'], keys: ['A', 'A'], share: 9 },
				{ events: ['sfb'], keys: ['A', 'B'], share: 1.26 }
			]
		})
	});
	const facts = new Map();
	exports.putSameFinger((key, value) => facts.set(key, value), engine(['b']), {});
	const name = `same_finger.${Object.keys(counts)[0]}.${corpus}`;
	assert.equal(facts.get(`${name}.pair_1`), 'ab');
	assert.equal(facts.get(`${name}.share_1`), 1.3);
	assert.throws(() => exports.putSameFinger(() => {}, engine([{ dead: 'x' }]), {}), {
		message: `${name}: a dead key among its first pairs has no letter to quote`
	});
});
