// src/kept_reads.cjs

/**
 * ==============================================================================
 * MODULE: Kept Reads
 * DESCRIPTION:
 * Keeps beside the results of a commit which files each unit opened to get them, so that
 * a later commit asks exactly what a unit depends on.
 *
 * FEATURES & RATIONALE:
 * 1. A file of its own: only a commit that is judged has its reads loaded, and they weigh
 *    far more than the results.
 * 2. Paths are written once and named by their place: a thousand units read mostly the
 *    same files.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');

/** Reads what a file keeps; another host's, or a broken one, keeps nothing. */
function load(file, key) {
	const empty = { key, paths: [], gates: {} };
	let kept;
	try {
		kept = JSON.parse(fs.readFileSync(file));
	} catch (error) {
		if (error.code === 'ENOENT' || error instanceof SyntaxError) return empty;
		throw error;
	}
	return JSON.stringify(kept?.key) === JSON.stringify(key) ? kept : empty;
}

/**
 * Keeps the files some units opened, in place of what was kept of the same units.
 * @param {string} file
 * @param {object} key What the results are bound to: the commit and the host.
 * @param {string} gate
 * @param {Map<string, Iterable<string>>} reads Files by unit.
 */
function keepReads(file, key, gate, reads) {
	const kept = load(file, key);
	const places = new Map(kept.paths.map((name, place) => [name, place]));
	const placeOf = (name) => {
		if (!places.has(name)) places.set(name, places.size);
		return places.get(name);
	};
	const units = { ...kept.gates[gate] };
	for (const [unit, files] of reads) units[unit] = Array.from(files, placeOf);
	const text = JSON.stringify({
		key,
		paths: [...places.keys()],
		gates: { ...kept.gates, [gate]: units }
	});
	const temporary = `${file}.${process.pid}.tmp`;
	fs.writeFileSync(temporary, text);
	fs.renameSync(temporary, file);
}

/**
 * What the units of a commit opened.
 * @param {string} file
 * @param {object} key
 * @returns {(gate: string, unit: string) => Set<string>|null} Null when nothing is known.
 */
function openReads(file, key) {
	const { paths, gates } = load(file, key);
	return (gate, unit) => {
		const places = Object.hasOwn(gates, gate) && gates[gate][unit];
		return places ? new Set(places.map((place) => paths[place])) : null;
	};
}

module.exports = { keepReads, openReads };
