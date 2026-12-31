// tools/mutation/ahk-once.cjs

/**
 * ==============================================================================
 * MODULE: What Runs Once A Process
 * DESCRIPTION:
 * Finds the tests of the code a « static » value runs: AutoHotkey computes it the
 * first time its function is entered, so among the tests of one process only the
 * first enters what the value calls.
 *
 * FEATURES & RATIONALE:
 * 1. Alone, every test entering the owner of such a value would compute it. The
 *    coverage says which functions each value entered, and those then count as
 *    entered by every test of the owner.
 * 2. What a value enters is a fact of the code, not of a test: one test file
 *    entering the owner tells it, so a coverage kept from before this was noted
 *    is completed by a few files and never measured again as a whole.
 * 3. The owner can be outside the sources of the module: it is then measured with
 *    them, or nothing would say which tests enter it.
 * ==============================================================================
 */

'use strict';

const { isMember } = require('./ahk-kill-state.cjs');
const { expressionEnd, functionAt, listFunctions } = require('./ahk-syntax.cjs');
const { tokenize } = require('./tokens.cjs');

const STATIC = /^static$/i;

/**
 * The « name := value » parts of the declaration whose word stands at an index, as token
 * ranges. It is inside a function, so a token follows it and every bracket is closed.
 */
function declaredValues(tokens, index) {
	const found = [];
	let name = index + 1;
	// A bare « static » makes every variable of its function static: the next line is no part of it.
	let more = tokens[name].line === tokens[index].line;
	while (more) {
		const assigned = tokens[name + 1].text === ':=';
		const first = assigned ? name + 2 : name;
		const last = expressionEnd(tokens, first);
		if (assigned) found.push({ first, last });
		more = tokens[last + 1].text === ',';
		name = last + 2;
	}
	return found;
}

/**
 * Lists the static values inside the functions of a source that call something.
 * @param {string} source File text.
 * @param {object[]} functions Its functions, from listFunctions.
 * @returns {{owner: number, start: number, end: number, names: string[], direct: string[]}[]} The
 *   ordinal of the function around each value, its place, the names it uses, in lower case,
 *   and those that are no member of another.
 */
function onceValues(source, functions) {
	const tokens = tokenize(source, 'ahk');
	return tokens.flatMap((token, index) => {
		if (token.type !== 'name' || !STATIC.test(token.text)) return [];
		const owner = functions.indexOf(functionAt(functions, token.start));
		if (owner === -1) return [];
		return declaredValues(tokens, index)
			.filter(({ first }) => tokens[first].type !== 'section')
			.map(({ first, last }) => ({ first, last, held: tokens.slice(first, last + 1) }))
			.filter(({ held }) => held.some(({ text }) => text === '('))
			.map(({ first, last, held }) => {
				const named = held.filter(({ type }) => type === 'name');
				const lower = (list) => list.map(({ text }) => text.toLowerCase());
				return {
					owner,
					start: tokens[first].start,
					end: tokens[last].end,
					names: lower(named),
					direct: lower(named.filter((token) => !isMember(tokens, tokens.indexOf(token))))
				};
			});
	});
}

/** The names of the functions and classes a source defines, in lower case. */
function definedNames(source, functions) {
	const classes = [...source.matchAll(/^\s*class\s+(\w+)/gim)].map(([, name]) => name);
	return new Set(
		[...functions.map(({ name }) => name), ...classes].map((name) => name.toLowerCase())
	);
}

/** The sources of the driver among its files: neither its tests nor what others wrote. */
const driverSources = (files) =>
	files.filter((file) => file.endsWith('.ahk') && !/\/(?:tests|vendor)\//.test(file));

/**
 * Finds, among the other sources of the driver, those with a static value that runs code of a
 * module. A member says too little to count: many objects have a « Call » or a « Close ».
 * @param {Map<string, string>} others The text of each source; one of the module, or a copy
 *   of it, is none of the others.
 * @param {string[]} module The texts of the module.
 * @returns {string[]} The files to measure with the module.
 */
function ownersBeyond(others, module) {
	const defined = new Set(
		module.flatMap((source) => [...definedNames(source, listFunctions(source))])
	);
	return [...others]
		.filter(([, source]) => !module.includes(source))
		.filter(([, source]) =>
			onceValues(source, listFunctions(source)).some(({ direct }) =>
				direct.some((name) => defined.has(name))
			)
		)
		.map(([file]) => file);
}

/**
 * The edits that make each static value say when it starts and when it is computed.
 * @param {object[]} values From onceValues.
 * @param {number[]} ids The numbers the functions of the source report.
 * @param {string} receiver The function they are told to, absent from a child script.
 */
function onceEdits(values, ids, receiver) {
	const told = (owner, step) => `IsSet(${receiver}) ? ${receiver}(${ids[owner]}, ${step}) : 0`;
	return values.flatMap(({ owner, start, end }) => [
		{ at: start, text: `[${told(owner, 1)}, (` },
		// On a line of its own: a comment may end the value's.
		{ at: end, text: `\n), ${told(owner, -1)}][2]` }
	]);
}

/** Adds the numbers of some sets to those of the same keys. */
function addAll(into, more) {
	for (const [key, numbers] of more) into.set(key, new Set([...(into.get(key) || []), ...numbers]));
}

/** Every function reached from one through what the static values enter. */
function closure(id, enters) {
	const found = new Set();
	const visit = (from) => {
		for (const to of enters.get(from) || []) {
			if (found.has(to)) continue;
			found.add(to);
			visit(to);
		}
	};
	visit(id);
	return found;
}

/** What the static values of the measured sources enter, kept for one state of both ends. */
class OnceCredit {
	/**
	 * @param {{get: Function, set: Function}} cache Where it is kept between runs.
	 * @param {object[]} sources Every measured source: file, hash, source, functions and ids.
	 * @param {object[]} wanted Those whose mutants are judged now.
	 */
	constructor(cache, sources, wanted) {
		Object.assign(this, { cache, sources, wanted });
		const names = new Set(
			wanted.flatMap(({ source, functions }) => [...definedNames(source, functions)])
		);
		this.owners = sources
			.map((from) => ({ from, values: onceValues(from.source, from.functions) }))
			.map((entry) => ({
				...entry,
				ordinals: [...new Set(entry.values.map(({ owner }) => owner))]
			}));
		// A source that names nothing of the wanted ones has nothing to tell of them.
		this.relevant = this.owners.filter(
			({ from, values }) =>
				wanted.includes(from) || values.some((value) => value.names.some((name) => names.has(name)))
		);
	}

	key(from, to) {
		return `once:${from.file}:${from.hash}:${to.file}:${to.hash}`;
	}

	/** Keeps what one run noted: the numbers entered while each owner computed its values. */
	keep(noted) {
		for (const { from, ordinals } of this.owners) {
			const seen = ordinals.filter((ordinal) => noted.has(from.ids[ordinal]));
			for (const to of this.sources) {
				const kept = { ...this.cache.get(this.key(from, to)) };
				const before = JSON.stringify(kept);
				for (const ordinal of seen) {
					const entered = to.ids.flatMap((id, at) =>
						noted.get(from.ids[ordinal]).has(id) ? [at] : []
					);
					kept[ordinal] = [...new Set([...(kept[ordinal] || []), ...entered])];
				}
				if (JSON.stringify(kept) !== before) this.cache.set(this.key(from, to), kept);
			}
		}
	}

	/**
	 * The test files to run so that each static value they compute says what it enters: for each
	 * owner nothing is known of, one that enters it and was measured before this was noted.
	 * @param {string[]} files The test files.
	 * @param {(file: string, source: object) => object} kept What is kept of a file for a source.
	 */
	telling(files, kept) {
		const chosen = new Set();
		for (const { from, ordinals } of this.relevant)
			for (const ordinal of ordinals) {
				const silent = this.wanted.filter((to) => !this.cache.get(this.key(from, to))?.[ordinal]);
				const entering = files.filter(
					(file) =>
						silent.some((to) => !kept(file, to).told) &&
						kept(file, from).reached.some(([, entered]) => entered.includes(ordinal))
				);
				if (entering.length > 0 && !entering.some((file) => chosen.has(file)))
					chosen.add(entering[0]);
			}
		return [...chosen];
	}

	/**
	 * Counts, as entered by every test of an owner, what its values enter.
	 * @param {Map<number, object[]>} tests The tests entering each function; completed in place.
	 * @returns {Map<number, Set<object>>} The tests added to each function.
	 */
	credit(tests) {
		const enters = new Map();
		for (const { from, ordinals } of this.relevant)
			for (const ordinal of ordinals) {
				const entered = this.wanted.flatMap((to) =>
					(this.cache.get(this.key(from, to))?.[ordinal] || []).map((at) => to.ids[at])
				);
				enters.set(from.ids[ordinal], entered);
			}
		const measured = new Map([...tests].map(([id, list]) => [id, [...list]]));
		const added = new Map();
		for (const owner of enters.keys())
			for (const id of closure(owner, enters)) {
				const own = new Set(tests.get(id));
				const more = (measured.get(owner) || []).filter((test) => !own.has(test));
				tests.set(id, [...own, ...more]);
				added.set(id, new Set([...(added.get(id) || []), ...more]));
			}
		return added;
	}
}

module.exports = { addAll, driverSources, OnceCredit, onceEdits, onceValues, ownersBeyond };
