// tools/lib/module-graph.cjs

/**
 * ==============================================================================
 * MODULE: Module Dependency Graph
 * DESCRIPTION:
 * Derives the dependency graph of the repository's modules (the module.json
 * registry) from their source: a JavaScript, TypeScript or Svelte file of
 * module A that imports `@ergopti/<b>` or a relative path inside module B
 * makes the edge A -> B, and so does an `@ergopti/<b>` entry of A's
 * package.json dependencies. docs/architecture.svg draws it
 * (gen-architecture-svg.cjs) and test-module-graph.cjs refuses its cycles and
 * its forbidden edges (engineering platform item 5).
 *
 * FEATURES & RATIONALE:
 * 1. Derived, never kept by hand: the nodes are the registry, the edges the
 *    imports, so a new module or import shows up without editing a list.
 * 2. Each edge keeps its evidence (the first file and specifier), so a
 *    refusal names the line to change.
 * 3. The forbidden edges are written once here with their reason: a package
 *    never reads an app (apps assemble packages, never the reverse), and a
 *    nested catalog is data its engine reads, so it imports no module.
 * 4. Pure: buildGraph() takes the registry, the file list and a reader, so
 *    the gate proves cycles and forbidden edges on planted graphs.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { NPM_SCOPE } = require('./modules.cjs');

/** The source files whose imports make edges. */
const SOURCE = /\.(?:c?js|mjs|ts|svelte)$/;

/** require('x'), import('x'), import ... from 'x', import 'x'. */
const SPECIFIER = /(?:\brequire\(\s*|\bimport\s*\(\s*|\bfrom\s+|\bimport\s+)['"]([^'"\n]+)['"]/g;

/** The dependency fields of a package.json that make edges. */
const DEPENDENCY_FIELDS = Object.freeze([
	'dependencies',
	'devDependencies',
	'peerDependencies',
	'optionalDependencies'
]);

/** Edges no module may have, by the kinds of their ends. */
const FORBIDDEN = Object.freeze([
	Object.freeze({
		from: 'package',
		to: 'app',
		reason: 'a package never reads an app: apps assemble packages, never the reverse'
	}),
	Object.freeze({
		from: 'catalog',
		to: '*',
		reason: 'a catalog is data its engine reads, so it imports no module'
	})
]);

/**
 * Finds the module that owns a repository path: the deepest module folder
 * holding it, so a nested catalog owns its own files.
 * @param {{dir: string}[]} byDepth The modules, deepest folder first.
 * @param {string} rel A repository-relative path.
 * @returns {object|null} The owning module.
 */
function ownerOf(byDepth, rel) {
	return byDepth.find((m) => rel === m.dir || rel.startsWith(`${m.dir}/`)) || null;
}

/**
 * Builds the graph.
 * @param {{name: string, kind: string, dir: string, packageName: string}[]} registry The modules.
 * @param {string[]} files The repository files.
 * @param {(rel: string) => string} read Reads a repository file.
 * @returns {{nodes: object[], edges: {from: string, to: string, file: string, spec: string}[]}} The graph.
 */
function buildGraph(registry, files, read) {
	const byDepth = [...registry].sort((a, b) => b.dir.length - a.dir.length);
	const byPackage = new Map(registry.map((m) => [m.packageName, m]));
	const edges = new Map();
	const add = (from, to, file, spec) => {
		if (!to || to === from) return;
		const key = `${from.name}\0${to.name}`;
		if (!edges.has(key)) edges.set(key, { from: from.name, to: to.name, file, spec });
	};
	const scoped = (spec) => byPackage.get(spec.split('/').slice(0, 2).join('/'));
	for (const rel of [...files].sort()) {
		const from = ownerOf(byDepth, rel);
		if (!from) continue;
		if (rel === `${from.dir}/package.json`) {
			const manifest = JSON.parse(read(rel));
			for (const field of DEPENDENCY_FIELDS)
				for (const name of Object.keys(manifest[field] || {}))
					add(from, byPackage.get(name), rel, name);
			continue;
		}
		if (!SOURCE.test(rel)) continue;
		for (const [, spec] of read(rel).matchAll(SPECIFIER)) {
			if (spec.startsWith(`${NPM_SCOPE}/`)) add(from, scoped(spec), rel, spec);
			else if (spec.startsWith('.'))
				add(
					from,
					ownerOf(byDepth, path.posix.normalize(path.posix.join(path.posix.dirname(rel), spec))),
					rel,
					spec
				);
		}
	}
	const nodes = [...registry].sort((a, b) => a.name.localeCompare(b.name));
	return {
		nodes,
		edges: [...edges.values()].sort(
			(a, b) => a.from.localeCompare(b.from) || a.to.localeCompare(b.to)
		)
	};
}

/**
 * Finds every cycle as a strongly connected component of two or more
 * modules (Tarjan), each listed in name order.
 * @param {{nodes: {name: string}[], edges: {from: string, to: string}[]}} graph The graph.
 * @returns {string[][]} The cycles.
 */
function findCycles(graph) {
	const next = new Map(graph.nodes.map((n) => [n.name, []]));
	for (const e of graph.edges) next.get(e.from).push(e.to);
	let counter = 0;
	const index = new Map();
	const low = new Map();
	const stack = [];
	const onStack = new Set();
	const cycles = [];
	const visit = (name) => {
		index.set(name, counter);
		low.set(name, counter);
		counter++;
		stack.push(name);
		onStack.add(name);
		for (const to of next.get(name)) {
			if (!index.has(to)) {
				visit(to);
				low.set(name, Math.min(low.get(name), low.get(to)));
			} else if (onStack.has(to)) low.set(name, Math.min(low.get(name), index.get(to)));
		}
		if (low.get(name) !== index.get(name)) return;
		const component = [];
		let member;
		do {
			member = stack.pop();
			onStack.delete(member);
			component.push(member);
		} while (member !== name);
		if (component.length > 1) cycles.push(component.sort());
	};
	for (const n of graph.nodes) if (!index.has(n.name)) visit(n.name);
	return cycles.sort((a, b) => a[0].localeCompare(b[0]));
}

/**
 * Lists the edges a FORBIDDEN rule refuses.
 * @param {{nodes: {name: string, kind: string}[], edges: object[]}} graph The graph.
 * @returns {{edge: object, reason: string}[]} The refused edges.
 */
function forbiddenEdges(graph) {
	const kind = new Map(graph.nodes.map((n) => [n.name, n.kind]));
	const refused = [];
	for (const edge of graph.edges) {
		const rule = FORBIDDEN.find(
			(r) => r.from === kind.get(edge.from) && (r.to === '*' || r.to === kind.get(edge.to))
		);
		if (rule) refused.push({ edge, reason: rule.reason });
	}
	return refused;
}

module.exports = Object.freeze({ FORBIDDEN, buildGraph, findCycles, forbiddenEdges, ownerOf });
