// tools/test/test-format-toml-importable.cjs

/**
 * ==============================================================================
 * MODULE: format_toml CLI — Behavioral / Importability Guard
 * DESCRIPTION:
 * {tools}/format_toml.py is a load-bearing dev tool: the pre-commit hook and the
 * "Validate · hotstrings" CI job shell out to it, and any silent breakage (an
 * import error from the tools.lib.paths SSOT, a mangled CLI contract) surfaces
 * only when a contributor tries to commit. Nothing in the JS validation layer
 * ever executed the script, so a regression could ship unnoticed.
 *
 * ROOT CAUSE ENCODED:
 * This guard invokes the real interpreter on the real script and asserts the two
 * halves of its documented contract that a breakage would violate:
 *   1. A bare invocation (no args) is a usage error — it must exit 1 and print
 *      the usage banner, never exit 0 (a script that imports cleanly but no
 *      longer reaches main() would regress this).
 *   2. `<file> --preview` formats deterministically — sections and keys are
 *      sorted alphabetically and styled headers are emitted — while leaving the
 *      input file byte-for-byte untouched (preview must never write to disk).
 *   3. Explicitly ordered hotstrings retain their physical rule sequence and
 *      repeated array boundaries while normal format/check enforce layout,
 *      syntax admission and unchanged decoded values.
 *
 * FEATURES & RATIONALE:
 * 1. Interpreter-agnostic: probes `python3` then `python` and uses the first
 *    that answers `--version` with status 0, so it runs unchanged on the ubuntu
 *    CI runner (python3) and a Windows dev box (python; the Store `python3` shim
 *    exits non-zero and is skipped).
 * 2. Owned fixtures: the preview fixture lives in an OS temp directory. Ordered
 *    hotstrings use a temporary directory under this root for repository-relative
 *    CLI diagnostics. Both are removed in `finally`; tracked sources stay intact.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const { readSpelled } = require('./lib/spelled-paths.cjs');
const { matching } = require('../lib/path_pattern.cjs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const { isDeepStrictEqual } = require('util');
const { parse } = require('smol-toml');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const SCRIPT = repoPaths.abs('tools', 'format_toml.py');

// python3 first (ubuntu CI), python second (Windows dev — its Store python3 shim
// exits non-zero on --version and is skipped by the status check below).
const PY_CANDIDATES = ['python3', 'python'];

// Unsorted, header-less input: sections and keys are both out of alphabetical
// order so a correct run must visibly reorder them.
const FIXTURE_CONTENT = '[banana]\nzebra = "1"\napple = "2"\n\n[apple]\nkey = "3"\n';

let _pass = 0;
let _fail = 0;
const _results = [];

/**
 * Records a single assertion outcome for the TAP report.
 * @param {string} name - Human-readable assertion label.
 * @param {boolean} ok - Whether the assertion held.
 * @param {string} [detail] - Diagnostic printed as a TAP comment on failure.
 */
function test(name, ok, detail) {
	_pass += ok ? 1 : 0;
	_fail += ok ? 0 : 1;
	_results.push({ name, ok, detail });
}

/**
 * Emits the TAP summary and exits non-zero if any assertion failed.
 */
function report() {
	const total = _pass + _fail;
	console.log('TAP version 14');
	console.log(`1..${total}`);
	let i = 1;
	for (const r of _results) {
		console.log(`${r.ok ? 'ok' : 'not ok'} ${i++} - ${r.name}`);
		if (!r.ok && r.detail) console.log(`  # ${r.detail}`);
	}
	console.log(`# passed: ${_pass}/${total}`);
	if (_fail > 0) {
		console.log(`# FAILED: ${_fail} test(s)`);
		process.exit(1);
	}
}

/**
 * Returns the first interpreter that answers `--version` with exit status 0.
 * @returns {string|null} The interpreter command, or null when none is usable.
 */
function resolvePython() {
	for (const cand of PY_CANDIDATES) {
		const probe = spawnSync(cand, ['--version'], { encoding: 'utf8' });
		if (!probe.error && probe.status === 0) return cand;
	}
	return null;
}

const PYTHON = resolvePython();
if (!PYTHON) {
	console.log('TAP version 14');
	console.log('1..0');
	console.log('# FAILED: no python interpreter found (tried: ' + PY_CANDIDATES.join(', ') + ')');
	process.exit(1);
}

const fixtureDir = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-fmttoml-'));
const fixturePath = path.join(fixtureDir, 'fixture.toml');
// Hotstring diagnostics use repository-relative paths, so own one temporary
// directory under this root and remove it after every outcome.
const hotstringDir = fs.mkdtempSync(path.join(ROOT, '.format-hotstrings-'));
const hotstringPath = path.join(hotstringDir, 'ordered.toml');
const directive = '# format_toml: preserve-rule-order';
const orderedInput = `${directive}
[_meta]
description = "Ordered fixture"

# Keep the first family comment.
  [[names]]\x20\x20
  "zeta"    =    { output = "Zeta", is_word = true }\x20\x20\x20
# Keep the intervening family comment.
[[abbreviations]]
"alpha" = { output = "ALPHA", is_word = true }
[[names]]
"beta"  =  { output = "Beta", is_word = true }   # inline note
`;
const orderedExpected = `${directive}
[_meta]
description = "Ordered fixture"

# Keep the first family comment.
[[names]]
"zeta" = { output = "Zeta", is_word = true }
# Keep the intervening family comment.
[[abbreviations]]
"alpha" = { output = "ALPHA", is_word = true }
[[names]]
"beta" = { output = "Beta", is_word = true } # inline note
`;
const hotstrings = (check = false) =>
	spawnSync(PYTHON, [SCRIPT, '--hotstrings', hotstringPath, ...(check ? ['--check'] : [])], {
		cwd: ROOT,
		encoding: 'utf8'
	});

try {
	// 1) Bare invocation is a usage error — exit 1 and print the usage banner.
	const bare = spawnSync(PYTHON, [SCRIPT], { cwd: ROOT, encoding: 'utf8' });
	test(
		'bare invocation exits 1 (usage), not 0',
		bare.status === 1,
		`status=${bare.status}\n${bare.stdout}${bare.stderr}`
	);
	test(
		'bare invocation prints the usage banner',
		/Usage:\s*format_toml\.py/.test(bare.stdout + bare.stderr),
		bare.stdout + bare.stderr
	);

	// 2) --preview on a real file: deterministic sort + styled headers, no write.
	fs.writeFileSync(fixturePath, FIXTURE_CONTENT, 'utf8');
	const prev = spawnSync(PYTHON, [SCRIPT, fixturePath, '--preview'], {
		cwd: ROOT,
		encoding: 'utf8'
	});
	const out = prev.stdout || '';

	test(
		'--preview exits 0 on a valid file',
		prev.status === 0,
		`status=${prev.status}\n${out}${prev.stderr}`
	);

	const idxApple = out.indexOf('[apple]');
	const idxBanana = out.indexOf('[banana]');
	test(
		'sections sorted alphabetically ([apple] before [banana])',
		idxApple !== -1 && idxBanana !== -1 && idxApple < idxBanana,
		`idxApple=${idxApple} idxBanana=${idxBanana}\n${out}`
	);

	const bananaBody = idxBanana === -1 ? '' : out.slice(idxBanana);
	const idxKeyApple = bananaBody.indexOf('apple = "2"');
	const idxKeyZebra = bananaBody.indexOf('zebra = "1"');
	test(
		'keys sorted within a section (apple before zebra under [banana])',
		idxKeyApple !== -1 && idxKeyZebra !== -1 && idxKeyApple < idxKeyZebra,
		`idxKeyApple=${idxKeyApple} idxKeyZebra=${idxKeyZebra}\n${bananaBody}`
	);

	test(
		'styled section headers are emitted for both sections',
		out.includes('# ======= Apple =======') && out.includes('# ======= Banana ======='),
		out
	);

	test(
		'--preview writes nothing to disk (file byte-identical)',
		fs.readFileSync(fixturePath, 'utf8') === FIXTURE_CONTENT,
		fs.readFileSync(fixturePath, 'utf8')
	);

	// A trigger that holds « = » is one key: « <=> » once became « < = > », which
	// nobody types, and a trigger that begins with « = » was dropped.
	const equals = `[[symbols]]\n"<=>★" = { output = "⇔" }\n"=/=>★" = { output = "a = b" }\n" =$" = { output = "<=" }\n'a=b' = { output = "\\"=\\"" }\n"\\"=" = { output = "q" }\n`;
	fs.writeFileSync(fixturePath, equals, 'utf8');
	const kept = spawnSync(PYTHON, [SCRIPT, fixturePath], { cwd: ROOT, encoding: 'utf8' });
	const keptText = fs.readFileSync(fixturePath, 'utf8');
	test(
		'a quoted key keeps the « = » it holds',
		kept.status === 0 && isDeepStrictEqual(parse(keptText), parse(equals)),
		kept.stdout + kept.stderr + keptText
	);

	fs.writeFileSync(hotstringPath, orderedInput, 'utf8');
	const unformatted = hotstrings(true);
	test(
		'marked misformatted rules fail --check without mutation',
		unformatted.status === 1 && fs.readFileSync(hotstringPath, 'utf8') === orderedInput,
		unformatted.stdout + unformatted.stderr
	);
	const formatted = hotstrings();
	test(
		'marked rules normalize layout while preserving sequence, metadata, comments and repeated arrays',
		formatted.status === 0 && fs.readFileSync(hotstringPath, 'utf8') === orderedExpected,
		formatted.stdout + formatted.stderr + fs.readFileSync(hotstringPath, 'utf8')
	);
	const repeated = hotstrings();
	const canonicalCheck = hotstrings(true);
	test(
		'ordered normal formatting is idempotent and canonical --check passes',
		repeated.status === 0 &&
			canonicalCheck.status === 0 &&
			fs.readFileSync(hotstringPath, 'utf8') === orderedExpected,
		repeated.stdout + repeated.stderr + canonicalCheck.stdout + canonicalCheck.stderr
	);

	const malformed = orderedExpected + '"broken" = { output = "unterminated }\n';
	fs.writeFileSync(hotstringPath, malformed, 'utf8');
	const invalid = hotstrings();
	test(
		'marked invalid TOML is refused before any file write',
		invalid.status !== 0 &&
			/Invalid ordered hotstring TOML/.test(invalid.stderr) &&
			fs.readFileSync(hotstringPath, 'utf8') === malformed,
		invalid.stdout + invalid.stderr
	);
	const inlineHeader = `${directive}\n[_meta]\ndescription = "Header comment fixture"\n[[names]] # first header note\n"zeta"    =    { output = "Zeta" }\n`;
	fs.writeFileSync(hotstringPath, inlineHeader, 'utf8');
	const unsupportedHeaderCheck = hotstrings(true);
	const unsupportedHeaderWrite = hotstrings();
	test(
		'an unsupported first array header refuses normal format and --check without treating rules as metadata',
		unsupportedHeaderCheck.status !== 0 &&
			unsupportedHeaderWrite.status !== 0 &&
			/Unsupported ordered hotstring array header/.test(unsupportedHeaderWrite.stderr) &&
			fs.readFileSync(hotstringPath, 'utf8') === inlineHeader,
		unsupportedHeaderCheck.stdout +
			unsupportedHeaderCheck.stderr +
			unsupportedHeaderWrite.stdout +
			unsupportedHeaderWrite.stderr
	);
	const multilineMetadata = `${directive}\n[_meta]\ndescription = """meaningful trailing spaces  \nnext line"""\n[[names]]\n"zeta"    =    { output = "Zeta" }\n`;
	fs.writeFileSync(hotstringPath, multilineMetadata, 'utf8');
	const multiline = hotstrings();
	test(
		'multiline metadata retains meaningful trailing spaces by refusing a value-changing normalization',
		multiline.status !== 0 &&
			/would change TOML values/.test(multiline.stderr) &&
			fs.readFileSync(hotstringPath, 'utf8') === multilineMetadata,
		multiline.stdout + multiline.stderr
	);
	const unsupported = orderedExpected + 'unquoted = { output = "Unsupported record" }\n';
	fs.writeFileSync(hotstringPath, unsupported, 'utf8');
	const unsupportedResult = hotstrings();
	test(
		'marked valid TOML outside the existing quoted-rule dialect is refused without dropping bytes',
		unsupportedResult.status !== 0 &&
			/Unsupported ordered hotstring record/.test(unsupportedResult.stderr) &&
			fs.readFileSync(hotstringPath, 'utf8') === unsupported,
		unsupportedResult.stdout + unsupportedResult.stderr
	);

	// The same three rules without the directive retain the ordinary sorter.
	// Inline comments are part of the ordered contract; use the ordinary
	// formatter's established comment-free entry dialect for this control.
	const unmarked = orderedExpected.replace(directive + '\n', '').replace(' # inline note', '');
	fs.writeFileSync(hotstringPath, unmarked, 'utf8');
	const sorted = hotstrings();
	const sortedText = fs.readFileSync(hotstringPath, 'utf8');
	test(
		'unmarked files still sort and group sections rather than inherit an order exemption',
		sorted.status === 0 &&
			sortedText.indexOf('[[abbreviations]]') >= 0 &&
			sortedText.indexOf('[[abbreviations]]') < sortedText.indexOf('[[names]]') &&
			sortedText.indexOf('"alpha"') >= 0 &&
			sortedText.indexOf('"beta"') >= 0 &&
			sortedText.indexOf('"beta"') < sortedText.indexOf('"zeta"') &&
			(sortedText.match(/\[\[names\]\]/g) ?? []).length === 1,
		sorted.stdout + sorted.stderr + sortedText
	);

	// French collation: an accented first letter sorts with its base letter,
	// never after « z », and a ligature as its two letters.
	const collation = (order) =>
		'[_meta]\ndescription = "Collation fixture"\n\n[[words]]\n' +
		order.map((t) => `"${t}" = { output = "${t.toUpperCase()}" }\n`).join('');
	const accentAfterZ = collation(['abeille', 'zèbre', 'été', 'cœur', 'coeur', 'col']);
	fs.writeFileSync(hotstringPath, accentAfterZ, 'utf8');
	const accentCheck = hotstrings(true);
	test(
		'a file with « été » after « zèbre » fails --check',
		accentCheck.status === 1 && fs.readFileSync(hotstringPath, 'utf8') === accentAfterZ,
		accentCheck.stdout + accentCheck.stderr
	);
	const accentFormat = hotstrings();
	const accentText = fs.readFileSync(hotstringPath, 'utf8');
	const position = (trigger) => accentText.indexOf(`"${trigger}" =`);
	test(
		'the formatter sorts « été » before « zèbre » and « cœur » beside « coeur »',
		accentFormat.status === 0 &&
			position('abeille') < position('coeur') &&
			position('coeur') < position('cœur') &&
			position('cœur') < position('col') &&
			position('col') < position('été') &&
			position('été') < position('zèbre'),
		accentFormat.stdout + accentFormat.stderr + accentText
	);

	// A named file that does not exist fails instead of being skipped.
	const absent = spawnSync(
		PYTHON,
		[SCRIPT, '--hotstrings', path.join(hotstringDir, 'absent.toml'), '--check'],
		{ cwd: ROOT, encoding: 'utf8' }
	);
	test(
		'a missing hotstring file fails --check instead of being skipped',
		absent.status === 1 && /missing/.test(absent.stdout),
		absent.stdout + absent.stderr
	);

	// --all covers every rule file of the catalogue, language folders included,
	// and every layout extension's hotstrings/ folder: the hand-written list it
	// replaced named two moved files and never named a language pack's subfolder.
	// The catalogue is the hotstrings catalog package (the app tree's copy is a
	// generated mount): the common rules, then every language pack.
	const catalogue = repoPaths.abs('hotstrings.catalog', 'common', 'catalogue');
	const languages = repoPaths.abs('hotstrings.catalog', 'languages');
	const expected = [];
	const walk = (dir) => {
		for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
			const full = path.join(dir, entry.name);
			if (entry.isDirectory()) walk(full);
			else if (
				entry.name.endsWith('.toml') &&
				!(dir === catalogue && ['_index.toml', 'defaults.toml'].includes(entry.name))
			)
				expected.push(full);
		}
	};
	walk(catalogue);
	walk(languages);
	const registry = repoPaths.abs('layouts.registry');
	for (const layout of fs.readdirSync(registry, { withFileTypes: true })) {
		const folder = path.join(registry, layout.name, 'hotstrings');
		if (!layout.isDirectory() || !fs.existsSync(folder)) continue;
		for (const name of fs.readdirSync(folder))
			if (name.endsWith('.toml')) expected.push(path.join(folder, name));
	}
	const all = spawnSync(PYTHON, [SCRIPT, '--hotstrings', '--all', '--check'], {
		cwd: ROOT,
		encoding: 'utf8'
	});
	const listed = (all.stdout.match(/^\s+(?:ok|FAIL)\s+(.+)$/gm) ?? []).map((line) =>
		path.resolve(ROOT, line.replace(/^\s+(?:ok|FAIL)\s+/, '').trim())
	);
	const uncovered = expected.filter((file) => !listed.includes(path.resolve(file)));
	test(
		'--all checks every catalogue and layout-extension hotstring file, language folders included',
		expected.some((file) => /[\\/]french[\\/]/.test(file)) && uncovered.length === 0,
		`not checked: ${uncovered.map((file) => path.relative(ROOT, file)).join(', ')}`
	);
	test('the shipped hotstring files are sorted and formatted', all.status === 0, all.stdout);

	// The first sorter dropped 17 shipped rules on 2026-05-16, each for the
	// comment after it. Every shipped file, shuffled and commented, keeps its rules.
	const rulesOf = (text) => {
		const { _meta: _, ...sections } = parse(text);
		return Object.fromEntries(
			Object.entries(sections).map(([name, blocks]) => [name, Object.assign({}, ...blocks)])
		);
	};
	const scrambledPath = path.join(hotstringDir, 'scrambled.toml');
	const formatScrambled = (text) => {
		fs.writeFileSync(scrambledPath, text);
		const run = spawnSync(PYTHON, [SCRIPT, '--hotstrings', scrambledPath], {
			cwd: ROOT,
			encoding: 'utf8'
		});
		return { run, text: fs.readFileSync(scrambledPath, 'utf8') };
	};
	const losses = expected.flatMap((file) => {
		const original = fs.readFileSync(file, 'utf8');
		let noted = 0;
		const scrambled = original
			.split(/\n(?=\[\[)/)
			.map((block, index) => {
				if (index === 0) return block;
				const [header, ...lines] = block.split('\n');
				const kept = lines.filter((line) => line && !line.startsWith('# ='));
				return [header, ...kept.reverse()].join('\n');
			})
			.join('\n')
			.replace(/^".*\}$/gm, (line) => (noted++ % 3 ? line : `${line}  # note ${noted}.`));
		const { run, text } = formatScrambled(scrambled);
		const notes = (text.match(/^# note \d+\.$/gm) ?? []).length;
		const same = isDeepStrictEqual(rulesOf(text), rulesOf(original));
		return run.status === 0 && same && notes === Math.ceil(noted / 3) ? [] : [file];
	});
	test(
		'formatting any hotstring file keeps every rule and every comment',
		losses.length === 0,
		`rules or comments lost: ${losses.map((file) => path.relative(ROOT, file)).join(', ')}`
	);
	const unreadable = '[_meta]\nx = 1\n[[a]]\n"b" = { output = "c" } trailing\n';
	const refused = formatScrambled(unreadable);
	test(
		'a line the formatter cannot read is refused, and the file is left as it was',
		refused.run.status !== 0 && refused.text === unreadable,
		refused.run.stdout
	);

	// The pre-commit hook formats the same files --all checks: its old pattern
	// matched the catalogue root only and never formatted a language pack.
	const hook = readSpelled(path.join(ROOT, '.husky', 'pre-commit'));
	const include = hook.match(matching`grep -E "(\^\({hotstrings}[^"]+)"`);
	const exclude = hook.match(/grep -v -E "([^"]+)"/);
	// The shell removes the backslash that keeps the final dollar for grep.
	const [included, excluded] = [include, exclude].map(
		(found) => found && new RegExp(found[1].replaceAll('\\$', '$'))
	);
	const relative = expected.map((file) => path.relative(ROOT, file).split(path.sep).join('/'));
	const unhooked = include
		? relative.filter((file) => !included.test(file) || excluded?.test(file))
		: relative;
	test(
		'the pre-commit hook formats every hotstring file --all checks',
		include !== null && exclude !== null && unhooked.length === 0,
		`not formatted by the hook: ${unhooked.join(', ')}`
	);
	test(
		'the pre-commit hook leaves the catalogue index and defaults alone',
		exclude !== null &&
			excluded.test(repoPaths.rel('hotstrings.catalog', 'common', 'catalogue', '_index.toml')) &&
			excluded.test(repoPaths.rel('hotstrings.catalog', 'common', 'catalogue', 'defaults.toml')),
		exclude ? exclude[1] : 'no exclusion pattern'
	);
} finally {
	fs.rmSync(fixtureDir, { recursive: true, force: true });
	fs.rmSync(hotstringDir, { recursive: true, force: true });
}

report();
