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
//      tools/lint/hex-literal-baseline.json, which can only shrink
//
// Every check takes the checkout it reads, so the tests run the lint on planted
// trees.
//
// Usage:
//   node tools/lint/lint-conventions.js [--fail-on-violations] [--warn-only]
//     [--fix-banners] [--fix-unbalanced] [--fix-spacing] [--update-hex-baseline]
//   Exit code 0 = clean (or warn-only), 1 = violations found (when --fail-on-violations).

import { existsSync, readFileSync, writeFileSync, readdirSync, statSync } from 'node:fs';
import { join, relative, extname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { execSync } from 'node:child_process';
import repoPaths from '#paths';
import hexColours from './hex-colours.cjs';
const { rel: repoRel, expand: repoExpand } = repoPaths;

const { REPO_ROOT } = repoPaths;

/** Collects the violations of one run, each as a line under the checkout. */
function reporter(root) {
	const found = { root, violations: 0 };
	found.warn = (file, line, msg) => {
		const rel = relative(root, file).replace(/\\/g, '/');
		const loc = line != null ? `:${line}` : '';
		console.warn(`  WARN  ${rel}${loc}  ${msg}`);
		found.violations++;
	};
	return found;
}

// ──────────────────────────────────────────────────────────────────────────────
// Helpers
// ──────────────────────────────────────────────────────────────────────────────

function walkFiles(dir, ext, out = []) {
	// The guards below refuse a scan that finds nothing where files belong.
	if (!existsSync(dir)) return out;
	for (const e of readdirSync(dir)) {
		if (e === 'node_modules' || e === '.git' || e === 'vendor') continue;
		const full = join(dir, e);
		// A link to nothing has no content to read.
		const st = statSync(full, { throwIfNoEntry: false });
		if (st?.isDirectory()) walkFiles(full, ext, out);
		else if (st && ext.includes(extname(e))) out.push(full);
	}
	return out;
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
	writeFileSync(file, raw.includes('\r\n') ? content.replace(/\n/g, '\r\n') : content, 'utf8');
	return true;
}

// ──────────────────────────────────────────────────────────────────────────────
// Check 1 — File header comment
// ──────────────────────────────────────────────────────────────────────────────

const AHK_COMMENT = /^;\s*\S/;
const LUA_COMMENT = /^---?\s*\S/;
// Path-like: contains a slash and a dot (e.g. "core/logger/engine/logger.ahk")
const PATH_LIKE = /[/\\][^/\\]+\.[a-z]+/i;

function checkFileHeader({ warn }, file) {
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
	if (!PATH_LIKE.test(first)) {
		warn(file, firstIdx, `Header comment does not look like a file path: ${first.slice(0, 60)}`);
	}
}

// ──────────────────────────────────────────────────────────────────────────────
// Check 2 — No Co-Authored-By in recent commits
// ──────────────────────────────────────────────────────────────────────────────

export function checkNoCoAuthor(report) {
	let log = '';
	try {
		// Integrating either published release history must not require rewriting it.
		// New commits, including unpublished second parents, remain in the checked set.
		const options = {
			cwd: report.root,
			encoding: 'utf8',
			stdio: ['pipe', 'pipe', 'pipe']
		};
		const published = ['refs/remotes/origin/dev', 'refs/remotes/origin/main'].filter((ref) => {
			try {
				execSync(`git rev-parse --verify ${ref}`, options);
				return true;
			} catch {
				return false;
			}
		});
		const range = published.length ? `HEAD --not ${published.join(' ')}` : '-20';
		log = execSync(`git log ${range} --format=%B`, options);
	} catch {
		return; // git not available
	}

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
		// Skip comments and section headers
		if (/^\s*[#\[]/.test(line)) return;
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
	for (let k = title + step; RULE.test(lines[k] ?? ''); k += step) run.push(k);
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
				if (RULE.test(lines[adj] ?? '')) lines[adj] = ruleLine(marker, equals, title);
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

	// Check for UIA wrapper guard in hotstring_prefix_watcher.ahk.
	// The guard was originally _UIA_WRAP_PAIRS.Has; after the refactor to
	// WrapSymbols_GetActivePairs() the equivalent check is .Has(Char) on that call.
	// The map may also be snapshotted into a local first — `X := WrapSymbols_GetActivePairs()`
	// then `X.Has(Char)` — which is the preferred form (one lookup, consistent
	// membership-vs-value read), so that pattern counts as a valid guard too.
	if (file.includes('hotstring_prefix_watcher.ahk')) {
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
// Check 7 — Lua Anti-patterns
// ──────────────────────────────────────────────────────────────────────────────

function checkLuaAntiPatterns({ warn }, file) {
	const raw = readFileSync(file, 'utf8');

	if (file.includes('healthcheck.lua')) {
		if (
			!raw.includes('title = "ErgoptiPlus — " .. title') &&
			!raw.includes('title = "ErgoptiPlus ??? " .. title')
		) {
			warn(file, null, `Healthcheck window title does not enforce ErgoptiPlus prefix.`);
		}
	}
}

// ──────────────────────────────────────────────────────────────────────────────
// Check 8 — Web UI Checks
// ──────────────────────────────────────────────────────────────────────────────

function checkWebUiAntiPatterns({ root, warn }) {
	const scriptPath = join(root, repoExpand('{ergoptia.shared}/ui/changelog/script.js'));
	const stylePath = join(root, repoExpand('{ergoptia.shared}/ui/changelog/style.css'));

	try {
		const script = readFileSync(scriptPath, 'utf8');
		if (
			!script.includes('btnGh.style.display = "none"') &&
			!script.includes("btnGh.style.display = 'none'")
		) {
			warn(scriptPath, null, `Does not hide GitHub button on clearContent().`);
		}
	} catch (e) {
		/* ignore if missing */
	}

	try {
		const style = readFileSync(stylePath, 'utf8');
		if (!style.match(/\.btn-github\s*\{[^}]*display:\s*none;/)) {
			warn(stylePath, null, `Does not hide .btn-github by default.`);
		}
	} catch (e) {
		/* ignore if missing */
	}
}

// ──────────────────────────────────────────────────────────────────────────────
// Check 9 — macOS Gesture Defaults
// ──────────────────────────────────────────────────────────────────────────────

function checkMacOsGestureDefaults({ root, warn }) {
	const manifestPath = join(
		root,
		repoExpand('{ergoptia.shared}/settings/data/features/manifest.toml')
	);
	try {
		const content = readFileSync(manifestPath, 'utf8');
		// Only look at the hs.gestures section
		const hsBlock = content
			.split('# ===== 5.1 hs.gestures =====')[1]
			.split('# =================================')[0];

		const ids = [
			'swipe_4_up',
			'swipe_4_down',
			'swipe_4_left',
			'swipe_4_right',
			'swipe_5_up',
			'swipe_5_down',
			'swipe_5_left',
			'swipe_5_right'
		];

		for (const id of ids) {
			const regex = new RegExp(`id\\s*=\\s*"${id}"\\s*default\\s*=\\s*"([^"]+)"`, 'm');
			const match = hsBlock.match(regex);
			if (match && match[1] !== 'none') {
				warn(
					manifestPath,
					null,
					`macOS gesture default for ${id} is "${match[1]}", expected "none".`
				);
			}
		}
	} catch (e) {
		/* ignore */
	}
}

// ──────────────────────────────────────────────────────────────────────────────
// Check 10 — AHK String Escaping (v2 style)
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
// Check 11 — macOS Path Integrity
// ──────────────────────────────────────────────────────────────────────────────

function checkMacOsPathIntegrity({ root, warn }) {
	const kbdMenu = join(root, repoExpand('{ergoptia.macos}/layouts/ui/menu/keyboard_layout.lua'));
	try {
		const content = readFileSync(kbdMenu, 'utf8');
		if (content.includes('local BUNDLES_RELDIR = "../macos/bundles/"')) {
			warn(
				kbdMenu,
				null,
				`BUNDLES_RELDIR is incorrect (relative to apps/ergoptia/src/macos/). Use "../../ergopti/macos/bundles/".`
			);
		}
	} catch (e) {
		/* ignore */
	}
}

// ──────────────────────────────────────────────────────────────────────────────
// Check 12 — Hex colour literals outside the theme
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
	// The pages' canvas, from the same scale, for the Linux windows.
	repoExpand('{ergoptia.linux}/_generated/page_canvas.lua')
]);
const HEX_BASELINE = '{tools}/lint/hex-literal-baseline.json';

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
	const baseline = JSON.parse(readFileSync(baselinePath, 'utf8'));
	const hint =
		'Use a var(--theme-*) token or the generated native palette (_shared/core/ui/data/native_theme.toml).';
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

// AHK files: each layer of the Windows driver, its tests and the shared tree,
// whose portable AHK policy is audited with its native consumers.
const AHK_DIRS = [
	'{ergoptia.windows}/updater/adapters',
	'{ergoptia.windows}/layouts/adapters',
	'{ergoptia.windows}/diagnostics/adapters',
	'{ergoptia.windows}/clipboard/adapters',
	'{ergoptia.windows}/apps/adapters',
	'{ergoptia.windows}/ai/adapters',
	'{ergoptia.windows}/platform/system',
	'{ergoptia.windows}/platform/input',
	'{ergoptia.windows}/platform/focus',
	'{ergoptia.windows}/core/ui/adapters',
	'{ergoptia.windows}/core/process/adapters',
	'{ergoptia.windows}/core/lifecycle',
	'{ergoptia.windows}/core/fs/adapters',
	'{ergoptia.windows}/core/events',
	'{ergoptia.windows}/core/crypto',
	'{ergoptia.windows}/shortcuts/engine',
	'{ergoptia.windows}/metrics/engine',
	'{ergoptia.windows}/keyboard/engine',
	'{ergoptia.windows}/onboarding/engine',
	'{ergoptia.windows}/diagnostics/engine/field_run',
	'{ergoptia.windows}/diagnostics/engine/reports',
	'{ergoptia.windows}/apps/engine',
	'{ergoptia.windows}/ai/engine',
	'{ergoptia.windows}/tray',
	'{ergoptia.windows}/menu/engine',
	'{ergoptia.windows}/settings/engine',
	'{ergoptia.windows}/core/ui/engine',
	'{ergoptia.windows}/core/timing/engine',
	'{ergoptia.windows}/core/text/engine',
	'{ergoptia.windows}/core/logger/engine',
	'{ergoptia.windows}/core/i18n/engine',
	'{ergoptia.windows}/core/fs/engine',
	'{ergoptia.windows}/updater',
	'{ergoptia.windows}/shortcuts',
	'{ergoptia.windows}/layouts/engine',
	'{ergoptia.windows}/hotstrings',
	'{ergoptia.windows}/gestures/adapters',
	'{ergoptia.windows}/gestures/engine',
	'{ergoptia.windows}/updater/ui',
	'{ergoptia.windows}/tap_hold/ui',
	'{ergoptia.windows}/metrics/ui/menu',
	'{ergoptia.windows}/metrics/ui/wpm',
	'{ergoptia.windows}/layouts/ui',
	'{ergoptia.windows}/onboarding/ui',
	'{ergoptia.windows}/gestures/ui',
	'{ergoptia.windows}/diagnostics/ui',
	'{ergoptia.windows}/apps/ui/menu',
	'{ergoptia.windows}/ai/ui/menu',
	'{ergoptia.windows}/ai/ui/model_browser',
	'{ergoptia.windows}/ai/ui/prompt_editor',
	'{ergoptia.windows}/menu/ui',
	'{ergoptia.windows}/settings/ui',
	'{ergoptia.windows}/core/ui/ui',
	'{ergoptia.windows}/core/network',
	'{ergoptia.shared}',
	'{ergoptia.windows}/tests'
];

// Lua files — every Lua tree the repo owns (walkFiles skips vendor/).
//
// This used to be the macOS driver alone, so the Linux driver and _shared
// were never checked for file-path headers, banner alignment or section
// spacing — the two trees that grew most recently, held to no convention at
// all. The conventions are language-wide, not driver-wide.
//
// adapters/ was the residue of that fix: linux/shortcuts/adapters made it into the list
// while macos/adapters and windows/adapters did not, leaving 45 files — the
// entire port layer of two drivers — unchecked while the third was held to the
// rules. A scan set assembled by hand drifts exactly this way, one directory at
// a time, and the gap is invisible because the linter still reports a large
// file count and passes.
const LUA_DIRS = [
	'{ergoptia.macos}/updater/adapters',
	'{ergoptia.macos}/tap_hold',
	'{ergoptia.macos}/shortcuts/adapters',
	'{ergoptia.macos}/layouts/adapters',
	'{ergoptia.macos}/keyboard/adapters',
	'{ergoptia.macos}/onboarding/adapters',
	'{ergoptia.macos}/diagnostics/adapters',
	'{ergoptia.macos}/apps/adapters',
	'{ergoptia.macos}/ai/adapters',
	'{ergoptia.macos}/tray/adapters',
	'{ergoptia.macos}/core/ui/adapters',
	'{ergoptia.macos}/core/process/adapters',
	'{ergoptia.macos}/core/logger/adapters',
	'{ergoptia.macos}/core/fs/adapters',
	'{ergoptia.macos}/core/events',
	'{ergoptia.macos}/core/crypto',
	'{ergoptia.macos}/shortcuts/engine',
	'{ergoptia.macos}/metrics/engine',
	'{ergoptia.macos}/keyboard/engine',
	'{ergoptia.macos}/onboarding/engine',
	'{ergoptia.macos}/hotstrings/engine',
	'{ergoptia.macos}/gestures/engine',
	'{ergoptia.macos}/clipboard',
	'{ergoptia.macos}/apps/engine',
	'{ergoptia.macos}/ai/engine',
	'{ergoptia.macos}/menu/engine',
	'{ergoptia.macos}/settings/engine',
	'{ergoptia.macos}/core/ui/engine',
	'{ergoptia.macos}/core/timing/engine',
	'{ergoptia.macos}/core/text/engine',
	'{ergoptia.macos}/core/logger/engine',
	'{ergoptia.macos}/core/lifecycle/engine',
	'{ergoptia.macos}/core/i18n/engine',
	'{ergoptia.macos}/core/fs/engine',
	'{ergoptia.macos}/updater/engine',
	'{ergoptia.macos}/metrics/adapters',
	'{ergoptia.macos}/layouts/engine',
	'{ergoptia.macos}/gestures/adapters',
	'{ergoptia.macos}/diagnostics/engine',
	'{ergoptia.macos}/updater/ui',
	'{ergoptia.macos}/shortcuts/ui/action_picker',
	'{ergoptia.macos}/shortcuts/ui/menu',
	'{ergoptia.macos}/metrics/ui/menu',
	'{ergoptia.macos}/metrics/ui/metrics_apps',
	'{ergoptia.macos}/metrics/ui/metrics_typing',
	'{ergoptia.macos}/metrics/ui/wpm',
	'{ergoptia.macos}/layouts/ui',
	'{ergoptia.macos}/keyboard/ui',
	'{ergoptia.macos}/onboarding/ui',
	'{ergoptia.macos}/hotstrings/ui/hotstring_editor',
	'{ergoptia.macos}/hotstrings/ui/hotstrings_config_window',
	'{ergoptia.macos}/hotstrings/ui/menu',
	'{ergoptia.macos}/hotstrings/ui/personal_info_editor',
	'{ergoptia.macos}/gestures/ui',
	'{ergoptia.macos}/diagnostics/ui',
	'{ergoptia.macos}/apps/ui',
	'{ergoptia.macos}/ai/ui',
	'{ergoptia.macos}/menu/ui',
	'{ergoptia.macos}/settings/ui',
	'{ergoptia.macos}/core/ui/ui',
	'{ergoptia.macos}/core/network',
	'{ergoptia.macos}/tests',
	'{ergoptia.linux}/shortcuts/adapters',
	'{ergoptia.linux}/metrics/adapters',
	'{ergoptia.linux}/layouts/adapters',
	'{ergoptia.linux}/hotstrings/adapters',
	'{ergoptia.linux}/clipboard/adapters',
	'{ergoptia.linux}/apps/adapters',
	'{ergoptia.linux}/tray/adapters',
	'{ergoptia.linux}/core/ui/adapters',
	'{ergoptia.linux}/core/process/adapters',
	'{ergoptia.linux}/core/fs/adapters',
	'{ergoptia.linux}/core/events',
	'{ergoptia.linux}/core/crypto',
	'{ergoptia.linux}/tap_hold/engine',
	'{ergoptia.linux}/shortcuts/engine',
	'{ergoptia.linux}/metrics/engine',
	'{ergoptia.linux}/layouts/engine',
	'{ergoptia.linux}/keyboard/engine/keys',
	'{ergoptia.linux}/hotstrings/engine',
	'{ergoptia.linux}/gestures/engine',
	'{ergoptia.linux}/diagnostics/engine/field_run',
	'{ergoptia.linux}/diagnostics/engine/reports',
	'{ergoptia.linux}/ai/engine',
	'{ergoptia.linux}/menu/engine',
	'{ergoptia.linux}/settings/engine',
	'{ergoptia.linux}/core/ui/engine',
	'{ergoptia.linux}/core/timing/engine',
	'{ergoptia.linux}/core/text/engine',
	'{ergoptia.linux}/core/logger/engine',
	'{ergoptia.linux}/core/lifecycle/engine',
	'{ergoptia.linux}/core/i18n/engine',
	'{ergoptia.linux}/core/fs/engine',
	'{ergoptia.linux}/updater/engine',
	'{ergoptia.linux}/keyboard/engine/layers',
	'{ergoptia.linux}/gestures/adapters',
	'{ergoptia.linux}/updater/ui',
	'{ergoptia.linux}/tap_hold/ui',
	'{ergoptia.linux}/shortcuts/ui',
	'{ergoptia.linux}/metrics/ui',
	'{ergoptia.linux}/layouts/ui',
	'{ergoptia.linux}/keyboard/ui',
	'{ergoptia.linux}/onboarding/ui',
	'{ergoptia.linux}/hotstrings/ui/hotstring_editor',
	'{ergoptia.linux}/hotstrings/ui/hotstrings_config_window',
	'{ergoptia.linux}/hotstrings/ui/menu',
	'{ergoptia.linux}/hotstrings/ui/personal_info_editor',
	'{ergoptia.linux}/gestures/ui',
	'{ergoptia.linux}/diagnostics/ui',
	'{ergoptia.linux}/apps/ui',
	'{ergoptia.linux}/ai/ui',
	'{ergoptia.linux}/menu/ui',
	'{ergoptia.linux}/settings/ui',
	'{ergoptia.linux}/core/ui/ui',
	'{ergoptia.linux}/core/network',
	'{ergoptia.linux}/tests',
	'{ergoptia.linux}/platform',
	'{ergoptia.macos}/platform',
	'{ergoptia.shared}'
];

// TOML files: the shared data and the three driver trees, plus the maintainer's
// sibling config repository when it happens to be checked out next door. It is
// never the reason this list is non-empty.
const TOML_DIRS = [
	'{ergoptia.shared}',
	'{ergoptia.windows}',
	'{ergoptia.macos}',
	'{ergoptia.linux}'
];
const SIBLING_TOML_DIR = ['..', 'config', 'ergopti_plus'];

// paths.toml is written by the driver in a PascalCase convention that predates
// ADR-003 and is read back by the same writer. An Ergopti layout source keys its
// mappings by W3C KeyboardEvent.code (KeyA, IntlBackslash), so its corpus has
// PascalCase keys by definition (packages/layout/format/schema/layout-source-format.md).
const FOREIGN_TOML = [
	/[/\\]paths\.toml$/,
	/[/\\]tests[/\\]corpus[/\\]layouts[/\\]source[/\\][^/\\]+\.toml$/
];

/** The repository folders each language is read from. */
export const SCANS = Object.freeze({ ahk: AHK_DIRS, lua: LUA_DIRS, toml: TOML_DIRS });

/**
 * A scan set assembled by hand drifts: a folder that moved makes its check pass
 * over nothing, so each listed folder must hold its language.
 * @throws {Error} When a folder holds no file of the language.
 */
function sources(root, dirs, extension, required = dirs) {
	return dirs.flatMap((dir) => {
		const found = walkFiles(join(root, repoExpand(dir)), [extension]);
		if (found.length === 0 && required.includes(dir))
			throw new Error(
				`lint-conventions: FATAL — no ${extension} found under ${repoExpand(dir)}. ` +
					'The scan path is stale; fix it rather than letting the checks pass on an empty set.'
			);
		return found;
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
 * @param {{root?: string, scans?: {ahk: string[], lua: string[], toml: string[]}}} [input]
 *   The checkout and the folders read; this repository's by default.
 * @returns {number} The exit status.
 */
export function main(argv = process.argv, { root = REPO_ROOT, scans = SCANS } = {}) {
	console.log('lint-conventions: scanning…');
	const ahk = sources(root, scans.ahk, '.ahk', []);
	const lua = sources(root, scans.lua, '.lua');
	const toml = [
		...sources(root, scans.toml, '.toml', ['{ergoptia.shared}']),
		...walkFiles(join(root, ...SIBLING_TOML_DIR), ['.toml'])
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
	for (const file of lua) {
		checkFileHeader(report, file);
		checkLuaAntiPatterns(report, file);
	}
	for (const file of toml) checkTomlKeys(report, file);
	for (const file of [...ahk, ...lua]) {
		checkSectionSpacing(report, file);
		checkBannerAlignment(report, file);
	}
	checkNoCoAuthor(report);
	checkWebUiAntiPatterns(report);
	checkMacOsGestureDefaults(report);
	checkMacOsPathIntegrity(report);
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

if (process.argv[1] === fileURLToPath(import.meta.url)) {
	try {
		process.exitCode = main();
	} catch (error) {
		console.error(error.message);
		process.exitCode = 1;
	}
}
