// tools/mutation/uncovered-tests.cjs

/**
 * ==============================================================================
 * MODULE: Tests A Mutation Configuration Leaves Out
 * DESCRIPTION:
 * Tells whether the « tests » of a configuration cover what it mutates. A test
 * that moves beside its module leaves a glob that still names files, just no
 * longer the right ones: the mutants it killed then survive, or read as equivalent.
 *
 * FEATURES & RATIONALE:
 * 1. A configuration is at fault for a package whose own tests it leaves out to
 *    the last one, and for a source when every test that names it is left out.
 *    Leaving out some is a choice: a large package is shared between lots.
 * 2. blind-sources.cjs warns of the second at the start of a run, by the last two
 *    parts of a name. This one refuses, so it only takes what is certain: it names a
 *    source as a test loads it, by its place in a driver, and wants the module in the
 *    name of a test left out. « core/text/engine/json » is not the « engine/json » of the metrics, and
 *    « data/keys » alone is nobody's.
 * 3. Every test is read once for all the configurations.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { runnerPath } = require('../lib/drivers/driver-tests.cjs');
const { rel } = require('../lib/repo-paths.cjs');

// The tree of each lane's driver.
const LANES = {
	linux: `${rel('ergoptia.linux')}/`,
	macos: `${rel('ergoptia.macos')}/`,
	windows: `${rel('ergoptia.windows')}/`
};
const TREES = [`${rel('ergoptia.shared')}/`, ...Object.values(LANES)];
const TEST = /\/test_[^/]+\.(?:lua|ahk)$/;
const SOURCE = /\.(?:lua|ahk)$/;
const PACKAGE = /^packages\/[^/]+\/[^/]+(?=\/src\/)/;
// `a.b.c`, `a/b/c.lua` or `..\a\b.ahk`.
const NAMES = /[\w-]+(?:[./\\]+[\w-]+)+/g;
const ENDING = /(?:\/init)?\/(?:lua|ahk)$/;

/** A name, whatever parts it, as the module before its last two parts and these two. */
function readName(name, modules) {
	const parts = name
		.replace(/[./\\]+/g, '/')
		.replace(ENDING, '')
		.split('/');
	return {
		short: parts.slice(-2).join('/'),
		module: parts.slice(0, -2).findLast((part) => modules.has(part))
	};
}

/** The path a file of a driver has in its tree, or undefined. */
function placeOf(file) {
	const tree = TREES.find((root) => file.startsWith(root));
	return tree && file.slice(tree.length);
}

/**
 * Reads the unit tests of the drivers, once for all the configurations.
 * @param {string[]} files The files of the repository.
 * @param {(file: string) => string} read Gives the text of one.
 * @returns {object} What uncoveredTests() asks.
 */
function readTests(files, read) {
	const sources = files.filter((file) => SOURCE.test(file));
	const placed = Map.groupBy(
		sources.filter((file) => placeOf(file)),
		(file) => path.posix.basename(file)
	);
	const modules = new Set([...placed.values()].flat().map((file) => placeOf(file).split('/')[0]));
	const lanes = Object.entries(LANES).map(([lane, tree]) => {
		const suite = `${tree}tests/unit/`;
		const tests = sources.filter((file) => TEST.test(file) && runnerPath(file).startsWith(suite));
		const naming = tests.flatMap((file) =>
			[...new Set(read(file).match(NAMES))].map((name) => ({ file, ...readName(name, modules) }))
		);
		return { lane, tests, naming: Map.groupBy(naming, ({ short }) => short) };
	});
	// A package source is loaded from its mounts, which hold its bytes under its file name.
	const placesOf = (source) =>
		placeOf(source)
			? [source]
			: (placed.get(path.posix.basename(source)) ?? []).filter(
					(mount) => read(mount) === read(source)
				);
	return { sources, lanes, placesOf, modules };
}

/**
 * What one configuration leaves out.
 * @param {{targets: {lane: string, mutate: Function, tests: Function}[]}} config From config.cjs.
 * @param {object} known What readTests() gave.
 * @returns {string[]} One line per package or source without any of its tests.
 */
function uncoveredTests({ targets }, { sources, lanes, placesOf, modules }) {
	return lanes.flatMap(({ lane, tests, naming }) => {
		const own = targets.filter((target) => target.lane === lane);
		if (own.length === 0) return [];
		const selected = (file) => own.some((target) => target.tests(file));
		const mutated = sources.filter((file) => own.some((target) => target.mutate(file)));
		const packages = new Set(mutated.map((file) => file.match(PACKAGE)?.[0]).filter(Boolean));
		const lines = [];
		for (const folder of packages) {
			const beside = tests.filter((file) => file.startsWith(`${folder}/tests/`));
			if (beside.length > 0 && !beside.some(selected))
				lines.push(`${lane}: none of the ${beside.length} tests of ${folder} is selected`);
		}
		for (const source of mutated) {
			const named = placesOf(source).flatMap((place) => {
				const [module] = placeOf(place).split('/');
				return (naming.get(readName(place, modules).short) ?? [])
					.filter((name) => (name.module ?? module) === module)
					.map((name) => ({ file: name.file, sure: name.module === module }));
			});
			const sure = named.find((name) => name.sure);
			if (sure && !named.some(({ file }) => selected(file)))
				lines.push(`${lane}: no selected test names ${source}, as ${sure.file} does`);
		}
		return lines;
	});
}

module.exports = { readTests, uncoveredTests };
