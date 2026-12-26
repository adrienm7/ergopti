// tools/test/tools-codegen/m-s/menu-section-header.test.cjs

/**
 * ==============================================================================
 * MODULE: Menu Section Header Generator Behaviour
 * DESCRIPTION:
 * codegen-menu-section-header.cjs splits one header format into the text before
 * and after the title, for Lua and AutoHotkey. Fixtures check the two strings
 * each driver ends up holding and the formats it refuses.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const path = require('node:path');
const { load } = require('../helpers/memory-sandbox.cjs');
const { REPO_ROOT, shared } = require('../../../lib/paths.cjs');

const SOURCE = shared('menu', 'data', 'section_header.json');
const LUA = shared('menu', 'engine', '_generated', 'section_header_data.lua');
const AHK = path.join(
	REPO_ROOT,
	`${repoPath('{ergoptia.windows}')}/_generated/menu_section_header.ahk`
);

const generate = (format) =>
	load('menu/codegen-menu-section-header.cjs', {
		files: { [SOURCE]: JSON.stringify({ format }) }
	});

/** What Lua reads in the generated module, or null without an interpreter. */
function luaValues(module) {
	const run = spawnSync(
		'lua',
		['-e', 'local d = load(io.read("a"))(); io.write(d.prefix, "\\0", d.suffix)'],
		{ input: module }
	);
	if (run.error && run.error.code === 'ENOENT') return null;
	assert.equal(run.status, 0, String(run.stderr));
	return run.stdout.toString('utf8').split('\0');
}

test('the text around the title is all that is projected, in both languages', () => {
	const { writes, logs } = generate('— {label} —');
	assert.deepEqual([...writes.keys()], [LUA, AHK]);
	assert.ok(writes.get(LUA).endsWith('\nreturn {\n\tprefix = "— ",\n\tsuffix = " —",\n}\n'));
	assert.ok(writes.get(LUA).startsWith('--- _shared/menu/engine/_generated/'));
	const ahk = writes.get(AHK);
	assert.ok(ahk.startsWith('\uFEFF; _generated/menu_section_header.ahk\n\n'));
	assert.ok(
		ahk.endsWith(
			'#Requires AutoHotkey v2.0\n\n' +
				'global MENU_SECTION_HEADER_PREFIX := "— "\n' +
				'global MENU_SECTION_HEADER_SUFFIX := " —"\n'
		),
		ahk
	);
	assert.deepEqual(logs, ['[OK] Generated shared menu section header format.']);
});

test('a title at either end leaves that side empty', () => {
	const { writes } = generate('{label}');
	assert.ok(writes.get(LUA).includes('prefix = "",\n\tsuffix = "",'));
	assert.ok(writes.get(AHK).includes('PREFIX := ""\n'));
});

test('quotes, backslashes, backticks and control characters survive in Lua', () => {
	for (const [prefix, suffix] of [
		['a"b\\c', "d'e"],
		['\u0001\u001f7', '\t\u007f'],
		['é✦\u2028', '`%$']
	]) {
		const lua = generate(`${prefix}{label}${suffix}`).writes.get(LUA);
		const values = luaValues(lua);
		if (values === null) assert.ok(!/\\u[0-9a-f]{4}/i.test(lua), lua);
		else assert.deepEqual(values, [prefix, suffix]);
	}
});

test('AutoHotkey literals escape the backtick and the quote with a backtick', () => {
	const ahk = generate('a`"{label}"\\b').writes.get(AHK);
	assert.ok(ahk.includes('PREFIX := "a```""\n'), ahk);
	assert.ok(ahk.includes('SUFFIX := "`"\\b"\n'), ahk);
});

test('a format without exactly one {label} is refused before any write', () => {
	for (const format of ['no title', '{label} and {label}']) {
		let writes;
		assert.throws(
			() => ({ writes } = generate(format)),
			/the format holds \{label\} exactly once/,
			format
		);
		assert.equal(writes, undefined);
	}
	for (const format of [undefined, 3, ['{label}']])
		assert.throws(() => generate(format), /section_header\.json: format is a string/);
});

test('a frame spanning two lines is refused', () => {
	for (const format of ['a\n{label}', '{label}\r'])
		assert.throws(() => generate(format), /a section header frame is one line/);
});
