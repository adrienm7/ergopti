// tools/test/test-mutation-editor-form-s4-answers.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Answers Nothing on Screen Reads
 * DESCRIPTION:
 * Three answers of the editor's modules that the page itself does not show:
 * what judging the other results again returns, the names a backup's sentence
 * is given, and an exported entry whose pick is empty.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');
const { miniPage } = require('./lib/mini-page.cjs');

const read = (file) => fs.readFileSync(shared('ui/hotstring_editor', file), 'utf8');

/** A module of the editor run over its page, with the globals it needs. */
function load(file, globals) {
	const { found, sandbox } = miniPage(read('index.html'));
	Object.assign(sandbox, globals);
	vm.createContext(sandbox);
	vm.runInContext(read(file), sandbox);
	return { found, sandbox };
}

// Judging again answers -1 while no result is wrong, and the first wrong one.
{
	const { sandbox } = load('results_form.js', {});
	let first = 'Hello';
	const form = sandbox.HOTSTRING_RESULTS_FORM.create({
		text: (key) => key,
		max: 4,
		first: () => first,
		setFirst() {},
		refusal: () => null,
		changed() {}
	});
	form.fill({ alternatives: ['one', 'two'] });
	assert.equal(form.refresh(), -1);
	first = 'two';
	assert.equal(form.refresh(), 1);
}

// A folder named like a placeholder is said as it is, and a missing one as nothing.
{
	const texts = {
		'menu.configuration.title': 'Settings',
		'menu.configuration.backup_copy': 'Copy'
	};
	const { sandbox } = load('backup.js', { _t: (key) => texts[key] || '{menu}: {folder}' });
	const { describe } = sandbox.LIBRARY_BACKUP;
	assert.equal(describe({ ok: true, folder: '/{menu}' }), 'Settings › Copy: /{menu}');
	assert.equal(describe({ ok: false, folder: null, reason: 'x' }), 'Settings › Copy: ');
}

// An empty pick is not written to the exported file.
{
	const { sandbox } = load('library_export.js', {});
	const entry = { trigger: 'hi', output: 'Hello', alternatives: ['Hey'], pick: '' };
	const file = sandbox.LIBRARY_EXPORT.build([{ section: { name: 's' }, entries: [entry] }]);
	const [written] = JSON.parse(file.content).sections[0].entries;
	assert.deepEqual(Object.keys(written), ['trigger', 'output', 'alternatives']);
}

console.log('hotstring editor: unshown answers OK');
