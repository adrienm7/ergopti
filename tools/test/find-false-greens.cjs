// tools/test/find-false-greens.cjs

/**
 * ==============================================================================
 * MODULE: False-Green Test Detector
 * DESCRIPTION:
 * Scans the three driver test trees for tests that CANNOT FAIL. A test that
 * cannot fail is worse than no test: it occupies the slot where a real guard
 * would live, it is counted in the "3380/3380 green" figure everyone trusts,
 * and it actively certifies the bug it was written to prevent.
 *
 * FEATURES & RATIONALE:
 * 1. Four mechanically detectable shapes (see SECTION 3). Two further shapes —
 *    a harness that stubs the very function under test, and a source-grep that
 *    pins the current SPELLING of the code rather than the invariant — need
 *    human judgement and are deliberately NOT reported here; the skill
 *    `false-green-tests` explains how to hunt those by hand.
 * 2. Ratchet, not gate. The trees already contain accepted occurrences (skip
 *    acknowledgements, deliberate smoke tests). A hard zero would be rejected
 *    on day one and the check would be disabled. Instead the tool fails only
 *    when a count rises ABOVE its recorded baseline, so the number can only go
 *    down over time — the same shape as the repo's other ratchets.
 * 3. Every finding prints file:line so it can be opened directly, because a
 *    bare count teaches nobody anything.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { appPath } = require('../lib/paths.cjs');
const { filesUnder } = require('../lib/drivers/driver-files.cjs');
const { memoizeBySource } = require('../lib/drivers/script-source.cjs');

const REPO_ROOT = path.resolve(__dirname, '..', '..');

// The three test trees. Windows is AHK, and first: its suite is read as a whole. macOS and
// Linux are Lua.
const TREES = [
	{ name: 'windows', dir: appPath('windows', 'tests'), ext: '.ahk' },
	{ name: 'macos', dir: appPath('macos', 'tests'), ext: '.lua' },
	{ name: 'linux', dir: appPath('linux', 'tests'), ext: '.lua' }
];

// Baseline: the highest count each pattern is allowed to reach. --update-baseline locks a
// lower one in, and refuses a higher one: a debt is never written off by a command.
const BASELINE_PATH = path.join(__dirname, 'false-greens-baseline.json');

// A test body may delegate its assertions to a helper defined in the same file.
// One level of indirection is resolved before calling a body assertion-free;
// deeper chains are rare here and would produce more noise than signal.
const DELEGATION_DEPTH = 1;

// AHK control statements are written `if (...) {` — lexically identical to a
// function definition. Without this list every `if` block is mistaken for a
// function, and a test registered inside a top-level `if` is reported as dead.
const AHK_CONTROL_KEYWORDS = new Set([
	'if',
	'else',
	'while',
	'for',
	'loop',
	'try',
	'catch',
	'finally',
	'switch',
	'case',
	'until',
	'return'
]);

/** True when `name` opens a control block rather than a function definition. */
function isControlKeyword(name) {
	return AHK_CONTROL_KEYWORDS.has(name.toLowerCase());
}

// ==================================================
// ==================================================
// ======= 1/ Walking the test trees ================
// ==================================================
// ==================================================

/**
 * Collects every test source file under a tree.
 * @param {string} dir - Absolute directory to walk.
 * @param {string} ext - File extension to keep (".ahk" or ".lua").
 * @returns {string[]} Absolute file paths.
 */
function testSources(dir, ext) {
	return fs.existsSync(dir) ? filesUnder(dir).filter((file) => file.endsWith(ext)) : [];
}

/** Repo-relative POSIX path, so findings are copy-pasteable into an editor. */
function rel(p) {
	return path.relative(REPO_ROOT, p).split(path.sep).join('/');
}

const WHOLE_LINE_COMMENT = { '.ahk': /^\s*;/, '.lua': /^\s*--/ };

/** Strips a whole-line comment so a commented-out example is never a finding. */
function isComment(line, ext) {
	return WHOLE_LINE_COMMENT[ext].test(line);
}

// ==================================================
// ==================================================
// ======= 2/ Parsing AHK function blocks ===========
// ==================================================
// ==================================================

/**
 * Marks the body lines of AHK continuation sections, which are string data.
 * A child-process harness carries its own `Test(…)` registrations inside one
 * such section; they register in the child, not in the file that writes them.
 * The opening line holds only `(` and options, and the first line beginning
 * with `)` closes the section.
 * @param {string[]} lines Physical source lines.
 * @returns {boolean[]} Index i is true when line i+1 is continuation data.
 */
function ahkContinuationLines(lines) {
	let open = false;
	return lines.map((line) => {
		if (open) {
			open = !/^[ \t]*\)/.test(line);
			return open;
		}
		open = /^[ \t]*\((?:[ \t]+[^()]*)?$/.test(line);
		return false;
	});
}

/**
 * Masks physical AHK quoted data and trailing comments in one lexical pass.
 * A quote of the other kind remains data; a backtick escapes the next quoted character.
 * @param {string} line One physical source line.
 * @param {string} [quoted] What stands for each quoted text, nothing by default.
 * @returns {string} Code whose braces can be counted without string/comment data.
 */
function ahkStructuralCode(line, quoted = '') {
	let code = '',
		quote = null;
	for (let at = 0; at < line.length; at++) {
		const ch = line[at];
		if (quote !== null) {
			if (ch === '`') at++;
			else if (ch === quote) quote = null;
			continue;
		}
		if (ch === ';') break;
		if (ch === '"' || ch === "'") {
			quote = ch;
			code += quoted;
		} else code += ch;
	}
	return code;
}

/**
 * Reads an AHK source once for every pattern.
 * @param {string} src - Full file text.
 * @returns {{lines: string[], code: string[], data: boolean[], definitions: object[]}} Its
 *   lines, the same without comments and strings, which ones are continuation data, and
 *   each function `{name, start, end, text, data}` at any depth, in the order they begin.
 */
const ahkSource = memoizeBySource((src) => {
	const lines = src.split(/\r?\n/);
	const data = ahkContinuationLines(lines);
	const code = lines.map((line) => ahkStructuralCode(line));
	// The braces of string data close no block of the file that writes it.
	const own = code.map((line, i) => (data[i] ? '' : line));
	const definitions = [];
	code.forEach((line, i) => {
		const name = /^[ \t]*([A-Za-z_]\w*)\s*\(/.exec(line)?.[1];
		// `if (…) {` reads like a definition, and is a control block.
		if (!name || isControlKeyword(name)) return;
		const read = data[i] ? code : own;
		// The parameters may go on over several lines; a call site is followed by no brace.
		const header = ahkCall(read, i);
		if (!header?.after.startsWith('{')) return;
		const { line: last } = ahkBlockEnd(read, header.line, header.col);
		const text = lines.slice(i, last + 1).join('\n');
		definitions.push({ name, start: i + 1, end: last + 1, text, data: data[i] });
	});
	return { lines, code, data, definitions };
});

/**
 * The function definitions of an AHK source that no other one holds.
 * @param {string} src - Full file text.
 * @returns {{name: string, start: number, end: number, text: string}[]} Blocks.
 */
function ahkFunctionBlocks(src) {
	let last = 0;
	return ahkSource(src).definitions.filter(({ start, end }) => {
		if (start <= last) return false;
		last = end;
		return true;
	});
}

/**
 * Every AHK function definition at ANY nesting depth, the first of each name.
 *
 * A function defined INSIDE another is no rare shape here: the corpus and
 * scan files define their result callback inside the helper that registers it,
 * and one of those bodies was empty — a test that could not fail, skipped by
 * the dead-test check because the callback name resolved to nothing and an
 * unresolvable name was quietly treated as fine.
 * @param {string} src - Full file text.
 * @returns {Map<string, {name: string, start: number, text: string}>} By name.
 */
function ahkAllFunctionBlocks(src) {
	const { definitions } = ahkSource(src);
	return new Map(definitions.toReversed().map((definition) => [definition.name, definition]));
}

/**
 * Names, for every line, the innermost enclosing AHK FUNCTION (or null).
 * Registering tests from inside a helper that the file then CALLS at top level
 * is a legitimate idiom here — it is how the corpus files emit one test per
 * JSON vector. Only a registration inside a function nobody calls is dead, so
 * the enclosing name has to be carried, not just a boolean.
 * @param {string} src - Full file text.
 * @returns {(string|null)[]} Index i is the function enclosing line i+1.
 */
function ahkEnclosingFunction(src) {
	const { lines, definitions } = ahkSource(src);
	const owners = new Array(lines.length).fill(null);
	// An inner function begins after the one that holds it, and takes its lines back.
	for (const { name, start, end, data } of definitions) if (!data) owners.fill(name, start, end);
	return owners;
}

// ==================================================
// ==================================================
// ======= 3/ The four detectable patterns ==========
// ==================================================
// ==================================================

/**
 * PATTERN 1 — Tautology. `AssertTrue(true)` passes whatever the driver does.
 * These are usually placeholders written to fill a coverage checklist; the
 * message string describes a real invariant that nothing verifies, which makes
 * them read like genuine coverage in a diff review.
 */
const TAUTOLOGY = [
	// AutoHotkey reads `True` as `true`.
	/\bAssert(?:True)?\s*\(\s*(?:true|1)\s*[,)]/i,
	/\bAssertFalse\s*\(\s*(?:false|0)\s*[,)]/i,
	/\bassert_true\s*\(\s*true\s*[,)]/,
	/\bassert_false\s*\(\s*false\s*[,)]/
];

function findTautologies(file, src, ext) {
	const out = [];
	src.split(/\r?\n/).forEach((line, i) => {
		if (isComment(line, ext)) return;
		if (TAUTOLOGY.some((re) => re.test(line)))
			out.push({ file: rel(file), line: i + 1, text: line.trim() });
	});
	return out;
}

/**
 * PATTERN 2 — Vacuous absence assertion (Windows only).
 * `InStr("", "anything") == 0` is TRUE, so a "the body must NOT contain X"
 * assertion passes for free on an empty body — which is what you get when the
 * function was renamed, moved out of the scanned tree, or simply mistyped. AHK
 * v2 raises no load-time error for an unknown name, so nothing reports it.
 *
 * ONLY `_DriverFuncBodyOrEmpty` CAN PRODUCE THAT EMPTY BODY.
 * This detector used to flag `_DriverFuncBody` as well, because that helper also
 * returned "" on a miss. It no longer does — it throws, naming the symbol. The
 * guarantee moved from each individual test (where it had to be remembered) into
 * the helper (where it cannot be forgotten), which is strictly stronger, so
 * continuing to flag its callers reported a hazard that no longer exists.
 * `_DriverFuncBodyOrEmpty` is the deliberate escape hatch for tests whose
 * assertion IS the absence, and it is the one that still needs proving.
 *
 * A body is considered proven non-empty by either an explicit emptiness guard
 * (`Assert(Body != "", …)`) or by any PRESENCE assertion on the same variable
 * (`InStr(Body, "x") > 0`), which cannot pass on an empty string.
 */
// The rest of a call's arguments: quoted text and one level of nested calls included.
const AHK_ARGUMENTS = `(?:"[^"\\n]*"|'[^'\\n]*'|\\([^()\\n]*\\)|[^()"'\\n])*`;

function findVacuousAbsence(file, src) {
	const out = [];
	for (const block of ahkFunctionBlocks(src)) {
		const vars = new Set();
		for (const m of block.text.matchAll(/(\w+)\s*:=\s*_DriverFuncBodyOrEmpty\s*\(/g))
			vars.add(m[1]);

		const lines = block.text.split('\n');
		const code = lines.filter((line) => !isComment(line, '.ahk')).join('\n');
		const proven = new Set();
		for (const v of vars) {
			const inStr = `InStr\\(\\s*${v}\\b${AHK_ARGUMENTS}\\)`;
			const guard = new RegExp(
				[
					`Assert\\w*\\(\\s*(?:!\\s*)?(?:${v}\\s*!==?\\s*""|StrLen\\(\\s*${v}\\s*\\)\\s*>|${v}\\s*==?\\s*"")`,
					`Assert[^\\n]*${inStr}\\s*(?:>\\s*0|>=\\s*1)`,
					`Assert(?:True)?\\(\\s*${inStr}\\s*[,)]`,
					`AssertContains\\(\\s*${v}\\s*,`
				].join('|')
			);
			if (guard.test(code)) proven.add(v);
		}

		lines.forEach((line, idx) => {
			if (isComment(line, '.ahk') || !/Assert/.test(line)) return;
			for (const v of vars) {
				if (proven.has(v)) continue;
				const inStr = `InStr\\(\\s*${v}\\b${AHK_ARGUMENTS}\\)`;
				const absence = new RegExp(
					[
						`${inStr}\\s*(?:==?|<)\\s*(?:0|1)\\b`,
						`(?:!\\s*|\\bnot\\s+)InStr\\(\\s*${v}\\b`,
						`AssertFalse\\(\\s*InStr\\(\\s*${v}\\b`,
						`AssertEqual\\(\\s*(?:0\\s*,\\s*InStr\\(\\s*${v}\\b|${inStr}\\s*,\\s*0\\b)`
					].join('|'),
					'i'
				);
				if (absence.test(line)) {
					out.push({
						file: rel(file),
						line: block.start + idx,
						text: line.trim(),
						detail: `"${v}" is never proven non-empty`
					});
					break;
				}
			}
		});
	}
	return out;
}

/**
 * PATTERN 3 — A registered test that asserts nothing, or a test that is never
 * registered at all.
 *
 * 3a (AHK): `Test("…", Fn)` where Fn's body contains no assertion, no `throw`
 *     and does not delegate to a same-file helper that asserts.
 * 3b (AHK): a `Test(…)` call sitting inside a FUNCTION body. The runner
 *     collects registrations made during the auto-execute pass, so a
 *     registration nested in a function that nobody calls never happens — the
 *     file contributes zero tests and the suite total silently shrinks.
 * 3c (Lua): an `it("…", function() end)` with an empty body.
 */
let suite = null;

const FIXTURE_INCLUDE = /^#Include %A_ScriptDir%[\\/]fixtures[\\/](\S+\.ahk)/gm;

// What makes a body able to fail.
const AHK_PROOF = /\bAssert\w*\s*\(|\bthrow\b/i;

/**
 * What the AHK suite holds as a whole. It is one process with one global namespace, so a
 * test may delegate to an asserting helper that another test file defines, and a file may
 * call the registration helper of another; the walks still have to reach an assertion.
 * The other scripts under fixtures/ run in a process of their own: a function of theirs
 * is no helper of the suite, and must not hide the suite's own of that name.
 * @returns {{functions: Map<string, {name: string, start: number, text: string}>,
 *   calls: Set<string>, asserting: Set<string>}} Its functions by name, the names its files
 *   call outside any function, and those of its functions whose own body asserts.
 */
function ahkSuite() {
	if (suite) return suite;
	suite = { functions: new Map(), calls: new Set(), asserting: new Set() };
	const [{ dir, ext }] = TREES;
	const files = new Set(
		testSources(dir, ext).filter((file) => !rel(file).includes('/tests/fixtures/'))
	);
	for (const file of files) {
		const src = fs.readFileSync(file, 'utf8');
		// A fixture one of them includes runs in the suite after all: the loop reaches it too.
		for (const [, name] of src.matchAll(FIXTURE_INCLUDE))
			files.add(path.join(dir, 'fixtures', ...name.split(/[\\/]/)));
		for (const [name, block] of ahkAllFunctionBlocks(src)) {
			if (suite.functions.has(name)) continue;
			suite.functions.set(name, block);
			if (assertsByItself(block)) suite.asserting.add(name);
		}
		for (const name of ahkTopLevelCalls(src)) suite.calls.add(name);
	}
	return suite;
}

/**
 * The functions a file calls outside any function, over one line or several.
 * @param {string} src - Full file text.
 * @returns {Set<string>} Their names.
 */
function ahkTopLevelCalls(src) {
	const owners = ahkEnclosingFunction(src);
	// A child script written as continuation data calls nothing here.
	const code = ahkCodeLines(ahkSource(src).lines);
	const called = new Set();
	code.forEach((line, i) => {
		const name = owners[i] ? null : /^[ \t]*([A-Za-z_]\w*)\s*\(/.exec(line)?.[1];
		// A definition goes on with its body.
		if (name && ahkCall(code, i)?.after === '') called.add(name);
	});
	return called;
}

/**
 * Reads the first call written on a line, over the lines it goes on.
 * @param {string[]} code - Lines without their strings and comments.
 * @param {number} start - The line of its opening parenthesis.
 * @returns {{given: string[], line: number, col: number, after: string}|null} Its
 *   arguments, the place after it and what follows it there, or null when it never closes.
 */
function ahkCall(code, start) {
	const given = [''];
	let depth = 0;
	for (let i = start; i < code.length; i++) {
		for (let at = i === start ? code[i].indexOf('(') : 0; at < code[i].length; at++) {
			const ch = code[i][at];
			if (')]}'.includes(ch) && --depth === 0)
				return { given, line: i, col: at + 1, after: code[i].slice(at + 1).trim() };
			if (ch === ',' && depth === 1) given.push('');
			else if (depth > 0) given[given.length - 1] += ch;
			if ('([{'.includes(ch)) depth++;
		}
		given[given.length - 1] += ' ';
	}
	return null;
}

function findDeadTests(file, src, ext) {
	const out = [];

	if (ext === '.lua') {
		// Comments are blanked, so a body that only holds some is empty too.
		const masked = luaMask(src);
		for (const m of masked.matchAll(
			/\bit\s*\(\s*(?:"[^"]*"|'[^']*')\s*,\s*function\s*\(\s*\)\s*end\s*\)/g
		)) {
			const line = masked.slice(0, m.index).split('\n').length;
			const text = src.split(/\r?\n/)[line - 1].trim();
			out.push({ file: rel(file), line, text, detail: 'empty test body' });
		}
		return out;
	}

	const blocks = ahkFunctionBlocks(src);
	const byName = new Map(blocks.map((b) => [b.name, b]));
	// Nested definitions too, so a callback defined inside its registering helper
	// resolves. Top-level blocks win on a name clash — they are the ones the
	// delegation walk below is built around.
	for (const [name, blk] of ahkAllFunctionBlocks(src)) {
		if (!byName.has(name)) byName.set(name, blk);
	}

	const functionNamed = (name) => byName.get(name) ?? ahkSuite().functions.get(name);

	/** True when the body asserts, throws, or reaches something that does. */
	const proves = (block, depth, seen) => {
		if (seen.has(block.name)) return false;
		seen.add(block.name);
		// An assertion in a comment or a string proves nothing.
		const code = ahkCodeLines(block.text.split('\n')).join('\n');
		if (AHK_PROOF.test(code)) return true;
		if (depth <= 0) return false;
		// Match bare identifiers, not just call syntax: the common idiom here passes
		// the asserting body to a fixture helper BY REFERENCE
		// (`_FIL_WithFeatures(Map(…), _FIL_SomethingBody)`), and a `Name(`-only
		// regex reads that as a test asserting nothing.
		for (const m of code.matchAll(/\b([A-Za-z_]\w*)\b/g)) {
			const next = functionNamed(m[1]);
			// A helper named for its assertion may leave it to another one.
			const left = /assert|expect/i.test(m[1]) ? depth : depth - 1;
			if (next && proves(next, left, seen)) return true;
		}
		return false;
	};

	const { lines, code: statements, data } = ahkSource(src);
	statements.forEach((line, i) => {
		if (!/^[ \t]*Test\s*\(/.test(line)) return;
		// The title is any expression: it is often built, and an empty body once hid behind
		// one that was. The callback is one too: a name, a bound function, or an arrow that
		// hands the body to a fixture. One function of it that proves is enough.
		const callback = ahkCall(statements, i)?.given[1];
		if (!callback || AHK_PROOF.test(callback)) return;
		const names = callback.match(/(?<![\w.])[A-Za-z_]\w*/g) ?? [];
		const known = names.filter((name) => functionNamed(name));
		if (known.length === 0) return;
		// An arrow delegates once by itself; a name, bound or not, is the body.
		const depth = callback.includes('=>') ? DELEGATION_DEPTH + 1 : DELEGATION_DEPTH;
		if (known.some((name) => proves(functionNamed(name), depth, new Set()))) return;
		const [tested] = known.slice(-1);
		out.push({
			file: rel(file),
			line: byName.get(tested)?.start ?? i + 1,
			text: `${tested}()`,
			detail: 'registered test body asserts nothing'
		});
	});

	const owners = ahkEnclosingFunction(src);
	// A registration helper is reached when a file of the suite calls it from outside any
	// function: it is often called once per corpus, or by each test file of a matrix.
	const reached = new Set([...ahkTopLevelCalls(src), ...ahkSuite().calls]);
	lines.forEach((line, i) => {
		// A child script written as continuation data registers nothing here.
		if (!owners[i] || data[i] || !/^\s*Test\s*\(/.test(line)) return;
		// Walk outward: a chain of helpers is fine as long as the outermost one runs.
		if (reached.has(owners[i])) return;
		out.push({
			file: rel(file),
			line: i + 1,
			text: line.trim(),
			detail: `Test() sits in ${owners[i]}(), which no file calls at top level`
		});
	});
	return out;
}

/**
 * PATTERN 5 — "It did not crash" masquerading as a behavioural assertion.
 * `assert_true(ok)` where `ok` came from `pcall` proves only that the call
 * returned. Every wrong-but-non-throwing result — a nil prediction, an empty
 * expansion, a guard that silently no-ops — passes. This is the shape that let
 * the macOS `on_done` bug ship: the callback aborted on its first line, the
 * surrounding pcall swallowed it, and the test stayed green
 * (docs/memory, project-lua-closure-before-local-nil-global).
 */
/**
 * True when `assert_eq(pcall(f), false)` compares the inline status with false:
 * an expected rejection, as `local ok = pcall(f)` then `assert_eq(ok, false)`.
 * @param {RegExpMatchArray} match The `assertX(pcall(` match on the line.
 * @param {string} line Source line.
 * @returns {boolean}
 */
function inlineExpectsFalse(match, line) {
	if (!['assert_eq', 'assert_equal'].includes(match[1])) return false;
	// The mask keeps the length of the line, so a place in one is the same in the other.
	const close = luaCloseParen(luaMask(line), line.indexOf('pcall', match.index));
	return /^\s*,\s*false\s*[,)]/.test(line.slice(close));
}

// `local ok, err = pcall(` or, for a status declared before, `ok = pcall(`. The results of
// `ok, err = pcall(` live on where the scan of the next lines cannot follow them.
const PCALL_STATUS = /(?:\blocal\s+(\w+)\s*(?:,\s*([\w, ]+?))?|^\s*(\w+))\s*=\s*pcall\s*\(/;

// A status assertion can be a necessary exception-isolation check within a
// behavioral test. Only consider later assertions in the same registered test;
// never borrow an assertion from the next test or from a comment.
function hasLaterBehavioralAssertion(lines, at, statusVars) {
	let start = at;
	while (start >= 0 && !/^([\t ]*)(?:(?:helpers|h)\.)?it\s*\(.*\bfunction\s*\(/.test(lines[start]))
		start--;
	if (start < 0) return false;
	const indent = lines[start].match(/^[\t ]*/)[0];
	let end = start;
	while (
		end < lines.length &&
		!(lines[end].startsWith(indent) && /^end\s*\)/.test(lines[end].slice(indent.length)))
	)
		end++;
	const statuses = new Set(statusVars);
	for (let j = start + 1; j < end; j++) {
		if (isComment(lines[j], '.lua')) continue;
		const assignment = lines[j].match(PCALL_STATUS);
		if (assignment) statuses.add(assignment[1] ?? assignment[3]);
	}
	for (let j = at + 1; j < end; j++) {
		if (isComment(lines[j], '.lua')) continue;
		const match = lines[j].match(/\b(assert\w*)\s*\(\s*([^,)]*)/);
		if (!match || /\bpcall\s*\(/.test(match[2])) continue;
		if (statuses.has(match[2].trim()) || /^(?:true|false|nil)$/.test(match[2].trim())) continue;
		return true;
	}
	return false;
}

function findPcallOnly(file, src) {
	const out = [];
	const lines = src.split(/\r?\n/);

	lines.forEach((line, i) => {
		if (isComment(line, '.lua')) return;
		for (const match of line.matchAll(/(assert\w*)\s*\(\s*pcall\s*\(/g)) {
			if (
				match[1] !== 'assert_false' &&
				!inlineExpectsFalse(match, line) &&
				!hasLaterBehavioralAssertion(lines, i, [])
			) {
				out.push({
					file: rel(file),
					line: i + 1,
					text: line.trim(),
					detail: 'asserts only that the call returned'
				});
				break;
			}
		}
	});

	for (let i = 0; i < lines.length; i++) {
		if (isComment(lines[i], '.lua')) continue;
		const m = lines[i].match(PCALL_STATUS);
		if (!m) continue;
		const statusVar = m[1] ?? m[3];
		// A test that ALSO asserts on the pcall's returned value is doing real
		// work — the status check is just a precondition. Only flag the case
		// where the status is the sole thing ever asserted.
		const resultVars = m[2]?.match(/\w+/g) ?? [];
		const window = lines
			.slice(i + 1, i + 12)
			.filter((l) => !isComment(l, '.lua'))
			.join('\n');
		if (resultVars.some((v) => new RegExp(`assert\\w*\\s*\\([^)\\n]*\\b${v}\\b`).test(window)))
			continue;

		for (let j = i + 1; j < Math.min(i + 8, lines.length); j++) {
			if (isComment(lines[j], '.lua')) continue;
			const assertions = lines[j].matchAll(
				new RegExp(`(assert\\w*)\\s*\\(\\s*${statusVar}\\s*([,)])`, 'g')
			);
			const weak = [...assertions].some((match) => {
				// Expecting failure proves rejection; it is not a mere no-crash check.
				if (match[1] === 'assert_false') return false;
				const rest = lines[j].slice(match.index + match[0].length);
				return !(
					['assert_eq', 'assert_equal'].includes(match[1]) &&
					match[2] === ',' &&
					/^\s*false\s*[,)]/.test(rest)
				);
			});
			if (weak && !hasLaterBehavioralAssertion(lines, j, [statusVar])) {
				out.push({
					file: rel(file),
					line: j + 1,
					text: lines[j].trim(),
					detail: `"${statusVar}" is a pcall status, not a result`
				});
				break;
			}
		}
	}
	return out;
}

/** The code an AHK `if` on this line runs: its block, or its single next statement. */
function ahkGuardBody(src, at) {
	const code = ahkCodeLines(ahkSource(src).lines);
	const open = code[at].includes('{') ? at : (ahkNextCodeLine(code, at + 1) ?? at);
	const brace = code[open].indexOf('{');
	const last = brace < 0 ? open : ahkBlockEnd(code, open, brace).line;
	return code.slice(at, last + 1).join('\n');
}

/** The code of the Lua `if` on this line, up to its `end`. */
function luaGuardBody(src, at) {
	const masked = luaMask(src);
	const from = masked.split('\n').slice(0, at).join('\n').length;
	return masked.slice(from, luaBlockEnd(masked, from));
}

/**
 * PATTERN 6 — A corpus consumer that SKIPS when its corpus cannot be loaded.
 * `Corpus := _CorpusHS_Parse()` followed by `if Corpus = "" { return }` turns a
 * missing or malformed corpus into a PASS. The shared corpora are cross-driver
 * contracts, so the one event that must fail loudest — the contract went
 * missing — was the one event that produced green.
 *
 * Measured before the guard existed: moving `common/tests/corpus/` produced
 * one red (the single readability test) and sixteen silent greens across
 * test_corpus_hotstrings.ahk and test_corpus_tap_hold.ahk. The fix is for the
 * LOADER to throw; a consumer never needs this branch.
 */
function findCorpusSkips(file, src, ext) {
	const out = [];
	const lines = src.split(/\r?\n/);
	const isAhk = ext === '.ahk';
	// Only a value that came from a corpus/fixture/vector loader — a plain "" guard
	// on a parsed field is ordinary defensive code, not a skipped contract.
	const assign = isAhk
		? /^\s*(\w+)\s*:=\s*[\w.]*(?:corpus|fixture|vectors)\w*\s*\(/i
		: /^\s*local\s+(\w+)\s*=\s*[\w.]*(?:corpus|fixture|vectors)\w*\s*\(/i;

	for (let i = 0; i < lines.length; i++) {
		const m = lines[i].match(assign);
		if (!m) continue;
		const v = m[1];
		const guard = isAhk
			? new RegExp(`^\\s*if\\s*\\(?\\s*!?\\s*${v}\\s*(?:==?=?\\s*""|\\)?\\s*(?:\\{|$))`)
			: new RegExp(`^\\s*if\\s+(?:not\\s+${v}\\b|${v}\\s*==\\s*nil)`);
		for (let j = i + 1; j < i + 5; j++) {
			if (isComment(lines[j], ext) || !guard.test(lines[j])) continue;
			// The guard is only a false green when its body gives up silently.
			const body = isAhk ? ahkGuardBody(src, j) : luaGuardBody(src, j);
			if (/\bAssert\w*\s*\(|\bassert\w*\s*\(|\bthrow\b|\berror\s*\(|\bTest\s*\(/.test(body)) break;
			if (/\breturn\b/.test(body)) {
				out.push({
					file: rel(file),
					line: j + 1,
					text: lines[j].trim(),
					detail: `"${v}" came from a corpus loader — skipping makes a missing contract pass`
				});
			}
			break;
		}
	}
	return out;
}

/**
 * PATTERN 7 — The error message as the only throw witness (Windows only).
 * `try F() catch as E X := E.Message` followed by `AssertEqual("", X)` (or
 * `X != ""`) judges "did F throw?" through the message alone. An exception whose
 * Message is "" — `Error("")`, a bare rethrow of one, an OSError whose system
 * text is empty — then reads as "did not throw", so the no-throw assertion cannot
 * fail for it and the must-throw assertion cannot tell it from a silent success.
 *
 * The convention is an explicit caught state: a Boolean set in the catch, with
 * the message kept only to describe the failure. A catch that sets any literal
 * `true` is taken to carry one; a message stored with other text (`Type(E) . ":
 * " . E.Message`) is never empty, so it is not this shape.
 *
 * Measured when the detector was added: 28 sites across 23 Windows test files,
 * after a first instance in the personal-info read had been fixed by hand. All
 * were converted, so the baseline is zero.
 */
function findMessageWitnesses(file, src) {
	const out = [];
	const { lines, code } = ahkSource(src);
	const owners = ahkEnclosingFunction(src);
	const functions = ahkAllFunctionBlocks(src);
	const escape = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

	for (let i = 0; i < code.length; i++) {
		const errVar = code[i].match(/\bcatch\b[^{]*?\bas\s+(\w+)/i)?.[1];
		if (!errVar) continue;
		// The catch body: the braced block it opens, or its single next statement.
		const last = /\{\s*$/.test(code[i])
			? ahkBlockEnd(code, i, code[i].lastIndexOf('{')).line
			: (ahkNextCodeLine(code, i + 1) ?? i);
		if (code.slice(i, last + 1).some((line) => /[\w\]]\s*:=\s*true\b/i.test(line))) continue;

		const assign = new RegExp(
			`(?:^|[\\s,{}])([A-Za-z_][\\w.]*(?:\\[[^\\]\\n]+\\])?)\\s*:=\\s*${errVar}\\.Message\\s*(?:[,}]|;.*)?$`
		);
		for (let at = i; at <= last; at++) {
			const target = isComment(lines[at], '.ahk') ? undefined : lines[at].match(assign)?.[1];
			if (!target) continue;
			// A property outlives its method, so it is judged anywhere in the file; a
			// plain local only inside the function that owns the catch.
			const local = /[.[]/.test(target) ? undefined : functions.get(owners[at]);
			const scope = local ? local.text.split(/\r?\n/) : lines;
			// A property is read back through another receiver: a fixture method
			// writes `this.Failure` and the test asserts `F.Failure`, so only the
			// member (`.Failure`, `["failure"]`) has to match, on any object.
			const member = target.match(/(\.\w+|\[[^\]\n]+\])$/);
			const t = member
				? `(?<![\\w.\\]])[A-Za-z_]\\w*${escape(member[1])}(?![\\w.\\[])`
				: `(?<![\\w.\\]])${escape(target)}(?![\\w.\\[])`;
			const empty = new RegExp(
				[
					`${t}\\s*(?:==|=|!==|!=|<>)\\s*""`,
					`""\\s*(?:==|=|!==|!=|<>)\\s*${t}`,
					`AssertEqual\\(\\s*""\\s*,\\s*${t}\\s*[,)]`,
					`AssertEqual\\(\\s*${t}\\s*,\\s*""\\s*[,)]`,
					// A ternary expectation whose no-throw branch is the empty message.
					`AssertEqual\\([^,\\n]*\\?[^,\\n]*:\\s*""\\s*,\\s*${t}\\s*[,)]`,
					`AssertEqual\\([^,\\n]*\\?\\s*""\\s*:[^,\\n]*,\\s*${t}\\s*[,)]`,
					`\\bAssert(?:True|False)?\\(\\s*!?\\s*${t}\\s*[,)]`,
					`\\bStrLen\\(\\s*${t}\\s*\\)`,
					`\\bif\\s*\\(?\\s*!?\\s*${t}\\s*\\)?\\s*(?:\\{|$)`
				].join('|')
			);
			const judged = scope.find((l) => !isComment(l, '.ahk') && l !== lines[at] && empty.test(l));
			if (!judged) continue;
			out.push({
				file: rel(file),
				line: at + 1,
				text: lines[at].trim(),
				detail: `"${target}" holds only ${errVar}.Message — an Error("") reads as "did not throw"`
			});
		}
	}
	return out;
}

/**
 * PATTERN 8 — An assertion inside a bare `try` (Windows only).
 * AutoHotkey v2 treats a `try` with neither `catch` nor `finally` as if it had
 * an empty catch: every exception raised in its body, including the one a failed
 * assertion throws, is discarded. A test body wrapped that way to guarantee its
 * cleanup cannot fail at all. Nine tests of test_apply_config_toml.ahk stayed
 * green that way while their expectations were wrong.
 *
 * Both spellings are covered: `try Statement` (on the same line or the next one)
 * and the braced block. An assertion is any call whose name contains `Assert` or
 * `Expect`, which also covers the per-file helpers (`_KLTO_AssertRefused`), or a
 * call to a suite function whose own body asserts.
 */
const AHK_ASSERTION_CALL =
	/(?<![\w.])[A-Za-z_]\w*(?:Assert|Expect)\w*\s*\(|(?<![\w.])(?:Assert|Expect)\w*\s*\(/;

// A line that continues the previous expression: a leading comma or binary
// operator (never `++`/`--`, which start a statement of their own).
const AHK_CONTINUATION_LINE =
	/^\s*(?:,|\.(?!\w)|\?|:(?!=)|&&|\|\||(?:and|or|is|in|contains)\b|[+\-](?![+\-])|[*/^~<>=!&|])/i;

// A line that the next one continues: AutoHotkey also carries on after a trailing comma or
// operator.
const AHK_OPEN_LINE = /(?:[,.?:*/^~<>=!&|]|(?<!\+)\+|(?<!-)-|\b(?:and|or|is|in|contains|not))\s*$/i;

/**
 * Masks what is not code of this file: whole-line and block comments, quoted
 * data, trailing comments, and continuation-section string data.
 * @param {string[]} lines Physical source lines.
 * @returns {string[]} Code per line, "" where the line carries none.
 */
function ahkCodeLines(lines) {
	const data = ahkContinuationLines(lines);
	let inBlockComment = false;
	return lines.map((line, i) => {
		if (inBlockComment) {
			if (/^\s*\*\//.test(line) || /\*\/\s*$/.test(line)) inBlockComment = false;
			return '';
		}
		if (/^\s*\/\*/.test(line)) {
			inBlockComment = !/\/\*.*\*\/\s*$/.test(line);
			return '';
		}
		if (data[i] || isComment(line, '.ahk')) return '';
		return ahkStructuralCode(line);
	});
}

/**
 * Finds where a braced block that opens at (line, col) closes.
 * @param {string[]} code Masked code lines.
 * @param {number} line Line of the opening brace.
 * @param {number} col Column of the opening brace.
 * @returns {{line: number, col: number}} Position just after the closing brace.
 */
function ahkBlockEnd(code, line, col) {
	let depth = 0;
	for (let j = line; j < code.length; j++) {
		for (const { 0: brace, index } of code[j].matchAll(/[{}]/g)) {
			if (j === line && index < col) continue;
			if (brace === '{') depth++;
			else if (--depth === 0) return { line: j, col: index + 1 };
		}
	}
	return { line: code.length - 1, col: code[code.length - 1].length };
}

/**
 * Finds where a single statement ends: its brackets balance, and no comma nor operator, at
 * the end of its last line or at the start of the next one, carries it on.
 * @param {string[]} code Masked code lines.
 * @param {{line: number, col: number}} start Where it begins.
 * @param {string[]} [lines] The same lines with their strings: one may end with a string.
 * @returns {{line: number, col: number}} The end of its last line.
 */
function ahkStatementEnd(code, start, lines = code) {
	let { line } = start;
	let text = code[line].slice(start.col);
	let depth = 0;
	for (;;) {
		for (const ch of text) {
			if ('([{'.includes(ch)) depth++;
			else if (')]}'.includes(ch)) depth--;
		}
		const next = ahkNextCodeLine(code, line + 1);
		const carried =
			depth > 0 ||
			AHK_OPEN_LINE.test(ahkStructuralCode(lines[line], '0')) ||
			AHK_CONTINUATION_LINE.test(code[next]);
		if (next === undefined || !carried) return { line, col: code[line].length };
		line = next;
		text = code[next];
	}
}

/** Index of the next line holding code at or after `from`, or undefined. */
function ahkNextCodeLine(code, from) {
	for (let j = from; j < code.length; j++) if (code[j].trim() !== '') return j;
}

/**
 * Whether the own body of a function asserts, its header left out: a helper is often named
 * for its assertion. One level of delegation is resolved, as for the dead-test check.
 * @param {{text: string}} block The function.
 * @returns {boolean}
 */
function assertsByItself(block) {
	const code = ahkCodeLines(block.text.split('\n'));
	const { line, col } = ahkCall(code, 0);
	return [code[line].slice(col), ...code.slice(line + 1)].some((text) =>
		AHK_ASSERTION_CALL.test(text)
	);
}

function findBareTryAssertions(file, src) {
	const out = [];
	const lines = src.split(/\r?\n/);
	const code = ahkCodeLines(lines);
	// The file's own helpers count even when it is read outside the suite tree,
	// as when an older revision is checked from history.
	const asserting = new Set();
	for (const [name, block] of ahkAllFunctionBlocks(src))
		if (assertsByItself(block)) asserting.add(name);
	const assertsIn = (text) => {
		if (AHK_ASSERTION_CALL.test(text)) return true;
		for (const m of text.matchAll(/(?<![\w.])([A-Za-z_]\w*)\s*\(/g))
			if (asserting.has(m[1]) || ahkSuite().asserting.has(m[1])) return true;
		return false;
	};

	for (let i = 0; i < code.length; i++) {
		for (const opener of code[i].matchAll(/(?:^|[{}])\s*(try)\b(?!\s*:)/gi)) {
			let start = { line: i, col: opener.index + opener[0].length };
			if (code[i].slice(start.col).trim() === '') {
				start = { line: ahkNextCodeLine(code, i + 1), col: 0 };
				if (start.line === undefined) continue;
			}
			const rest = code[start.line].slice(start.col);
			const end =
				/^\s*\{/.test(rest) || /\{\s*$/.test(rest)
					? ahkBlockEnd(code, start.line, start.col)
					: ahkStatementEnd(code, start, lines);
			// The end is cut first: both are on one line when the body is.
			const body = code.slice(start.line, end.line + 1);
			body.push(body.pop().slice(0, end.col));
			body[0] = body[0].slice(start.col);
			if (!body.some(assertsIn)) continue;

			// The handler follows the body: on the closing line (`} finally {`) or on
			// the next line holding code.
			let follow = code[end.line].slice(end.col);
			if (follow.trim() === '') follow = code[ahkNextCodeLine(code, end.line + 1)];
			if (/^\s*(?:catch|finally)\b/i.test(follow)) continue;
			out.push({
				file: rel(file),
				line: i + 1,
				text: lines[i].trim(),
				detail: 'bare try is an empty catch — a failed assertion in its body is swallowed'
			});
		}
	}
	return out;
}

/**
 * PATTERN 9 — An assertion inside a pcall whose status is dropped (macOS, Linux).
 * The Lua counterpart of the bare AHK `try`: `pcall(function() … assert … end)`
 * used as a statement discards the status, so the error a failed assertion
 * raises never reaches the runner. A status stored in a variable that nothing
 * reads afterwards is the same shape.
 *
 * An assertion is any call whose last name segment starts with `assert` or
 * `expect`, in the anonymous function itself or in a function of the same file
 * that the pcall names directly.
 */
const LUA_ASSERTION_CALL = /(?<![\w])(?:[A-Za-z_][\w]*[.:])*(?:assert|expect)\w*\s*\(/;

/**
 * Blanks Lua comments and string contents while keeping every offset and line
 * break, so brackets and keywords can be counted on code alone.
 * @param {string} src Full file source.
 * @returns {string} Source of the same length with only code left.
 */
const luaMask = memoizeBySource((src) => {
	const blank = (text) => text.replace(/[^\n]/g, ' ');
	// A comment, long or not, a long string, then a quoted one, which ends with its line.
	const DATA =
		/--(?:\[(=*)\[[^]*?(?:\]\1\]|$)|[^\n]*)|\[(=*)\[[^]*?(?:\]\2\]|$)|(["'])((?:\\[^]?|(?!\3)[^\\\n])*)(\3?)/g;
	return src.replace(DATA, (text, _comment, _string, quote, inner, closing) => {
		if (quote) return quote + blank(inner) + closing;
		return text.startsWith('[') ? `[${blank(text.slice(1, -1))}${text.at(-1)}` : blank(text);
	});
});

/** Offset just after the bracket that closes the one opened at `open`. */
function luaCloseParen(masked, open) {
	let depth = 0;
	for (const { 0: bracket, index } of masked.slice(open).matchAll(/[()]/g)) {
		if (bracket === '(') depth++;
		else if (--depth === 0) return open + index + 1;
	}
	return masked.length;
}

/**
 * Finds where the first block opened from a place ends.
 * @param {string} masked Lua code without comments nor strings.
 * @param {number} from Offset of its opening keyword, or before it.
 * @returns {number} Offset of the keyword that closes it, or the end of the code.
 */
function luaBlockEnd(masked, from) {
	let depth = 0;
	// `while` and `for` open their block with `do`; the `then` of an `elseif` opens none.
	const words = /\belseif\b[^]*?\bthen\b|\b(?:function|do|then|repeat)\b|\b(?:end|until)\b/g;
	words.lastIndex = from;
	for (let word = words.exec(masked); word; word = words.exec(masked)) {
		if (/^(?:end|until)$/.test(word[0])) depth--;
		else if (!word[0].startsWith('elseif')) depth++;
		if (depth === 0) return word.index;
	}
	return masked.length;
}

function findPcallSwallowedAssertions(file, src) {
	const out = [];
	const masked = luaMask(src);
	const lineOf = (at) => masked.slice(0, at).split('\n').length;
	const lines = src.split(/\r?\n/);

	// Local functions of this file whose own body asserts, for `pcall(helper, …)`.
	const asserting = new Set();
	for (const m of masked.matchAll(
		/\bfunction\s+([\w.:]+)\s*\(|\blocal\s+(\w+)\s*=\s*function\s*\(/g
	)) {
		const name = (m[1] || m[2]).split(/[.:]/).pop();
		if (LUA_ASSERTION_CALL.test(masked.slice(m.index, luaBlockEnd(masked, m.index))))
			asserting.add(name);
	}

	for (const m of masked.matchAll(/(?<![\w.:])x?pcall\s*\(/g)) {
		const open = m.index + m[0].length - 1;
		const close = luaCloseParen(masked, open);
		const args = masked.slice(open + 1, close);
		const target = args.match(/^\s*([\w.:]+)/);
		const asserts = /^\s*function\b/.test(args)
			? LUA_ASSERTION_CALL.test(args)
			: Boolean(target) && asserting.has(target[1].split(/[.:]/).pop());
		if (!asserts) continue;

		const before = masked.slice(masked.lastIndexOf('\n', m.index) + 1, m.index);
		const assigned = before.match(/^\s*(?:local\s+)?([A-Za-z_]\w*)\s*(?:,[^=]*)?=\s*$/);
		let dropped;
		if (assigned) {
			// A status nobody reads afterwards is as good as no status. Its next
			// mention must be a read: a reassignment starts an unrelated value.
			const after = masked.slice(close);
			const next = new RegExp(`(?<![\\w.:])${assigned[1]}(?!\\w)`).exec(after);
			const write = new RegExp(
				`(?<=\\n[ \\t]*(?:local[ \\t]+)?(?:\\w+[ \\t]*,[ \\t]*)*)${assigned[1]}[ \\t]*(?:,[^=\\n]*)?=(?!=)`,
				'y'
			);
			write.lastIndex = next?.index;
			const reassigned = write.test(after);
			dropped = assigned[1] === '_' || !next || reassigned;
		} else {
			// Only a pcall that starts its own statement drops its status.
			dropped = /(?:^|\b(?:then|do|else|end)|;)\s*$/.test(before);
		}
		if (!dropped) continue;
		const line = lineOf(m.index);
		out.push({
			file: rel(file),
			line,
			text: lines[line - 1].trim(),
			detail: 'pcall status is dropped — a failed assertion inside it is swallowed'
		});
	}
	return out;
}

// ==================================================
// ==================================================
// ======= 4/ Scanning and reporting ================
// ==================================================
// ==================================================

/**
 * Splits a Lua test file into its `it("…", function() … end)` cases.
 * @param {string} src Full file source.
 * @returns {{start: number, text: string}[]} One entry per case.
 */
function luaItBlocks(src) {
	const lines = src.split(/\r?\n/);
	const masked = luaMask(src);
	const lineOf = (at) => masked.slice(0, at).split('\n').length;
	return [...masked.matchAll(/\bit\s*\(/g)].map(({ index }) => {
		const start = lineOf(index);
		const end = lineOf(luaCloseParen(masked, index));
		return { start, text: lines.slice(start - 1, end).join('\n') };
	});
}

/**
 * PATTERN 6 — A source-scan loop with no floor.
 * A test that loops over regex matches and asserts only INSIDE the loop passes
 * for free when the pattern matches nothing. Zero matches and only-good matches
 * are indistinguishable from outside the loop, so a pattern that stops matching
 * — because the code it targets was renamed, reformatted, or moved out of the
 * scanned tree — silently converts the guard into a permanent pass.
 *
 * This has happened twice here. The AltGr number-row guard searched for
 * `HotIf\([^)]*ergopti_alt_gr[^)]*\)`, which matches the real registration
 * `HotIf((*) => Features[…]["ergopti_alt_gr"] and IsRealAltGrPress())` ZERO
 * times, because `[^)]` stops at the ")" of "(*)". It had been scanning nothing
 * since it was written. The first version of test-ahk-loop-capture.cjs hit the
 * same trap in its own regex.
 *
 * A loop is considered floored when the enclosing function counts iterations and
 * asserts on that count, or asserts a match variable outside the loop.
 */
// What an assertion holds before one of its words: quoted text, and calls two deep.
const CALL_ARGUMENTS = `(?:"[^"]*"|'[^']*'|\\((?:[^()]|\\([^()]*\\))*\\)|[^()"'])*?`;

function findUnflooredScans(file, src, ext) {
	const out = [];
	const isAhk = ext === '.ahk';
	// Lua has no ahkFunctionBlocks equivalent; an it("…", function() … end) case
	// is the right unit — it is what passes or fails.
	const blocks = isAhk ? ahkFunctionBlocks(src) : luaItBlocks(src);
	// A loop driven by a regex search over source text.
	const LOOP = isAhk
		? /\b(?:while|loop)\b[^\n]*\bRegExMatch\s*\(/i
		: /\bfor\b[^\n]*[:.]\s*(?:gmatch|gfind)\s*\(/;
	const ASSERT = /\bAssert\w*\s*\(|\bassert_\w+\s*\(/;

	for (const block of blocks) {
		// Matched per LINE, not against the whole block: `\s*` in the pattern will
		// happily cross a newline, so testing the joined text reported a loop in
		// blocks that contain none and pointed the finding at an unrelated line.
		const rows = block.text.split(/\r?\n/);
		// A gmatch over a string literal, or one whose pattern is `.`, walks characters
		// to drive input (`("12345"):gmatch(".")` types five keys): nothing is matched
		// against a moving target, so there is no scan to floor.
		const LITERAL_RECEIVER =
			/\(\s*(?:"[^"\n]*"|'[^'\n]*')\s*\)\s*:\s*(?:gmatch|gfind)\s*\(|:\s*(?:gmatch|gfind)\s*\(\s*(?:"\."|'\.')\s*\)/;
		const idx = rows.findIndex((l) => LOOP.test(l) && !LITERAL_RECEIVER.test(l));
		if (idx < 0) continue;

		// Two shapes count as a floor, and both are common here.
		//
		// A COUNTER incremented in the loop and then asserted on. The name does
		// not matter — Bare, Guarded, Sites and Seen are all in use — so the test
		// is "was this variable incremented inside the loop, and does an assertion
		// mention it", not a list of blessed identifiers.
		//
		// A COLLECTOR whose length is asserted. That assertion is often in the
		// CALLER: a helper returns its list and the consumer asserts the length.
		// So the collector search covers the whole file, not just this block.
		const counters = new Set();
		for (const m of block.text.matchAll(/(\w+)\s*\+=\s*1\b/g)) counters.add(m[1]);
		for (const m of block.text.matchAll(/(\w+)\s*=\s*\1\s*\+\s*1\b/g)) counters.add(m[1]);
		for (const m of block.text.matchAll(/(\w+)\+\+/g)) counters.add(m[1]);
		let floored = false;
		for (const c of counters) {
			// Over several lines when its message is long, but in the call itself: a counter
			// that only goes up after an assertion of the loop is asserted by nobody.
			const re = new RegExp(`(?:Assert\\w*|assert_\\w+)\\s*\\(${CALL_ARGUMENTS}\\b${c}\\b`);
			if (re.test(block.text)) {
				floored = true;
				break;
			}
		}

		// A collector is anything the loop accumulates into: a list it pushes to,
		// or — just as common here — a Map it keys (`Found[Name] := true`), whose
		// floor is then written as `Found.Count >= 4`.
		const collectors = new Set();
		for (const m of block.text.matchAll(/(\w+)\s*\.\s*(?:Push|insert)\s*\(/g)) collectors.add(m[1]);
		for (const m of block.text.matchAll(/table\.insert\s*\(\s*(\w+)/g)) collectors.add(m[1]);
		// `\[.*\]` greedy to the LAST bracket on the line, not `[^\]]*`: the key is
		// routinely itself a subscript (`Names[M[1]] := true`), and a negated class
		// stops at the inner `]` — the same bracket-nesting trap that made the
		// AltGr guard match nothing in the first place.
		for (const m of block.text.matchAll(/^[^\n]*?(\w+)\s*\[.*\]\s*:=/gm)) collectors.add(m[1]);
		// The Lua half of the same shape. `:=` is AHK; Lua writes `t[k] = v`, and
		// the idiomatic append is `t[#t + 1] = v`. Only the AHK spelling was
		// recognised, so every Lua collector in the suite — the majority — was
		// invisible and its floor could not be found however it was written.
		// `(?!=)` keeps `t[k] == v` (a comparison) out of the collector set.
		for (const m of block.text.matchAll(/^[^\n]*?(\w+)\s*\[.*\]\s*=(?!=)/gm)) collectors.add(m[1]);
		// A boolean FLAG is a collector too, and the fifth blind spot of this
		// detector. A positive control — "feed the scanner a sample containing the
		// forbidden shape and prove it fires" — accumulates into `flagged = true`
		// rather than into a list, and its floor is `assert_true(flagged)`. That is
		// a stronger floor than a count, not a weaker one: it ties the loop to the
		// exact shape it is supposed to find. Only assignments of a literal
		// true/false count, so `x = compute()` inside a loop is not mistaken for
		// one.
		// The trailing `end`/`}` matters: the idiomatic spelling is a one-line
		// guarded set — `if cond then flagged = true end` — so anchoring at the end
		// of the line found nothing at all, which is how this class stayed invisible
		// through four earlier widenings of exactly this recogniser.
		for (const m of block.text.matchAll(/\b(\w+)\s*:?=\s*(?:true|false)\s*(?:end\b|\}|$)/gm)) {
			collectors.add(m[1]);
		}
		// An AHK scan that keeps where its match was found (`Result := Call.Pos`) is
		// floored by asserting that position is positive: a pattern matching nothing
		// leaves it at zero.
		for (const m of block.text.matchAll(/\b(\w+)\s*:=\s*\w+\.Pos\b/g)) collectors.add(m[1]);
		// A block with no assertion and no collector is a dead test; findDeadTests
		// owns that, and reporting it twice helps nobody.
		if (!ASSERT.test(block.text) && collectors.size === 0) continue;
		for (const c of collectors) {
			// Compared against anything, not only a literal: `Stages.Count ==
			// Counted` is a floor too — it ties the scan's result to a number
			// derived elsewhere, so an empty scan fails.
			//
			// The second alternative is the comma form. `assert_eq(#rows, 3)`
			// is exactly as strong a floor as `#rows == 3`, but the size sits
			// next to a comma rather than an operator, so an operator-only
			// pattern rated the stricter spelling as no floor at all. Both
			// argument orders count: `assert_eq(3, #rows)` is the same claim.
			const size = `(?:${c}\\s*\\.\\s*(?:Length|Count)|#\\s*${c})`;
			const re = new RegExp(
				`${size}\\s*(?:>|>=|!=|~=|==)\\s*\\w` +
					`|(?:Assert\\w*|assert_\\w+)\\s*\\(\\s*${size}\\s*,` +
					`|(?:Assert\\w*|assert_\\w+)\\s*\\(\\s*[\\w."']+\\s*,\\s*${size}\\s*[,)]` +
					// A boolean flag has no size to compare. Asserting it directly IS
					// the floor, and a stricter one than any count: it ties the loop to
					// the exact shape it was supposed to find, so an empty scan leaves
					// the flag false and the assertion fails.
					`|(?:Assert\\w*|assert_\\w+)\\s*\\(\\s*${c}\\s*[,)]` +
					// A position kept from the match: positive means something matched.
					`|(?:Assert\\w*|assert_\\w+)\\s*\\(\\s*${c}\\s*(?:>|>=)\\s*\\d`
			);
			if (re.test(src)) {
				floored = true;
				break;
			}
		}
		// A collector HELPER — a scanning function that only gathers and returns,
		// with the assertions in its caller — is floored by whatever the caller
		// asserts about the returned list. The caller binds it to its OWN name
		// (`Walkers := _WalkerEntryPoints()`), so matching on the helper's internal
		// variable finds nothing. Any size assertion in the file is therefore taken
		// as the floor: a file that asserts a scan result is non-empty anywhere is
		// not the shape this pattern is about.
		// A size floor anywhere in the same block counts, whatever it is on. A scan
		// over a file list is floored by `#files > 0` — no files, nothing scanned —
		// even though the collector the loop fills is `offenders`. A block that
		// asserts some collection is non-empty has thought about vacuity.
		if (
			!floored &&
			/(?:Assert\w*|assert_\w+)\s*\([^\n]*(?:#\s*\w+|\.\s*(?:Length|Count))\s*(?:>|>=|~=|!=)\s*0/.test(
				block.text
			)
		) {
			floored = true;
		}

		// The caller's floor is just as often a plain counter it increments while
		// iterating (`Checked >= 11`) as a size read on the list, so both count.
		// A helper that asserts by itself is one of them when it returns its count.
		const returned = [...counters].some((c) =>
			new RegExp(`\\breturn\\b[^\\n]*\\b${c}\\b`).test(block.text)
		);
		if (!floored && (returned || !ASSERT.test(block.text))) {
			const CALLER_FLOOR =
				/(?:Assert\w*|assert_\w+)\s*\([^\n]*(?:(?:\.\s*(?:Length|Count)|#\s*\w+)\s*(?:>|>=|==|~=|!=)\s*\w|\b\w+\s*(?:>|>=)\s*\d)/;
			if (CALLER_FLOOR.test(src)) floored = true;
		}

		// The subject of the scan is itself asserted non-nil, and it came from a
		// locator that returns nil on a miss.
		//
		// helpers.read_driver_source(selector) searches the driver tree for a
		// declaration and returns nil when it finds none. So `assert_true(src ~=
		// nil)` is not a null check — it is the statement "the selector matched a
		// real file", which is precisely the vacuity this pattern hunts. Without
		// this, the most careful shape in the suite (locate by symbol, assert the
		// locate worked, then scan) was rated as no floor at all, while a bare
		// `#lines > 0` on an unchecked read was rated as one.
		const subject = rows[idx].match(/\bfor\b[^\n]*?\b(\w+)\s*[:.]\s*(?:gmatch|gfind)\s*\(/);
		if (subject && /read_driver_source\s*\(|read_file\s*\(/.test(src)) {
			const nilFloor = new RegExp(
				`(?:Assert\\w*|assert_\\w+)\\s*\\(${CALL_ARGUMENTS}\\b${subject[1]}\\b\\s*(?:~=|!=)\\s*nil`
			);
			if (nilFloor.test(src)) floored = true;
		}
		if (floored) continue;

		out.push({
			file: rel(file),
			line: block.start + idx,
			text: rows[idx].trim(),
			detail: 'scan loop never asserts it matched anything — a broken pattern passes'
		});
	}
	return out;
}

const PATTERNS = {
	tautology: 'Assertion that cannot fail (Assert(true) / assert_true(true))',
	'vacuous-absence': 'Absence assertion on a _DriverFuncBodyOrEmpty() that may be empty',
	'dead-test': 'Test body that asserts nothing, or a Test() never registered',
	'pcall-only': 'Assertion on a pcall status — proves "did not crash", nothing else',
	'corpus-skip': 'Early return when a corpus could not be loaded — a missing contract passes',
	'unfloored-scan': 'Source-scan loop that never asserts it matched anything',
	'message-witness': 'Caught error message as the only throw witness — Error("") reads as no throw',
	'bare-try': 'Assertion inside a try with no catch or finally — AHK swallows its failure',
	'pcall-swallow': 'Assertion inside a pcall whose status is dropped — Lua swallows its failure'
};

function scan() {
	const findings = {
		tautology: [],
		'vacuous-absence': [],
		'dead-test': [],
		'pcall-only': [],
		'corpus-skip': [],
		'unfloored-scan': [],
		'message-witness': [],
		'bare-try': [],
		'pcall-swallow': []
	};
	for (const tree of TREES) {
		const files = testSources(tree.dir, tree.ext);
		if (files.length === 0) throw new Error(`no test of ${tree.name} in ${rel(tree.dir)}`);
		for (const file of files) {
			const src = fs.readFileSync(file, 'utf8');
			findings.tautology.push(...findTautologies(file, src, tree.ext));
			findings['dead-test'].push(...findDeadTests(file, src, tree.ext));
			findings['corpus-skip'].push(...findCorpusSkips(file, src, tree.ext));
			findings['unfloored-scan'].push(...findUnflooredScans(file, src, tree.ext));
			if (tree.ext === '.ahk') {
				findings['vacuous-absence'].push(...findVacuousAbsence(file, src));
				findings['message-witness'].push(...findMessageWitnesses(file, src));
				findings['bare-try'].push(...findBareTryAssertions(file, src));
			} else {
				findings['pcall-only'].push(...findPcallOnly(file, src));
				findings['pcall-swallow'].push(...findPcallSwallowedAssertions(file, src));
			}
		}
	}
	return findings;
}

/**
 * Reads the recorded counts. Without one of them the ratchet compares nothing, so a
 * missing or damaged baseline is refused and never taken for an absent limit.
 * @returns {Record<string, number>} The count each pattern may reach.
 */
function readBaseline() {
	const recorded = JSON.parse(fs.readFileSync(BASELINE_PATH));
	for (const key of Object.keys(PATTERNS))
		if (!Number.isSafeInteger(recorded?.[key]) || recorded[key] < 0)
			throw new Error(`${rel(BASELINE_PATH)} holds no count of ${key}`);
	return recorded;
}

/** Reads the command line, refusing what it does not know: a typo would judge nothing. */
function parseArguments(args) {
	const options = { verbose: false, update: false, only: null };
	for (const argument of args) {
		const pattern = /^--pattern=(.*)$/.exec(argument)?.[1];
		if (argument === '--list') options.verbose = true;
		else if (argument === '--update-baseline') options.update = true;
		else if (Object.hasOwn(PATTERNS, pattern)) options.only = pattern;
		else throw new Error(`unknown argument ${argument}`);
	}
	return options;
}

function main(args = process.argv.slice(2)) {
	const { verbose, update, only } = parseArguments(args);

	const findings = scan();
	const counts = Object.fromEntries(Object.entries(findings).map(([k, v]) => [k, v.length]));

	if (update) {
		const recorded = readBaseline();
		const raised = Object.keys(PATTERNS).filter((key) => counts[key] > recorded[key]);
		if (raised.length > 0) {
			const said = raised.map((key) => `${key} ${recorded[key]} -> ${counts[key]}`).join(', ');
			console.error(`find-false-greens: a count only goes down, nothing written: ${said}`);
			return 1;
		}
		fs.writeFileSync(BASELINE_PATH, JSON.stringify(counts, null, '\t') + '\n');
		console.log(`find-false-greens: baseline written to ${rel(BASELINE_PATH)}`);
		console.log(JSON.stringify(counts, null, '\t'));
		return 0;
	}

	console.log('find-false-greens: tests that cannot fail\n');
	const baseline = readBaseline();
	let regressions = 0;

	for (const [key, label] of Object.entries(PATTERNS)) {
		if (only && only !== key) continue;
		const list = findings[key];
		const max = baseline[key];
		const over = list.length > max;
		if (over) regressions += list.length - max;

		console.log(
			`  ${over ? 'OVER  ' : 'ok    '} ${String(list.length).padStart(4)}  ${key.padEnd(16)} baseline ${max}`
		);
		console.log(`         ${label}`);

		if (verbose || over) {
			// When over budget, print everything: the tool cannot know WHICH
			// occurrence is new, and pointing at the wrong line wastes more time
			// than printing the full list.
			for (const f of list) {
				console.log(`           ${f.file}:${f.line}${f.detail ? `  — ${f.detail}` : ''}`);
				if (verbose) console.log(`               ${f.text.slice(0, 120)}`);
			}
		}
		console.log('');
	}

	console.log('  Not detectable here — hunt these by hand (see the false-green-tests skill):');
	console.log('   - a harness that stubs the very function the test claims to verify');
	console.log('   - a source-grep pinning the current SPELLING of the code, not the invariant\n');

	if (regressions > 0) {
		console.error(
			`find-false-greens: ${regressions} new occurrence(s) above baseline — the ratchet only turns down.`
		);
		console.error(
			'Make the test able to fail (skill false-green-tests); --update-baseline refuses a higher count.'
		);
		return 1;
	}
	const total = Object.values(counts).reduce((a, b) => a + b, 0);
	const baseTotal = Object.values(baseline).reduce((a, b) => a + b, 0);
	console.log(`find-false-greens: within baseline (${total} vs ${baseTotal}).`);
	if (total < baseTotal)
		console.log(
			'Some patterns dropped — re-run with --update-baseline to lock the improvement in.'
		);
	return 0;
}

module.exports = {
	TREES,
	ahkAllFunctionBlocks,
	ahkBlockEnd,
	ahkCall,
	ahkCodeLines,
	ahkContinuationLines,
	ahkEnclosingFunction,
	ahkFunctionBlocks,
	ahkStatementEnd,
	ahkStructuralCode,
	ahkTopLevelCalls,
	findBareTryAssertions,
	findCorpusSkips,
	findDeadTests,
	findMessageWitnesses,
	findPcallOnly,
	findPcallSwallowedAssertions,
	findTautologies,
	findUnflooredScans,
	findVacuousAbsence,
	luaCloseParen,
	luaBlockEnd,
	luaItBlocks,
	luaMask,
	main
};

if (require.main === module) process.exit(main());
