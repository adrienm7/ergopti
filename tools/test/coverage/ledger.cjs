// tools/test/coverage/ledger.cjs

/**
 * ==============================================================================
 * MODULE: Coverage Ledger
 * DESCRIPTION:
 * Keeps what each check executed of each source, and joins it into what all of
 * them execute.
 *
 * FEATURES & RATIONALE:
 * 1. An entry holds the digest of the source it speaks of: once the source has
 *    another text its places mean nothing, and the entry counts for nothing.
 * 2. Only the checks that exist today are joined, and only those that passed.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { readSource } = require('./sources.cjs');

const FOLDER = '.coverage-cache';
const KINDS = ['lines', 'functions', 'branches'];

const sha = (text) => createHash('sha256').update(text).digest('hex').slice(0, 16);

/** The file that keeps the answer of a check. */
const entryName = (id) => `${id.replace(/[^\w.-]/g, '_')}.json`;

/** The measured sources with their units and digest. */
function sourceTable(root, scope, python) {
	const table = new Map();
	for (const file of [...scope.scripts, ...scope.python]) {
		const text = fs.readFileSync(path.join(root, file), 'utf8');
		const units = python[file] || readSource(text, file).units;
		table.set(file, { units, hash: sha(text) });
	}
	return table;
}

/** The first line of the source a unit is told by. */
const lineOf = (unit) => (Array.isArray(unit) ? unit[0] : unit);

/** What of one source no check executed, by kind. */
function leftOf(units, ran) {
	return Object.fromEntries(
		KINDS.map((kind) => [
			kind,
			units[kind]
				.filter((_, index) => !ran[kind].has(index))
				.map((unit) => ({
					line: lineOf(unit),
					name: kind === 'functions' ? unit[2] : undefined
				}))
		])
	);
}

/**
 * Opens the ledger of a checkout.
 * @param {string} root The checkout.
 * @param {{scripts: string[], python: string[]}} scope The measured sources.
 * @param {Record<string, object>} python The units of the Python ones.
 */
function openLedger(root, scope, python) {
	const folder = path.join(root, FOLDER);
	const table = sourceTable(root, scope, python);
	fs.mkdirSync(folder, { recursive: true });
	return {
		/** Keeps the answer of one check. */
		keep({ id }, { passed, seconds, cut, unseen, ran }) {
			const files = Object.entries(ran).map(([file, found]) => [
				file,
				{ hash: table.get(file).hash, ...found }
			]);
			const entry = { id, passed, seconds, cut, unseen, files: Object.fromEntries(files) };
			fs.writeFileSync(path.join(folder, entryName(id)), JSON.stringify(entry));
		},

		/**
		 * Joins what the checks executed.
		 * @param {{id: string}[]} checks The checks that exist.
		 * @returns {{files: {file: string, all: object, left: object}[], missing: string[], red: string[], cut: string[], unseen: string[]}}
		 */
		measured(checks) {
			const ran = new Map(
				[...table.keys()].map((file) => [
					file,
					Object.fromEntries(KINDS.map((kind) => [kind, new Set()]))
				])
			);
			const known = { missing: [], red: [], cut: [], unseen: [] };
			for (const { id } of checks) {
				const file = path.join(folder, entryName(id));
				if (!fs.existsSync(file)) {
					known.missing.push(id);
					continue;
				}
				const entry = JSON.parse(fs.readFileSync(file, 'utf8'));
				if (entry.cut > 0) known.cut.push(id);
				if (entry.unseen) known.unseen.push(`${id} (${entry.unseen})`);
				if (!entry.passed) {
					known.red.push(id);
					continue;
				}
				for (const [name, found] of Object.entries(entry.files))
					if (table.get(name)?.hash === found.hash)
						for (const kind of KINDS)
							for (const index of found[kind]) ran.get(name)[kind].add(index);
			}
			const files = [...table].map(([file, { units }]) => ({
				file,
				all: Object.fromEntries(KINDS.map((kind) => [kind, units[kind].length])),
				left: leftOf(units, ran.get(file))
			}));
			return { files, ...known };
		}
	};
}

module.exports = { KINDS, openLedger };
