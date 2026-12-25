// tools/test/svelte-site/static/site-static-find.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Entry Finder Test
 * DESCRIPTION:
 * Behaviour of the page script find.js, over a page's own tables and over a file.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Element, plain, settle, run, check } = require('../support/site-static-page.cjs');

/** A table row element that takes cells. */
function row() {
	const element = new Element('tr');
	element.insertCell = () => {
		const cell = new Element('td');
		element.append(cell);
		return cell;
	};
	return element;
}

/** A finder page; `rows` become two tables of its own when it names no file. */
function page({ source, plain: words_ = false, rows = [], value = '', said = '', fetch } = {}) {
	const field = new Element('input', { value });
	const status = new Element('p', { text: said });
	const body = new Element('tbody');
	const results = new Element('table', { hidden: true, tBodies: [body] });
	const hints = new Element('ul');
	const words = {
		none: 'none',
		one: 'one #',
		other: 'other #',
		first: '# first %',
		failed: 'failed'
	};
	if (source) words.source = source;
	if (words_) words.plain = 'true';
	const finder = new Element('div', { dataset: words })
		.on('input', field)
		.on('[role=status]', status)
		.on('table', results)
		.on('ul', hints);
	const tableRow = ([typed, written]) => ({
		cells: [{ textContent: typed }, { textContent: written }]
	});
	const lists = [rows.slice(0, 1), rows.slice(1)].map((part) =>
		new Element('details', { hidden: false }).on('tbody tr', ...part.map(tableRow))
	);
	const document = new Element('document', {
		createElement: (tag) => (tag === 'tr' ? row() : new Element(tag))
	})
		.on('.finder', finder)
		.on('main details', ...lists);
	const script = run('find.js', { document, fetch });
	const drawn = ({ code = true } = {}) =>
		body.children.map((line) => {
			assert.equal(line.tagName, 'TR');
			assert.equal(line.children[0].children[0]?.tagName, code ? 'CODE' : undefined);
			return line.children.map((cell) => cell.textContent);
		});
	const type = async (text) => {
		field.value = text;
		await field.emit('input');
	};
	return { field, status, results, hints, lists, drawn, type, errors: script.errors };
}

const answer = (rows) => ({ ok: true, json: async () => rows });

/** The entries of the page's own tables. */
const rows = [
	['xab', 'first written'],
	['abc', 'second'],
	['zz', 'holds ab inside'],
	['Été’*', 'Summer'],
	['other', 'Éléphant']
];

/** The page's own tables: order, folding, counts and the limit. */
async function searchesOwnTables() {
	const own = page({ rows });
	assert.equal(own.drawn().length, 0);
	assert.equal(own.status.textContent, '', 'an empty field searches nothing');

	// Abbreviations the search starts come first; then the ones that hold it.
	await own.type('  AB ');
	assert.deepEqual(own.drawn(), [
		['abc', 'second'],
		['xab', 'first written'],
		['zz', 'holds ab inside']
	]);
	assert.equal(own.status.textContent, 'other 3');
	assert.equal(own.results.hidden, false);
	assert.deepEqual(
		own.lists.map((list) => list.hidden),
		[true, true]
	);

	// Accents, case, apostrophes and the star.
	await own.type("ete'*");
	assert.deepEqual(own.drawn(), [['Été’*', 'Summer']]);
	assert.equal(own.status.textContent, 'one 1');
	await own.type('ÉTÉ’★');
	assert.equal(own.drawn().length, 1);
	await own.type('elephant');
	assert.deepEqual(own.drawn(), [['other', 'Éléphant']]);

	await own.type('nothing');
	assert.deepEqual(own.drawn(), []);
	assert.equal(own.status.textContent, 'none');
	assert.equal(own.results.hidden, true);
	assert.equal(own.lists[0].hidden, true);

	await own.type('   ');
	assert.deepEqual(own.drawn(), []);
	assert.equal(own.status.textContent, '');
	assert.equal(own.results.hidden, true);
	assert.deepEqual(
		own.lists.map((list) => list.hidden),
		[false, false]
	);

	// A click on a suggested search searches it; a click elsewhere does nothing.
	await own.hints.emit('click', {
		target: { textContent: 'zz', matches: (selector) => selector !== 'button' }
	});
	await settle();
	assert.equal(own.field.value, '   ');
	await own.hints.emit('click', {
		target: { textContent: 'zz', matches: (selector) => selector === 'button' }
	});
	await settle();
	assert.equal(own.field.value, 'zz');
	assert.deepEqual(own.drawn(), [['zz', 'holds ab inside']]);
}

/** A sharp s stays one letter, and a failure of an older search is not said. */
async function keepsTheNewerAnswer() {
	const sharp = page({ rows: [['aß', 'b']] });
	await sharp.type('ss');
	assert.equal(sharp.drawn().length, 0);

	const held = [];
	const slow = page({
		source: '/all.json',
		fetch: () => new Promise((resolve, reject) => held.push(reject))
	});
	const older = slow.type('a');
	await slow.type('');
	slow.status.textContent = 'kept';
	held[0](new Error('lost'));
	await older;
	assert.equal(slow.status.textContent, 'kept');

	// An empty restored field searches nothing: the page stays as it came.
	const empty = page({ rows: [['ab', 'cd']], said: 'as served' });
	await settle();
	assert.equal(empty.status.textContent, 'as served');
}

/** An answer that a newer search makes stale. */
async function dropsAStaleAnswer() {
	// The answer to an older search is dropped.
	let release;
	const slow = page({
		source: '/all.json',
		fetch: () => new Promise((resolve) => (release = resolve))
	});
	const older = slow.type('abc');
	const newer = slow.type('');
	await newer;
	slow.status.textContent = 'kept';
	release(answer([['abc', 'late']]));
	await older;
	assert.equal(slow.status.textContent, 'kept');
	assert.deepEqual(plain(slow.drawn()), []);
}

/** How many results are shown, and a field the browser restored. */
async function limitsAndRestores() {
	// The limit of results, on both sides.
	const many = (count) => Array.from({ length: count }, (_, at) => [`k${at}`, `v${at}`]);
	for (const [count, said, lines] of [
		[2, 'other 2', 2],
		[20, 'other 20', 20],
		[21, '21 first 20', 20]
	]) {
		const full = page({ rows: many(count) });
		await full.type('k');
		assert.equal(full.status.textContent, said);
		assert.equal(full.drawn().length, lines);
	}

	// A list of plain words is written as words.
	const worded = page({ rows: [['ab', 'cd']], plain: true });
	await worded.type('a');
	assert.equal(worded.drawn({ code: false })[0][0], 'ab');

	// A restored field searches at once.
	const restored = page({ rows, value: 'abc' });
	await settle();
	assert.deepEqual(restored.drawn(), [['abc', 'second']]);
}

/** A file of entries: asked once, again after a failure, and late. */
async function searchesNamedFile() {
	// A named file: asked for on focus, once, and the page's own lists stay.
	const requests = [];
	const named = page({
		source: '/all.json',
		rows,
		fetch: async (url) => {
			requests.push(url);
			return answer([['abc', 'from the file']]);
		}
	});
	assert.equal(requests.length, 0);
	await named.field.emit('focus');
	await settle();
	assert.deepEqual(requests, ['/all.json']);
	await named.field.emit('focus');
	await named.type('a');
	await named.type('ab');
	assert.deepEqual(requests, ['/all.json']);
	assert.deepEqual(named.drawn(), [['abc', 'from the file']]);
	assert.deepEqual(
		named.lists.map((list) => list.hidden),
		[false, false]
	);

	// A file that does not come is said, and asked for again.
	let attempts = 0;
	const failing = page({
		source: '/all.json',
		fetch: async (url) => {
			attempts++;
			if (attempts < 3) return { ok: false, status: 503, url };
			return answer([['abc', 'at last']]);
		}
	});
	await failing.field.emit('focus');
	await settle();
	assert.equal(attempts, 1);
	assert.equal(failing.status.textContent, '', 'a failed preload says nothing');
	await failing.field.emit('focus');
	await settle();
	assert.equal(attempts, 1, 'the entries are preloaded on the first visit of the field only');
	await failing.type('a');
	assert.equal(attempts, 2);
	assert.equal(failing.status.textContent, 'failed');
	assert.equal(failing.errors[0][0], '[find] The list did not come:');
	assert.equal(failing.errors[0][1].message, '/all.json: 503');
	await failing.type('a');
	assert.equal(attempts, 3);
	assert.equal(failing.status.textContent, 'one 1');
}

check(async () => {
	await searchesOwnTables();
	await limitsAndRestores();
	await searchesNamedFile();
	await dropsAStaleAnswer();
	await keepsTheNewerAnswer();
});
