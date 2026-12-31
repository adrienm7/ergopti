#!/usr/bin/env node
// tools/lint/lint-conventions.js
// Cross-platform convention linter for .ahk and .lua source files.
//
// Checks enforced:
//   1. File header   — first non-empty line must be a comment containing a relative path
//   2. No Co-Authored-By — recent commits must not contain Co-Authored-By or Claude-Session trailers
//   3. No PascalCase TOML keys — keys in config/**/*.toml must start with lowercase
//   4. Section spacing — major sections need 5 blank lines before, minor 3
//   5. Banner alignment — = counts must match title line length exactly
//   6. Hex colour literals — only the theme files may spell a colour; the others are held to
//      tools/lint/baselines/hex-literal-baseline.json, which can only shrink
//
// Every check takes the checkout it reads, so the tests run the lint on planted
// trees.
//
// Usage:
//   node tools/lint/lint-conventions.js [--fail-on-violations] [--warn-only]
//     [--fix-banners] [--fix-unbalanced] [--fix-spacing] [--update-hex-baseline]
//   Exit code 0 = clean (or warn-only), 1 = violations found (when --fail-on-violations).

import { existsSync, readFileSync, writeFileSync, readdirSync } from 'node:fs';
import { join, relative, dirname, extname, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { execSync } from 'node:child_process';
import repoPaths from '#paths';
import hexColours from './hex-colours.cjs';
import moduleMounts from '../build/build-module-mounts.cjs';
const { expand: repoExpand } = repoPaths;
const { mountList } = moduleMounts;

const { REPO_ROOT } = repoPaths;

/** Collects the violations of one run, each as a line under the checkout. */
function reporter(root) {
	const found = { root, violations: 0 };
	found.warn = (file, line, msg) => {
		const rel = relative(root, file).split(sep).join('/');
		const loc = line != null ? `:${line}` : '';
		console.warn(`  WARN  ${rel}${loc}  ${msg}`);
		found.violations++;
	};
	return found;
}

// ──────────────────────────────────────────────────────────────────────────────
// Helpers
// ──────────────────────────────────────────────────────────────────────────────

/** The TOML files of the maintainer's configuration checkout, where there is one. */
function siblingToml(folder) {
	if (!existsSync(folder)) return [];
	return readdirSync(folder, { recursive: true })
		.filter((file) => file.endsWith('.toml') && !NOT_OURS.test(file.split(sep).join('/')))
		.map((file) => join(folder, file));
}

const BOM = '\uFEFF';

/** The lines of a source, without its byte order mark and line endings. */
function readLines(file) {
	return readFileSync(file, 'utf8').replace(BOM, '').replace(/\r\n/g, '\n').split('\n');
}

/**
 * Rewrites the lines of a source in place, keeping its mark and line endings.
 * @param {string} file The source.
 * @param {(lines: string[]) => boolean} edit Changes the lines; true when it did.
 * @returns {boolean} Whether the file was written.
 */
function rewrite(file, edit) {
	const raw = readFileSync(file, 'utf8');
	const lines = raw.replace(BOM, '').replace(/\r\n/g, '\n').split('\n');
	if (!edit(lines)) return false;
	const content = (raw.startsWith(BOM) ? BOM : '') + lines.join('\n');
	writeFileSync(file, raw.includes('\r\n') ? content.replace(/\n/g, '\r\n') : content);
	return true;
}

// ──────────────────────────────────────────────────────────────────────────────
// Check 1 — File header comment
// ──────────────────────────────────────────────────────────────────────────────

const AHK_COMMENT = /^;\s*\S/;
const LUA_COMMENT = /^---?\s*\S/;
// Path-like: contains a slash and a dot (e.g. "core/logger/engine/logger.ahk")
const PATH_LIKE = /[/\\][^/\\]+\.[a-z]+/i;

function checkFileHeader({ root, warn }, file) {
	const top = readLines(file).slice(0, 5);
	const index = top.findIndex((line) => line.trim() !== '');
	if (index === -1) {
		warn(file, 1, 'File is empty or has no content in first 5 lines');
		return;
	}
	const first = top[index];
	const firstIdx = index + 1;

	const ext = extname(file);
	const isComment = ext === '.ahk' ? AHK_COMMENT.test(first) : LUA_COMMENT.test(first);
	if (!isComment) {
		warn(file, firstIdx, `First non-empty line is not a comment: ${first.slice(0, 60)}`);
		return;
	}
	// A driver's entry point stands beside its modules: it has no path to name
	// (the file-header audit leaves it out too).
	const folder = relative(root, dirname(file)).split(sep).join('/');
	if (!ENTRY_FOLDERS.includes(folder) && !PATH_LIKE.test(first)) {
		warn(file, firstIdx, `Header comment does not look like a file path: ${first.slice(0, 60)}`);
	}
}

// ──────────────────────────────────────────────────────────────────────────────
// Check 2 — No Co-Authored-By in recent commits
// ──────────────────────────────────────────────────────────────────────────────

export function checkNoCoAuthor(report) {
	// Integrating either published release history must not require rewriting it.
	// New commits, including unpublished second parents, remain in the checked set.
	const options = { cwd: report.root, encoding: 'utf8' };
	// Outside a repository this fails: a history nobody read holds no proof.
	execSync('git rev-parse --git-dir', options);
	const exists = (ref) => {
		try {
			execSync(`git rev-parse --quiet --verify ${ref}`, options);
			return true;
		} catch {
			return false;
		}
	};
	// A repository before its first commit has no message yet.
	if (!exists('HEAD')) return;
	// A checkout without a release ref keeps that history checked.
	const published = ['refs/remotes/origin/dev', 'refs/remotes/origin/main'].filter(exists);
	const range = published.length ? `HEAD --not ${published.join(' ')}` : '-20';
	const log = execSync(`git log ${range} --format=%B`, options);

	const lines = log.split('\n');
	lines.forEach((line, i) => {
		if (/^\s*(?:co-authored-by|claude-session):/i.test(line)) {
			console.warn(
				`  WARN  git-log:${i + 1}  Tool attribution trailer found in recent commit: ${line.trim()}`
			);
			report.violations++;
		}
	});
}

// ──────────────────────────────────────────────────────────────────────────────
// Check 3 — No PascalCase TOML keys
// ──────────────────────────────────────────────────────────────────────────────

const TOML_KEY_RE = /^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=/;

function checkTomlKeys({ warn }, file) {
	const lines = readLines(file);
	lines.forEach((line, i) => {
		// A comment or a section header does not start like a key.
		const m = TOML_KEY_RE.exec(line);
		if (!m) return;
		const key = m[1];
		if (/^[A-Z]/.test(key)) {
			warn(file, i + 1, `PascalCase TOML key: "${key}" — use snake_case`);
		}
	});
}

// ──────────────────────────────────────────────────────────────────────────────
// Check 4 — Section spacing (AHK and Lua)
// ──────────────────────────────────────────────────────────────────────────────

// Major: ======= Title ======= (7 = on each side). Lua banners legitimately use
// either "--" (the language's own comment marker, the dominant convention) or
// "---" (the EmmyLua docstring marker, used where a banner opens right after a
// module docstring) — both must be recognized, or spacing goes unchecked.
// Minor: ===== Title ===== (5 = on each side).
const SECTIONS = [
	{ name: 'Major', ahk: /^; ={7} .+ ={7}$/, lua: /^---? ={7} .+ ={7}$/, rules: 2, blanks: 5 },
	{ name: 'Minor', ahk: /^; ={5} .+ ={5}$/, lua: /^---? ={5} .+ ={5}$/, rules: 1, blanks: 3 }
];

/** The blank lines missing before each section of a file, last section first. */
function missingBlanks(file, lines) {
	const language = extname(file) === '.ahk' ? 'ahk' : 'lua';
	const found = [];
	for (const [index, line] of lines.entries()) {
		const section = SECTIONS.find((one) => one[language].test(line));
		if (!section) continue;
		// The title is preceded by its rule lines: blanks are counted before them.
		const banner = index - section.rules;
		if (banner < 0) continue;
		let blanks = 0;
		while (lines[banner - 1 - blanks]?.trim() === '') blanks++;
		if (blanks < section.blanks) found.unshift({ index, banner, section, blanks });
	}
	return found;
}

function checkSectionSpacing({ warn }, file) {
	for (const { index, section, blanks } of missingBlanks(file, readLines(file)).reverse())
		warn(
			file,
			index + 1,
			`${section.name} section needs ${section.blanks} blank lines before it, found ${blanks}`
		);
}

/** Inserts the missing blank lines, from the last section so no index moves. */
function fixSpacingInFile(file) {
	return rewrite(file, (lines) => {
		const missing = missingBlanks(file, lines);
		for (const { banner, section, blanks } of missing)
			lines.splice(banner, 0, ...Array(section.blanks - blanks).fill(''));
		return missing.length > 0;
	});
}

// ──────────────────────────────────────────────────────────────────────────────
// Check 5 — Banner alignment
// ──────────────────────────────────────────────────────────────────────────────

// A title line: marker + 5 or 7 = + title + 5 or 7 =. The marker is THIS line's
// own, never assumed from the file extension: Lua banners use "--" or "---".
const TITLE = /^(;|---?) (={5,7}) (.+) (={5,7})$/;
const RULE = /^(;|---?) (=+)$/;

/** The contiguous rule lines on one side of a title, nearest first. */
function ruleRun(lines, title, step) {
	const run = [];
	for (let k = title + step; RULE.test(lines[k]); k += step) run.push(k);
	return run;
}

/** Convention 2: a major banner (7 « = ») has 2 rule lines a side, a minor one 1. */
const rulesOf = (equals) => (equals === 7 ? 2 : 1);

/** The rule line a title asks for: as long as the title line, with its marker. */
const ruleLine = (marker, equals, title) =>
	`${marker} ${'='.repeat(equals + 1 + title.length + 1 + equals)}`;

function checkBannerAlignment({ warn }, file) {
	const lines = readLines(file);

	lines.forEach((line, i) => {
		const m = line.match(TITLE);
		if (!m) return;
		const [, marker, left, title, right] = m;

		if (left.length !== right.length) {
			warn(file, i + 1, `Unbalanced = counts: ${left.length} left vs ${right.length} right`);
			return;
		}

		const expectedLength = ruleLine(marker, left.length, title).length;
		const expectedRules = rulesOf(left.length);

		// Both the COUNT and the length of the rule lines are checked: looking only
		// at the adjacent lines once let banners with one rule line, or none, pass.
		for (const [side, run] of [
			['above', ruleRun(lines, i, -1)],
			['below', ruleRun(lines, i, 1)]
		]) {
			if (run.length !== expectedRules) {
				warn(
					file,
					i + 1,
					`${left.length === 7 ? 'Major' : 'Minor'} banner needs ${expectedRules} rule line(s) ${side} the title, found ${run.length}`
				);
			}
			for (const adj of run) {
				const [, own] = lines[adj].match(RULE);
				if (own !== marker) {
					warn(
						file,
						adj + 1,
						`Banner marker '${own}' does not match title line marker '${marker}'`
					);
					continue;
				}
				if (lines[adj].length !== expectedLength) {
					warn(
						file,
						adj + 1,
						`Banner line length ${lines[adj].length} does not match title line length ${expectedLength}`
					);
				}
			}
		}
	});
}

// ──────────────────────────────────────────────────────────────────────────────
// Fix — Banner alignment auto-fixer
// ──────────────────────────────────────────────────────────────────────────────

function fixBannersInFile(file) {
	return rewrite(file, (lines) => {
		let changed = false;
		for (let i = 0; i < lines.length; i++) {
			const m = lines[i].match(TITLE);
			if (!m) continue;
			const [, marker, left, title, right] = m;
			if (left.length !== right.length) continue; // unbalanced — skip
			const bannerLine = ruleLine(marker, left.length, title);
			const expectedRules = rulesOf(left.length);

			// A rule line of the run belongs to this title: marker and length both.
			for (const adj of [...ruleRun(lines, i, -1), ...ruleRun(lines, i, 1)]) {
				if (lines[adj] !== bannerLine) {
					lines[adj] = bannerLine;
					changed = true;
				}
			}

			// INSERT the missing rule lines; never delete a surplus one: it may close
			// a module docstring above a badly spaced banner. A surplus stays a
			// warning for a human to read.
			const below = ruleRun(lines, i, 1).length;
			if (below < expectedRules) {
				lines.splice(i + 1, 0, ...Array(expectedRules - below).fill(bannerLine));
				changed = true;
			}
			const above = ruleRun(lines, i, -1).length;
			if (above < expectedRules) {
				lines.splice(i - above, 0, ...Array(expectedRules - above).fill(bannerLine));
				// The title moved down by however many lines were inserted above it.
				i += expectedRules - above;
				changed = true;
			}
		}
		return changed;
	});
}

// ──────────────────────────────────────────────────────────────────────────────
// Fix — Unbalanced = counts (balance title lines, then fix adjacent banners)
// ──────────────────────────────────────────────────────────────────────────────

function fixUnbalancedInFile(file) {
	return rewrite(file, (lines) => {
		let changed = false;
		for (const [i, line] of lines.entries()) {
			const m = line.match(TITLE);
			if (!m) continue;
			const [, marker, left, title, right] = m;
			if (left.length === right.length) continue; // already balanced
			// Use the larger side as the canonical count
			const equals = Math.max(left.length, right.length);
			lines[i] = `${marker} ${'='.repeat(equals)} ${title} ${'='.repeat(equals)}`;
			// The adjacent rule lines take this title's marker and length.
			for (const adj of [i - 1, i + 1])
				if (RULE.test(lines[adj])) lines[adj] = ruleLine(marker, equals, title);
			changed = true;
		}
		return changed;
	});
}

// ──────────────────────────────────────────────────────────────────────────────
// Check 6 — AHK Anti-patterns
// ──────────────────────────────────────────────────────────────────────────────

function checkAhkAntiPatterns({ warn }, file) {
	const raw = readFileSync(file, 'utf8');
	// Strip comments to check for code anti-patterns
	const codeOnly = raw.replace(/;.*$/gm, '').replace(/\/\*[\s\S]*?\*\//g, '');

	if (codeOnly.includes('JSON.parse(')) {
		warn(file, null, `JSON.parse() is not valid AHK. Use JsonParse() instead.`);
	}

	// Check for UIA wrapper guard where the selection is read, inputhook.ahk.
	// The guard was originally _UIA_WRAP_PAIRS.Has; after the refactor to
	// WrapSymbols_GetActivePairs() the equivalent check is .Has(Char) on that call.
	// The map may also be snapshotted into a local first — `X := WrapSymbols_GetActivePairs()`
	// then `X.Has(Char)` — which is the preferred form (one lookup, consistent
	// membership-vs-value read), so that pattern counts as a valid guard too.
	if (file.includes('inputhook.ahk')) {
		const hasUiaCall = codeOnly.includes('GetUIASelection');
		const hasOldGuard = codeOnly.includes('_UIA_WRAP_PAIRS.Has');
		const hasNewGuard = codeOnly.includes('WrapSymbols_GetActivePairs().Has');
		// Snapshot form: any var assigned from WrapSymbols_GetActivePairs() whose .Has is checked.
		let hasSnapshotGuard = false;
		const snapRe = /(\w+)\s*:=\s*WrapSymbols_GetActivePairs\(\)/g;
		let snap;
		while ((snap = snapRe.exec(codeOnly)) !== null) {
			if (codeOnly.includes(`${snap[1]}.Has`)) {
				hasSnapshotGuard = true;
				break;
			}
		}
		if (hasUiaCall && !hasOldGuard && !hasNewGuard && !hasSnapshotGuard) {
			warn(
				file,
				null,
				`GetUIASelection used without an active-pairs .Has guard. This causes severe lag.`
			);
		}
	}

	// Check for Lua-style comments in AHK files which evaluate as pre-decrements
	const lines = readLines(file);
	lines.forEach((line, i) => {
		if (/^\s*--\s/.test(line)) {
			warn(file, i + 1, `Lua-style comment (-- comment) found in AHK file.`);
		}
	});
}

// ──────────────────────────────────────────────────────────────────────────────
// Check 7 — Web UI Checks
// ──────────────────────────────────────────────────────────────────────────────

function checkWebUiAntiPatterns({ root, warn }) {
	const scriptPath = join(root, repoExpand('{ergoptia.shared}/ui/changelog/script.js'));
	const stylePath = join(root, repoExpand('{ergoptia.shared}/ui/changelog/style.css'));

	const script = readFileSync(scriptPath).toString();
	if (
		!script.includes('btnGh.style.display = "none"') &&
		!script.includes("btnGh.style.display = 'none'")
	) {
		warn(scriptPath, null, `Does not hide GitHub button on clearContent().`);
	}
	if (!/\.btn-github\s*\{[^}]*display:\s*none;/.test(readFileSync(stylePath))) {
		warn(stylePath, null, `Does not hide .btn-github by default.`);
	}
}

// ──────────────────────────────────────────────────────────────────────────────
// Check 8 — AHK String Escaping (v2 style)
// ──────────────────────────────────────────────────────────────────────────────

function checkAhkStringEscaping({ warn }, file) {
	const raw = readFileSync(file, 'utf8');
	// wrap_symbols_config.ahk legitimately uses `" to embed literal double-quotes
	// inside TOML strings built via concatenation — no single-quote alternative exists.
	if (file.includes('wrap_symbols_config.ahk')) return;

	// Line-based, and comments are skipped. The rule discourages WRITING a
	// backtick-escaped quote in a string literal; a comment explaining why one
	// was wrong is the opposite of the problem. Widening this linter to
	// adapters/ surfaced exactly that — shell_runner.ahk documents a historical
	// StrReplace bug involving `" and was flagged for describing it.
	//
	// The old whole-file match also reported no line number, so locating the
	// offender meant searching by hand.
	raw.split(/\r?\n/).forEach((line, i) => {
		if (line.trim().startsWith(';')) return;
		if (!line.includes('`"')) return;
		warn(
			file,
			i + 1,
			`Found backtick-escaped quote (\`"). Prefer single-quoted strings '...' for cleaner Regex/literals in AHK v2.`
		);
	});
}

// ──────────────────────────────────────────────────────────────────────────────
// Check 9 — Hex colour literals outside the theme
// ──────────────────────────────────────────────────────────────────────────────

// The files that own a colour. Every other source file reaches a colour through a
// theme token (var(--theme-*)) or the generated native palette.
const THEME_OWNER_FILES = new Set([
	repoExpand('{ergoptia.shared}/ui/theme.css'),
	// The colour scale's source (its validated palettes are pairs of colours) and
	// the sheet codegen-web-theme-scale.cjs computes from it.
	repoExpand('{ergoptia.shared}/core/ui/data/web_theme_scale.toml'),
	repoExpand('{ergoptia.shared}/ui/_generated/theme_scale.css'),
	repoExpand('{ergoptia.shared}/ui/_generated/subject_hues.css'),
	repoExpand('{ergoptia.shared}/core/ui/data/native_theme.toml'),
	repoExpand('{ergoptia.shared}/core/ui/engine/native_theme_data.lua'),
	repoExpand('{ergoptia.windows}/_generated/native_theme.ahk'),
	// The palettes codegen-widgets.cjs computes from the theme's hues.
	repoExpand('{ergoptia.shared}/metrics/engine/view/widgets/widget_catalogue.lua'),
	repoExpand('{ergoptia.windows}/metrics/engine/view/widgets/widget_catalogue.ahk'),
	repoExpand('{ergoptia.shared}/ui/_generated/widget_examples.js'),
	// The pages' canvas, from the same scale, for the Linux windows.
	repoExpand('{ergoptia.linux}/_generated/page_canvas.lua')
]);
const HEX_BASELINE = '{tools}/lint/baselines/hex-literal-baseline.json';

// The literals each file may still spell, from before the theme existed. A file
// may only go down: a rise is a new literal outside the theme, and a drop must
// lower the entry so the debt cannot grow back unnoticed.
function checkHexLiteralsOutsideTheme({ root, warn }, update) {
	const baselinePath = join(root, repoExpand(HEX_BASELINE));
	const found = new Map();
	for (const [file, literals] of hexColours.scanTree(root)) {
		if (!THEME_OWNER_FILES.has(file)) found.set(file, literals);
	}
	if (update) {
		// scanTree lists its files in order.
		const next = Object.fromEntries([...found].map(([file, literals]) => [file, literals.length]));
		writeFileSync(baselinePath, JSON.stringify(next, null, '\t') + '\n');
		console.log(`  Wrote ${baselinePath} (${found.size} file(s)).`);
		return;
	}
	const baseline = JSON.parse(readFileSync(baselinePath));
	const hint =
		'Use a var(--theme-*) token or the generated native palette (common/core/ui/data/native_theme.toml).';
	for (const [file, literals] of found) {
		const allowed = baseline[file] ?? 0;
		const abs = join(root, file);
		if (literals.length > allowed) {
			const lines = literals.map((l) => `${l.line}:${l.value}`).join(', ');
			warn(
				abs,
				literals[0].line,
				`${literals.length} hex colour literal(s) outside the theme, baseline ${allowed} (${lines}). ${hint}`
			);
		} else if (literals.length < allowed) {
			warn(
				abs,
				null,
				`Only ${literals.length} hex colour literal(s) remain, baseline says ${allowed}: lower it with --update-hex-baseline.`
			);
		}
	}
	for (const file of Object.keys(baseline)) {
		if (!found.has(file)) {
			warn(
				join(root, file),
				null,
				'Has no hex colour literal left (or is gone), but the baseline lists it: lower it with --update-hex-baseline.'
			);
		}
	}
}

// ──────────────────────────────────────────────────────────────────────────────
// Runner
// ──────────────────────────────────────────────────────────────────────────────

// Each language is read from whole tracked trees, so a new folder is read
// without editing a list: a hand-kept list of folders left 71 files unread.
const DRIVER = {
	windows: '{ergoptia.windows}',
	macos: '{ergoptia.macos}',
	linux: '{ergoptia.linux}'
};
const SHARED = '{ergoptia.shared}';
const PACKAGES = '{packages}';
const ENTRY_FOLDERS = Object.values(DRIVER).map((tree) => repoExpand(tree));
/** The trees read for each language; each must hold it, or its path is stale. */
export const TREES = Object.freeze({
	ahk: [DRIVER.windows, SHARED, PACKAGES],
	lua: [DRIVER.macos, DRIVER.linux, SHARED, PACKAGES],
	toml: [SHARED, DRIVER.windows, DRIVER.macos, DRIVER.linux, PACKAGES]
});
// A driver tree without TOML of its own is not a moved tree; the shared data is.
const TOML_REQUIRED = [SHARED];
// The maintainer's sibling config repository when it happens to be checked out
// next door. It is never the reason a language is non-empty.
const SIBLING_TOML_DIR = ['..', 'config', 'ergopti_plus'];
// Neither vendored code nor generated output is edited by hand; the history archive under docs
// archives the files a former generator released.
const NOT_OURS = /(^|\/)(vendor|node_modules|_generated|docs\/history)\//;

// paths.toml is written by the driver in a PascalCase convention that predates
// ADR-003 and is read back by the same writer. An Ergopti layout source keys its
// mappings by W3C KeyboardEvent.code (KeyA, IntlBackslash), so its corpus has
// PascalCase keys by definition (packages/layout/format/schema/layout-source-format.md).
// A pyproject.toml names its links with the labels PyPI shows (PEP 621).
const FOREIGN_TOML = [
	/[/\\]pyproject\.toml$/,
	/[/\\]paths\.toml$/,
	/[/\\]tests[/\\]corpus[/\\]layouts[/\\]source[/\\][^/\\]+\.toml$/
];

/** The files of the checkout Git tracks or would: a new one is read before it is added. */
function listed(root) {
	const out = execSync('git ls-files -z --cached --others --exclude-standard', {
		cwd: root,
		encoding: 'utf8',
		// The tracked paths of the repository do not fit the default limit.
		maxBuffer: Infinity
	});
	return out.split('\0').slice(0, -1);
}

/**
 * The sources of one language in its trees.
 * @param {{root: string, files: string[], mounts: string[]}} checkout What it holds; a mount
 *   is a copy of a package's files, which are read where they are written.
 * @throws {Error} When a required tree holds no file of the language.
 */
function sources({ root, files, mounts }, trees, extension, required = trees) {
	const mine = files.filter(
		(file) =>
			extname(file) === extension &&
			!NOT_OURS.test(file) &&
			!mounts.some((mount) => file === mount || file.startsWith(`${mount}/`)) &&
			// A file deleted from the checkout is not source any more.
			existsSync(join(root, file))
	);
	return trees.flatMap((tree) => {
		const found = mine.filter((file) => file.startsWith(`${repoExpand(tree)}/`));
		if (found.length === 0 && required.includes(tree))
			throw new Error(
				`lint-conventions: FATAL — no ${extension} found under ${repoExpand(tree)}. ` +
					'The scan path is stale; fix it rather than letting the checks pass on an empty set.'
			);
		return found.map((file) => join(root, file));
	});
}

/** Each fix a flag asks for, applied to every source before the checks read it. */
const FIXES = [
	['--fix-banners', fixBannersInFile, 'banners'],
	['--fix-unbalanced', fixUnbalancedInFile, 'unbalanced = counts'],
	['--fix-spacing', fixSpacingInFile, 'section spacing']
];

/**
 * Lints a checkout.
 * @param {string[]} [argv] The command line.
 * @param {{root?: string, trees?: typeof TREES, mounts?: string[]}} [input] The checkout, the
 *   trees read and the folders that copy a package's files; this repository's by default.
 * @returns {number} The exit status.
 */
export function main(argv = process.argv, { root = REPO_ROOT, trees = TREES, mounts } = {}) {
	console.log('lint-conventions: scanning…');
	const checkout = {
		root,
		files: listed(root),
		mounts: mounts ?? mountList().map((mount) => mount.to)
	};
	const ahk = sources(checkout, trees.ahk, '.ahk');
	const lua = sources(checkout, trees.lua, '.lua');
	const toml = [
		...sources(checkout, trees.toml, '.toml', TOML_REQUIRED),
		...siblingToml(join(root, ...SIBLING_TOML_DIR))
	].filter((file) => !FOREIGN_TOML.some((foreign) => foreign.test(file)));

	console.log(`  AHK files : ${ahk.length}`);
	console.log(`  Lua files : ${lua.length}`);
	console.log(`  TOML files: ${toml.length}`);
	console.log('');

	for (const [flag, fix, what] of FIXES) {
		if (!argv.includes(flag)) continue;
		const fixed = [...ahk, ...lua].filter((file) => fix(file)).length;
		console.log(`  Fixed ${what} in ${fixed} file(s).`);
		console.log('');
	}

	const report = reporter(root);
	for (const file of ahk) {
		checkFileHeader(report, file);
		checkAhkAntiPatterns(report, file);
		checkAhkStringEscaping(report, file);
	}
	for (const file of lua) checkFileHeader(report, file);
	for (const file of toml) checkTomlKeys(report, file);
	for (const file of [...ahk, ...lua]) {
		checkSectionSpacing(report, file);
		checkBannerAlignment(report, file);
	}
	checkNoCoAuthor(report);
	checkWebUiAntiPatterns(report);
	checkHexLiteralsOutsideTheme(report, argv.includes('--update-hex-baseline'));

	console.log('');
	if (report.violations === 0) {
		console.log('lint-conventions: OK — no violations found.');
		return 0;
	}
	console.log(`lint-conventions: ${report.violations} violation(s) found.`);
	if (argv.includes('--fail-on-violations') && !argv.includes('--warn-only')) return 1;
	console.log('  (running in warn-only mode — exit 0)');
	return 0;
}

// A scan that cannot run ends the process with its error.
if (process.argv[1] === fileURLToPath(import.meta.url)) process.exitCode = main();
