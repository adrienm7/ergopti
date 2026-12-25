// tools/test/analyzer-comparer/table-csv.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Ranking Download
 * DESCRIPTION:
 * Drives « Download the table (CSV) » through the app's saver and as a browser
 * download, then the relative view with QWERTY compared and with nothing compared.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read } = require('../lib/comparer-mount.cjs');
const {
	S,
	tr,
	names,
	rankingHeaders,
	keyOf,
	cellOf,
	mountRanking
} = require('./table-helpers.cjs');

/** Reads RFC 4180 lines ended by CR LF into cells. */
function parseCsv(text) {
	const rows = [[]];
	let cell = '';
	let quoted = false;
	for (let i = 0; i < text.length; i++) {
		const c = text[i];
		if (quoted) {
			if (c !== '"') cell += c;
			else if (text[i + 1] === '"') cell += text[++i];
			else quoted = false;
		} else if (c === '"') quoted = true;
		else if (c === ',') {
			rows.at(-1).push(cell);
			cell = '';
		} else if (c === '\r' && text[i + 1] === '\n') {
			i++;
			rows.at(-1).push(cell);
			cell = '';
			rows.push([]);
		} else cell += c;
	}
	assert.equal(cell, '', 'the text ends with a line end');
	assert.deepEqual(rows.pop(), []);
	return rows;
}

/** The app's saver gets the file, and the page says where it went. */
async function saveThroughHost(page) {
	const host = globalThis.LAYOUT_ANALYSIS_HOST;
	const saved = [];
	host.saveFile = async (name, text) => {
		saved.push({ name, text });
		return '/exports/ranking.csv';
	};
	const status = page.$('la-table-csv-status');
	assert.equal(page.$('la-table-csv').disabled, false);
	await page.press('la-table-csv');
	assert.equal(saved.length, 1);
	const [{ name }] = saved;
	assert.match(name, /^[a-z]+-ranking\.csv$/);
	const [{ text }] = saved;
	assert.equal(text[0], '\ufeff', 'a byte order mark, for spreadsheets');
	assert.equal(
		status.textContent,
		S('layout_analysis.table.csv_saved', { path: '/exports/ranking.csv' })
	);
	assert.equal(status.className, 'la-muted');

	return text;
}

/** The rows, their order and their columns; a formula made inert; raw numbers. */
function csvContent({ page, seen }, text) {
	const [head, ...lines] = parseCsv(text.slice(1));
	const columns = rankingHeaders(page).map(keyOf);
	assert.equal(head.length, columns.length);
	assert.deepEqual(head.slice(0, 3), [
		S('layout_analysis.table.rank'),
		S('layout_analysis.table.layout'),
		S('layout_analysis.table.score')
	]);
	// A name a spreadsheet would run is made inert by a quote; the others are kept.
	const guarded = {
		'=Mine': "'=Mine",
		'+plus,comma': "'+plus,comma",
		'-minus\nline': "'-minus\nline",
		'@at\rcr': "'@at\rcr",
		'\ttab': "'\ttab"
	};
	assert.deepEqual(
		lines.map((cells) => cells[1]),
		names(page).map((n) => guarded[n] || n)
	);
	// Only a cell that needs it is quoted.
	for (const written of [
		"'=Mine",
		'"a;b"',
		'"q""uote"',
		'x+y-z@\t',
		'"\'+plus,comma"',
		'"\'-minus\nline"',
		'"\'@at\rcr"',
		"'\ttab"
	])
		assert.ok(text.includes(`,${written},`), JSON.stringify(written));
	// Numbers as computed (six decimals at most), a dot, no unit, a minus kept.
	const round = (value) => String(Number(value.toFixed(6)));
	lines.forEach((cells) => {
		const name = names(page)[lines.indexOf(cells)];
		const result = seen.results.find((r) => r.layout.name === name);
		assert.equal(cells[0], String(result.rank));
		assert.equal(cells[2], round(result.score.mark));
		assert.equal(cells[columns.indexOf('sfb')], round(result.metrics.sfb));
	});
}

/** The saver's refusal is said, with its code or else its words. */
async function saveRefused(page) {
	const host = globalThis.LAYOUT_ANALYSIS_HOST;
	const status = page.$('la-table-csv-status');
	// The saver's refusal is said, with its code or else its words.
	for (const [error, code] of [
		[Object.assign(new Error('no'), { code: 'disk_full' }), 'disk_full'],
		[new Error('boom'), 'Error: boom'],
		[null, 'null']
	]) {
		host.saveFile = async () => {
			throw error;
		};
		await page.press('la-table-csv');
		assert.equal(status.textContent, S('layout_analysis.table.csv_failed', { code }));
		assert.equal(status.className, 'la-error');
	}
}

/** On the site, the browser downloads it. */
async function browserDownload(page, text) {
	const host = globalThis.LAYOUT_ANALYSIS_HOST;
	const status = page.$('la-table-csv-status');
	// On the site, the browser downloads it.
	delete host.saveFile;
	const clicked = [];
	page.document.addEventListener('click', (event) => {
		if (event.target.localName === 'a')
			clicked.push({ href: event.target.href, name: event.target.download });
	});
	await page.press('la-table-csv');
	assert.equal(clicked.length, 1);
	const [{ href, name }] = clicked;
	assert.equal(href, 'blob:test/1');
	assert.match(name, /^[a-z]+-ranking\.csv$/);
	assert.equal(page.document.querySelector('a[download]'), null);
	assert.ok(!page.all('a').some((a) => a.href === 'blob:test/1'), 'the link is removed');
	assert.equal(page.blobs.length, 1);
	assert.equal(page.blobs[0].type, 'text/csv;charset=utf-8');
	const bytes = Buffer.from(await page.blobs[0].arrayBuffer());
	assert.equal(bytes.toString('utf8'), text);
	await new Promise((resolve) => setTimeout(resolve, 5));
	assert.deepEqual(page.revoked, ['blob:test/1']);
	assert.equal(status.textContent, S('layout_analysis.table.csv_downloaded', { name }));
	assert.equal(status.className, 'la-muted');
}

/** QWERTY compared is its own reference; nothing compared leaves nothing to do. */
async function comparedReferenceAndNothing(page) {
	const E = read('LAYOUT_ANALYSIS');
	const analyse = E.analyse;
	let runs = 0;
	E.analyse = (layout, ...rest) => {
		if (layout.id === 'qwerty') runs++;
		return analyse(layout, ...rest);
	};
	assert.equal(page.$('la-table-relative').disabled, false);
	await page.press('la-table-relative');
	assert.equal(runs, 0, 'the compared QWERTY is not analysed a second time');
	const qwerty = tr(page).find((r) => r.querySelector('[data-pin="qwerty"]'));
	assert.ok(cellOf(page, qwerty, 'score').textContent.startsWith('0'));
	E.analyse = analyse;

	// Nothing compared: nothing to measure against, nothing to download.
	await page.press('la-clear');
	assert.equal(tr(page).length, 0);
	assert.equal(page.$('la-table-relative').disabled, true);
	assert.equal(page.$('la-table-relative-help').hidden, true);
	assert.equal(page.$('la-table-csv').disabled, true);
	assert.equal(
		page.$('la-table-relative-label').textContent.trim(),
		S('layout_analysis.table.relative', { layout: '' }).trim()
	);
}

async function download() {
	const state = await mountRanking();
	const text = await saveThroughHost(state.page);
	csvContent(state, text);
	await saveRefused(state.page);
	await browserDownload(state.page, text);
	await comparedReferenceAndNothing(state.page);
}

async function main() {
	await download();
	console.log('OK analyzer-comparer/table-csv');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
