// tools/test/test-menu-selected-group.cjs

/**
 * ==============================================================================
 * MODULE: The Selected Group Proof Of One Native Owner
 * DESCRIPTION:
 * A group drawn one at a time is credited when its real AutoHotkey owner builds
 * it, hands it on and consumes it, once each and in that order. One planted
 * owner, then one change at a time, each refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { publishesSelectedMenuGroup } = require('../lib/menu-shared-delegation.cjs');

const ROW = { type: 'group', id: 'g' };
const CALL = 'MenuRenderer_GroupRow("s", "g", Menu)';
const HANDOFF = 'Rows.Push(Row)';
const CONSUMER = 'Draw(Rows)';
const PROOF = {
	row: ROW,
	owner_signature: 'Build(Menu) {',
	call: `Row := ${CALL}`,
	handoff: HANDOFF,
	consumer: CONSUMER
};
const BODY = [`Row := ${CALL}`, HANDOFF, CONSUMER];
const owner = (lines = BODY, head = PROOF.owner_signature) =>
	[head, ...lines.map((line) => `\t${line}`), '}'].join('\n');

/** Judges one source and proof, changed from the accepted ones. */
function judge({ source = owner(), extension = '.ahk', proof = {}, definition, whole } = {}) {
	const given = whole === undefined ? { ...PROOF, ...proof } : whole;
	return publishesSelectedMenuGroup(
		source,
		extension,
		's',
		definition === undefined ? [given?.row] : definition,
		given
	);
}
const accepted = (changes, why) => assert.equal(judge(changes), true, why);
const refused = (changes, why) => assert.equal(judge(changes), false, why);

// ==============================
// ======= 1/ The proof =======
// ==============================

accepted({}, 'the planted owner');
refused({ extension: '.lua' }, 'an AutoHotkey owner only');
refused({ whole: null, definition: [ROW] }, 'no proof');
for (const definition of [null, [], [ROW, ROW], { 0: ROW, length: 1 }, [{ ...ROW, id: 'h' }]])
	refused({ definition }, JSON.stringify(definition));
for (const row of [{ ...ROW, type: 'command' }, { type: 'group' }, { ...ROW, id: '' }, undefined])
	refused({ proof: { row } }, JSON.stringify(row));
const unnamed = {
	row: { ...ROW, id: '' },
	call: `Row := ${CALL.replace('"g"', '""')}`
};
refused({ source: owner([unnamed.call, HANDOFF, CONSUMER]), proof: unnamed }, 'an unnamed group');
refused({ proof: { row: { ...ROW, id: 3 } } }, 'a numbered group');

/** The owner and its proof with the row built by another expression. */
const built = (call) => ({
	source: owner([`Row := ${call}`, HANDOFF, CONSUMER]),
	proof: { call: `Row := ${call}` }
});
for (const call of [
	'("s", "g", Menu)',
	'Other("s", "g", Menu)',
	'MenuRenderer_GroupRow["s", "g", Menu]',
	'MenuRenderer_GroupRow(s, "g", Menu)',
	'MenuRenderer_GroupRow("t", "g", Menu)',
	'MenuRenderer_GroupRow("s" . "g", Menu)',
	'MenuRenderer_GroupRow("s", g, Menu)',
	'MenuRenderer_GroupRow("s", "h", Menu)'
])
	refused(built(call), call);
accepted(
	{ source: owner([CALL, HANDOFF, CONSUMER]), proof: { call: CALL } },
	'the call opens both the proof and the body'
);

// A proof is read as AutoHotkey too: its comments are no tokens.
for (const [key, text] of [
	['owner_signature', `${PROOF.owner_signature} ; opens`],
	['call', PROOF.call.replace('("s"', '( ; the section\n"s"')],
	['handoff', `${HANDOFF} ; handed on`]
])
	accepted({ proof: { [key]: text } }, `a comment in the ${key}`);
refused(
	{ source: owner([...BODY, `n--, ${HANDOFF}`]) },
	'a decrement opens no comment in the owner'
);

// ==============================
// ======= 2/ The owner =======
// ==============================

accepted({ source: `\n${owner()}` }, 'after an empty first line');
accepted({ source: `; note\n${owner()}\n; end` }, 'between comments');
accepted({ source: `X := 1\n${owner()}` }, 'under another statement');
accepted({ source: owner(['if Menu {', 'Log("}")', 'Log("}")', '}', ...BODY]) }, 'nested braces');
for (const [source, why] of [
	[owner(BODY, `x := ${PROOF.owner_signature}`), 'the signature does not start its line'],
	[`} ${owner()}`, 'a brace before it on the line'],
	[`${owner()}\n${owner()}`, 'two owners'],
	[owner([]), 'an empty body'],
	[owner(BODY, 'Other(Menu) {'), 'no owner'],
	[owner().slice(0, -1), 'an unclosed body'],
	[owner(BODY.map((line) => `; ${line}`)), 'commented statements'],
	[owner(BODY.map((line) => `x := '${line.replaceAll('"', '""')}'`)), 'quoted statements'],
	[owner().replace('("s", "g"', "('s', 'g'"), 'strings spelled otherwise']
])
	refused({ source }, why);
refused(
	{ source: owner([CALL, HANDOFF, CONSUMER]), proof: { call: `{ ${CALL}` } },
	"the signature's brace is not part of the body"
);

// ==============================
// ======= 3/ Once each, in order =======
// ==============================

for (const statement of BODY) {
	refused({ source: owner(BODY.filter((line) => line !== statement)) }, `without ${statement}`);
	refused({ source: owner([...BODY, statement]) }, `twice ${statement}`);
}
refused({ source: owner([BODY[1], BODY[0], BODY[2]]) }, 'handed on before it is built');
refused({ source: owner([BODY[0], BODY[2], BODY[1]]) }, 'consumed before it is handed on');
refused({ proof: { consumer: HANDOFF } }, 'one statement cannot be both');
for (const receiver of ['x.', 'x:'])
	refused({ source: owner([BODY[0], HANDOFF, `${receiver}${CONSUMER}`]) }, receiver);

// ==============================
// ======= 4/ The comment masker it borrows =======
// ==============================

const GATE = path.join(__dirname, 'test-ahk-loop-capture.cjs');
const gate = fs.readFileSync(GATE, 'utf8');
const start = gate.indexOf('function codeLines(src) {');
const masker = gate.slice(start, gate.indexOf('/**', start));
/** The verdict with another text served as the loop gate. */
function servedBy(text) {
	const { readFileSync } = fs;
	fs.readFileSync = (file, ...rest) =>
		path.resolve(String(file)) === GATE ? text : readFileSync.call(fs, file, ...rest);
	try {
		return judge();
	} finally {
		fs.readFileSync = readFileSync;
	}
}
assert.equal(servedBy(`${masker}/** next */\n`), true, 'the masker opens the file');
assert.equal(servedBy(`'use strict';\n${masker}\n\n`), false, 'no doc comment ends the masker');
assert.equal(servedBy(gate.replace('function codeLines(', 'function other(')), false, 'renamed');

console.log('menu selected group: ok');
