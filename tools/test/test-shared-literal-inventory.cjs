// tools/test/test-shared-literal-inventory.cjs

/**
 * ==============================================================================
 * MODULE: Shared Literal Inventory Ratchet (Rule A)
 * DESCRIPTION:
 * Holds the hand-typed values the drivers declare instead of reading them
 * from common (durations, sizes and limits, colors, file and enum names,
 * bare timer delays) and the Lua logic macOS and Linux both carry, to the
 * named ledger shared-literal-inventory-ledger.json ({docs}/design/
 * structure-plan.md, Rule A). The measurement is
 * {tools}/audit/shared-literal-inventory.cjs.
 *
 * Names, not counts: each admitted copy is its constant (or timer call, or
 * Lua table) name within its driver and kind, so a file move or an edit
 * around it does not churn the ledger, a new hand-typed copy fails by name
 * with its file and line, and a migrated copy fails until its entry goes
 * (`--update-baseline`, which only ever drops entries). A bare count let a
 * migration and a new copy cancel out and named neither.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const Inventory = require('../audit/shared-literal-inventory.cjs');
const { compareKnownDebt, readJsonLedger, withOrdinals } = require('./lib/known-debt.cjs');

const LEDGER_FILE = path.join(__dirname, 'shared-literal-inventory-ledger.json');

// Sections held empty for good: no ledger update or structure step may fill
// them. A Lua function the macOS and Linux drivers both carry lives once in
// common (maintainer decision of 2026-12-07, {docs.memory}/maintainer-decisions.md).
const EMPTY_FOREVER = ['macos+linux.lua_function'];

const SECTION_REASONS = {
	cross_driver_names:
		'A constant name two or three drivers each declare, measured when Rule A was written; it moves to common once.',
	cross_driver_divergent:
		'A constant name the drivers declare with different values, measured when Rule A was written; reconcile it, then share it.'
};

/** The reason a new section of the measurement gets when the runner writes it. */
function reasonOf(section) {
	if (SECTION_REASONS[section]) return SECTION_REASONS[section];
	const [tree, kind] = section.split('.');
	return `A hand-typed ${kind} the ${tree} tree declares instead of reading it from common, measured when Rule A was written.`;
}

/**
 * Names every offender of the inventory, per ledger section.
 * @param {object} inventory The result of Inventory.inventory().
 * @returns {Record<string, Array<{id: string, where: string}>>} Offenders per
 *   "tree.kind" section (and the two cross-driver sections), in scan order;
 *   ids repeat-ranked (" #2") within a section.
 */
function offenders(inventory) {
	const raw = {};
	const add = (section, id, where) => (raw[section] ||= []).push({ id, where });
	for (const item of inventory.items)
		add(`${item.tree}.${item.kind}`, item.name, `${item.file}:${item.line}`);
	for (const duplicate of inventory.duplicates) {
		const where = duplicate.decls.map((d) => `${d.file}:${d.line}`).join(', ');
		add('cross_driver_names', duplicate.name, where);
		if (duplicate.divergent) add('cross_driver_divergent', duplicate.name, where);
	}
	const out = {};
	for (const [section, list] of Object.entries(raw)) {
		const ids = withOrdinals(list.map((entry) => entry.id));
		out[section] = list.map((entry, index) => ({ id: ids[index], where: entry.where }));
	}
	return out;
}

/** Writes the measurement as the ledger, every empty section kept explicit. */
function writeLedger(ledger, found) {
	const out = { _comment: ledger._comment };
	for (const section of [...new Set([...Object.keys(found), ...Object.keys(ledger)])].sort()) {
		if (section.startsWith('_')) continue;
		out[section] = {
			reason: ledger[section]?.reason ?? reasonOf(section),
			entries: (found[section] || []).map((entry) => entry.id)
		};
	}
	fs.writeFileSync(LEDGER_FILE, JSON.stringify(out, null, '\t') + '\n', 'utf8');
	// The format gate holds the ledger like any other tracked JSON.
	require('../lint/format.cjs').prettierWrite([LEDGER_FILE]);
}

/** The classifiers recognise what the inventory is about, and nothing else. */
function selfTest() {
	const v = (rhs) => Inventory.valueOf(rhs);
	assert.equal(Inventory.kindOf('RETRY_DELAY_MS', v('250')), 'duration');
	assert.equal(Inventory.kindOf('MAX_ENTRIES', v('64')), 'limit');
	assert.equal(Inventory.kindOf('ACCENT', v('"#1A2B3C"')), 'color');
	assert.equal(Inventory.kindOf('CONFIG_FILE', v('"config.toml"')), 'path_name');
	assert.equal(Inventory.kindOf('REASON_BUSY', v('"busy"')), 'enum_name');
	assert.equal(
		Inventory.kindOf('GREETING', v('"Hello, world"')),
		null,
		"a sentence is the i18n gate's, not this one"
	);
	assert.equal(Inventory.valueOf('compute(1)'), null, 'a computed value is not a literal');
	// Two copies of one name in one driver are two entries, and a cross-driver
	// duplicate names every declaration.
	const named = offenders({
		items: [
			{ tree: 'linux', kind: 'limit', name: 'MAX_ROWS', file: 'linux/a.lua', line: 3 },
			{ tree: 'linux', kind: 'limit', name: 'MAX_ROWS', file: 'linux/b.lua', line: 9 }
		],
		duplicates: [
			{
				name: 'MAX_ROWS',
				divergent: false,
				decls: [
					{ file: 'linux/a.lua', line: 3 },
					{ file: 'macos/a.lua', line: 4 }
				]
			}
		]
	});
	assert.deepEqual(
		named['linux.limit'].map((entry) => entry.id),
		['MAX_ROWS', 'MAX_ROWS #2']
	);
	assert.deepEqual(named.cross_driver_names, [
		{ id: 'MAX_ROWS', where: 'linux/a.lua:3, macos/a.lua:4' }
	]);
	assert.equal(named.cross_driver_divergent, undefined);
}

function main() {
	selfTest();
	const inventory = Inventory.inventory();
	assert.ok(inventory.files > 1000, `the scan read only ${inventory.files} driver files`);
	const found = offenders(inventory);
	const ledger = JSON.parse(fs.readFileSync(LEDGER_FILE, 'utf8'));
	for (const section of EMPTY_FOREVER) {
		assert.deepEqual(ledger[section]?.entries, [], `${section} must stay in the ledger, empty`);
		for (const entry of found[section] || []) {
			console.error(
				`\x1b[31m[ERROR] ${section}: ${entry.id} (${entry.where}): a Lua function both Lua drivers carry belongs in common (node ${repoPath('{tools}')}/audit/shared-literal-inventory.cjs --write lists it).\x1b[0m`
			);
			process.exitCode = 1;
		}
	}
	if (process.exitCode) return;

	const added = [];
	const fixed = [];
	const sections = [...new Set([...Object.keys(found), ...Object.keys(ledger)])]
		.filter((section) => !section.startsWith('_'))
		.sort();
	for (const section of sections) {
		const admitted = ledger[section] ? readJsonLedger(LEDGER_FILE, section) : {};
		const list = found[section] || [];
		const where = new Map(list.map((entry) => [entry.id, entry.where]));
		const result = compareKnownDebt(
			list.map((entry) => entry.id),
			admitted
		);
		for (const id of result.added) added.push(`${section}: new ${id} (${where.get(id)})`);
		for (const id of result.fixed) fixed.push(`${section}: ${id} is gone`);
	}

	if (process.argv.includes('--update-baseline')) {
		// The structure phase 2 runner only: a step that brings two drivers'
		// copies of one function to the same spelling exposes a duplicate the
		// tree already had. The rise moves the ledger and is named in the
		// step's commit, one [RISE] line each, never taken silently.
		if (
			added.length > 0 &&
			process.argv.includes('--allow-rise') &&
			process.env.ERGOPTI_STRUCTURE_PHASE === '2'
		) {
			writeLedger(ledger, found);
			for (const line of added) console.log(`[RISE] Rule A ${line}`);
			return;
		}
		if (added.length > 0) {
			console.error(
				'[ERROR] refusing to add to the shared literal ledger:\n    - ' + added.join('\n    - ')
			);
			process.exit(1);
		}
		writeLedger(ledger, found);
		console.log(`[OK] shared literal ledger: ${fixed.length} entr(ies) dropped.`);
		return;
	}
	if (added.length > 0 || fixed.length > 0) {
		console.error('\x1b[31m[ERROR] shared literal inventory (Rule A):\x1b[0m');
		for (const line of [...added, ...fixed]) console.error('    - ' + line);
		if (added.length > 0)
			console.error(
				repoPath(
					'    Read the value from its shared home ({docs}/design/structure-plan.md, Rule A) instead of typing it.'
				)
			);
		if (fixed.length > 0)
			console.error(
				repoPath(
					'    Drop the entries of copies that are gone: node {tools.test}/test-shared-literal-inventory.cjs --update-baseline'
				)
			);
		process.exit(1);
	}
	console.log(
		`\x1b[32m[OK] shared literal inventory (Rule A): ${inventory.items.length} item(s), every one named in the ledger.\x1b[0m`
	);
}

main();
