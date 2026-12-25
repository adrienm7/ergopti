// tools/test/test-menu-parent-source-gate.cjs

/**
 * ==============================================================================
 * MODULE: The Gate On The Menu Parents' Shared Source
 * DESCRIPTION:
 * What the gate of the Debug, Configuration, Metrics and About parents accepts:
 * the committed shared module with a driver that imports it once and delegates
 * its three ports. Then one line changed in either, or a reader that sees less
 * than it should, each refused. The committed drivers respect the gate, so they
 * never show it refuse.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const {
	checkParentSource,
	SHARED_PATH,
	IMPORT
} = require('../lib/menu/menu-parent-source-gate.cjs');

const SHARED = fs.readFileSync(SHARED_PATH, 'utf8');
const BLOCK_OPEN = /\b(?:function|then|do)\b/g;
const BLOCK_CLOSE = /\bend\b/g;

/** The lines of a Lua text without comments, each with the depth it sits at. */
function linesOf(source) {
	let depth = 0;
	return source.split('\n').map((raw) => {
		const line = raw.replace(/--.*$/, '').trim();
		const code = line.replace(/"[^"]*"/g, '""');
		const opened = (code.match(BLOCK_OPEN) ?? []).length - (/^elseif\b/.test(line) ? 1 : 0);
		const closed = (code.match(BLOCK_CLOSE) ?? []).length;
		const own = { line, depth: /^(?:end|else|elseif)\b/.test(line) ? depth - 1 : depth };
		depth += opened - closed;
		return own;
	});
}

/** Readers of the first level of a Lua text, as each menu check brings its own. */
const readers = (label) => ({
	ownerBody(source, signature) {
		const lines = linesOf(source);
		const starts = lines.flatMap(({ line, depth }, at) =>
			depth === 0 && line === signature ? [at] : []
		);
		assert.equal(starts.length, 1, `physical native ${label} owner ${signature}`);
		const end = lines.findIndex(
			({ line, depth }, at) => at > starts[0] && depth === 0 && line === 'end'
		);
		return source
			.split('\n')
			.slice(starts[0] + 1, end)
			.join('\n');
	},
	hasStatement: (source, statement, wanted = 0) =>
		linesOf(source).some(({ line, depth }) => depth === wanted && line === statement)
});

/** A driver that delegates one parent to the shared module. */
const driver = (section, prefix = section) =>
	[
		IMPORT,
		`local function ${prefix}_dense(value, records)`,
		'	return ParentSource.dense(value, records)',
		'end',
		`local function ${prefix}_source(renderer, platform)`,
		`	return ParentSource.read(renderer, platform, "${section}")`,
		'end',
		`local function ${prefix}_parent_unchanged(parent, fields)`,
		'	return ParentSource.unchanged(parent, fields)',
		'end'
	].join('\n');

/** Runs the gate, with the shared module replaced when one is given. */
function check({ section = 'debug', source, prefix = section, gate, shared = SHARED } = {}) {
	const { readFileSync } = fs;
	fs.readFileSync = (file, ...rest) =>
		file === SHARED_PATH ? shared : readFileSync.call(fs, file, ...rest);
	try {
		checkParentSource(
			gate ?? readers('Parent'),
			section,
			'Parent',
			source ?? driver(section, prefix),
			prefix
		);
	} finally {
		fs.readFileSync = readFileSync;
	}
}
const refuses = (changes, message) =>
	assert.throws(() => check(changes), { name: 'AssertionError', message });
/** A text with one line replaced, wherever it is indented. */
function edited(source, line, into) {
	const parts = source.split(line);
	assert.ok(parts.length > 1, line);
	return parts.join(into);
}

for (const section of ['debug', 'configuration', 'metrics', 'about']) {
	check({ section });
	check({ section, prefix: 'own' });
	const line = SHARED.split('\n').find((own) => own.startsWith(`\t${section} = {`));
	for (const into of ['', `${line}\n${line}`, `-- ${line}`, `${line} -- x`])
		refuses(
			{ section, shared: edited(SHARED, line, into) },
			new RegExp(`^${section}: one physical SECTIONS line`)
		);
}

// ==============================
// ======= 1/ The driver =======
// ==============================

const DRIVER = driver('debug');
for (const [line, into, message] of [
	[IMPORT, '', /^one ParentSource binding/],
	[IMPORT, `${IMPORT}\n${IMPORT}`, /^one ParentSource binding/],
	[IMPORT, `do\n${IMPORT}\nend`, /^root-level shared import/],
	[IMPORT, `-- ${IMPORT}`, /^root-level shared import/],
	['ParentSource.dense(', 'Foreign.dense(', /^delegating port return ParentSource\.dense/],
	['return ParentSource.read(', 'ParentSource.read(', /^delegating port return ParentSource\.read/],
	['"debug"', '"about"', /^delegating port return ParentSource\.read/],
	['ParentSource.unchanged(', 'Own.unchanged(', /^delegating port return ParentSource\.unchanged/],
	['function debug_dense', 'function other', /^physical native Parent owner .*debug_dense/],
	['function debug_source', 'function other', /^physical native Parent owner .*debug_source/],
	['debug_parent_unchanged', 'other', /^physical native Parent owner .*debug_parent_unchanged/]
])
	refuses({ source: edited(DRIVER, line, into) }, message);

// ==============================
// ======= 2/ The shared module =======
// ==============================

const STATEMENTS = [
	'if type(root) ~= "table" or getmetatable(root) ~= nil then return nil end',
	'local top, children = rawget(root, "top_level"), rawget(root, spec.children)',
	'if not dense(top, true) or not dense(children, true) then return nil end',
	'if spec.children_required and #children == 0 then return nil end',
	'if spec.plain_label and rawget(parent, "label_prefix") ~= nil then return nil end',
	'local fields = {}',
	'return root, top, children, parent, fields',
	'if type(value) ~= "table" or getmetatable(value) ~= nil then return false end',
	'return count == maximum',
	'return true'
];
for (const statement of STATEMENTS)
	refuses(
		{ shared: edited(SHARED, statement, '') },
		`actual shared raw structural helper ${statement}`
	);
for (const statement of [
	'ok, root = pcall(renderer.get_root)',
	'if not ok then return nil end',
	'root = renderer.get_root()'
])
	refuses(
		{ shared: edited(SHARED, `\t\t${statement}`, '') },
		`nested shared statement ${statement}`
	);
for (const signature of [
	'local function read_source(renderer, platform, section)',
	'local function dense(value, records)',
	'local function parent_unchanged(parent, fields)'
])
	refuses(
		{ shared: edited(SHARED, signature, 'local function other()') },
		/^physical native Parent owner /
	);

// ==============================
// ======= 3/ The readers =======
// ==============================

/** Readers that answer as the true ones, but for the cases a test names. */
function blinded(statement, body = () => null) {
	const own = readers('Parent');
	return {
		hasStatement: (source, wanted, depth) =>
			statement(source, wanted) || own.hasStatement(source, wanted, depth),
		ownerBody: (source, signature) => body(source, signature) ?? own.ownerBody(source, signature)
	};
}
const wrapped = (source) => source.startsWith('if false then\n');
const inShared = (source) => source.includes('local SECTIONS');
assert.ok(inShared(SHARED) && !inShared(DRIVER));
for (const [gate, message] of [
	[(source, wanted) => wrapped(source) && wanted === IMPORT, /^conditional import refused/],
	[(source) => source.startsWith(`-- ${IMPORT}`), /^commented import refused/],
	[
		(source, wanted) => source.trim() === 'return nil' && wanted.includes('ParentSource'),
		/^withdrawn port/
	],
	[(source) => source.includes('Foreign.'), /^foreign shared module cannot own the port/],
	...STATEMENTS.map((statement) => [
		(source, wanted) => wanted === statement && !source.includes(statement),
		`a withdrawn shared statement is refused ${statement}`
	])
])
	refuses({ gate: blinded(gate) }, message);
const never = () => false;
for (const shared of [true, false])
	for (const [why, blind] of [
		['a definition under a condition', wrapped],
		['a commented definition', (source, signature) => source.includes(`-- ${signature}`)],
		['a second definition', (source, signature) => source.split(signature).length === 3]
	])
		assert.throws(
			() =>
				check({
					gate: blinded(never, (source, signature) =>
						inShared(source) === shared && blind(source, signature) ? 'body' : null
					)
				}),
			/Missing expected exception/,
			why
		);
{
	const vague = readers('Other');
	refuses({ gate: vague }, /physical native (?:Other|Parent) owner/);
}

console.log('menu parent source gate: ok');
