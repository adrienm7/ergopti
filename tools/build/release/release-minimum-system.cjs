// tools/build/release/release-minimum-system.cjs

/**
 * ==============================================================================
 * MODULE: Release Minimum System
 * DESCRIPTION:
 * States the oldest system a release runs on, from the app's declared floors
 * (_shared/updater/data/minimum_system.json), wherever a release says it: its
 * notes, which every installed app reads before it offers or installs that
 * release, its macOS bundle and its Sparkle appcast.
 *
 * WHY THIS EXISTS:
 * A release that raises a floor must not reach a computer below it, or macOS
 * refuses to open what the updater just installed. Sparkle skips an item whose
 * sparkle:minimumSystemVersion is too high, but a feed holding the newest release
 * alone would leave that computer without the updates it can run. `merge` keeps,
 * after the new item, the newest earlier item of each lower minimum.
 *
 * USAGE:  node release-minimum-system.cjs line
 *         Prints the line the release notes carry.
 *         node release-minimum-system.cjs <id>
 *         Prints one floor: macos, webview2 or webkitgtk.
 *         node release-minimum-system.cjs merge <new> <published> <output>
 *         Writes the feed to publish; <published> may not exist yet.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { shared } = require('../../lib/paths.cjs');

// What every release published before the feed stated a minimum runs on.
const UNSTATED_MINIMUM = '11.0';
const ITEM = /[ \t]*<item>[\s\S]*?<\/item>\n?/g;
const MINIMUM = /<sparkle:minimumSystemVersion>\s*([\d.]+)\s*<\/sparkle:minimumSystemVersion>/;

/**
 * Reads the declaration.
 * @return {{label: string, floors: Array<{id: string, name: string, minimum: string}>}}
 */
function declaration() {
	const data = JSON.parse(fs.readFileSync(shared('updater/data/minimum_system.json'), 'utf8'));
	for (const floor of data.floors) {
		if (!/^[A-Za-z0-9]+$/.test(floor.name) || !/^\d+(\.\d+)+$/.test(floor.minimum)) {
			throw new Error(`minimum_system.json declares an unreadable floor: ${JSON.stringify(floor)}`);
		}
	}
	return data;
}

/**
 * The declared floor of one system.
 * @param {string} id macos, webview2 or webkitgtk.
 * @return {string}
 */
function minimumOf(id) {
	const floor = declaration().floors.find((entry) => entry.id === id);
	if (!floor) throw new Error(`minimum_system.json declares no floor « ${id} ».`);
	return floor.minimum;
}

/**
 * The line a release's notes carry.
 * @return {string}
 */
function line() {
	const { label, floors } = declaration();
	return `${label} ${floors.map(({ name, minimum }) => `${name} ${minimum}`).join(', ')}`;
}

/**
 * Orders two dotted versions, missing parts counting as zero.
 * @param {string} a
 * @param {string} b
 * @return {number}
 */
function compare(a, b) {
	const left = a.split('.').map(Number);
	const right = b.split('.').map(Number);
	for (let index = 0; index < Math.max(left.length, right.length); index += 1) {
		const difference = (left[index] ?? 0) - (right[index] ?? 0);
		if (difference !== 0) return difference;
	}
	return 0;
}

/**
 * The feed to publish: the new release's own, followed by the earlier items a
 * system below its minimum can still install, newest first.
 * @param {string} fresh The new release's appcast.
 * @param {string} published The feed it replaces, '' for a first publication.
 * @return {string}
 */
function mergeAppcast(fresh, published) {
	const minimum = (item) => MINIMUM.exec(item)?.[1] ?? UNSTATED_MINIMUM;
	const own = fresh.match(ITEM) ?? [];
	if (own.length === 0) return fresh;
	let lowest = minimum(own[0]);
	const kept = [];
	for (const item of published.match(ITEM) ?? []) {
		if (compare(minimum(item), lowest) >= 0) continue;
		lowest = minimum(item);
		kept.push(item);
	}
	return fresh.replace(own[0], () => own[0] + kept.join(''));
}

if (require.main === module) {
	const [operation, ...args] = process.argv.slice(2);
	if (operation === 'line' && args.length === 0) console.log(line());
	else if (operation === 'merge' && args.length === 3) {
		const [fresh, published, output] = args;
		const previous = fs.existsSync(published) ? fs.readFileSync(published, 'utf8') : '';
		fs.writeFileSync(output, mergeAppcast(fs.readFileSync(fresh, 'utf8'), previous));
	} else if (operation && args.length === 0) console.log(minimumOf(operation));
	else
		throw new Error(
			'Usage: release-minimum-system.cjs line | <id> | merge <new> <published> <output>'
		);
}

module.exports = { compare, declaration, line, mergeAppcast, minimumOf };
