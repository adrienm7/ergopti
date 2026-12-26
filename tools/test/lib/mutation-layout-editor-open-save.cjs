// tools/test/lib/mutation-layout-editor-open-save.cjs

/**
 * ==============================================================================
 * MODULE: Files and Tabs of the Layout Editor Page Tests
 * DESCRIPTION:
 * What the open and save tests share: sample layout files of each format, the
 * one edit that makes a document unsaved, and the state a refused file must
 * leave untouched.
 * ==============================================================================
 */

'use strict';

const { boot } = require('./mutation-layout-editor-page.cjs');

// ============================
// ======= 1/ Samples =========
// ============================

const SAMPLES = Object.freeze({
	rows: 'qwertyuiop\nasdfghjkl;\nzxcvbnm,./',
	xkb: 'xkb_symbols "x" {\n name[Group1]="My XKB";\n key <AC01> { [ q, Q ] };\n};',
	klc:
		'KBD\ttest1\t"My KLC"\r\n\r\nSHIFTSTATE\r\n\r\n0\r\n1\r\n\r\n' +
		'LAYOUT\r\n\r\n10\tQ\t0\tq\tQ\r\n\r\nKEYNAME\r\n\r\nENDKBD\r\n',
	// Recognized by its content, refused by its reader: a key with no character.
	emptyXkb: 'xkb_symbols "x" {\n key <AC01> { [ ] };\n};'
});

/** A KLC as Windows writes it: UTF-16 with its byte-order mark. */
function utf16(text) {
	return Buffer.concat([Buffer.from([0xff, 0xfe]), Buffer.from(text, 'utf16le')]);
}

// ================================
// ======= 2/ Page states =========
// ================================

/** A page on a blank layout: the host has nothing to start from. */
function blankPage(options = {}) {
	return boot({ ...options, host: { startFrom: undefined, ...options.host } });
}

/** Types a character on a key, the edit that makes the document unsaved. */
async function typeOnKey(page, code, text) {
	await page.selectKey(code);
	// A blank layout's key does nothing yet: say it types a character first.
	if (!page.$('#le-text')) page.choose('#le-kind', 'text');
	page.type('#le-text', text);
	page.click('#le-apply');
	await page.settle();
}

/** What a refused file or a canceled question must leave as it was. */
function snapshot(page) {
	return {
		tabs: page.tabs(),
		source: page.source(),
		undo: page.get('#le-undo').disabled,
		state: page.text('#le-doc-state')
	};
}

/** The bytes a page downloads for one format of the « Export » tool. */
async function exported(page, format) {
	await page.openTool('export');
	const before = page.downloads.length;
	page.choose('#le-export-format', format);
	page.click('#le-export-download');
	await page.until(() => page.downloads.length > before);
	const download = page.downloads[before];
	return { name: download.name, bytes: Buffer.from(await download.bytes()) };
}

module.exports = { SAMPLES, utf16, blankPage, typeOnKey, snapshot, exported };
