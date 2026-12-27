// tools/test/test-mutation-import-adapters-a-names.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Unknown Name Tests
 * DESCRIPTION:
 * A macro naming a key, a filter or a modifier that does not exist is listed
 * as lost and the rest of the file imports, even when that name is one every
 * JavaScript object answers to (« constructor »): a plain lookup table used to
 * accept it, then stop the whole import or type a function's source.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read, outcomes } = require('./support/mutation-import-adapters-a.cjs');

const json = (value) => JSON.stringify(value);
const xml = (text) => text.replace(/&/g, '&amp;').replace(/</g, '&lt;');
const plist = (body) =>
	'<plist version="1.0"><dict><key>snippets</key><array>' +
	`<dict><key>abbreviation</key><string>bad</string><key>plainText</key><string>${body}</string></dict>` +
	'<dict><key>abbreviation</key><string>ok</string><key>plainText</key><string>Ok</string></dict>' +
	'</array></dict></plist>';

/** One export per format: a snippet `bad` holding the body, and a snippet `ok`. */
const EXPORTS = {
	alfred: (body) => ({
		'a.json': json({ alfredsnippet: { keyword: 'bad', snippet: body } }),
		'b.json': json({ alfredsnippet: { keyword: 'ok', snippet: 'Ok' } })
	}),
	beeftext: (body) => ({
		'a.json': json({
			combos: [
				{ keyword: 'bad', snippet: body },
				{ keyword: 'ok', snippet: 'Ok' }
			]
		})
	}),
	breevy: (body) => ({
		'a.bvy': `<Breevy><a a="bad" e="${xml(body)}"/><a a="ok" e="Ok"/></Breevy>`
	}),
	circut: (body) => ({
		'a.json': json({
			circuts: [
				{ trigger: 'bad', expandedText: body },
				{ trigger: 'ok', expandedText: 'Ok' }
			]
		})
	}),
	raycast: (body) => ({
		'a.json': json([
			{ name: 'n', keyword: 'bad', text: body },
			{ name: 'n', keyword: 'ok', text: 'Ok' }
		])
	}),
	rockettypist: (body) => ({ 'a.rtfolder': plist(body) }),
	textblaze: (body) => ({
		'a.json': json([
			{ shortcut: 'bad', text: body },
			{ shortcut: 'ok', text: 'Ok' }
		])
	}),
	textexpander: (body) => ({
		'a.csv': `bad,${body}\nok,Ok\n`
	})
};

const CASES = [
	['alfred', '{clipboard.constructor}'],
	['beeftext', '#{key:constructor}'],
	['breevy', '%(Key constructor)'],
	['breevy', '%(constructor)'],
	['circut', '{clipboard:constructor}'],
	['raycast', '{clipboard | constructor}'],
	['rockettypist', '%specialKey:value=constructor:specialKey%'],
	['textblaze', '{key: constructor}'],
	['textexpander', '%key:constructor%']
];

for (const [format, body] of CASES) {
	const got = outcomes(read(format, 'export', EXPORTS[format](body)));
	assert.deepEqual(
		got,
		{ bad: `lost unsupported_variable ${body}`, ok: 'Ok' },
		`${format} ${body}`
	);
}

console.log('Import adapters: a name no table holds is listed as lost.');
