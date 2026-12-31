// tools/test/lib/visual-geometry/proofs.cjs

/**
 * ==============================================================================
 * MODULE: Visual Geometry Proofs
 * DESCRIPTION:
 * Two small pages, or more, per rule of the visual geometry gate: one planted with the
 * defect, which must be found once on the marked element, and the same page
 * put right, which must be found clean. The gate runs them before it trusts
 * its own silence. Sizes are written in pixels on purpose: a proof states the
 * defect a reader saw (a panel 22 px to the right), not a scale.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { measureGeometry } = require('./index.cjs');
const { measureDocument } = require('./views.cjs');
const { formerNames } = require('./words.cjs');

const {
	former: [FORMER],
	shared: SHARED
} = formerNames();
const SHEET = `body{margin:20px;font:16px/1.4 sans-serif;width:700px} *{box-sizing:border-box}
p,h2,h3,ul,figure,fieldset{margin:0;padding:0;border:0} ul{list-style:none}
.card{border:1px solid #888;padding:16px;margin-bottom:16px;background:#fff}
.row{display:flex;gap:12px;align-items:center} .grid{display:grid;gap:16px}
.grid .card{margin:0} button{font:inherit;padding:8px 12px;border:1px solid #888;border-radius:6px;background:#eee}
td,th{padding:4px 12px;text-align:left}`;

const card = (text, style = '', id = '') =>
	`<section class="card" ${id && `id="${id}"`} style="${style}"><p>${text}</p></section>`;

/** Where a proof stands, unless it says otherwise: a window of the app. */
const WINDOW = '/ui/planted/index.html';

/** Per rule, a page from its defect: called with the wrong value, then the right one. */
const PROOFS = Object.freeze({
	// The Optimiser's « Comment utiliser l'Optimiseur » (2026-12-23).
	'shared-edge': {
		bad: 'margin-left:22px',
		good: '',
		page: (style) =>
			`${card('Search')}${card('How to use it', style, 'planted')}<div><div>${card('Corpus')}</div></div>`
	},
	// The descriptions of its options, between the box and the text of their titles.
	'shared-edge (description)': {
		bad: 'margin-left:12px',
		good: 'margin-left:24px',
		page: (style) =>
			`<div><label style="display:flex;gap:8px"><input type="checkbox" style="margin:0;width:16px">Move the digits</label><p id="planted" style="${style}">The keys that type a digit may change place</p></div>`
	},
	// The analyser's tables, pulled out by the padding of their cells.
	'shared-edge (table)': {
		bad: 'margin-left:10px',
		good: 'margin-left:-12px',
		page: (style) =>
			`<div class="card" style="padding:16px 40px"><h3>Fingers</h3><section id="planted" style="${style}"><table style="border-spacing:0"><thead style="background:#ddd"><tr><th>Layout</th><th>Left</th></tr></thead><tbody><tr><td>Bépo</td><td>12</td></tr></tbody></table></section></div>`
	},
	// The keyboard of an article on a phone: out of both margins alike, never of one alone.
	'shared-edge (drawing)': {
		bad: 'margin-left:-10px',
		good: 'margin-inline:-10px',
		page: (style) =>
			`<article style="padding:0 20px"><p>The Bépo layout</p><p>Its keys at rest</p><section id="planted" style="${style}">${card('Every key')}</section></article>`
	},
	// A table wider than the phone, out of both margins: what it scrolls is not seen past its box.
	'shared-edge (scrolled table)': {
		bad: 'margin-left:-10px',
		good: 'margin-inline:-10px',
		page: (style) =>
			`<article style="padding:0 20px"><p>The Bépo layout</p><p>Its keys at rest</p><div id="planted" style="overflow-x:auto;${style}"><table style="width:120%;border-spacing:0"><tbody><tr><td style="padding:0">Inward rolls</td><td style="padding:0;text-align:right">12 %</td></tr></tbody></table></div></article>`
	},
	// The quotation mark is drawn by the browser: a link wrapped under it starts where it does.
	'shared-edge (quotation)': {
		bad: 'position:relative;left:0.5em',
		good: '',
		page: (style) =>
			`<ul><li><q style="display:block">to make both hands do equal work</q> <a id="planted" style="display:inline-block;${style}" href="#quote">Back to the quote</a></li></ul>`
	},
	'row-middle': {
		bad: 'align-items:flex-start',
		good: 'align-items:center',
		page: (style) =>
			`<div class="row" style="${style}"><input id="planted" type="radio" style="margin:0"><label style="padding:12px 0">This layout as it is</label></div>`
	},
	'lone-control': {
		bad: 'display:block',
		good: 'display:inline',
		page: (style) =>
			`<div><p style="display:inline-block">Move the thumb keys</p><span style="${style}"><button id="planted" type="button">i</button></span></div>`
	},
	'uneven-gap': {
		bad: '20px',
		good: '8px',
		page: (gap) =>
			`<ul>${['8px', '8px', '8px', gap, '8px'].map((each, index) => `<li ${index === 4 ? 'id="planted"' : ''} style="margin-bottom:${each}">Item ${index}</li>`).join('')}</ul>`
	},
	'uneven-padding': {
		bad: 'padding-left:28px',
		good: '',
		page: (style) => `${card('First card')}${card('Second card', style, 'planted')}`
	},
	'empty-room': {
		bad: 'min-height:80px',
		good: '',
		page: (style) =>
			`<details id="planted" class="card" style="${style}"><summary>How it works</summary><p>Text</p></details>`
	},
	// The hotstring editor's « Variables et actions » (2026-12-31).
	'off-middle': {
		bad: 'padding:12px 12px 4px',
		good: 'padding:8px 12px',
		page: (style) => `<button id="planted" style="${style}">Variables and actions</button>`
	},
	// Its two choices of one question, 52 px apart (2026-12-31).
	'loose-choices': {
		bad: 'margin-top:30px',
		good: '',
		page: (style) =>
			`<fieldset><p><label><input type="radio" name="pick">Choose in a list</label></p><p id="planted" style="${style}"><label><input type="radio" name="pick">Take one at random</label></p></fieldset>`
	},
	'cut-word': {
		bad: 'width:32px;overflow-wrap:anywhere',
		good: 'width:200px',
		page: (style) => `<p id="planted" style="${style}">Prefixes</p>`
	},
	'tight-text': {
		bad: 'padding:16px 0',
		good: '',
		page: (style) =>
			`<section class="card" style="width:200px;${style}"><p id="planted">A text at the edge</p></section>`
	},
	'narrow-column': {
		bad: 'width:60px',
		good: 'width:400px',
		page: (style) =>
			`<p id="planted" style="${style}">A long text set in a column too narrow to read it well</p>`
	},
	'two-looks': {
		bad: 'padding:10px 12px',
		good: '',
		page: (style) =>
			`<div class="row"><button type="button">Cancel</button><button type="button">Undo</button><button id="planted" type="button" style="${style}">Save</button></div>`
	},
	'half-empty': {
		bad: '400px',
		good: '90px',
		page: (height) =>
			`<div class="grid" style="grid-template-columns:1fr 1fr"><section id="planted" class="card"><p>Short</p></section><section class="card"><div style="height:${height};background:#ccc"></div></section></div>`
	},
	'orphan-card': {
		bad: 'repeat(3,1fr)',
		good: 'repeat(2,1fr)',
		page: (columns) =>
			`<div class="grid" style="width:900px;grid-template-columns:${columns}">${[1, 2, 3, 4].map((index) => card('Card ' + index, '', index === 4 ? 'planted' : '')).join('')}</div>`
	},
	'figure-line': {
		bad: 'Pairs typed with one single finger of the same hand',
		good: 'Pairs',
		page: (title) =>
			`<div class="grid" style="grid-template-columns:1fr 1fr"><section class="card"><p>Keys</p><strong>1204</strong></section><section class="card"><p>${title}</p><strong id="planted">12 %</strong></section></div>`
	},
	'table-column': {
		bad: 'left',
		good: 'right',
		page: (side) =>
			`<table><tbody>${[9, 1250, 37].map((value, index) => `<tr><th>Row ${value}</th><td ${index ? '' : 'id="planted"'} style="width:120px;text-align:${side}">${value}</td></tr>`).join('')}</tbody></table>`
	},
	// The Optimiser's keyboard, at the left of a card (2026-12-24).
	'lone-group': {
		bad: '',
		good: 'margin:auto',
		page: (style) =>
			`<section class="card"><p>Click a key to pin it.</p><div><svg id="planted" width="260" height="120" style="display:block;${style}"></svg></div></section>`
	},
	// Its main action, under a card as wide as the page.
	'lone-group (action)': {
		bad: 'flex-start',
		good: 'center',
		page: (place) =>
			`<div>${card('Corpus and start')}<div class="row" style="justify-content:${place}"><button id="planted" type="button" style="background:#0050b0;color:#fff">Optimize</button><p id="status"></p><progress max="1" value="0" aria-labelledby="status" style="flex:${place === 'center' ? 'none' : 1}"></progress></div></div>`
	},
	// The « Stop » greyed beside it, and its progress bar before any run.
	'idle-control': {
		bad: '',
		good: 'hidden',
		page: (state) =>
			`<div class="row"><button type="button" style="background:#0050b0;color:#fff">Optimize</button><button id="planted" type="button" disabled ${state}>Stop</button></div>`
	},
	'idle-control (progress)': {
		bad: '',
		good: 'Trying layouts',
		page: (status) =>
			`<div class="row"><button type="button">Optimize</button><p id="status">${status}</p><progress id="planted" max="1" value="0" aria-labelledby="status"></progress></div>`
	},
	// The app under its former name, on a page of the site (2026-12-24).
	'former-name': {
		bad: FORMER,
		good: 'the app',
		page: (name) => `<p id="planted">As the ${name} drivers perform it</p>`
	},
	// The layout's name, given to the app by a text that is no catalogue entry.
	'former-name (shared)': {
		bad: `Type with ${SHARED}`,
		good: SHARED,
		page: (text) => `<p id="planted">${text}</p>`
	},
	// The same words on a page of the site, where the layout is written by its name.
	'former-name (site)': {
		bad: 'software',
		good: 'layout',
		at: '/planted',
		page: (kind) => `<p id="planted">Meet the ${SHARED} ${kind}</p>`
	},
	'figure-sum': {
		bad: '4.2',
		good: '4.0',
		page: (gap) =>
			`<dl data-figures><dt>Mine</dt><dd class="mine">12.3</dd><dt>Other</dt><dd><input class="other" value="8.3"></dd><dt>Gap</dt><dd id="planted" data-figure-of="difference: .mine, .other">${gap}</dd></dl>`
	},
	'figure-source': {
		bad: '',
		good: 'data-figure-of="data: counted by the engine on every key"',
		page: (source) =>
			`<dl><div><dt id="planted">Total words</dt><dd ${source}>1,250</dd></div></dl>`
	}
});

/** The rule a proof is for: its name, a second case of one rule named in brackets. */
const ruleOf = (name) => name.split(' ')[0];

const documentOf = (body) =>
	`<!doctype html><html lang="en"><head><style>${SHEET}</style></head><body>${body}</body></html>`;

/** Shows a document at an address: some rules read which screen it is. */
async function show(page, at, html) {
	const address = 'http://proof.test' + at;
	await page.route(address, (route) => route.fulfill({ contentType: 'text/html', body: html }));
	await page.goto(address);
	await page.unroute(address);
}

/** Fails unless the rule finds its defect, on the planted element alone, and nothing once fixed. */
async function proveRule(page, name) {
	const { bad, good, at = WINDOW, page: build } = PROOFS[name];
	const rule = ruleOf(name);
	await show(page, at, documentOf(build(bad)));
	const planted = (await measureGeometry(page, [rule])).found;
	assert.equal(planted.length, 1, `${name} on its planted page: ${JSON.stringify(planted)}`);
	assert.match(planted[0].element, /#planted/, name + ' names the planted element');
	await show(page, at, documentOf(build(good)));
	const clean = (await measureGeometry(page, [rule])).found;
	assert.deepEqual(clean, [], name + ' on its page put right');
}

/** Fails unless an exception with a reason excuses its rule alone, and an empty one nothing. */
async function proveExceptions(page) {
	const { bad, page: build } = PROOFS['shared-edge'];
	const written = (text) =>
		documentOf(build(bad).replace('id="planted"', `id="planted" data-geometry-intended="${text}"`));
	const measure = async (text) => {
		await page.setContent(written(text));
		return measureGeometry(page, ['shared-edge']);
	};
	const excused = await measure('shared-edge: the note belongs to the card above');
	assert.deepEqual(excused.found, [], 'An exception with a reason excuses');
	assert.equal(excused.excuses[0].used, true);
	assert.equal((await measure('shared-edge:')).found.length, 1, 'No reason, no exception');
	const other = await measure('row-middle: another rule');
	assert.equal(other.found.length, 1, 'An exception excuses its own rule alone');
	assert.equal(other.excuses[0].used, false, 'and is told to be of no use');
}

/**
 * Fails unless a help panel opened over the page below the window's end is seen
 * to cover it, and two texts of the page drawn there over each other are told.
 */
async function proveCovers(page) {
	const over = 'position:absolute;top:1200px;left:20px;margin:0;border:0;padding:0';
	const overlaps = async (panel) => {
		await page.setContent(
			documentOf(`<p style="${over}">The method that suits most searches</p>${panel}`)
		);
		const { found } = await measureDocument(page);
		return found.filter(({ rule }) => rule === 'text-overlap').length;
	};
	const text = 'Each trial swaps two keys of the layout';
	assert.equal(
		await overlaps(`<dialog open style="${over};background:#fff"><p>${text}</p></dialog>`),
		0,
		'An open panel covers the page'
	);
	assert.equal(await overlaps(`<p style="${over}">${text}</p>`), 1, 'Two texts of a page do not');
}

/**
 * Proves every rule and the exceptions in a browser.
 * @param {object} browser - A Playwright browser.
 */
async function proveRules(browser) {
	const context = await browser.newContext({ viewport: { width: 1000, height: 900 } });
	try {
		const page = await context.newPage();
		for (const name of Object.keys(PROOFS)) await proveRule(page, name);
		await proveExceptions(page);
		await proveCovers(page);
	} finally {
		await context.close();
	}
}

module.exports = { PROOFS, proveRules, ruleOf };
