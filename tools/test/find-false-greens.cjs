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

const REPO_ROOT = path.resolve(__dirname, '..', '..');

// The three test trees. Windows is AHK, macOS and Linux are Lua.
const TREES = [
	{ name: 'windows', dir: appPath('windows', 'tests'), ext: '.ahk' },
	{ name: 'macos', dir: appPath('macos', 'tests'), ext: '.lua' },
	{ name: 'linux', dir: appPath('linux', 'tests'), ext: '.lua' }
];

// Baseline: the highest count each pattern is allowed to reach. Regenerate with
// --update-baseline ONLY after deliberately accepting the new occurrences.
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
	return path.relative(REPO_ROOT, p).replace(/\\/g, '/');
}

/** Strips a whole-line comment so a commented-out example is never a finding. */
function isComment(line, ext) {
	return ext === '.ahk' ? /^\s*;/.test(line) : /^\s*--/.test(line);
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
	const data = new Array(lines.length).fill(false);
	let open = false;
	for (let i = 0; i < lines.length; i++) {
		if (open) {
			if (/^[ \t]*\)/.test(lines[i])) open = false;
			else data[i] = true;
		} else if (/^[ \t]*\((?:[ \t]+[^()]*)?$/.test(lines[i])) open = true;
	}
	return data;
}

/**
 * Masks physical AHK quoted data and trailing comments in one lexical pass.
 * A quote of the other kind remains data; a backtick escapes the next quoted character.
 * @param {string} line One physical source line.
 * @returns {string} Code whose braces can be counted without string/comment data.
 */
function ahkStructuralCode(line) {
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
		if (ch === '"' || ch === "'") quote = ch;
		else code += ch;
	}
	return code;
}

/**
 * Splits an AHK source into its function definitions, tracking WHICH open brace
 * belongs to a function versus to a control block. Distinguishing the two is the
 * whole point: `Test(...)` inside a top-level `Loop Files { … }` is a normal
 * generated-test idiom, while `Test(...)` inside a function body never runs.
 * @param {string} src - Full file text.
 * @returns {{name: string, start: number, end: number, text: string}[]} Blocks.
 */
function ahkFunctionBlocks(src) {
	const lines = src.split(/\r?\n/);
	const blocks = [];
	let current = null;
	let depth = 0;

	for (let i = 0; i < lines.length; i++) {
		const line = lines[i];
		if (isComment(line, '.ahk')) {
			if (current) current.body.push(line);
			continue;
		}
		// A definition is `Name(params) {` — a call site never carries a trailing brace.
		if (!current) {
			const m = line.match(/^([ \t]*)([A-Za-z_]\w*)\s*\([^()]*\)\s*\{/);
			if (m && !isControlKeyword(m[2])) {
				current = { name: m[2], start: i + 1, body: [] };
				depth = 0;
			}
		}
		if (!current) continue;

		current.body.push(line);
		// Ignore braces inside strings and trailing comments: a `"{"` literal would
		// otherwise unbalance the whole file and swallow every later function.
		const code = ahkStructuralCode(line);
		for (const ch of code) {
			if (ch === '{') depth++;
			else if (ch === '}') depth--;
		}
		if (depth <= 0) {
			blocks.push({
				name: current.name,
				start: current.start,
				end: i + 1,
				text: current.body.join('\n')
			});
			current = null;
		}
	}
	return blocks;
}

/**
 * Every AHK function definition at ANY nesting depth, by brace matching.
 *
 * ahkFunctionBlocks tracks one block at a time, so a function defined INSIDE
 * another is invisible to it. That is not a rare shape here: the corpus and
 * scan files define their result callback inside the helper that registers it,
 * and one of those bodies was empty — a test that could not fail, skipped by
 * the dead-test check because the callback name resolved to nothing and an
 * unresolvable name was quietly treated as fine.
 * @param {string} src - Full file text.
 * @returns {Map<string, {name: string, start: number, text: string}>} By name.
 */
function ahkAllFunctionBlocks(src) {
	const lines = src.split(/\r?\n/);
	const found = new Map();
	for (let i = 0; i < lines.length; i++) {
		if (isComment(lines[i], '.ahk')) continue;
		const m = lines[i].match(/^[ \t]*([A-Za-z_]\w*)\s*\([^()]*\)\s*\{/);
		if (!m || isControlKeyword(m[1])) continue;
		let depth = 0;
		const body = [];
		let j = i;
		for (; j < lines.length; j++) {
			body.push(lines[j]);
			const code = ahkStructuralCode(lines[j]);
			for (const ch of code) {
				if (ch === '{') depth++;
				else if (ch === '}') depth--;
			}
			if (j > i || depth <= 0) {
				if (depth <= 0) break;
			}
		}
		if (!found.has(m[1])) found.set(m[1], { name: m[1], start: i + 1, text: body.join('\n') });
	}
	return found;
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
	const lines = src.split(/\r?\n/);
	const owners = new Array(lines.length).fill(null);
	// Stack entries hold the function name a block belongs to, or null for a
	// control block (Loop/if/try), which must NOT mask an outer function.
	const stack = [];
	const data = ahkContinuationLines(lines);
	for (let i = 0; i < lines.length; i++) {
		const line = lines[i];
		if (isComment(line, '.ahk')) continue;
		for (let k = stack.length - 1; k >= 0; k--) {
			if (stack[k]) {
				owners[i] = stack[k];
				break;
			}
		}
		// String data opens and closes no block of this file.
		if (data[i]) continue;
		const raw = line.match(/^[ \t]*([A-Za-z_]\w*)\s*\([^()]*\)\s*\{/);
		const def = raw && !isControlKeyword(raw[1]) ? raw : null;
		const code = ahkStructuralCode(line);
		let first = true;
		for (const ch of code) {
			if (ch === '{') {
				stack.push(def && first ? def[1] : null);
				first = false;
			} else if (ch === '}') {
				stack.pop();
			}
		}
	}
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
	/\bAssertTrue\s*\(\s*(?:true|1)\s*[,)]/,
	/\bAssert\s*\(\s*(?:true|1)\s*[,)]/,
	/\bassert_true\s*\(\s*true\s*[,)]/,
	/\bassert\s*\(\s*true\s*[,)]/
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
function findVacuousAbsence(file, src) {
	const out = [];
	for (const block of ahkFunctionBlocks(src)) {
		const vars = new Set();
		for (const m of block.text.matchAll(/(\w+)\s*:=\s*_DriverFuncBodyOrEmpty\s*\(/g))
			vars.add(m[1]);
		if (vars.size === 0) continue;

		const proven = new Set();
		for (const v of vars) {
			const explicit = new RegExp(
				`Assert\\w*\\(\\s*(?:!\\s*)?(?:${v}\\s*!==?\\s*""|StrLen\\(\\s*${v}\\s*\\)\\s*>|${v}\\s*==?\\s*"")`
			);
			const presence = new RegExp(`InStr\\(\\s*${v}\\b[^\\r\\n]*?\\)\\s*(?:>\\s*0|>=\\s*1)`);
			if (explicit.test(block.text) || presence.test(block.text)) proven.add(v);
		}

		block.text.split('\n').forEach((line, idx) => {
			if (isComment(line, '.ahk') || !/Assert/.test(line)) return;
			for (const v of vars) {
				if (proven.has(v)) continue;
				const absence = new RegExp(
					`(?:InStr\\(\\s*${v}\\b[^\\r\\n]*?\\)\\s*(?:==?|<)\\s*(?:0|1)\\b|!\\s*InStr\\(\\s*${v}\\b)`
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
let sharedAhkBlocks = null;

/**
 * Every AHK function of the scanned trees by name. The AHK suite is one process
 * with one global namespace, so a test may delegate to an asserting helper that
 * another test file defines; the delegation walk still has to reach an assertion.
 * The scripts under fixtures/ run in a process of their own: a function of theirs
 * is no helper of the suite, and must not hide the suite's own of that name.
 * @returns {Map<string, {name: string, start: number, text: string}>} By name.
 */
function sharedAhkFunctionBlocks() {
	if (sharedAhkBlocks) return sharedAhkBlocks;
	sharedAhkBlocks = new Map();
	for (const tree of TREES) {
		if (tree.ext !== '.ahk') continue;
		for (const file of testSources(tree.dir, tree.ext)) {
			if (rel(file).includes('/tests/fixtures/')) continue;
			for (const [name, blk] of ahkAllFunctionBlocks(fs.readFileSync(file, 'utf8'))) {
				if (!sharedAhkBlocks.has(name)) sharedAhkBlocks.set(name, blk);
			}
		}
	}
	return sharedAhkBlocks;
}

function findDeadTests(file, src, ext) {
	const out = [];

	if (ext === '.lua') {
		src.split(/\r?\n/).forEach((line, i) => {
			if (isComment(line, ext)) return;
			if (/\bit\s*\(\s*(?:"[^"]*"|'[^']*')\s*,\s*function\s*\(\s*\)\s*end\s*\)/.test(line)) {
				out.push({ file: rel(file), line: i + 1, text: line.trim(), detail: 'empty test body' });
			}
		});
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

	/** True when the body asserts, throws, or reaches something that does. */
	const proves = (block, depth, seen) => {
		if (!block || seen.has(block.name)) return false;
		seen.add(block.name);
		if (/\bAssert\w*\s*\(|\bthrow\b/.test(block.text)) return true;
		if (depth <= 0) return false;
		// Match bare identifiers, not just call syntax: the common idiom here passes
		// the asserting body to a fixture helper BY REFERENCE
		// (`_FIL_WithFeatures(Map(…), _FIL_SomethingBody)`), and a `Name(`-only
		// regex reads that as a test asserting nothing.
		for (const m of block.text.matchAll(/\b([A-Za-z_]\w*)\b/g)) {
			if (m[1] === block.name) continue;
			const next = byName.get(m[1]) ?? sharedAhkFunctionBlocks().get(m[1]);
			if (next && proves(next, depth - 1, seen)) return true;
		}
		return false;
	};

	// The title is any expression, not necessarily a plain literal. It is often
	// built by concatenation so the count appears in the run — and
	// test_no_duplicate_defaults did exactly that around an EMPTY body, which a
	// string-literal-only pattern skipped entirely. Greedy up to the last comma
	// takes the callback whatever the title is made of.
	for (const m of src.matchAll(/^[ \t]*Test\s*\([^\n]*,\s*([A-Za-z_]\w*)\s*\)/gm)) {
		// A bound callback (`Body.Bind("state", Setup)`) registers Body: the last
		// identifier is one of its arguments, which may be a setup asserting
		// nothing by design or the asserting body a fixture wrapper runs. Either
		// of the two proving is enough.
		const bound = /,\s*([A-Za-z_]\w*)\.Bind\(/.exec(m[0]);
		const callback = m[1];
		const block = byName.get(callback);
		if (!block) continue;
		const boundProves =
			bound && byName.has(bound[1]) && proves(byName.get(bound[1]), DELEGATION_DEPTH, new Set());
		if (!boundProves && !proves(block, DELEGATION_DEPTH, new Set())) {
			out.push({
				file: rel(file),
				line: block.start,
				text: `${callback}()`,
				detail: 'registered test body asserts nothing'
			});
		}
	}

	const owners = ahkEnclosingFunction(src);
	const lines = src.split(/\r?\n/);
	// A child script written as continuation data neither calls nor registers here.
	const data = ahkContinuationLines(lines);
	// A function is "reached" when the file calls it from outside any function,
	// with or without arguments: a registration helper is often called once per
	// corpus (`_Register("updates")`). A definition always opens its brace on the
	// header line here (see ahkEnclosingFunction), so a bare call cannot be one.
	const reached = new Set();
	lines.forEach((line, i) => {
		if (isComment(line, '.ahk') || owners[i] || data[i]) return;
		const m = line.match(/^[ \t]*([A-Za-z_]\w*)\s*\(.*\)\s*$/);
		if (m) reached.add(m[1]);
	});
	lines.forEach((line, i) => {
		if (isComment(line, '.ahk') || !owners[i] || data[i]) return;
		if (!/^\s*Test\s*\(\s*["']/.test(line)) return;
		// Walk outward: a chain of helpers is fine as long as the outermost one runs.
		if (reached.has(owners[i])) return;
		out.push({
			file: rel(file),
			line: i + 1,
			text: line.trim(),
			detail: `Test() sits in ${owners[i]}(), which the file never calls at top level`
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
	let depth = 1;
	let quote = null;
	for (let k = match.index + match[0].length; k < line.length; k++) {
		const ch = line[k];
		if (quote) {
			if (ch === '\\') k++;
			else if (ch === quote) quote = null;
		} else if (ch === '"' || ch === "'") quote = ch;
		else if (ch === '(') depth++;
		else if (ch === ')' && --depth === 0) return /^\s*,\s*false\s*[,)]/.test(line.slice(k + 1));
	}
	return false;
}

// A status assertion can be a necessary exception-isolation check within a
// behavioral test. Only consider later assertions in the same registered test;
// never borrow an assertion from the next test or from a comment.
function hasLaterBehavioralAssertion(lines, at, statusVars) {
	let start = at;
	while (start >= 0 && !/^([\t ]*)(?:(?:helpers|h)\.)?it\s*\(.*\bfunction\s*\(/.test(lines[start]))
		start--;
	if (start < 0) return false;
	const indent = lines[start].match(/^[\t ]*/)[0];
	let end = start + 1;
	while (
		end < lines.length &&
		!(lines[end].startsWith(indent) && /^end\s*\)/.test(lines[end].slice(indent.length)))
	)
		end++;
	const statuses = new Set(statusVars);
	for (let j = start + 1; j < end; j++) {
		if (isComment(lines[j], '.lua')) continue;
		const assignment = lines[j].match(/\blocal\s+(\w+)(?:\s*,[^=]+)?\s*=\s*pcall\s*\(/);
		if (assignment) statuses.add(assignment[1]);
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
		const m = lines[i].match(/local\s+(\w+)\s*(?:,\s*([\w, ]+?))?\s*=\s*pcall\s*\(/);
		if (!m) continue;
		const statusVar = m[1];
		// A test that ALSO asserts on the pcall's returned value is doing real
		// work — the status check is just a precondition. Only flag the case
		// where the status is the sole thing ever asserted.
		const resultVars = (m[2] || '')
			.split(',')
			.map((s) => s.trim())
			.filter(Boolean);
		const window = lines
			.slice(i + 1, Math.min(i + 12, lines.length))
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
		if (isComment(lines[i], ext)) continue;
		const m = lines[i].match(assign);
		if (!m) continue;
		const v = m[1];
		const guard = isAhk
			? new RegExp(`^\\s*if\\s*\\(?\\s*!?\\s*${v}\\s*(?:==?=?\\s*""|\\)?\\s*(?:\\{|$))`)
			: new RegExp(`^\\s*if\\s+(?:not\\s+${v}\\b|${v}\\s*==\\s*nil)`);
		for (let j = i + 1; j < Math.min(i + 5, lines.length); j++) {
			if (isComment(lines[j], ext)) continue;
			if (!guard.test(lines[j])) continue;
			// The guard is only a false green when its body gives up silently.
			const body = lines.slice(j, Math.min(j + 4, lines.length)).join('\n');
			if (/\bAssert\w*\s*\(|\bassert\w*\s*\(|\bthrow\b|\berror\s*\(|\bTest\s*\(/.test(body)) break;
			if (/^\s*return\b|\breturn\s+end\b/m.test(body)) {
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
	const lines = src.split(/\r?\n/);
	const owners = ahkEnclosingFunction(src);
	const functions = ahkAllFunctionBlocks(src);
	const escape = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

	for (let i = 0; i < lines.length; i++) {
		if (isComment(lines[i], '.ahk')) continue;
		const code = ahkStructuralCode(lines[i]);
		const opener = code.match(/\bcatch\b[^{]*?\bas\s+(\w+)/i);
		if (!opener) continue;
		const errVar = opener[1];

		// The catch body: the braced block it opens, or its single next statement.
		// Braces are counted from the `catch` keyword on, because the usual
		// spelling `} catch as E {` closes the try block on the same line.
		let last = i;
		if (/\{\s*$/.test(code)) {
			let depth = 0;
			for (let j = i; j < lines.length; j++) {
				const counted = j === i ? code.slice(opener.index) : ahkStructuralCode(lines[j]);
				for (const ch of counted) {
					if (ch === '{') depth++;
					else if (ch === '}') depth--;
				}
				last = j;
				if (depth <= 0) break;
			}
		} else {
			while (last + 1 < lines.length && isComment(lines[last + 1], '.ahk')) last++;
			last = Math.min(last + 1, lines.length - 1);
		}
		const body = lines.slice(i, last + 1).filter((l) => !isComment(l, '.ahk'));
		if (body.some((l) => /[\w\]]\s*:=\s*true\b/i.test(ahkStructuralCode(l)))) continue;

		const assign = new RegExp(
			`(?:^|[\\s,{}])([A-Za-z_][\\w.]*(?:\\[[^\\]\\n]+\\])?)\\s*:=\\s*${errVar}\\.Message\\s*(?:[,}]|;.*)?$`
		);
		for (let k = 0; k < body.length; k++) {
			const m = body[k].match(assign);
			if (!m) continue;
			const target = m[1];
			const at = lines.indexOf(body[k], i);
			// A property outlives its method, so it is judged anywhere in the file; a
			// plain local only inside the function that owns the catch.
			const owner = owners[at];
			const scope =
				/[.[]/.test(target) || !owner || !functions.has(owner)
					? lines
					: functions.get(owner).text.split(/\r?\n/);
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
			const judged = scope.find((l) => !isComment(l, '.ahk') && l !== body[k] && empty.test(l));
			if (!judged) continue;
			out.push({
				file: rel(file),
				line: at + 1,
				text: body[k].trim(),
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
			inBlockComment = !/\*\/\s*$/.test(line.replace(/^\s*\/\*/, ''));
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
		const text = code[j];
		for (let k = j === line ? col : 0; k < text.length; k++) {
			if (text[k] === '{') depth++;
			else if (text[k] === '}' && --depth === 0) return { line: j, col: k + 1 };
		}
	}
	return { line: code.length - 1, col: code[code.length - 1].length };
}

/** Index of the next line holding code at or after `from`, or -1. */
function ahkNextCodeLine(code, from) {
	for (let j = from; j < code.length; j++) if (code[j].trim() !== '') return j;
	return -1;
}

let assertingAhkFunctions = null;

/**
 * Names of the suite's functions whose own body asserts. The suite shares one
 * namespace, so a helper defined in support/ or in another test file counts.
 * One level of delegation is resolved, as for the dead-test check.
 * @returns {Set<string>} Function names.
 */
function ahkAssertingFunctions() {
	if (assertingAhkFunctions) return assertingAhkFunctions;
	assertingAhkFunctions = new Set();
	for (const [name, block] of sharedAhkFunctionBlocks()) {
		const body = ahkCodeLines(block.text.split(/\r?\n/)).slice(1).join('\n');
		if (AHK_ASSERTION_CALL.test(body)) assertingAhkFunctions.add(name);
	}
	return assertingAhkFunctions;
}

function findBareTryAssertions(file, src) {
	const out = [];
	const lines = src.split(/\r?\n/);
	const code = ahkCodeLines(lines);
	// The file's own helpers count even when it is read outside the suite tree,
	// as when an older revision is checked from history.
	const asserting = new Set(ahkAssertingFunctions());
	for (const [name, block] of ahkAllFunctionBlocks(src)) {
		const body = ahkCodeLines(block.text.split(/\r?\n/)).slice(1).join('\n');
		if (AHK_ASSERTION_CALL.test(body)) asserting.add(name);
	}
	const assertsIn = (text) => {
		if (AHK_ASSERTION_CALL.test(text)) return true;
		for (const m of text.matchAll(/(?<![\w.])([A-Za-z_]\w*)\s*\(/g))
			if (asserting.has(m[1]) && !isControlKeyword(m[1])) return true;
		return false;
	};

	for (let i = 0; i < code.length; i++) {
		for (const opener of code[i].matchAll(/(?:^|[{}])\s*(try)\b(?!\s*:)/gi)) {
			const after = opener.index + opener[0].length;
			let rest = code[i].slice(after);
			let bodyText;
			let end;
			let startLine = i;
			let startCol = after;
			if (rest.trim() === '') {
				startLine = ahkNextCodeLine(code, i + 1);
				if (startLine < 0) continue;
				startCol = 0;
				rest = code[startLine];
			}
			const brace = rest.indexOf('{');
			const blockStatement = /^\s*\{/.test(rest) || /\{\s*$/.test(rest);
			if (blockStatement && brace >= 0) {
				end = ahkBlockEnd(code, startLine, startCol + brace);
				const parts = [code[startLine].slice(startCol)];
				for (let j = startLine + 1; j < end.line; j++) parts.push(code[j]);
				if (end.line > startLine) parts.push(code[end.line].slice(0, end.col));
				bodyText = parts.join('\n');
			} else {
				// A single statement ends where its brackets balance and the next line
				// does not continue it with a leading operator or comma.
				let last = startLine;
				let depth = 0;
				let text = rest;
				const parts = [];
				for (;;) {
					parts.push(text);
					for (const ch of text) {
						if ('([{'.includes(ch)) depth++;
						else if (')]}'.includes(ch)) depth--;
					}
					const next = ahkNextCodeLine(code, last + 1);
					if (next < 0) break;
					if (depth <= 0 && !AHK_CONTINUATION_LINE.test(code[next])) break;
					last = next;
					text = code[next];
				}
				end = { line: last, col: code[last].length };
				bodyText = parts.join('\n');
			}
			if (!assertsIn(bodyText)) continue;

			// The handler follows the body: on the closing line (`} finally {`) or on
			// the next line holding code.
			let follow = code[end.line].slice(end.col);
			if (follow.trim() === '') {
				const next = ahkNextCodeLine(code, end.line + 1);
				follow = next < 0 ? '' : code[next];
			}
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
function luaMask(src) {
	const out = src.split('');
	const blank = (from, to) => {
		for (let k = from; k < to; k++) if (out[k] !== '\n') out[k] = ' ';
	};
	const longClose = (at) => {
		const m = src.slice(at).match(/^\[(=*)\[/);
		if (!m) return -1;
		const close = src.indexOf(`]${m[1]}]`, at + m[0].length);
		return close < 0 ? src.length : close + m[1].length + 2;
	};
	for (let i = 0; i < src.length; i++) {
		const ch = src[i];
		if (ch === '-' && src[i + 1] === '-') {
			const end = longClose(i + 2);
			const stop = end >= 0 ? end : (src.indexOf('\n', i) + 1 || src.length + 1) - 1;
			blank(i, stop);
			i = stop - 1;
		} else if (ch === '[' && /^\[=*\[/.test(src.slice(i, i + 64))) {
			const end = longClose(i);
			blank(i + 1, end - 1);
			i = end - 1;
		} else if (ch === '"' || ch === "'") {
			let j = i + 1;
			while (j < src.length && src[j] !== ch && src[j] !== '\n') j += src[j] === '\\' ? 2 : 1;
			blank(i + 1, j);
			i = j;
		}
	}
	return out.join('');
}

/** Offset just after the bracket that closes the one opened at `open`. */
function luaCloseParen(masked, open) {
	let depth = 0;
	for (let k = open; k < masked.length; k++) {
		if (masked[k] === '(') depth++;
		else if (masked[k] === ')' && --depth === 0) return k + 1;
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
		let depth = 0;
		let end = masked.length;
		const re = /\b(?:function|do|then|repeat)\b|\b(?:end|until)\b/g;
		re.lastIndex = m.index;
		for (let t = re.exec(masked); t; t = re.exec(masked)) {
			depth += /^(?:end|until)$/.test(t[0]) ? -1 : 1;
			// `while … do` and `for … do` open one block with two keywords.
			if (
				t[0] === 'do' &&
				/\b(?:while|for)\b[^\n]*$/.test(masked.slice(m.index, t.index).split('\n').pop())
			)
				depth--;
			if (depth === 0) {
				end = t.index;
				break;
			}
		}
		if (LUA_ASSERTION_CALL.test(masked.slice(m.index + m[0].length, end))) asserting.add(name);
	}

	for (const m of masked.matchAll(/(?<![\w.:])x?pcall\s*\(/g)) {
		const open = m.index + m[0].length - 1;
		const close = luaCloseParen(masked, open);
		const args = masked.slice(open + 1, close - 1);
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
			const next = new RegExp(`(?<![\\w.:])${assigned[1]}(?![\\w])`).exec(masked.slice(close));
			const reassigned =
				next &&
				/(?:^|\n)[ \t]*(?:local[ \t]+)?(?:\w+[ \t]*,[ \t]*)*$/.test(
					masked.slice(0, close + next.index)
				) &&
				/^\w+[ \t]*(?:,[^=\n]*)?=(?!=)/.test(masked.slice(close + next.index));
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
			text: (lines[line - 1] || '').trim(),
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
	const out = [];
	for (let i = 0; i < lines.length; i++) {
		if (!/\bit\s*\(/.test(lines[i])) continue;
		let depth = 0;
		let j = i;
		for (; j < lines.length; j++) {
			// Every Lua block opener, not just `function`. Counting only functions
			// made a `for … do … end` inside the case close the case early, so the
			// block text stopped before its own assertions and every floor after a
			// loop looked absent.
			depth += (lines[j].match(/\b(?:function|do|then|repeat)\b/g) || []).length;
			depth -= (lines[j].match(/\b(?:end|until)\b/g) || []).length;
			if (j > i && depth <= 0) break;
		}
		out.push({ start: i + 1, text: lines.slice(i, j + 1).join('\n') });
		i = j;
	}
	return out;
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
function findUnflooredScans(file, src, ext) {
	const out = [];
	const isAhk = ext === '.ahk';
	// Lua has no ahkFunctionBlocks equivalent; an it("…", function() … end) case
	// is the right unit — it is what passes or fails.
	const blocks = isAhk ? ahkFunctionBlocks(src) : luaItBlocks(src);
	// A loop driven by a regex search over source text.
	const LOOP = isAhk
		? /\b(?:while|loop)\b[^\n]*\bRegExMatch\s*\(/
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
			// `[\s\S]` rather than `[^\n]`: an assertion whose message is long
			// enough to wrap is written across three lines, and the counter is on
			// the first while the closing paren is on the third. Refusing to cross
			// a newline meant the longest, most carefully explained floors were the
			// ones the detector could not see. Bounded so it cannot run to the end
			// of the file and call a distant mention a floor.
			const re = new RegExp(`(?:Assert\\w*|assert_\\w+)\\s*\\([\\s\\S]{0,200}?\\b${c}\\b`);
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
		if (!floored) {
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
		if (!floored && collectors.size > 0 && !ASSERT.test(block.text)) {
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
		if (!floored) {
			const subject = (rows[idx] || '').match(
				/\bfor\b[^\n]*?\b(\w+)\s*[:.]\s*(?:gmatch|gfind)\s*\(/
			);
			if (subject && /read_driver_source\s*\(|read_file\s*\(/.test(src)) {
				const nilFloor = new RegExp(
					`(?:Assert\\w*|assert_\\w+)\\s*\\([\\s\\S]{0,120}?\\b${subject[1]}\\b\\s*(?:~=|!=)\\s*nil`
				);
				if (nilFloor.test(src)) floored = true;
			}
		}
		if (floored) continue;

		// A block with no assertion and no collector is a dead test; findDeadTests
		// owns that, and reporting it twice helps nobody.
		if (!ASSERT.test(block.text) && collectors.size === 0) continue;

		out.push({
			file: rel(file),
			line: block.start + idx,
			text: (rows[idx] || '').trim(),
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
	const recorded = JSON.parse(fs.readFileSync(BASELINE_PATH, 'utf8'));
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
		else if (Object.hasOwn(PATTERNS, pattern ?? '')) options.only = pattern;
		else throw new Error(`unknown argument ${argument}`);
	}
	return options;
}

function main(args = process.argv.slice(2)) {
	const { verbose, update, only } = parseArguments(args);

	const findings = scan();
	const counts = Object.fromEntries(Object.entries(findings).map(([k, v]) => [k, v.length]));

	if (update) {
		fs.writeFileSync(BASELINE_PATH, JSON.stringify(counts, null, '\t') + '\n', 'utf8');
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
			'If an occurrence is genuinely justified, say why in the test and re-run with --update-baseline.'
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
	ahkContinuationLines,
	ahkEnclosingFunction,
	ahkFunctionBlocks,
	findBareTryAssertions,
	findCorpusSkips,
	findDeadTests,
	findMessageWitnesses,
	findPcallOnly,
	findPcallSwallowedAssertions,
	findTautologies,
	findUnflooredScans,
	findVacuousAbsence,
	main
};

if (require.main === module) process.exit(main());
