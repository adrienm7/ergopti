// tools/test/mutation/tools/build/release-minimum-system.test.js

/**
 * ==============================================================================
 * MODULE: Release Minimum System Mutation Suite
 * DESCRIPTION:
 * Pins the floor declaration checks, the notes line, the version order, the
 * appcast merge and the command line of the release-minimum-system build script.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { cli, put, refuses, require, source, temporary } from './lib/macos-release.js';

const realRead = fs.readFileSync;
let declared = null;
fs.readFileSync = (file, ...rest) =>
	declared !== null && String(file).endsWith('minimum_system.json')
		? declared
		: realRead(file, ...rest);

const system = require(source('release/release-minimum-system.cjs'));

const floors = (...list) => JSON.stringify({ label: 'L:', floors: list });

test('the line and each floor come from the declaration, in order', (t) => {
	declared = floors(
		{ id: 'a', name: 'A1', minimum: '10.0' },
		{ id: 'b', name: 'Bee', minimum: '1.2.3' }
	);
	t.after(() => (declared = null));
	assert.equal(system.line(), 'L: A1 10.0, Bee 1.2.3');
	assert.equal(system.minimumOf('a'), '10.0');
	assert.equal(system.minimumOf('b'), '1.2.3');
	refuses(() => system.minimumOf('c'), 'minimum_system.json declares no floor « c ».');
});

test('the repository declaration reads as published', () => {
	assert.equal(system.minimumOf('macos'), '11.0');
	assert.equal(system.line(), 'Minimum system: macOS 11.0, WebView2 87.0.664.8, WebKitGTK 2.32');
});

test('an unreadable floor name or minimum is refused', (t) => {
	t.after(() => (declared = null));
	const bad = [
		{ id: 'x', name: '', minimum: '1.0' },
		{ id: 'x', name: 'a b', minimum: '1.0' },
		{ id: 'x', name: ' ab', minimum: '1.0' },
		{ id: 'x', name: 'ab ', minimum: '1.0' },
		{ id: 'x', name: 'a', minimum: '1' },
		{ id: 'x', name: 'a', minimum: 'v1.0' },
		{ id: 'x', name: 'a', minimum: '1.0b' },
		{ id: 'x', name: 'a', minimum: '1.' },
		{ id: 'x', name: 'a', minimum: '1..0' }
	];
	for (const floor of bad) {
		declared = floors(floor);
		refuses(
			() => system.declaration(),
			`minimum_system.json declares an unreadable floor: ${JSON.stringify(floor)}`
		);
	}
	declared = floors({ id: 'x', name: 'Ab', minimum: '10.12' });
	assert.equal(system.declaration().floors[0].minimum, '10.12');
});

test('versions order numerically, missing parts counting as zero', () => {
	assert.equal(system.compare('10.0', '9.0'), 1);
	assert.equal(system.compare('9.0', '10.0'), -1);
	assert.equal(system.compare('11', '11.0.0'), 0);
	assert.equal(system.compare('11.0', '11.0.2'), -2);
	assert.equal(system.compare('11.0.2', '11.0'), 2);
	assert.equal(system.compare('1.5', '1.3'), 2);
	assert.equal(system.compare('2.0', '1.9'), 1);
});

const item = (name, minimum) =>
	`    <item>\n      <title>${name}</title>\n${
		minimum ? `      <sparkle:minimumSystemVersion>${minimum}</sparkle:minimumSystemVersion>\n` : ''
	}    </item>\n`;
const feed = (...items) => `<channel>\n${items.join('')}</channel>\n`;

test('a merge keeps the newest earlier item of each strictly lower minimum', () => {
	const fresh = feed(item('new', '14.0'));
	const published = feed(
		item('same', '14.0'),
		item('higher', '15.0'),
		item('thirteen', '13.0'),
		item('thirteen-old', '13.0'),
		item('unstated', null),
		item('eleven-old', '11.0'),
		item('ten', ' 10.15 ')
	);
	assert.equal(
		system.mergeAppcast(fresh, published),
		feed(
			item('new', '14.0'),
			item('thirteen', '13.0'),
			item('unstated', null),
			item('ten', ' 10.15 ')
		)
	);
});

test('an item without a stated minimum counts as 11.0', () => {
	assert.equal(
		system.mergeAppcast(feed(item('new', null)), feed(item('a', '11.0'), item('b', '10.9'))),
		feed(item('new', null), item('b', '10.9'))
	);
	assert.equal(
		system.mergeAppcast(feed(item('new', '11.1')), feed(item('a', null))),
		feed(item('new', '11.1'), item('a', null))
	);
});

test('a multi-digit minimum is read whole, and dollar signs survive', () => {
	const fresh = feed(item('$& $1', '12.10'));
	assert.equal(
		system.mergeAppcast(fresh, feed(item('old', '12.9'))),
		feed(item('$& $1', '12.10'), item('old', '12.9'))
	);
});

test('a feed without an item is published unchanged, over an empty one too', () => {
	assert.equal(system.mergeAppcast('<channel/>', feed(item('a', '10.0'))), '<channel/>');
	const literal = '<title>undefined</title>';
	assert.equal(system.mergeAppcast(literal, feed(item('a', '10.0'))), literal);
	assert.equal(system.mergeAppcast(feed(item('a', '12.0')), ''), feed(item('a', '12.0')));
});

test('items indented with tabs and without a final newline are still items', () => {
	const fresh = '\t<item><sparkle:minimumSystemVersion>12.0</sparkle:minimumSystemVersion></item>';
	const old = ' \t<item><title>o</title></item>';
	assert.equal(system.mergeAppcast(fresh, `x\n${old}`), fresh + old);
});

test('the command line prints the line and one floor', (t) => {
	const printed = cli(t, 'release/release-minimum-system.cjs', ['line']);
	assert.equal(printed.stdout, `${system.line()}\n`);
	assert.equal(printed.status, 0, printed.stderr);
	const floor = cli(t, 'release/release-minimum-system.cjs', ['webkitgtk']);
	assert.equal(floor.stdout, '2.32\n');
});

test('merge writes the feed, with or without a published one', (t) => {
	const directory = temporary(t);
	const fresh = put(path.join(directory, 'new.xml'), feed(item('n', '12.0')));
	const published = put(path.join(directory, 'old.xml'), feed(item('o', '11.0')));
	const output = path.join(directory, 'out.xml');
	for (const [previous, expected] of [
		[published, feed(item('n', '12.0'), item('o', '11.0'))],
		[path.join(directory, 'absent.xml'), feed(item('n', '12.0'))]
	]) {
		const result = cli(t, 'release/release-minimum-system.cjs', ['merge', fresh, previous, output]);
		assert.equal(result.status, 0, result.stderr);
		assert.equal(result.stdout, '');
		assert.equal(fs.readFileSync(output, 'utf8'), expected);
	}
});

test('any other invocation fails with the usage', (t) => {
	for (const args of [
		[],
		['line', 'x'],
		['merge', 'a', 'b'],
		['x', 'a', 'b', 'c'],
		['macos', 'x'],
		['']
	]) {
		const result = cli(t, 'release/release-minimum-system.cjs', args);
		assert.notEqual(result.status, 0, args.join(' '));
		assert.equal(result.stdout, '');
		assert.match(
			result.stderr,
			/Error: Usage: release-minimum-system\.cjs line \| <id> \| merge <new> <published> <output>/
		);
	}
});
