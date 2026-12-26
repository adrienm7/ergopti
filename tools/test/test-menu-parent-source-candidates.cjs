// tools/test/test-menu-parent-source-candidates.cjs

/**
 * ==============================================================================
 * MODULE: The Altered Texts Of The Menu Parent Gate
 * DESCRIPTION:
 * The gate proves its readers by handing them altered copies of the shared
 * module and of the driver. An alteration that changes less than it says (a
 * block never closed, a statement erased instead of replaced) lets a blind
 * reader pass, so this records what the readers are handed and which words of
 * theirs the gate takes for a refusal.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const {
	checkParentSource,
	SHARED_PATH,
	IMPORT
} = require('../lib/menu/menu-parent-source-gate.cjs');

const SHARED = fs.readFileSync(SHARED_PATH, 'utf8');
const READER = 'local function read_source(renderer, platform, section)';
const PORT = 'local function debug_dense(value, records)';
const DRIVER = [
	IMPORT,
	...[
		[PORT, 'return ParentSource.dense(value, records)'],
		[
			'local function debug_source(renderer, platform)',
			'return ParentSource.read(renderer, platform, "debug")'
		],
		[
			'local function debug_parent_unchanged(parent, fields)',
			'return ParentSource.unchanged(parent, fields)'
		]
	].flatMap(([signature, statement]) => [signature, `\t${statement}`, 'end'])
].join('\n');

/** Permissive readers that keep every text they are handed. */
function recording(refusal) {
	const owners = [];
	const statements = [];
	const altered = (source, signature) =>
		source.startsWith('if false then\n') ||
		source.includes(`-- ${signature}`) ||
		source.split(signature).length === 3;
	return {
		owners,
		statements,
		ownerBody(source, signature) {
			assert.equal(typeof source, 'string', 'the readers are handed text');
			owners.push(source);
			if (altered(source, signature)) throw new Error(refusal);
			const start = source.indexOf(signature) + signature.length;
			return source.slice(start, source.indexOf('\nend', start));
		},
		hasStatement(source, statement) {
			statements.push(source);
			const lines = source.split('\n').map((line) => line.trim());
			return (
				lines.includes(statement) &&
				!source.startsWith('if false then\n') &&
				!source.includes('Foreign.')
			);
		}
	};
}

const gate = recording('physical native Debug owner');
checkParentSource(gate, 'debug', 'Debug', DRIVER, 'debug');

for (const source of [SHARED, DRIVER]) {
	assert.ok(gate.owners.includes(`if false then\n${source}\nend`), 'a closed condition');
}
assert.ok(gate.statements.includes(`if false then\n${DRIVER}\nend`), 'a conditional import');
assert.ok(gate.owners.includes(`${SHARED}\n${READER}\nend\n`), 'a whole second definition');
assert.ok(gate.owners.includes(`${DRIVER}\n${PORT}\nend\n`), 'a whole second port');
assert.ok(
	gate.statements.some((text) => text.includes('return nil\n') && !text.includes('local fields')),
	'a withdrawn statement is replaced by another one'
);
assert.ok(
	gate.statements.some((text) => text.trim() === 'return nil'),
	'a withdrawn port returns nothing'
);
assert.ok(
	gate.statements.some(
		(text) => text.trim() === 'return Foreign.ParentSource.dense(value, records)'
	),
	'the foreign receiver keeps the module name'
);

// A refusal counts only in the words of the gate's own physical owner.
for (const refusal of ['Debug owner', 'physical native Debug helper', 'owner'])
	assert.throws(
		() => checkParentSource(recording(refusal), 'debug', 'Debug', DRIVER, 'debug'),
		(error) => error.code === 'ERR_ASSERTION' && error.actual.message === refusal,
		refusal
	);

console.log('menu parent source candidates: ok');
