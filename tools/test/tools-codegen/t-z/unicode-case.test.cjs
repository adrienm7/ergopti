// tools/test/tools-codegen/t-z/unicode-case.test.cjs

/**
 * ==============================================================================
 * MODULE: Unicode Case Codegen Behaviour
 * DESCRIPTION:
 * Runs a copy of codegen-unicode-case.cjs in a temporary tree, loads the Lua
 * table with LuaJIT and reads the AutoHotkey map back. The expected values are
 * Unicode facts; completeness is checked against the runtime's own case data.
 * The runtime guards are driven by preloading a doctored runtime.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { spawnSync } = require('node:child_process');
const { sandbox, withSandbox } = require('../helpers/script-tree-apps.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/hotstrings/codegen-unicode-case.cjs`;
const FOLD = `${repoPath('{tools.codegen}')}/unicode/CaseFolding-17.0.0.txt`;
const LUA = `${repoPath('{ergoptia.shared}')}/core/text/_generated/unicode_case_data.lua`;
const AHK = `${repoPath('{ergoptia.windows}')}/_generated/unicode_title.ahk`;
const COPY = [SCRIPT, FOLD];
// The Windows _generated folder is committed; the script does not create it.
const FILES = { [`${AHK}.keep`]: '' };

// ==========================================
// ==========================================
// ======= 1/ One generation ================
// ==========================================
// ==========================================

let generated;

/** Runs the generator once and loads both outputs. */
function outputs() {
	if (generated) return generated;
	const box = sandbox({ copy: COPY, files: FILES });
	try {
		const result = box.run(SCRIPT);
		assert.equal(result.status, 0, result.stderr);
		// One line per entry, code points in hex, so no escaping is involved.
		box.write(
			'dump.lua',
			`local function hex(s)
	return (s:gsub(".", function(c) return string.format("%02x", c:byte()) end))
end
local data = dofile(arg[1])
for name, rows in pairs(data) do
	if type(rows) == "table" then
		for from, to in pairs(rows) do
			io.write(name, " ", hex(from), " ", to == true and "-" or hex(to), "\\n")
		end
	else
		io.write(name, " ", hex(rows), " =\\n")
	end
end`
		);
		const lua = spawnSync('luajit', [box.path('dump.lua'), box.path(LUA)], {
			encoding: 'utf8',
			maxBuffer: 1 << 26
		});
		assert.equal(lua.status, 0, lua.stderr);
		const tables = {};
		const text = (hex) => Buffer.from(hex, 'hex').toString('utf8');
		for (const line of lua.stdout.trim().split('\n')) {
			const [name, from, to] = line.split(' ');
			if (to === '=') tables[name] = text(from);
			else (tables[name] ||= new Map()).set(text(from), to === '-' ? true : text(to));
		}
		generated = { tables, ahk: box.read(AHK), lua: box.read(LUA), stdout: result.stdout };
		return generated;
	} finally {
		box.remove();
	}
}

/** Every Unicode scalar value the predicate accepts. */
function scalars(accepts) {
	const out = [];
	for (let code = 0; code <= 0x10ffff; code++) {
		if (code >= 0xd800 && code <= 0xdfff) continue;
		const character = String.fromCodePoint(code);
		if (accepts(character)) out.push(character);
	}
	return out;
}

/**
 * Compares two large sets by their differences only: an assertion diff of
 * thousands of entries takes minutes to print.
 */
function assertSameMembers(actual, expected, label) {
	const have = new Set(actual);
	const want = new Set(expected);
	const missing = [...want].filter((value) => !have.has(value)).slice(0, 5);
	const extra = [...have].filter((value) => !want.has(value)).slice(0, 5);
	assert.deepEqual(
		{ missing, extra, size: have.size },
		{ missing: [], extra: [], size: want.size },
		label
	);
}

// ==========================================
// ==========================================
// ======= 2/ Lua table =====================
// ==========================================
// ==========================================

test('upper and lower hold every character whose case changes, and only those', () => {
	const { upper, lower } = outputs().tables;
	assertSameMembers(
		upper.keys(),
		scalars((c) => c.toUpperCase() !== c),
		'upper'
	);
	assertSameMembers(
		lower.keys(),
		scalars((c) => c.toLowerCase() !== c),
		'lower'
	);
	for (const [from, to] of upper) assert.equal(to, from.toUpperCase());
	for (const [from, to] of lower) assert.equal(to, from.toLowerCase());
	assert.equal(upper.get('é'), 'É');
	assert.equal(upper.get('ß'), 'SS');
	assert.equal(upper.get('ﬁ'), 'FI');
	assert.equal(lower.get('À'), 'à');
	assert.equal(upper.has('1'), false);
});

test('title case uses the dedicated title letters and capitalises only the first one', () => {
	const { title, upper } = outputs().tables;
	const expected = {
		a: 'A',
		é: 'É',
		ß: 'Ss',
		ﬁ: 'Fi',
		ﬄ: 'Ffl',
		ǆ: 'ǅ',
		Ǆ: undefined,
		ǉ: 'ǈ',
		ǈ: undefined,
		ǌ: 'ǋ',
		ǳ: 'ǲ'
	};
	for (const [from, to] of Object.entries(expected)) assert.equal(title.get(from), to, from);
	// Only characters with an uppercase form can have a title form.
	for (const from of title.keys()) assert.ok(upper.has(from), from);
	for (const [from, to] of title) assert.notEqual(from, to);
});

test('simple folding takes statuses C and S, never the full or Turkic ones', () => {
	const fold = outputs().tables.simple_fold;
	assert.equal(fold.get('A'), 'a');
	// Status C: the Kelvin sign folds to k.
	assert.equal(fold.get('K'), 'k');
	// Status S for capital sharp s, whose F mapping is "ss".
	assert.equal(fold.get('ẞ'), 'ß');
	// I has a C mapping to i; the T mapping (dotless i) is not taken.
	assert.equal(fold.get('I'), 'i');
	// İ has only F and T mappings; ß only F.
	assert.equal(fold.has('İ'), false);
	assert.equal(fold.has('ß'), false);
	for (const to of fold.values()) assert.equal([...to].length, 1);
});

test('the character classes hold exactly their Unicode properties', () => {
	const { boundary, word_separator, case_ignorable, cased } = outputs().tables;
	const classes = [
		[boundary, /^[\p{White_Space}\p{P}]$/u],
		[word_separator, /^[\p{White_Space}\p{Pd}]$/u],
		[case_ignorable, /^\p{Case_Ignorable}$/u],
		[cased, /^\p{Cased}$/u]
	];
	for (const [set, property] of classes) {
		assertSameMembers(
			set.keys(),
			scalars((c) => property.test(c)),
			String(property)
		);
		assert.ok([...set.values()].every((value) => value === true));
	}
	// Quote, backslash and control characters survive the Lua literal.
	for (const c of ['"', '\\', '\t', '\n', ' ', '.']) assert.equal(boundary.get(c), true, c);
	assert.equal(word_separator.has('-'), true);
	assert.equal(word_separator.has('.'), false);
});

test('the Lua file declares its Unicode version and tells how to refresh it', () => {
	const { tables, lua } = outputs();
	assert.equal(tables.unicode_version, '17.0');
	assert.ok(lua.startsWith('--- common/core/text/_generated/unicode_case_data.lua\n'));
	assert.ok(lua.includes('run `npm run codegen:unicode-case` to refresh'));
	assert.ok(lua.endsWith('\t},\n}\n'));
	assert.ok(lua.includes('["\\009"] = true'));
});

// ==========================================
// ==========================================
// ======= 3/ AutoHotkey map ================
// ==========================================
// ==========================================

test('AutoHotkey receives exactly the title forms StrUpper cannot give', () => {
	const { ahk, tables } = outputs();
	assert.ok(ahk.startsWith('﻿; _generated/unicode_title.ahk\n'));
	const map = ahk.match(
		/\nUnicodeTitleExceptions\(\) \{\n\tstatic Data := Map\(\n([\s\S]*?)\n\t\)\n\treturn Data\n\}\n$/
	);
	assert.ok(map, 'the function returns one static map');
	const lines = map[1].split('\n');
	const pairs = lines.map((line, index) => {
		const comma = index < lines.length - 1 ? ',' : '';
		const match = line.match(new RegExp(`^\\t\\t"([^"\`]+)", "([^"\`]+)"${comma}$`, 'u'));
		assert.ok(match, `map line ${index}: ${line}`);
		return [match[1], match[2]];
	});
	const expected = [...tables.title].filter(([from, to]) => to !== from.toUpperCase());
	assertSameMembers(pairs.map(String), expected.map(String), 'exceptions');
	const exceptions = new Map(pairs);
	assert.equal(exceptions.get('ǆ'), 'ǅ');
	assert.equal(exceptions.get('ß'), 'Ss');
	assert.equal(exceptions.has('a'), false);
});

test('the run reports both files and the size of each table', () => {
	const { stdout, tables } = outputs();
	assert.ok(stdout.includes(`wrote ${LUA}\n`));
	assert.ok(stdout.includes(`wrote ${AHK}\n`));
	assert.ok(
		stdout.includes(
			`[OK] Unicode 17.0: ${tables.upper.size} upper, ${tables.lower.size} lower, ` +
				`${tables.title.size} title mappings, ${tables.boundary.size} word boundaries, ` +
				`${tables.word_separator.size} title-case word separators, ` +
				`${tables.case_ignorable.size} case-ignorable characters, ` +
				`${tables.cased.size} cased characters.`
		),
		stdout
	);
});

// ==========================================
// ==========================================
// ======= 4/ Guards ========================
// ==========================================
// ==========================================

test('a case-folding source that was altered is refused before anything is written', () => {
	withSandbox({ copy: COPY, files: FILES }, (box) => {
		fs.appendFileSync(box.path(FOLD), '# edited\n');
		const result = box.run(SCRIPT);
		assert.notEqual(result.status, 0);
		assert.match(result.stderr, /does not match the reviewed official source/);
		assert.ok(!box.exists(LUA) && !box.exists(AHK));
	});
});

test('an unexpected runtime is refused before anything is written', () => {
	const cases = [
		[
			'another Unicode version',
			"Object.defineProperty(process, 'versions', { value: { ...process.versions, unicode: '16.0' } });",
			/Unicode 17\.0 is required; Node exposes 16\.0/
		],
		[
			'no uppercase data',
			'String.prototype.toUpperCase = function () { return String(this); };',
			/case data unexpectedly small: upper=0, lower=\d{4}, title=0,/
		],
		[
			'no lowercase data',
			'String.prototype.toLowerCase = function () { return String(this); };',
			/case data unexpectedly small: upper=\d{4}, lower=0,/
		],
		[
			'no special casing',
			"const up = String.prototype.toUpperCase; String.prototype.toUpperCase = function () { return String(this) === 'straße' ? 'STRAẞE' : up.call(this); };",
			/does not expose the expected Unicode special casing/
		]
	];
	for (const [label, preload, reason] of cases)
		withSandbox({ copy: COPY, files: { ...FILES, 'preload.cjs': preload } }, (box) => {
			const result = spawnSync(
				process.execPath,
				['-r', box.path('preload.cjs'), box.path(SCRIPT)],
				{ cwd: box.root, encoding: 'utf8' }
			);
			assert.notEqual(result.status, 0, label);
			assert.match(result.stderr, reason, label);
			assert.ok(!box.exists(LUA) && !box.exists(AHK), label);
		});
});
