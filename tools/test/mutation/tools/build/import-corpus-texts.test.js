// tools/test/mutation/tools/build/import-corpus-texts.test.js

/**
 * ==============================================================================
 * MODULE: Corpus Text Import Mutation Suite
 * DESCRIPTION:
 * Pins the import-corpus-texts build script on small pages with an in-memory
 * filesystem and a fake curl: both extraction rules, every refusal, the
 * downloads and what the command writes. Nothing reaches the network.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { load, memoryFs } from './lib/load-module.js';

const CORPUS = repoPaths.abs('corpus');
const SOURCES = repoPaths.abs('corpus.common', 'text_sources.json');
const REGISTER = repoPaths.abs('corpus.common', 'register.json');
const REGISTER_REL = repoPaths.rel('corpus.common', 'register.json');
const SCRATCH = `${path.join(os.tmpdir(), 'ergopti-corpus-texts-')}XXXX`;
const sha256 = (text) => crypto.createHash('sha256').update(text).digest('hex');

/**
 * Loads the importer with fakes.
 * @param {object} [options] files, curl (url → {content, error, status}), loader options.
 * @returns {object} The loaded tool with its filesystem, curl calls and pauses.
 */
function importer({ files = {}, curl = () => ({}), ...options } = {}) {
	const fs = memoryFs(files);
	const spawns = [];
	const events = [];
	const spawnSync = (command, args, opts) => {
		spawns.push([command, args, opts]);
		events.push('curl');
		const { content, error, status = 0 } = curl(args.at(-1));
		if (content !== undefined) fs.store.set(args[args.indexOf('-o') + 1], content);
		return { status, error, stderr: 'why' };
	};
	const atomics = {
		wait: (array, index, value, ms) =>
			events.push([array.constructor.name, array.length, index, value, ms])
	};
	const tool = load('imports/import-corpus-texts.cjs', {
		modules: { 'node:fs': fs, 'node:child_process': { spawnSync } },
		atomics,
		expose: ['decodeEntities', 'revisionHtml', 'wikisourceWork', 'ebookOf', 'option', 'main'],
		...options
	});
	return { ...tool, fs, spawns, events };
}

const base = importer();
const api = base.exports;

test('the constants and URLs are the documented ones', () => {
	assert.equal(api.WIKISOURCE_LICENCE, 'CC BY-SA 4.0');
	assert.equal(api.WIKISOURCE_CREDIT, 'Wikisource contributors');
	assert.equal(api.ebookPage(7), 'https://www.gutenberg.org/ebooks/7');
	assert.equal(api.ebookText(7), 'https://www.gutenberg.org/cache/epub/7/pg7.txt');
	assert.equal(api.workPage('A B C/d/é'), 'https://fr.wikisource.org/wiki/A_B_C/d/%C3%A9');
	assert.equal(
		api.revisionParse(9),
		'https://fr.wikisource.org/w/api.php?action=parse&oldid=9&prop=text&format=json&formatversion=2'
	);
	assert.equal(api.pageCitation({ title: 'T/1', revid: 3 }), 'T/1 (revision 3)');
});

/**
 * An ebook with the given body.
 * @param {...string} lines Body lines.
 * @returns {string} Ebook.
 */
const ebook = (...lines) => ['*** START OF X ***', ...lines, '*** END OF X ***', 'tail'].join('\n');

test('the work between the markers is trimmed, keeping indentation', () => {
	assert.equal(
		api.gutenbergText(
			`\ufeffhead\r\n${ebook('', '  ', '  a\ufeffz  ', '', 'b\t', ' ').replace(/\n/g, '\r\n')}`
		),
		'  a\ufeffz\n\nb\n'
	);
	assert.equal(api.gutenbergText(ebook('a\ufeffz')), 'a\ufeffz\n');
});

test('closing lines of Project Gutenberg go, only at the end', () => {
	for (const closing of ['End of Project Gutenberg', '  end of the project gutenberg EBook of X'])
		assert.equal(api.gutenbergText(ebook('a', closing, '', closing, '')), 'a\n', closing);
	const kept = ['End of Project Gutenberg', 'a', 'The End of Project Gutenberg'];
	assert.equal(api.gutenbergText(ebook(...kept)), `${kept.join('\n')}\n`);
});

test('a missing or misordered marker and an empty work are refused', () => {
	const markers = { message: 'the ebook has no START and END markers' };
	assert.throws(() => api.gutenbergText('a\nb\n*** END OF X'), markers);
	assert.throws(() => api.gutenbergText('*** START OF X\na'), markers);
	assert.throws(() => api.gutenbergText('*** END OF X\n*** START OF X\na'), markers);
	const empty = { message: 'the ebook has no text between its markers' };
	assert.throws(() => api.gutenbergText(ebook('', ' ')), empty);
	assert.throws(() => api.gutenbergText(ebook('End of Project Gutenberg')), empty);
});

test('character references decode, unknown names are refused', () => {
	const { decodeEntities } = base.internals;
	assert.equal(
		decodeEntities('&amp;&lt;&gt;&quot;&apos;&nbsp;&#233;&#xE9;&#X41; &; & x'),
		'&<>"\'\u00a0ééA &; & x'
	);
	for (const unknown of ['&AMP;', '&eacute;'])
		assert.throws(() => decodeEntities(unknown), { message: `unknown entity ${unknown}` });
});

test('only paragraphs are kept, one line each', () => {
	const html = [
		'<div>head</div>',
		'<pre>code</pre>',
		'<p class="x">  one',
		'\t two\r\n  three </p>',
		'<p>a<br>b<br />c<br  />d<br/>e</p>',
		'<p> </p>',
		'<p>x\u00a0y</p><p>z</p>'
	].join('\n');
	assert.deepEqual(api.wikisourceText(html), ['one two three', 'a b c d e', 'x\u00a0y', 'z']);
});

test('styles, scripts and zero-width characters are not text', () => {
	const html =
		'<style><p>css</p></style><script><p>js</p></script>' +
		'<p>a<style>.b{}</style>\u200bb\u200cc\u200dd\u00ade\ufefff\u200ag\u200eh<script>1</script></p>';
	assert.deepEqual(api.wikisourceText(html), ['abcdef\u200ag\u200eh']);
});

test('footnote calls and hidden indents go, other sup and span stay', () => {
	const shown = (inner) => api.wikisourceText(`<p>a${inner}b</p>`)[0];
	for (const hidden of [
		'<sup class="reference">1</sup>',
		'<sup id="i" class="mw first reference and more">1</sup>',
		'<span style="visibility:hidden">__</span>',
		'<span style="color:red; visibility:   hidden;">__</span>'
	])
		assert.equal(shown(hidden), 'ab', hidden);
	for (const kept of [
		'<sup>1</sup>',
		'<sup class="xreference">1</sup>',
		'<sup class="referencex">1</sup>',
		'<sup data-x="1"data-class="reference">1</sup>',
		'<sup style="visibility:hidden">1</sup>',
		'<span class="reference">1</span>',
		'<span style="visibility:visible">1</span>'
	])
		assert.equal(shown(kept), 'a1b', kept);
});

const PAGE = { title: 'Ouvrage/1', revid: 42 };
/**
 * A work that may ship.
 * @returns {{source: object, entry: object}} Its source and register entry.
 */
const valid = () => ({
	source: {
		work: 'Ouvrage',
		output: 'x/w.txt',
		public_domain: { author_died: 1955, published: 1930 },
		gutenberg_absent: { checked_on: '2026-11-24', evidence: 'searched' },
		pages: [{ ...PAGE }]
	},
	entry: {
		url: api.workPage('Ouvrage'),
		licence: 'CC BY-SA 4.0',
		attribution: 'A; Wikisource contributors',
		note: 'Read: Ouvrage/1 (revision 42).'
	}
});
/**
 * The refusal of a work after one change.
 * @param {(work: object) => void} change Edit.
 * @returns {string} Refusal.
 */
function refusal(change) {
	const work = valid();
	change(work);
	return api.wikisourceRefusal(work.source, work.entry);
}

test('each broken piece is refused with its own reason', () => {
	const url = `${REGISTER_REL} must list it with url https://fr.wikisource.org/wiki/Ouvrage`;
	const absent =
		'gutenberg_absent must record when (checked_on) and how (evidence) Project Gutenberg was found to lack it';
	const published = 'public_domain.published must be before 1931 (US term in 2026)';
	const died = 'public_domain.author_died must be before 1956 (EU term in 2026)';
	const credit = 'its attribution must credit « Wikisource contributors »';
	const note = 'its register note must name « Ouvrage/1 (revision 42) »';
	const table = [
		[() => {}, ''],
		[(w) => (w.entry = undefined), url],
		[(w) => (w.entry.url += 'x'), url],
		[(w) => (w.entry.licence = 'CC0'), 'its licence must be CC BY-SA 4.0'],
		[(w) => delete w.entry.attribution, credit],
		[(w) => delete w.source.pages, 'its pages are not listed'],
		[(w) => (w.source.pages = []), 'its pages are not listed'],
		[(w) => (w.source.pages = { length: 1 }), 'its pages are not listed'],
		[(w) => (w.source.pages[0].title = 'Ouvrage'), 'Ouvrage is not a page of Ouvrage'],
		[(w) => (w.source.pages[0].title = 5), '5 is not a page of Ouvrage'],
		[(w) => (w.source.pages[0].revid = 0), 'Ouvrage/1: no revision'],
		[(w) => (w.source.pages[0].revid = -3), 'Ouvrage/1: no revision'],
		[(w) => (w.source.pages[0].revid = '42'), 'Ouvrage/1: no revision'],
		[(w) => (w.source.pages[0].revid = 1.5), 'Ouvrage/1: no revision'],
		[
			(w) => {
				w.source.pages[0].revid = 1;
				w.entry.note = 'Ouvrage/1 (revision 1)';
			},
			''
		],
		[(w) => delete w.entry.note, note],
		[(w) => delete w.source.gutenberg_absent, absent],
		[(w) => delete w.source.gutenberg_absent.checked_on, absent],
		[(w) => delete w.source.gutenberg_absent.evidence, absent],
		[(w) => (w.source.gutenberg_absent.evidence = ['a']), absent],
		[(w) => (w.source.gutenberg_absent.evidence = '  '), absent],
		...['x2026-11-24', '2026-11-24x', '226-11-24', '2026-1-24', '2026-11-4', '2026/11-24'].map(
			(day) => [(w) => (w.source.gutenberg_absent.checked_on = day), absent]
		),
		[(w) => delete w.source.public_domain, published],
		[(w) => (w.source.public_domain.published = 1931), published],
		[(w) => (w.source.public_domain.published = '1900'), published],
		[(w) => (w.source.public_domain.author_died = 1956), died],
		[(w) => (w.source.public_domain.author_died = '1900'), died],
		[(w) => delete w.source.public_domain.author_died, died]
	];
	for (const [change, reason] of table) assert.equal(refusal(change), reason, String(change));
});

test('an ebook is read from the archive folder and held to its pin', () => {
	const tool = importer({ files: { [path.join('/a', 'pg7.txt')]: 'é' } });
	const source = { gutenberg_id: 7, sha256: sha256('é') };
	assert.equal(tool.internals.ebookOf(source, '/a', '/s'), 'é');
	assert.deepEqual(tool.spawns, []);
	assert.throws(() => tool.internals.ebookOf({ ...source, sha256: 'no' }, '/a', '/s'), {
		message: `${path.join('/a', 'pg7.txt')} is not the pinned ebook 7 (SHA-256 differs)`
	});
});

test('an ebook is otherwise downloaded with curl, and a failure refused', () => {
	const tool = importer({ curl: () => ({ content: 'text' }) });
	const source = { gutenberg_id: 7, sha256: sha256('text') };
	assert.equal(tool.internals.ebookOf(source, undefined, '/s'), 'text');
	assert.deepEqual(tool.spawns, [
		['curl', ['-sSfL', '-o', path.join('/s', 'pg7.txt'), api.ebookText(7)], { encoding: 'utf8' }]
	]);
	for (const failure of [{ status: 1 }, { error: new Error('no curl') }]) {
		const bad = importer({ curl: () => failure });
		assert.throws(() => bad.internals.ebookOf(source, undefined, '/s'), {
			message: 'download of ebook 7 failed: why'
		});
	}
});

const parsed = (revid, text) => JSON.stringify({ parse: { revid, text } });

test('a revision is downloaded after a pause', () => {
	const tool = importer({ curl: () => ({ content: parsed(5, '<p>a</p>') }) });
	assert.equal(tool.internals.revisionHtml(5, undefined, '/s'), '<p>a</p>');
	assert.deepEqual(tool.events, [['Int32Array', 1, 0, 0, 1500], 'curl']);
	assert.deepEqual(tool.spawns, [
		[
			'curl',
			[
				'-sSfL',
				'--retry',
				'6',
				'--retry-delay',
				'30',
				'-A',
				'corpus-import/1.0',
				'-o',
				path.join('/s', '5.json'),
				api.revisionParse(5)
			],
			{ encoding: 'utf8' }
		]
	]);
	for (const failure of [{ status: 22 }, { error: new Error('no curl') }]) {
		const bad = importer({ curl: () => failure });
		assert.throws(() => bad.internals.revisionHtml(5, undefined, '/s'), {
			message: 'download of revision 5 failed: why'
		});
	}
});

test('an archived revision is read without waiting, and checked', () => {
	const file = path.join('/a', '5.json');
	const tool = importer({ files: { [file]: parsed(5, '') } });
	assert.equal(tool.internals.revisionHtml(5, '/a', '/s'), '');
	assert.deepEqual(tool.events, []);
	for (const content of ['{}', parsed(6, 'a'), parsed(5, 7)]) {
		const bad = importer({ files: { [file]: content } });
		assert.throws(() => bad.internals.revisionHtml(5, '/a', '/s'), {
			message: `${file} is not the parse output of revision 5`
		});
	}
});

test('a work joins its pages in order and must match its pin', () => {
	const files = {
		[path.join('/a', '1.json')]: parsed(1, '<p>é</p><p>b</p>'),
		[path.join('/a', '2.json')]: parsed(2, '<p>c</p>'),
		[path.join('/a', '3.json')]: parsed(3, '<div>none</div>')
	};
	const tool = importer({ files });
	const source = {
		output: 'o.txt',
		sha256: sha256('é\nb\nc\n'),
		pages: [{ revid: 1 }, { revid: 2 }]
	};
	assert.equal(tool.internals.wikisourceWork(source, '/a', '/s'), 'é\nb\nc\n');
	assert.throws(
		() => tool.internals.wikisourceWork({ ...source, pages: [{ revid: 2 }] }, '/a', '/s'),
		{ message: 'o.txt: the text read is not its pin (SHA-256 differs)' }
	);
	assert.throws(
		() =>
			tool.internals.wikisourceWork(
				{ ...source, pages: [{ revid: 1 }, { title: 'T', revid: 3 }] },
				'/a',
				'/s'
			),
		{ message: 'T (3) has no paragraph' }
	);
});

const BOOK = ebook('book');
/**
 * A whole import: two ebooks and two works, all in the archive folder.
 * @param {string[]} [args] Command arguments.
 * @param {object} [change] sources, register overrides.
 * @returns {object} The loaded command.
 */
function command(args = ['--archive-dir', '/a'], { sources, register } = {}) {
	const work = (output, revid) => ({
		...valid().source,
		output,
		sha256: sha256(`w${revid}\n`),
		pages: [{ title: 'Ouvrage/1', revid }]
	});
	const book = (output, id) => ({ output, gutenberg_id: id, sha256: sha256(BOOK) });
	const entry = (revid) => ({ ...valid().entry, note: `Ouvrage/1 (revision ${revid})` });
	return importer({
		main: true,
		argv: ['node', 'tool', ...args],
		files: {
			[SOURCES]: JSON.stringify(
				sources ?? {
					schema_version: 1,
					texts: [book('g/one.txt', 1), book('g/two.txt', 2)],
					wikisource_texts: [work('w/one.txt', 8), work('w/two.txt', 9)]
				}
			),
			[REGISTER]: JSON.stringify({
				files: register ?? {
					'g/one.txt': { url: api.ebookPage(1) },
					'g/two.txt': { url: api.ebookPage(2) },
					'w/one.txt': entry(8),
					'w/two.txt': entry(9)
				}
			}),
			[path.join('/a', 'pg1.txt')]: BOOK,
			[path.join('/a', 'pg2.txt')]: BOOK,
			[path.join('/a', '8.json')]: parsed(8, '<p>w8</p>'),
			[path.join('/a', '9.json')]: parsed(9, '<p>w9</p>')
		}
	});
}
const written = (tool) => tool.fs.calls.writes.map((w) => [path.relative(CORPUS, w.file), w.data]);
const CLEANUP = [{ target: SCRATCH, options: { recursive: true, force: true } }];

test('the command writes every text and removes its scratch folder', () => {
	const tool = command();
	assert.equal(tool.exit, undefined);
	assert.deepEqual(written(tool), [
		[path.join('g', 'one.txt'), 'book\n'],
		[path.join('g', 'two.txt'), 'book\n'],
		[path.join('w', 'one.txt'), 'w8\n'],
		[path.join('w', 'two.txt'), 'w9\n']
	]);
	assert.deepEqual(
		tool.fs.calls.mkdirs,
		['g', 'g', 'w', 'w'].map((dir) => ({
			dir: path.join(CORPUS, dir),
			options: { recursive: true }
		}))
	);
	assert.deepEqual(tool.out, [
		'import-corpus-texts: wrote g/one.txt (5 characters)',
		'import-corpus-texts: wrote g/two.txt (5 characters)',
		'import-corpus-texts: wrote w/one.txt (3 characters)',
		'import-corpus-texts: wrote w/two.txt (3 characters)'
	]);
	assert.deepEqual(tool.err, []);
	assert.deepEqual(tool.fs.calls.removed, CLEANUP);
});

test('--only writes that output alone', () => {
	for (const [only, data] of [
		['g/two.txt', 'book\n'],
		['w/two.txt', 'w9\n']
	]) {
		const tool = command(['--only', only, '--archive-dir', '/a']);
		assert.deepEqual(written(tool), [[path.normalize(only), data]]);
	}
});

test('without an archive folder the ebook is downloaded into the scratch folder', () => {
	assert.equal(base.internals.option('only'), undefined);
	const tool = importer({
		main: true,
		curl: () => ({ content: BOOK }),
		files: {
			[SOURCES]: JSON.stringify({
				schema_version: 1,
				texts: [{ output: 'g.txt', gutenberg_id: 1, sha256: sha256(BOOK) }],
				wikisource_texts: []
			}),
			[REGISTER]: JSON.stringify({ files: { 'g.txt': { url: api.ebookPage(1) } } })
		}
	});
	assert.equal(tool.spawns[0][1][2], path.join(SCRATCH, 'pg1.txt'));
	assert.deepEqual(written(tool), [['g.txt', 'book\n']]);
});

/**
 * Asserts the command stopped with a reason.
 * @param {object} tool Loaded command.
 * @param {string} reason Message.
 */
function refused(tool, reason) {
	assert.equal(tool.exit, 1);
	assert.deepEqual(tool.err, [`import-corpus-texts: ${reason}`]);
	assert.deepEqual(tool.fs.calls.writes, []);
}

test('an option needs a value', () => {
	refused(command(['--only']), '--only needs a value');
	refused(command(['--archive-dir', '--x']), '--archive-dir needs a value');
	refused(command(['--archive-dir', '']), '--archive-dir needs a value');
});

test('a sources file of another shape is refused', () => {
	const good = { schema_version: 1, texts: [], wikisource_texts: [] };
	assert.equal(command([], { sources: good }).exit, undefined);
	for (const bad of [{ schema_version: 2 }, { texts: {} }, { wikisource_texts: {} }])
		refused(command([], { sources: { ...good, ...bad } }), 'text_sources.json is refused');
});

test('a text the register does not list stops the import and cleans up', () => {
	const args = ['--archive-dir', '/a'];
	for (const register of [{}, { 'g/one.txt': { url: api.ebookPage(2) } }]) {
		const tool = command(args, { register });
		refused(
			tool,
			`g/one.txt: ${REGISTER_REL} must list it with url https://www.gutenberg.org/ebooks/1`
		);
		assert.deepEqual(tool.fs.calls.removed, CLEANUP);
	}
	const tool = command(['--only', 'w/one.txt', ...args], { register: {} });
	refused(
		tool,
		`w/one.txt: ${REGISTER_REL} must list it with url https://fr.wikisource.org/wiki/Ouvrage`
	);
	assert.deepEqual(tool.fs.calls.removed, CLEANUP);
});

test('an import does not run the command', () => {
	const tool = importer();
	assert.deepEqual(tool.fs.calls.reads, []);
});
