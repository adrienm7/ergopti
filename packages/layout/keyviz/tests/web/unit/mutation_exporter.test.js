// packages/layout/keyviz/tests/web/unit/mutation_exporter.test.js

/**
 * The export of a board: the SVG file carries the look of the page and none of
 * its interaction, the PNG is that file at twice its size, every temporary URL
 * is given back, and a file name keeps letters and digits of any script.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { boardPngBlob, boardSvgText, download, fileStem } from '../../../src/web/exporter.js';
import { SVG_NS, openPage, settled } from './mutation_dom.js';

const LOOK = [
	'fill',
	'fill-opacity',
	'stroke',
	'stroke-width',
	'stroke-dasharray',
	'stroke-opacity',
	'opacity',
	'font-family',
	'font-size',
	'font-weight',
	'paint-order',
	'filter'
];

/** The style attribute of an element whose computed values name the element. */
const styleOf = (name) => LOOK.map((property) => `${property}:${name} ${property}`).join(';');

/** A drawing in the page, one key marked as the board marks its keys. */
function drawing(document, viewBox = '-4 -5 120 60') {
	document.computed = (element, name) => `${element.localName} ${name}`;
	const host = document.createElement('div');
	host.innerHTML =
		`<svg xmlns="${SVG_NS}" class="keyviz" viewBox="${viewBox}" role="group" aria-describedby="d">` +
		'<g class="keyviz-button" role="button" tabindex="0" aria-pressed="true" aria-describedby="m" aria-label="a">' +
		'<text x="1">é &amp; è</text></g></svg>';
	document.body.append(host);
	return host.firstElementChild;
}

test('the SVG file carries the computed look and drops what only a live board needs', (t) => {
	const svg = drawing(openPage(t));
	const before = svg.outerHTML;
	assert.equal(
		boardSvgText(svg),
		`<svg xmlns="${SVG_NS}" viewBox="-4 -5 120 60" style="${styleOf('svg')}" width="120" height="60">` +
			`<g aria-label="a" style="${styleOf('g')}">` +
			`<text x="1" style="${styleOf('text')}">é &amp; è</text></g></svg>`
	);
	assert.equal(svg.outerHTML, before, 'the live board is left as it was');
});

test('the background is painted under everything, over the whole drawing', (t) => {
	const text = boardSvgText(drawing(openPage(t), '-4  -5\t120 60'), { background: 'rgb(1, 2, 3)' });
	const [, first] = /^<svg[^>]*>(<[^>]*>)/.exec(text);
	assert.equal(first, '<rect x="-4" y="-5" width="120" height="60" fill="rgb(1, 2, 3)">');
	assert.match(text, /^<svg[^>]* width="120" height="60">/);
});

test('the background belongs to the SVG, not to the HTML page', (t) => {
	const document = openPage(t);
	const made = [];
	const create = document.createElementNS.bind(document);
	document.createElementNS = (namespace, name) => {
		made.push([namespace, name]);
		return create(namespace, name);
	};
	const svg = drawing(document);
	made.length = 0;
	boardSvgText(svg, { background: 'red' });
	assert.deepEqual(made.at(-1), [SVG_NS, 'rect']);
});

test('the PNG is the SVG drawn at twice its size', async (t) => {
	const document = openPage(t);
	const text = boardSvgText(drawing(document));
	const blob = await boardPngBlob(text);
	assert.equal(blob.type, 'image/png');
	assert.deepEqual(JSON.parse(await blob.text()), {
		width: 240,
		height: 120,
		drawn: [
			['scale', 2, 2],
			['image', text, 0, 0]
		]
	});
	assert.equal(document.files.size, 0, 'the temporary URL is given back');
});

test('a drawing the browser refuses rejects, and gives its URL back', async (t) => {
	const document = openPage(t);
	await assert.rejects(boardPngBlob('not a drawing'), {
		message: 'keyviz: the browser could not draw the board SVG'
	});
	assert.equal(document.files.size, 0);
});

test('a picture the browser cannot encode rejects', async (t) => {
	const document = openPage(t);
	document.encodes = false;
	await assert.rejects(boardPngBlob(boardSvgText(drawing(document))), {
		message: 'keyviz: the browser could not encode the PNG'
	});
	assert.equal(document.files.size, 0);
});

test('a download is one click on a link of the page, which leaves nothing behind', async (t) => {
	const document = openPage(t);
	const blob = new Blob(['x']);
	download(blob, 'board.svg');
	assert.deepEqual(document.downloads, [{ name: 'board.svg', blob, connected: true }]);
	assert.equal(document.body.childElementCount, 0);
	assert.equal(document.files.size, 1, 'the browser still reads the file in this turn');
	await settled();
	assert.equal(document.files.size, 0);
});

test('a file name keeps letters and digits, one dash between words, none at its ends', () => {
	assert.equal(fileStem('  --Ergopti  &  v2 ! '), 'ergopti-v2');
	assert.equal(fileStem('ÉÀ ñ'), 'ea-n');
	assert.equal(fileStem('Ｗｉｄｅ ½'), 'wide-1-2');
	assert.equal(fileStem('日本 Русский'), '日本-русскии');
	assert.equal(fileStem('« ! »'), 'keyboard');
	assert.equal(fileStem(''), 'keyboard');
});
