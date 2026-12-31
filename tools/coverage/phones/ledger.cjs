// tools/coverage/phones/ledger.cjs

/**
 * ==============================================================================
 * MODULE: Phone Coverage Ledger
 * DESCRIPTION:
 * Holds what no test runs of each file of a phone: the places kept with a reason,
 * and how many are left without one. Android (jacoco.cjs) and iOS (llvm.cjs) bring
 * their measure in one form, so both are judged here.
 *
 * FEATURES & RATIONALE:
 * 1. A count per file, never a share: a percentage lets a long file gain a line no
 *    test runs. A file the ledger does not name admits nothing.
 * 2. The ledger only shrinks; nothing here can raise a count.
 * 3. A reason names its place by its text, so an edit elsewhere in the file moves
 *    nothing. One whose place is gone, or now runs, is refused: the list says what
 *    is true today.
 * 4. Only the kind `timing` may run or not, for what hangs on the clock or on the
 *    order of two threads.
 * ==============================================================================
 */

'use strict';

/**
 * `unreachable`: no input gets there today. `device`: only a real phone or its emulator does.
 * `timing`: a test runs it or not from one run to the next.
 */
const KINDS = ['unreachable', 'device', 'timing'];
const LEDGER_FILE = 'coverage.json';
const REASONS_FILE = 'coverage-reasons.json';

/**
 * The places of a file no test runs.
 * @param {{line: number, whole: boolean, missed: number}[]} unrun Each line with something unrun,
 *   in order: the whole of it, or that many of its branches.
 * @param {(from: number, to: number) => boolean} follow Whether two unrun lines are one block.
 * @param {string} text The file.
 * @returns {{at: string, line: number, lines: number, missed: number}[]} The text of each, where it
 *   starts, how many whole lines it holds and how many branches.
 */
function places(unrun, follow, text) {
	const written = text.split('\n');
	const all = [];
	let last = null;
	for (const { line, whole, missed } of unrun) {
		const code = written[line - 1].trim();
		if (whole && last?.whole && follow(last.end, line)) {
			last.place.at += ` ${code}`;
			last.place.lines += 1;
			last.place.missed += missed;
			last.end = line;
			continue;
		}
		const place = { at: code, line, lines: whole ? 1 : 0, missed };
		all.push(place);
		last = { whole, end: line, place };
	}
	return all;
}

/** Whether a reason speaks of this place. */
function names(reason, place, kind) {
	if (reason.at !== place.at) return false;
	const missed = reason.missed || 0;
	return kind === 'timing' ? place.missed <= missed || place.lines > 0 : missed === place.missed;
}

/** Refuses a list of reasons that cannot be read. */
function checkReasons({ reasons, files }) {
	for (const [id, { kind, why }] of Object.entries(reasons)) {
		if (!KINDS.includes(kind)) throw new Error(`reason ${id}: no kind "${kind}"`);
		if (!why) throw new Error(`reason ${id} says nothing`);
		if (!Object.values(files).some((list) => list.some((one) => one.why === id)))
			throw new Error(`reason ${id} is used nowhere`);
	}
	for (const [file, list] of Object.entries(files))
		for (const { at, why } of list)
			if (!reasons[why]) throw new Error(`${file}: "${at}" has the unknown reason "${why}"`);
}

/**
 * Parts the places by whether a reason names them.
 * @param {Record<string, object[]>} found places() by file.
 * @param {{reasons: object, files: Record<string, {at: string, missed?: number, why: string}[]>}} list
 * @returns {{open: Record<string, object[]>, explained: object[], stale: object[]}}
 */
function explain(found, list) {
	checkReasons(list);
	const kindOf = (reason) => list.reasons[reason.why].kind;
	const open = {};
	const explained = [];
	const stale = [];
	for (const file of new Set([...Object.keys(found), ...Object.keys(list.files)])) {
		const left = [...(list.files[file] || [])];
		for (const place of found[file] || []) {
			const at = left.findIndex((reason) => names(reason, place, kindOf(reason)));
			if (at < 0) (open[file] ??= []).push(place);
			else explained.push({ file, kind: kindOf(left.splice(at, 1)[0]), ...place });
		}
		for (const reason of left)
			if (kindOf(reason) !== 'timing' || !found[file]) stale.push({ file, ...reason });
	}
	return { open, explained, stale };
}

/** How many lines and branches some places hold. */
function count(list = []) {
	const sum = (key) => list.reduce((total, place) => total + place[key], 0);
	return { lines: sum('lines'), branches: sum('missed') };
}

const nothing = ({ lines, branches }) => lines + branches === 0;

/**
 * What a measure has against the ledger, in words.
 * @param {{open: object, stale: object[]}} judged explain().
 * @param {Record<string, {lines: number, branches: number}>} admitted
 * @returns {string[]} Nothing when no file got worse and every reason still holds.
 */
function problems({ open, stale }, admitted) {
	const worse = Object.entries(open).flatMap(([file, list]) => {
		const now = count(list);
		const most = admitted[file] || { lines: 0, branches: 0 };
		if (now.lines <= most.lines && now.branches <= most.branches) return [];
		return [
			`${file}: no test runs ${now.lines} lines and ${now.branches} branches, ` +
				`${most.lines} and ${most.branches} admitted`,
			...list.map(({ line, at, missed }) => `  ${line}: ${at}${missed ? ` (${missed})` : ''}`)
		];
	});
	return [
		...worse,
		...stale.map(({ file, at, why }) => `${file}: the reason "${why}" names what is gone: ${at}`)
	];
}

/** The ledger after a measure: never more than it admits, and no file with nothing left. */
function shrunk({ open }, admitted) {
	const files = {};
	for (const file of Object.keys(admitted).sort()) {
		const now = count(open[file]);
		const kept = Object.fromEntries(
			Object.entries(now).map(([key, value]) => [key, Math.min(value, admitted[file][key])])
		);
		if (!nothing(kept)) files[file] = kept;
	}
	return files;
}

/** One line about the places kept, and one about those left. */
function summary({ open, explained }) {
	const of = (kind) => explained.filter((place) => place.kind === kind).length;
	const left = count(Object.values(open).flat());
	return (
		`${explained.length} places kept with a reason: ${of('unreachable')} no input reaches, ` +
		`${of('device')} only a phone runs, ${of('timing')} hang on the moment.\n` +
		`Left without one: ${left.lines} lines and ${left.branches} branches in ${Object.keys(open).length} files.`
	);
}

module.exports = {
	KINDS,
	LEDGER_FILE,
	REASONS_FILE,
	count,
	explain,
	places,
	problems,
	shrunk,
	summary
};
