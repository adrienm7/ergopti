// tools/test/analyzer-comparer/settings-file.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Score Settings File
 * DESCRIPTION:
 * Exports, imports and resets the score settings of the mounted Comparer.
 *
 * FEATURES & RATIONALE:
 * 1. The expected file is the engine's own (scoreConfig) of what is saved.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { open } = require('./settings-helpers.cjs');

// The export's file name, after the product's own.
const FILE_NAME = /^[a-z]+-score-settings\.json$/;

// The page under test, set once by main().
let page,
	$,
	one,
	all,
	choose,
	press,
	send,
	document,
	E,
	INFO,
	HOST,
	engine,
	saved,
	parts,
	runs,
	resetRuns,
	status,
	undoName,
	focused;

const settingsFile = async (name, text) => {
	const input = $('la-config-import');
	input.files = name ? [{ name, text: async () => text }] : [];
	input.value = 'C:\\fakepath';
	await send(input, 'change');
	assert.equal(input.value, '', 'the same file can be chosen again');
};
const offer = () => one('#la-config-label').closest('section').querySelector('p.la-undo');
/** The site downloads the settings in use. */
async function browserExport() {
	// ====== Export ======
	const current = () => `${JSON.stringify(E.scoreConfig(parts()), null, '\t')}\n`;
	await choose('la-weight-sfb', '6');
	await choose('la-floor-sfs', '1');
	await choose('la-grade-sfb-same_row', '3');
	await press('la-config-export');
	assert.equal(page.blobs.length, 1);
	assert.equal(page.blobs[0].type, 'application/json');
	const exported = await page.blobs[0].text();
	assert.equal(exported, current());
	assert.equal(document.downloads.length, 1);
	const [{ name, href }] = document.downloads;
	assert.match(name, FILE_NAME);
	assert.equal(href, 'blob:test/1');
	assert.equal(all('a[download]').length, 0, 'the link leaves the page');
	assert.equal(status().textContent, `Settings downloaded as ${name}.`);
	assert.equal(status().className, 'la-muted');
	await new Promise((resolve) => setTimeout(resolve, 5));
	assert.deepEqual(page.revoked, ['blob:test/1']);
}

/** The app saves through its host, and says a failure. */
async function hostExport() {
	const exported = `${JSON.stringify(E.scoreConfig(parts()), null, '\t')}\n`;
	const writes = [];
	HOST.saveFile = async (name, text) => {
		writes.push([name, text]);
		return '/exports/score.json';
	};
	await press('la-config-export');
	assert.equal(writes.length, 1);
	assert.match(writes[0][0], FILE_NAME);
	assert.equal(writes[0][1], exported);
	assert.equal(status().textContent, 'Settings saved: /exports/score.json');
	assert.equal(status().className, 'la-muted');
	assert.equal(page.blobs.length, 1, 'the host saves, the browser does not');
	for (const [thrown, code] of [
		[Object.assign(new Error('no'), { code: 'EACCES' }), 'EACCES'],
		[new Error('boom'), 'Error: boom'],
		[undefined, 'undefined']
	]) {
		HOST.saveFile = () => Promise.reject(thrown);
		await press('la-config-export');
		assert.equal(status().textContent, `The settings could not be saved (${code}).`);
		assert.equal(status().className, 'la-error');
	}
}

/** A file applies whole or not at all. */
async function importFile() {
	const load = E.defaultIdealLoad();
	const shortcuts = E.defaultShortcuts();
	const forms = E.defaultFormFactorWeights();
	const defaults = engine;
	// ====== Import ======
	const kept = parts();
	const said = status().textContent;
	await settingsFile(null);
	assert.equal(status().textContent, said);
	await settingsFile('bad.json', '{');
	assert.equal(
		status().textContent,
		`bad.json was not imported, nothing changed: ${INFO.refusal(new SyntaxError())}`
	);
	assert.equal(status().className, 'la-error');
	assert.deepEqual(parts(), kept);
	const incoming = E.scoreConfig({
		...defaults,
		weights: { ...defaults.weights, sfb: 4 },
		idealLoad: { ...load, lp: 4.5, li: 18.5 },
		shortcuts: { ...shortcuts, letters: { ...shortcuts.letters, a: 1 } },
		formWeights: { ...forms, 40: 3 }
	});
	resetRuns();
	await settingsFile('theirs.json', JSON.stringify(incoming));
	assert.equal(status().textContent, 'Settings imported from theirs.json.');
	assert.equal(status().className, 'la-muted');
	assert.equal(undoName(), 'Undo: import theirs.json');
	assert.equal(runs(), 1);
	assert.deepEqual(E.scoreConfig(parts()), incoming);
	assert.equal($('la-weight-sfb').value, '4');
	assert.equal($('la-ideal-list').querySelectorAll('input')[0].value, '4.5');
	assert.equal($('la-shortcut-letters').querySelector('input').value, '1');
	assert.equal($('la-form-list').querySelector('input').value, '3');
}

/** Reset returns every setting, with an « Undo ». */
async function resetAll() {
	const defaults = engine;
	// ====== Reset all ======
	assert.equal(status().previousElementSibling, offer());
	assert.equal(offer().textContent, '');
	await choose('la-floor-sfs', '1');
	await choose('la-grade-sfb-same_row', '3');
	const before = parts();
	await press('la-config-reset');
	assert.deepEqual(parts(), defaults);
	assert.equal(status().textContent, '');
	assert.equal(status().className, 'la-muted');
	assert.equal(undoName(), 'Undo: restore Import, export and reset');
	assert.equal($('la-weight-sfb').value, String(defaults.weights.sfb));
	assert.equal(offer().textContent, 'Import, export and reset: defaults restored. Undo');
	await press(offer().querySelector('button'));
	assert.deepEqual(parts(), before);
	assert.equal($('la-floor-sfs').value, '1');
	assert.equal(focused(), $('la-config-reset'));
	await press('la-config-reset');
	assert.ok(offer().querySelector('button'));
	await press('la-config-reset');
	assert.equal(offer().textContent, '', 'nothing to restore, nothing to offer');
}

async function main() {
	const opened = await open();
	page = opened;
	({
		$,
		one,
		all,
		choose,
		press,
		send,
		document,
		E,
		INFO,
		HOST,
		engine,
		saved,
		parts,
		runs,
		resetRuns,
		status,
		undoName,
		focused
	} = opened);
	await browserExport();
	await hostExport();
	await importFile();
	await resetAll();
	opened.restoreConsole();
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
