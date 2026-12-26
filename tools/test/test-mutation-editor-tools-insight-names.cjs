// tools/test/test-mutation-editor-tools-insight-names.cjs

/**
 * ==============================================================================
 * MODULE: Editor — Names With Special Characters in Messages
 * DESCRIPTION:
 * Runs the real editor page. A name holding a replacement pattern or a message
 * placeholder is shown as written: in the verdict under a trigger and in the
 * message read after a section moves.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openEditor, payload, section, entry } = require('./lib/mutation-editor-tools-page.cjs');

const NAME = 'Cash $& {n}/{total} $1';

// The other entry's trigger and section, in the verdict.
{
	const page = openEditor(payload([section('one', [entry('a$&b', 'x')], { description: NAME })]));
	page.click('.btn-add');
	page.wait(1000);
	page.type('#e-trig', 'a$&b');
	assert.equal(
		page.$('#trig-verdict').textContent,
		page
			.t('editor.hotstrings.verdict_taken')
			.replace('{trigger}', () => 'a$&b')
			.replace('{section}', () => NAME)
	);
}

// A moved section's own name keeps its braces.
{
	const page = openEditor(payload([section('one', [], { description: NAME }), section('two', [])]));
	page.context.moveSection(0, 1);
	assert.equal(
		page.$('#move-status').textContent,
		page
			.t('editor.hotstrings.section_moved')
			.replace('{n}', '2')
			.replace('{total}', '2')
			.replace('{name}', () => NAME)
	);
}

console.log('hotstring editor shows names with special characters as written');

// A trigger holding the message's own placeholder leaves the section its place.
{
	const page = openEditor(payload([section('one', [entry('a%sb', 'x')], { description: NAME })]));
	page.context.ThemeTokens = { color: () => '' };
	page.click('.btn-add');
	page.wait(1000);
	page.type('#e-trig', 'a%sb');
	page.type('#e-out', 'y');
	page.click('[onclick="saveEntry(false)"]');
	const asked = page.$('#confirm-text').textContent;
	assert.ok(asked.includes('a%sb') && asked.includes(NAME), asked);
}
