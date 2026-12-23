// tools/lib/quality/cross-file.cjs

/**
 * ==============================================================================
 * MODULE: Cross-File Code Facts
 * DESCRIPTION:
 * Joins the per-file facts of the whole tree into the three counts no file
 * can earn alone: duplicated blocks, membership in an import cycle and
 * exports that no other file names.
 *
 * FEATURES & RATIONALE:
 * 1. Clones: a window of CLONE_TOKENS tokens counts when its hash occurs at
 *    another place (another file, or a non-overlapping place in the same
 *    file); overlapping windows of one file merge into one clone.
 * 2. Cycles: relative JavaScript imports resolve against the files measured;
 *    a Lua module name resolves to the file whose path ends with it, nearest
 *    the requiring file's tree first. Cycles are Tarjan's strongly connected
 *    components, computed iteratively (the require graph overflows recursion).
 * 3. Dead exports: an exported name that no other scanned file spells, HTML,
 *    Svelte, data and driver files included, since any of them may use it.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const LIMITS = require('./limits.cjs');
const { TREES_REL } = require('../paths.cjs');

/** The hash of window k of a file's facts. */
const windowHash = (windows, k) =>
	windows.hashes.slice(k * LIMITS.HASH_CHARS, (k + 1) * LIMITS.HASH_CHARS);

/** Every place each window hash occurs. */
function occurrences(facts) {
	const places = new Map();
	for (const [file, f] of facts)
		f.windows.starts.forEach((start, k) => {
			const hash = windowHash(f.windows, k);
			const list = places.get(hash);
			if (list) list.push([file, start]);
			else places.set(hash, [[file, start]]);
		});
	return places;
}

/** True when place i of a list has a twin elsewhere. */
function hasTwin(list, i) {
	const [file, start] = list[i];
	return list.some(
		([f2, s2], j) => j !== i && (f2 !== file || Math.abs(s2 - start) >= LIMITS.CLONE_TOKENS)
	);
}

/** The number of separate runs a sorted list of window starts covers. */
function runCount(starts) {
	let runs = 0;
	let end = -1;
	for (const s of starts.sort((a, b) => a - b)) {
		if (s > end) runs++;
		end = Math.max(end, s + LIMITS.CLONE_TOKENS);
	}
	return runs;
}

/**
 * Clones per file.
 * @param {Map<string, object>} facts
 * @returns {Map<string, number>}
 */
function clones(facts) {
	const covered = new Map();
	for (const list of occurrences(facts).values()) {
		if (list.length < 2) continue;
		list.forEach(([file, start], i) => {
			if (!hasTwin(list, i)) return;
			if (!covered.has(file)) covered.set(file, []);
			covered.get(file).push(start);
		});
	}
	return new Map([...covered].map(([file, starts]) => [file, runCount(starts)]));
}

/** Resolves a relative JavaScript import to a measured file, or null. */
function resolveJs(from, spec, known) {
	const base = path.posix.normalize(path.posix.join(path.posix.dirname(from), spec));
	const candidates = [
		base,
		`${base}.js`,
		`${base}.cjs`,
		`${base}.mjs`,
		`${base}.ts`,
		`${base}/index.js`
	];
	if (base.endsWith('.js')) candidates.push(base.replace(/\.js$/, '.ts'));
	return candidates.find((c) => known.has(c)) || null;
}

/** Indexes the Lua files by every path suffix, for module-name resolution. */
function luaSuffixIndex(files) {
	const index = new Map();
	for (const file of files) {
		if (!file.endsWith('.lua')) continue;
		const parts = file.split('/');
		for (let k = 0; k < parts.length; k++) {
			const key = parts.slice(k).join('/');
			if (!index.has(key)) index.set(key, []);
			index.get(key).push(file);
		}
	}
	return index;
}

/**
 * The tree a file belongs to: a driver or the shared tree of the application,
 * wherever they sit, else the package (`packages/<group>/<name>`).
 * @param {string} file Repository path.
 * @returns {string} The tree's path, with a trailing slash.
 */
function treeOf(file) {
	const depth = file.startsWith(`${TREES_REL}/`) ? TREES_REL.split('/').length + 1 : 3;
	return `${file.split('/').slice(0, depth).join('/')}/`;
}

/** Resolves a Lua module name to a measured file, nearest the requiring tree first. */
function resolveLua(from, spec, index) {
	const stem = spec.replace(/\./g, '/');
	const matches = [...(index.get(`${stem}.lua`) || []), ...(index.get(`${stem}/init.lua`) || [])];
	if (!matches.length) return null;
	const root = treeOf(from);
	const near = matches.filter((m) => m.startsWith(root));
	return (near.length ? near : matches).sort((a, b) => a.length - b.length)[0];
}

/**
 * The import graph of the measured files. A Lua name is resolved from where a
 * file runs: a package file runs from its module mount, which is not measured,
 * so without its place every import across the mount would vanish from the graph.
 * @param {Map<string, object>} facts The measured files.
 * @param {Map<string, string>} [places] Each mounted file's mount path.
 * @returns {Map<string, string[]>} File to the files it imports.
 */
function importGraph(facts, places = new Map()) {
	const known = new Set(facts.keys());
	const placeOf = (file) => places.get(file) ?? file;
	const fileAt = new Map([...known].map((file) => [placeOf(file), file]));
	const lua = luaSuffixIndex(new Set(fileAt.keys()));
	const resolve = (file, spec) => fileAt.get(resolveLua(placeOf(file), spec, lua));
	const graph = new Map();
	for (const [file, f] of facts) {
		const edges = f.imports
			.map((spec) => (f.lang === 'js' ? resolveJs(file, spec, known) : resolve(file, spec)))
			.filter((target) => target && target !== file);
		graph.set(file, edges);
	}
	return graph;
}

/**
 * The nodes on a cycle: members of a strongly connected component of more
 * than one node (Tarjan, iterative).
 * @param {Map<string, string[]>} graph
 * @returns {Set<string>}
 */
function cycleMembers(graph) {
	const state = {
		index: 0,
		idx: new Map(),
		low: new Map(),
		stack: [],
		onStack: new Set(),
		members: new Set()
	};
	for (const v of graph.keys()) if (!state.idx.has(v)) strongConnect(graph, v, state);
	return state.members;
}

function discover(state, v) {
	state.idx.set(v, state.index);
	state.low.set(v, state.index);
	state.index++;
	state.stack.push(v);
	state.onStack.add(v);
}

function closeComponent(state, node) {
	const component = [];
	let w;
	do {
		w = state.stack.pop();
		state.onStack.delete(w);
		component.push(w);
	} while (w !== node);
	if (component.length > 1) for (const m of component) state.members.add(m);
}

function strongConnect(graph, root, state) {
	const work = [[root, 0]];
	discover(state, root);
	while (work.length) {
		const frame = work[work.length - 1];
		const [node, i] = frame;
		const edges = graph.get(node) || [];
		if (i < edges.length) {
			frame[1]++;
			const w = edges[i];
			if (!state.idx.has(w)) {
				discover(state, w);
				work.push([w, 0]);
			} else if (state.onStack.has(w))
				state.low.set(node, Math.min(state.low.get(node), state.idx.get(w)));
			continue;
		}
		work.pop();
		if (work.length) {
			const parent = work[work.length - 1][0];
			state.low.set(parent, Math.min(state.low.get(parent), state.low.get(node)));
		}
		if (state.low.get(node) === state.idx.get(node)) closeComponent(state, node);
	}
}

/**
 * Dead exports per file: exported names no other file spells.
 * @param {Map<string, object>} facts
 * @param {Map<string, Iterable<string>>} wordsByFile
 * @returns {Map<string, number>}
 */
function deadExports(facts, wordsByFile) {
	// The one file that spells a word, or null once a second one does.
	const spelledBy = new Map();
	for (const [file, words] of wordsByFile)
		for (const w of words) {
			const by = spelledBy.get(w);
			if (by === undefined) spelledBy.set(w, file);
			else if (by !== file) spelledBy.set(w, null);
		}
	const out = new Map();
	for (const [file, f] of facts) {
		const dead = [...new Set(f.exports)].filter((name) => {
			const by = spelledBy.get(name);
			return by === undefined || by === file;
		}).length;
		if (dead) out.set(file, dead);
	}
	return out;
}

module.exports = { clones, importGraph, cycleMembers, deadExports };
