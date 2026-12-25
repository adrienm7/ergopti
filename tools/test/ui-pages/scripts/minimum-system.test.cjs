// tools/test/ui-pages/scripts/minimum-system.test.cjs

/**
 * ==============================================================================
 * MODULE: Release Minimum System Behaviour Test
 * DESCRIPTION:
 * Runs the real minimum_system.js: line parsing, version comparison and the sentence.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const context = vm.createContext(withMutant({}));
vm.runInContext(fs.readFileSync(shared('ui/minimum_system.js'), 'utf8'), context);
const port = context.ReleaseMinimumSystem;
const plain = (value) => JSON.parse(JSON.stringify(value));
const parse = (text) => plain(port.parse(text));

const one = { macOS: '12.3' };
for (const prefix of ['', 'Notes\n', 'Notes\r', '<p>', '&lt;p&gt;']) {
	assert.deepEqual(parse(`${prefix}Minimum system: macOS 12.3`), one, JSON.stringify(prefix));
}
for (const tail of ['\n', '\r', '<br>', '&amp;']) {
	assert.deepEqual(
		parse(`Minimum system: macOS 12.3${tail}, Windows 10`),
		one,
		`the line stops at ${JSON.stringify(tail)}`
	);
}
assert.deepEqual(parse('The line Minimum system: macOS 12 is quoted'), {});
assert.deepEqual(parse('no line at all'), {});
assert.deepEqual(parse('Minimum system:'), {});
assert.deepEqual(parse(null), {});
assert.deepEqual(parse(undefined), {});
assert.deepEqual(parse({ toString: () => 'Minimum system: macOS 12' }), {}, 'text only');
assert.deepEqual(parse('Minimum system:macOS 9'), { macOS: '9' });
assert.deepEqual(parse('Minimum system:   Windows 10  ,  macOS 11.0  '), {
	Windows: '10',
	macOS: '11.0'
});
assert.deepEqual(parse('Minimum system: macOS 12\\.3\\.1'), { macOS: '12.3.1' });
assert.deepEqual(parse('Minimum system: garbage, Ubuntu2 22.04'), { Ubuntu2: '22.04' });
for (const entry of [
	'Mac OS 12',
	'-macOS 12',
	'macOS 12 beta',
	'macOS 12x',
	'macOS  12',
	'macOS .1'
]) {
	assert.deepEqual(parse(`Minimum system: ${entry}`), {}, entry);
}

const refusal = (current, minimum, name = 'macOS') =>
	plain(port.refusal(`Minimum system: macOS ${minimum}`, { name, version: current }));

for (const [current, minimum, below] of [
	['11', '12', true],
	['12', '11', false],
	['12', '12', false],
	['9', '12', true],
	['12', '9', false],
	['12', '12.1', true],
	['12.1', '12', false],
	['12.0', '12', false],
	['12', '12.0', false],
	['12.0', '12.1', true],
	['12.2', '12.10', true],
	['13.0', '12.9', false],
	['11.9.9', '12', true],
	['10.0.19045', '10.0.22000', true]
]) {
	assert.deepEqual(
		refusal(current, minimum),
		below ? { name: 'macOS', minimum, current } : null,
		`${current} against ${minimum}`
	);
}

const notes = 'Minimum system: macOS 13';
for (const system of [
	null,
	undefined,
	{ name: 'macOS' },
	{ name: 'macOS', version: 11 },
	{ name: 'macOS', version: '' },
	{ name: 'macOS', version: 'v11' },
	{ name: 'macOS', version: '11-beta' },
	{ name: 'macOS', version: 'abc' },
	{ name: 'Windows', version: '1' },
	{ name: 'constructor', version: '1' }
]) {
	assert.equal(port.refusal(notes, system), null, JSON.stringify(system));
}

const release = { tag_name: 'v2.0', body: notes };
const template = '{tag} needs {requirement}; {tag}: {requirement}.';
assert.equal(
	port.sentence(template, release, { name: 'macOS', version: '12' }),
	'v2.0 needs macOS 13; v2.0: macOS 13.'
);
assert.equal(port.sentence(template, release, { name: 'macOS', version: '13' }), '');
assert.equal(port.sentence(template, release, null), '');

console.log('[OK] minimum_system: line, entries, comparison and sentence.');
