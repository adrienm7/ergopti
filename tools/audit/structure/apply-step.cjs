// tools/audit/structure/apply-step.cjs

/**
 * ==============================================================================
 * MODULE: Structure Plan Step Applier (Rule B, phase 2)
 * DESCRIPTION:
 * Applies one step of docs/design/structure-plan.md mechanically: `git mv`
 * of every file the step moves on the three drivers, common and the tests,
 * then the rewrite of every reference to those files (Lua require names,
 * AutoHotkey #Include lines, and repository paths in tools, workflows,
 * manifests and docs), then the re-relativisation of the relative #Include
 * lines inside the moved AutoHotkey files themselves.
 *
 * It recomputes the step from the Git index of the day rather than from the
 * appendix, because the trees keep changing while the plan waits: a file born
 * after the plan was written moves with its module all the same.
 *
 * SAFETY:
 * Without --apply it only prints what it would do. --apply additionally needs
 * ERGOPTI_STRUCTURE_PHASE=2 in the environment, the coordinator's go for
 * phase 2, and refuses when any file it would touch has unstaged or staged
 * changes, so it never mixes a move with somebody else's edit. It stages the
 * exact paths it touched and commits nothing: the gates of the step run first.
 *
 * USAGE:
 *   node tools/audit/structure/apply-step.cjs --list
 *   node tools/audit/structure/apply-step.cjs <module>            dry run
 *   ERGOPTI_STRUCTURE_PHASE=2 node tools/audit/structure/apply-step.cjs <module> --apply
 *     [--moves-out=<file>]   also writes the step's [old, new] moves as JSON
 *   <module> is a step key such as infra/config (ids such as S01 also work,
 *   but they renumber when the trees change).
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { execFileSync, spawnSync } = require('node:child_process');
const Plan = require('./plan.cjs');
const Edits = require('./edits.cjs');
const { APP_REL, TREES_REL } = require('../../lib/paths.cjs');

const ROOT = path.resolve(__dirname, '..', '..', '..');
const PREFIX = `${TREES_REL}/`;

function git(...args) {
	return execFileSync('git', args, { cwd: ROOT, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
}

// Windows refuses a command line over 32,767 characters, and a step of a
// thousand moves names far more paths than that: the path lists go to Git in
// batches that stay well below it.
const PATH_BATCH_CHARS = 16000;

/**
 * Splits `paths` into batches whose joined length stays under `limit`.
 * @param {string[]} paths The repository paths.
 * @param {number} [limit] The largest batch length in characters.
 * @returns {string[][]}
 */
function pathBatches(paths, limit = PATH_BATCH_CHARS) {
	const batches = [];
	let batch = [];
	let length = 0;
	for (const p of paths) {
		if (batch.length > 0 && length + p.length + 1 > limit) {
			batches.push(batch);
			batch = [];
			length = 0;
		}
		batch.push(p);
		length += p.length + 1;
	}
	if (batch.length > 0) batches.push(batch);
	return batches;
}

/** Runs `git <args> -- <paths>` in batches and joins their outputs. */
function gitPaths(args, paths) {
	return pathBatches(paths)
		.map((batch) => git(...args, '--', ...batch))
		.join('');
}

/** True when Git ignores `repoPath`: a build output, never a source. */
function isIgnored(repoPath) {
	const run = spawnSync('git', ['check-ignore', '-q', '--no-index', '--', repoPath], { cwd: ROOT });
	if (run.status !== 0 && run.status !== 1)
		throw new Error(`git check-ignore failed for ${repoPath}`);
	return run.status === 0;
}

// The kinds whose new token newPathToken spells from the referencing file's
// place; every other kind carries its new text in the row.
const SPELLED_KINDS = new Set(['path', 'dir', 'dir-successor', 'dir-split-prose', 'dir-split']);

/** Builds the new spelling of a path token in the form it was written. */
function newPathToken(row, movedRepo) {
	const r = row.resolution;
	// The separator the token was written with: "/", "\" (AHK, Windows) or
	// the doubled "\\" of a JavaScript string that spells a Windows path.
	const sep = row.old.includes('/')
		? '/'
		: row.old.includes('\\\\')
			? '\\\\'
			: row.old.includes('\\')
				? '\\'
				: '/';
	let out;
	if (r.form === 'repo') out = r.newRepo;
	else if (r.form === 'embedded') out = r.keep + r.newRepo.slice(PREFIX.length);
	else if (r.form === 'shared-alias') out = r.keep + r.newRepo.slice(`${PREFIX}common/`.length);
	else if (r.form === 'tree') out = r.newRepo.slice(PREFIX.length);
	// Paths.shared("../macos/adapters/x.sh") climbs out of common: the new
	// spelling is the target relative to common, never a sliced prefix.
	else if (r.form === 'shared') out = path.posix.relative(`${PREFIX}common`, r.newRepo);
	// A shared file's driver-relative path: the target under its own driver.
	else if (r.form === 'driver')
		out = path.posix.relative(
			`${PREFIX}${r.newRepo.slice(PREFIX.length).split('/')[0]}`,
			r.newRepo
		);
	// An #Include climb from the Windows suite's folder: from there again.
	else if (r.form === 'tests-relative') out = path.posix.relative(r.keep, r.newRepo);
	else if (r.form === 'root') {
		// Relative to the root of the referencing file's tree, which may not be
		// the target's: driver_root .. "/../common/data/x" keeps its "../common".
		const refTree = row.file.slice(PREFIX.length).split('/')[0];
		out = r.lead + path.posix.relative(`${PREFIX}${refTree}`, r.newRepo);
		// A token that climbs out of the tree and back in keeps that climb:
		// driver_root() .. "/../common/modules/x" written in a common file still
		// starts from a driver root at run time.
		const segs = row.old
			.replace(/\\\\|\\/g, '/')
			.slice(r.lead.length)
			.replace(/^\//, '')
			.split('/');
		for (let i = segs.length - 1; i > 0; i--) {
			const head = segs.slice(0, i);
			if (!head.includes('..')) continue;
			const dir = path.posix.normalize(`${PREFIX}${refTree}/${head.join('/')}`);
			if (!r.newRepo.startsWith(`${dir}/`)) continue;
			out = `${r.lead}${head.join('/')}/${path.posix.relative(dir, r.newRepo)}`;
			break;
		}
	} else {
		// File-relative: relative to where the referencing file will be.
		const from = path.posix.dirname(movedRepo.get(row.file) || row.file);
		let rel = path.posix.relative(from, r.newRepo);
		if (r.lead === '' && !rel.startsWith('.') && row.old.startsWith('./')) rel = `./${rel}`;
		out = r.lead + rel;
	}
	// A token spelled with a leading separator (DIR .. "/adapters/x.lua",
	// _SharedDir . "\modules\x.json") keeps it.
	if (row.old.startsWith(sep) && out !== '' && !out.startsWith('/')) out = `/${out}`;
	return sep === '/' ? out : out.replace(/\//g, sep);
}

/** Re-relativises the relative #Include lines of an AHK file that moves. */
function rewriteOwnIncludes(text, oldRepo, newRepo, finalRepo) {
	return text.replace(
		/^(\s*#Include\s+(?:\*i\s+)?)(%A_LineFile%[\\/]\.\.[\\/])?([^\s;%<][^\s;]*)/gm,
		(all, head, lead, target) => {
			const sep = target.includes('\\') && !target.includes('/') ? '\\' : '/';
			const posix = target.replace(/\\/g, '/');
			const resolvedOld = path.posix.normalize(`${path.posix.dirname(oldRepo)}/${posix}`);
			// An optional include of a build output (bundle.ahk's
			// `#Include *i ../build/bundle_inventory.ahk`) names a file only a
			// build writes: it keeps naming that path of its driver. S06 left
			// it on core/lifecycle/build/, so the compiled exe had no asset
			// inventory and refused its own bundle.
			const optional = /\*i\s+$/.test(head);
			const driver = PREFIX + oldRepo.slice(PREFIX.length).split('/')[0];
			if (
				optional &&
				!fs.existsSync(path.join(ROOT, resolvedOld)) &&
				resolvedOld.startsWith(`${driver}/`) &&
				isIgnored(resolvedOld)
			) {
				const rel = path.posix.relative(path.posix.dirname(newRepo), resolvedOld);
				return head + (lead || '') + (sep === '\\' ? rel.replace(/\//g, '\\') : rel);
			}
			if (!fs.existsSync(path.join(ROOT, resolvedOld))) return all; // A_ScriptDir-relative or a directory: untouched
			const finalTarget = finalRepo.get(resolvedOld) || resolvedOld;
			const rel = path.posix.relative(path.posix.dirname(newRepo), finalTarget);
			return head + (lead || '') + (sep === '\\' ? rel.replace(/\//g, '\\') : rel);
		}
	);
}

/**
 * Rewrites one file's text for the references a step lists in it. Rows run
 * longest first, so a long path is rewritten before a token it contains; the
 * shared Lua root switch runs last, on what the path rewrites leave.
 * @param {string} text The file's text.
 * @param {object[]} rows The file's rows of Plan.references().
 * @param {Map<string, string>} movedRepo The step's moves, repository paths.
 * @param {string} file The file's repository path, for messages.
 * @returns {string} The rewritten text.
 */
function rewriteText(text, rows, movedRepo, file) {
	const original = text;
	rows.sort((a, b) => b.old.length - a.old.length);
	let rootSwitch = false;
	// Every replacement is final: a rewritten span becomes a placeholder until
	// the end, so a shorter row (the folder common/core) never rewrites inside
	// what a longer one wrote (…/common/core/network/data/x.json).
	const slots = [];
	const hold = (value) => {
		slots.push(value);
		return `\u0000${slots.length - 1}\u0000`;
	};
	const swap = (from, to) => {
		text = text.split(from).join(hold(to));
	};
	// A Go module path names the module, not its folder: imports resolve it
	// against go.mod wherever the module lives, and respelling it would
	// change every committed binary built from the module.
	text = text.replace(Plan.GO_MODULE_PATH, (m) => hold(m));
	// A region describing a published artifact keeps the paths it ships.
	for (const region of Plan.publishedRegions(file)) text = text.replace(region, (m) => hold(m));
	for (const row of rows) {
		// The root switch runs last, on what the path rewrites leave.
		if (row.kind === 'shared-root') {
			rootSwitch = true;
			continue;
		}
		if (row.new === '(retired)') {
			console.log(`  review by hand: ${file} names retired ${row.old}`);
			continue;
		}
		// A scattered folder that keeps its name: listed for review, not rewritten.
		if (row.kind === 'dir-kept') continue;
		if (Plan.REFUSED_KINDS.has(row.kind))
			throw new Error(`refused reference ${row.file}: ${row.old}`);
		// A sentence naming a folder that scatters stays as written; the
		// review list of the step names it.
		if (row.new === Plan.SPLIT) continue;
		const esc = row.old.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
		if (row.kind === 'lua-rewrite') {
			if (!text.includes(row.old))
				throw new Error(`${file}: the listed runtime edit no longer matches`);
			swap(row.old, row.new);
			continue;
		}
		if (
			[
				'lua-tail',
				'lua-climb',
				'folder-edit',
				'lua-module-quoted',
				'lua-module-member',
				'scope-split',
				'shared-prefix',
				'source-check',
				'tree-list',
				'lua-concat',
				'ahk-scriptdir'
			].includes(row.kind)
		) {
			swap(row.old, row.new);
			continue;
		}
		if (row.kind === 'lua-module-field') {
			text = text.replace(new RegExp(`${esc}(?!\\w)`, 'g'), () => hold(row.new));
			continue;
		}
		if (row.kind === 'lua-module-list') {
			swap(row.old, row.new);
			continue;
		}
		if (row.kind === 'lua-module-inline') {
			const inline = new RegExp(`(?<![\\w.%])${esc}(?!\\w|\\.[A-Za-z_])`, 'g');
			text = text.replace(Plan.LUA_SHORT_STRING, (lit) => lit.replace(inline, () => hold(row.new)));
			continue;
		}
		if (row.kind === 'path-regex') {
			text = text.replace(new RegExp(`(?<![\\w\\\\])${esc}(?![\\w])`, 'g'), () => hold(row.new));
			continue;
		}
		// A module-prefix sweep literal moves whole, or is held whole (Plan).
		if (row.kind === 'lua-prefix-pattern') {
			swap(row.old, row.new);
			continue;
		}
		if (row.kind === 'join' || row.kind === 'join-successor') {
			swap(row.old, row.new);
			continue;
		}
		if (row.kind === 'lua-module-escaped') {
			text = text.replace(new RegExp(`(?<![\\w%.])${esc}(?![\\w])`, 'g'), () => hold(row.new));
		} else if (
			row.kind === 'lua-module' &&
			(!row.old.includes('.') || row.resolution?.loadOnly || row.resolution?.listed)
		) {
			// A one-word name moves only where it is loaded (Plan.isModuleLoadSite)
			// or where a listed tool names it (Plan.isListedModuleSite); a dotted
			// one also as the tag of a Lua log call (Plan.isLuaLogTagSite).
			text = text.replace(new RegExp(`(["'])${esc}\\1`, 'g'), (whole, quote, offset, all) =>
				Plan.isModuleLoadSite(all, offset) ||
				Plan.isListedModuleSite(file, all, offset) ||
				(row.old.includes('.') && Plan.isLuaLogTagSite(all, offset))
					? `${quote}${hold(row.new)}${quote}`
					: whole
			);
		} else if (row.kind === 'lua-module' || row.kind === 'lua-prefix') {
			text = text.replace(
				new RegExp(`(["'])${esc}\\1`, 'g'),
				(whole, quote) => `${quote}${hold(row.new)}${quote}`
			);
		} else {
			// Whole tokens only: tests/unit/modules/llm must not rewrite
			// inside tests/unit/modules/llm_extra or a longer path.
			// A folder never as the head of a longer path: modules/llm in a
			// driver's own modules/llm/x.lua header is that file's.
			const folder = row.kind === 'dir' || row.kind === 'dir-successor';
			const bounded = new RegExp(
				`(?<![A-Za-z0-9_.\\-/\\\\])${esc}(?![A-Za-z0-9_\\-]|\\.[A-Za-z0-9]${
					folder ? '|[\\\\/](?:[A-Za-z0-9_%-]|\\.[A-Za-z0-9_])' : ''
				})`,
				'g'
			);
			const next = newPathToken(row, movedRepo);
			// A shared reading never applies where a driver-named base precedes
			// the same spelling (${DRIVER_REL}/modules/llm is the driver's own).
			const shared = row.resolution?.form === 'shared';
			text = text.replace(bounded, (whole, offset, all) =>
				shared && Plan.foreignBaseBefore(all, offset) ? whole : hold(next)
			);
		}
	}
	text = text.replace(/\u0000(\d+)\u0000/g, (_, i) => slots[Number(i)]);
	text = dropCoveredScopeLines(text, rows);
	if (rootSwitch) text = Plan.sharedRootRewrite(text);
	return text === original ? text : repairCoupled(original, text);
}

/**
 * Drops a scope line a split added when its list already scans that folder.
 * Two scattered elements of one list can each gain a new home, and one home
 * can hold the other (ui gained core/network while adapters gained
 * core/network/adapters): a recursive scan of both reads its files twice, as
 * the convention lint's Lua roots did after S08. A line is dropped when the
 * same list holds the same line, or the same line naming a parent folder.
 * @param {string} text The rewritten text.
 * @param {object[]} rows The rows applied to it.
 * @returns {string}
 */
function dropCoveredScopeLines(text, rows) {
	const added = new Set();
	for (const row of rows) {
		if (row.kind !== 'scope-split') continue;
		const old = new Set(row.old.split('\n').map((l) => l.trim()));
		for (const line of row.new.split('\n')) if (!old.has(line.trim())) added.add(line.trim());
	}
	if (added.size === 0) return text;
	const lines = text.split('\n');
	const folderOf = (line) => line.trim().match(/^(.*?)(["'`])([\w./-]+?)\/?\2(.*)$/);
	const drop = new Set();
	for (let i = 0; i < lines.length; i++) {
		if (!added.has(lines[i].trim())) continue;
		const own = folderOf(lines[i]);
		if (!own) continue;
		// The list around the line: contiguous elements up to its brackets.
		let a = i;
		while (a > 0 && !/[[]\s*$/.test(lines[a - 1]) && !/^\s*]/.test(lines[a - 1])) a--;
		let b = i;
		while (b < lines.length - 1 && !/^\s*]/.test(lines[b + 1]) && !/[[]\s*$/.test(lines[b + 1]))
			b++;
		for (let j = a; j <= b; j++) {
			if (j === i || drop.has(j)) continue;
			const other = folderOf(lines[j]);
			if (!other || other[1] !== own[1] || other[4] !== own[4]) continue;
			const same = other[3] === own[3];
			if (same ? j < i || !added.has(lines[j].trim()) : own[3].startsWith(`${other[3]}/`)) {
				drop.add(i);
				break;
			}
		}
	}
	return lines.filter((_, i) => !drop.has(i)).join('\n');
}

// Driver . "\core\lifecycle\engine\bundle.ahk": an AutoHotkey path joined
// onto a base, with the folder it names.
const AHK_BASE_PATH = /(\b\w+) \. "\\((?:[\w.-]+\\)+)[\w.-]+\.\w+"/g;

/**
 * An AutoHotkey fixture creates its tree with DirCreate(Base . "\infra") and
 * writes files under it. A step that respells a written path into a folder
 * that fixture never creates (S06: Driver . "\core\lifecycle\engine\x.ahk"
 * under DirCreate(Driver . "\infra")) left the write without a folder, and
 * FileAppend failed. The new folder is created right after the DirCreate
 * that made the old one.
 * @param {string} before The file's text before the step.
 * @param {string} after The rewritten text.
 * @returns {string}
 */
function repairAhkDirCreate(before, after) {
	const was = [...before.matchAll(AHK_BASE_PATH)];
	const now = [...after.matchAll(AHK_BASE_PATH)];
	if (was.length === 0 || was.length !== now.length) return after;
	let out = after;
	// Last to first, so an inserted line never moves a write still to repair.
	for (let i = now.length - 1; i >= 0; i--) {
		const [, base, oldDir] = was[i];
		const newDir = now[i][2];
		if (now[i][1] !== base || oldDir === newDir) continue;
		const folder = (dir) => dir.replace(/\\$/, '');
		const create = (dir) => `DirCreate(${base} . "\\${folder(dir)}")`;
		const head = out.slice(0, now[i].index);
		// The DirCreate before this write that made the old folder, or the
		// nearest folder above it.
		const parts = folder(oldDir).split('\\');
		let at = -1;
		let made = '';
		for (let n = parts.length; n > 0 && at < 0; n--) {
			made = `DirCreate(${base} . "\\${parts.slice(0, n).join('\\')}")`;
			at = head.lastIndexOf(made);
		}
		if (at < 0 || head.slice(at).includes(create(newDir))) continue;
		const lineEnd = out.indexOf('\n', at);
		const lineStart = out.lastIndexOf('\n', at) + 1;
		const indent = out.slice(lineStart, at).match(/^[ \t]*/)[0];
		out = `${out.slice(0, lineEnd)}\n${indent}${create(newDir)}${out.slice(lineEnd)}`;
	}
	return out;
}

// x:sub(1, 12) == "common/lua/": a length written beside the literal it measures.
const SUB_PREFIX =
	/(:sub\(\s*1\s*,\s*|\bstring\.sub\(\s*[\w.]+\s*,\s*1\s*,\s*)(\d+)(\s*\)\s*[=~]=\s*)(["'])([^"'\n]*)\4/g;
// for _, dir in ipairs({ base, base .. "/a", base .. "/a/b" }) do … mkdir(dir
const MKDIR_LADDER =
	/(\bfor\s+_\s*,\s*(\w+)\s+in\s+ipairs\s*\(\s*\{)([^{}]*)(\}\s*\)\s*do\b[^\n]*\n?[^\n]*?mkdir\s*\(\s*)/g;

/**
 * Repairs what a rewrite of paths cannot keep consistent on its own:
 * - a `sub(1, N) == "literal"` check whose literal was rewritten keeps N equal
 *   to the literal's length, when it was equal before;
 * - a list of folders created one `mkdir` at a time (a fixture tree) keeps
 *   each folder once and gains the parents a deeper new path needs, in order.
 * @param {string} before The file's text before the step.
 * @param {string} after The rewritten text.
 * @returns {string}
 */
function repairCoupled(before, after) {
	const was = [...before.matchAll(SUB_PREFIX)].map((m) => Number(m[2]) === m[5].length);
	let index = 0;
	let out = after.replace(SUB_PREFIX, (whole, head, n, mid, q, lit) => {
		const coupled = was[index++];
		return coupled && Number(n) !== lit.length ? `${head}${lit.length}${mid}${q}${lit}${q}` : whole;
	});
	// A file path the step respelled under a base (base .. "/core/fs/engine/x.lua"):
	// a fixture written there needs its new folders from that base's ladder.
	const respelled = [];
	for (const m of after.matchAll(
		/\b([A-Za-z_][\w.]*)\s*\.\.\s*(["'])(\/[^"'\n]+)\/[^"'\n\/]+\.[A-Za-z0-9]+\2/g
	))
		if (!before.includes(m[0]) && !/(^|\/)\.\.(\/|$)/.test(m[3]))
			respelled.push({ base: m[1], rel: m[3], q: m[2] });
	out = out.replace(MKDIR_LADDER, (whole, head, _v, body, tail) => {
		// Split at the top-level commas only: an entry may call a function.
		const entries = [];
		let depth = 0;
		let cur = '';
		for (const ch of body) {
			if (ch === '(') depth++;
			if (ch === ')') depth--;
			if (ch === ',' && depth === 0) {
				entries.push(cur.trim());
				cur = '';
			} else cur += ch;
		}
		entries.push(cur.trim());
		if (entries[entries.length - 1] === '') entries.pop();
		// base, base .. "/a/b", or a bare "a/b" a loop joins onto a base itself.
		const parsed = entries.map((e) => {
			const m = e.match(/^([A-Za-z_][\w.]*)(?:\s*\.\.\s*(["'])(\/[^"'\n]*)\2)?$/);
			if (m) return { base: m[1], rel: m[3] || '', q: m[2] || '"' };
			const lit = e.match(/^(["'])([^"'\n\/][^"'\n]*)\1$/);
			return lit ? { base: '', rel: `/${lit[2]}`, q: lit[1] } : { raw: e };
		});
		const render = (base, rel, q) =>
			base === '' ? `${q}${rel.slice(1)}${q}` : rel ? `${base} .. ${q}${rel}${q}` : base;
		const hasRoot = (base) => base === '' || parsed.some((p) => p.base === base && p.rel === '');
		const seen = new Set();
		const ordered = [];
		const emit = (base, rel, q) => {
			const key = `${base}|${rel}`;
			if (seen.has(key)) return;
			const parent = rel.slice(0, rel.lastIndexOf('/'));
			if (rel && parent && !seen.has(`${base}|${parent}`) && hasRoot(base)) emit(base, parent, q);
			seen.add(key);
			ordered.push(render(base, rel, q));
		};
		for (const p of parsed) {
			if (p.raw !== undefined) ordered.push(p.raw);
			else emit(p.base, p.rel, p.q);
		}
		for (const r of respelled)
			if (parsed.some((p) => p.base === r.base) && hasRoot(r.base)) emit(r.base, r.rel, r.q);
		if (ordered.join(', ') === entries.join(', ')) return whole;
		const lead = body.match(/^\s*/)[0];
		const trail = body.match(/\s*$/)[0];
		return `${head}${lead}${ordered.join(', ')}${trail}${tail}`;
	});
	return repairAhkDirCreate(before, out);
}

/**
 * Removes the folders a step leaves empty. Git forgets them, but a checkout
 * that applied the step keeps them on disk, and a source scan that walks the
 * file system (a runner discovering suites, a gate counting folders) would
 * still see the old tree. A folder holding an ignored file is not empty and
 * stays.
 * @param {string[]} oldRepoPaths Repository paths of the files that left.
 */
/**
 * The needles a payload guard quotes from its reader follow the reader's
 * rewrite. tools/test/test-macos-bundle-payload.cjs pairs each reader with
 * the exact source text it must still contain; S08 recounted the reader's
 * `Path(__file__).resolve().parents[3]` climb and the guard reported the
 * reader no longer contained the quoted one. The reader's old line is split
 * as prefix + needle + suffix; the needle becomes what its rewritten line
 * holds between the same prefix and suffix. A needle that cannot be found so
 * is refused rather than guessed.
 * @param {string} guardText The guard's text, its reader paths already rewritten.
 * @param {(reader: string) => {before: string, after: string}|null} readerTexts
 *   The reader's text before and after the step, by its rewritten guard path;
 *   null when the step did not rewrite it.
 * @returns {string} The guard's text with its needles following their readers.
 */
function followGuardNeedles(guardText, readerTexts) {
	const quote = (x) => `'${x.replace(/\\/g, '\\\\').replace(/'/g, "\\'")}'`;
	const unquote = (x) => x.replace(/\\(.)/g, '$1');
	return guardText.replace(
		// The list is a run of quoted strings: a needle may hold brackets. Each
		// gap between strings has one parse (whitespace, then an optional comma
		// and whitespace), so an unclosed list fails in linear time.
		/(reader:\s*'([^']+)',\s*needles:\s*\[)(\s*(?:'(?:[^'\\]|\\.)*'(?:\s*(?:,\s*)?'(?:[^'\\]|\\.)*')*\s*(?:,\s*)?)?)\]/g,
		(whole, head, reader, list) => {
			const texts = readerTexts(reader);
			if (!texts) return whole;
			const oldLines = texts.before.split('\n');
			const newLines = texts.after.split('\n');
			const next = list.replace(/'((?:[^'\\]|\\.)*)'/g, (lit, body) => {
				const needle = unquote(body);
				if (texts.after.includes(needle) || !texts.before.includes(needle)) return lit;
				const at = oldLines.findIndex((l) => l.includes(needle));
				const line = oldLines[at];
				const cut = line.indexOf(needle);
				const prefix = line.slice(0, cut);
				const suffix = line.slice(cut + needle.length);
				const candidates = (oldLines.length === newLines.length ? [newLines[at]] : newLines).filter(
					(l) =>
						l.startsWith(prefix) && l.endsWith(suffix) && l.length >= prefix.length + suffix.length
				);
				if (candidates.length !== 1)
					throw new Error(
						`refusing --apply: the needle ${needle} quoted from ${reader} has no single rewritten line`
					);
				return quote(candidates[0].slice(prefix.length, candidates[0].length - suffix.length));
			});
			return `${head}${next}]`;
		}
	);
}

/**
 * The repository path of a reader a payload guard names: `repo:` and that path,
 * or the path from the folder that holds the app.
 */
function readerPath(reader) {
	return reader.startsWith('repo:')
		? reader.slice('repo:'.length)
		: path.posix.join(path.posix.dirname(APP_REL), reader);
}

/**
 * The README markers `step` writes (edits.cjs PLATFORM_MARKERS), as tree-relative
 * paths, each with its authored source.
 * @returns {{file: string, source: string}[]}
 */
function platformMarkers(step) {
	const moved = new Set(step.moves.map(([o]) => o));
	return Edits.PLATFORM_MARKERS.filter((m) => moved.has(m.moves)).map((m) => ({
		file: m.file,
		source: path.join(__dirname, 'markers', m.file)
	}));
}

/**
 * Writes the step's README markers into the tree; refuses one whose source is
 * missing or whose target already exists.
 * @returns {string[]} The repository paths written.
 */
function writePlatformMarkers(step) {
	const written = [];
	for (const { file, source } of platformMarkers(step)) {
		const target = path.join(ROOT, PREFIX, file);
		if (!fs.existsSync(source)) throw new Error(`platform marker source missing: ${source}`);
		if (fs.existsSync(target)) throw new Error(`platform marker would overwrite ${PREFIX}${file}`);
		fs.mkdirSync(path.dirname(target), { recursive: true });
		fs.copyFileSync(source, target);
		written.push(`${PREFIX}${file}`);
	}
	return written;
}

function pruneEmptyFolders(oldRepoPaths) {
	const folders = new Set();
	for (const f of oldRepoPaths) {
		const parts = f.split('/');
		for (let i = parts.length - 1; i > PREFIX.split('/').length; i--)
			folders.add(parts.slice(0, i).join('/'));
	}
	// Deepest first, so a parent is seen after its emptied children.
	for (const dir of [...folders].sort((a, b) => b.split('/').length - a.split('/').length)) {
		const abs = path.join(ROOT, dir);
		if (fs.existsSync(abs) && fs.readdirSync(abs).length === 0) fs.rmdirSync(abs);
	}
}

/**
 * The dry run of the whole sequence on today's index. A later step runs on
 * the tree its predecessors leave, so a per-step dry run on today's tree
 * would not be the run phase 2 makes; instead this proves, for the full map:
 * the rules are idempotent (a step recomputed after its predecessors moves
 * nothing twice), no step leaves two Lua roots answering one name, no
 * touched file has local changes, and every reference is either rewritten
 * mechanically or listed for review, with nothing refused.
 * @returns {number} The exit code: 0 when the sequence is clean.
 */
function checkAll(map, plan) {
	const problems = [];
	const targets = [...map.values()].filter(Boolean);
	const again = Plan.moveMap(targets).map;
	const twice = [...again].filter(([o, t]) => o !== t);
	if (twice.length > 0)
		problems.push(
			`${twice.length} path(s) the rules would move a second time, e.g. ${twice[0].join(' -> ')}`
		);
	const left = Plan.luaCollisions(targets);
	if (left.length > 0)
		problems.push(
			`${left.length} Lua module name(s) answered by two roots: ${left.map((c) => c.name).join(', ')}`
		);
	const refs = Plan.attributeSteps(plan, Plan.references(map));
	const byStep = new Map(plan.map((s) => [s.id, []]));
	for (const r of refs) (byStep.get(r.step) || byStep.set(r.step, []).get(r.step)).push(r);
	// Every rewrite must be computable: a token the applier cannot spell
	// would stop phase 2 in the middle of a step.
	const finalRepo = new Map(
		[...map].filter(([, t]) => t).map(([o, t]) => [PREFIX + o, PREFIX + t])
	);
	for (const r of refs) {
		if (
			!SPELLED_KINDS.has(r.kind) ||
			r.new === '(retired)' ||
			r.new === Plan.SPLIT ||
			Plan.REFUSED_KINDS.has(r.kind)
		)
			continue;
		try {
			newPathToken(r, finalRepo);
		} catch (error) {
			problems.push(
				`${r.step}: cannot spell the rewrite of ${r.old} in ${r.file}: ${error.message}`
			);
		}
	}
	const touched = new Set();
	for (const s of plan)
		for (const [o, t] of s.moves) touched.add(PREFIX + o).add(PREFIX + (t || o));
	for (const r of refs) touched.add(r.file);
	// A rename would otherwise be one entry « new\0old », whose old name has no status.
	const dirty = git('status', '--porcelain', '--no-renames', '-z')
		.split('\0')
		.filter(Boolean)
		.map((l) => l.slice(3));
	const dirtyTouched = dirty.filter((f) => touched.has(f));
	if (dirtyTouched.length > 0)
		problems.push(
			`${dirtyTouched.length} touched file(s) have local changes: ${dirtyTouched.slice(0, 5).join(', ')}`
		);
	console.log('step\tfeature\tmoves\trenames\trewrites\treview\trefused');
	for (const s of plan) {
		const own = byStep.get(s.id) || [];
		const renames = s.moves.filter(
			([o, t]) => t && path.posix.basename(o) !== path.posix.basename(t)
		).length;
		const review = own.filter((r) => Plan.REVIEWED_KINDS.has(r.kind)).length;
		const refused = own.filter((r) => Plan.REFUSED_KINDS.has(r.kind));
		console.log(
			`${s.id}\t${s.key}\t${s.moves.length}\t${renames}\t${own.length}\t${review}\t${refused.length}`
		);
		for (const r of refused.slice(0, 20))
			problems.push(`${s.id} ${s.key}: ${r.kind} ${r.file}: ${r.old} ${r.new}`);
		if (refused.length > 20)
			problems.push(`${s.id} ${s.key}: ${refused.length - 20} more refusal(s)`);
	}
	const orphan = byStep.get('unknown') || [];
	for (const r of orphan.filter((x) => Plan.REFUSED_KINDS.has(x.kind)).slice(0, 20))
		problems.push(`no step: ${r.kind} ${r.file}: ${r.old}`);
	if (problems.length > 0) {
		console.error(`\n[REFUSED] ${problems.length} problem(s):\n  - ${problems.join('\n  - ')}`);
		return 1;
	}
	console.log(
		`\n[OK] ${plan.length} steps, ${refs.length} references: the sequence runs without design work.`
	);
	return 0;
}

function main() {
	const args = process.argv.slice(2);
	const { map } = Plan.moveMap();
	const plan = Plan.steps(map);
	if (args.includes('--list') || args.length === 0) {
		for (const s of plan) console.log(`${s.id}\t${s.key}\t${s.moves.length} move(s)`);
		return;
	}
	if (args.includes('--check-all')) {
		process.exit(checkAll(map, plan));
	}
	const wanted = args.find((a) => !a.startsWith('--'));
	const step = plan.find((s) => s.key === wanted || s.id === wanted);
	if (!step) throw new Error(`no step named ${wanted}; run --list`);
	const apply = args.includes('--apply');
	if (apply && process.env.ERGOPTI_STRUCTURE_PHASE !== '2')
		throw new Error(
			"refusing --apply: phase 2 of the structure plan needs ERGOPTI_STRUCTURE_PHASE=2 (the coordinator's go)"
		);

	const movedRepo = new Map(
		step.moves.filter(([, t]) => t).map(([o, t]) => [PREFIX + o, PREFIX + t])
	);
	const retiredRepo = step.moves.filter(([, t]) => !t).map(([o]) => PREFIX + o);
	// Only this step's moves are applied; the references to them are rewritten.
	const stepMap = new Map(
		[...map].map(([o, t]) => [o, step.moves.some(([so]) => so === o) ? t : o])
	);
	const refs = Plan.references(stepMap);
	const edits = new Map();
	for (const row of refs) {
		if (!edits.has(row.file)) edits.set(row.file, []);
		edits.get(row.file).push(row);
	}

	const touched = new Set([
		...movedRepo.keys(),
		...movedRepo.values(),
		...retiredRepo,
		...edits.keys()
	]);
	const dirty = gitPaths(
		['status', '--porcelain', '--no-renames', '-z'],
		[...touched].filter((f) => fs.existsSync(path.join(ROOT, f)))
	)
		.split('\0')
		.filter(Boolean);
	console.log(
		`${step.id} ${step.key}: ${movedRepo.size} move(s), ${retiredRepo.length} retirement(s), ` +
			`${refs.length} reference(s) in ${edits.size} file(s)`
	);
	if (dirty.length > 0)
		console.log(
			`  ${dirty.length} touched path(s) have local changes:\n    ${dirty.join('\n    ')}`
		);
	const after = [...stepMap.values()].filter(Boolean);
	const before = new Set(Plan.luaCollisions([...map.keys()], false).map((c) => c.file));
	const created = Plan.luaCollisions(after).filter(
		(c) =>
			!before.has(c.file) &&
			(movedRepo.has(PREFIX + c.file) ||
				[...movedRepo.values()].some(
					(t) => Plan.luaModuleName(t.slice(PREFIX.length), true) === c.name
				))
	);
	for (const c of created)
		console.log(
			`  collision: ${c.name} would be answered by ${c.file} and by common/lua — retire or rename the shim in this step`
		);
	if (!apply) {
		for (const [o, t] of movedRepo) console.log(`  git mv ${o} ${t}`);
		for (const r of retiredRepo)
			console.log(`  git rm ${r}  (absence declared in common/core/features.json)`);
		for (const [file, rows] of edits) {
			for (const row of rows) {
				const next =
					!SPELLED_KINDS.has(row.kind) || row.new === '(retired)' || row.new === Plan.SPLIT
						? row.new
						: newPathToken(row, movedRepo);
				console.log(`  ${file}: ${row.old} -> ${next}`);
			}
		}
		console.log('dry run: nothing changed. Add --apply with ERGOPTI_STRUCTURE_PHASE=2 to apply.');
		return;
	}
	if (dirty.length > 0)
		throw new Error('refusing --apply: commit or set aside the local changes above first');
	if (created.length > 0)
		throw new Error('refusing --apply: resolve the Lua module collisions above first');

	// Every refusal is found before the first write, so a refused step leaves
	// the tree as it found it instead of half rewritten.
	const refusedRows = refs.filter((row) => Plan.REFUSED_KINDS.has(row.kind));
	if (refusedRows.length > 0)
		throw new Error(
			`refusing --apply: ${refusedRows.length} refused reference(s), nothing changed:\n  ` +
				refusedRows.map((row) => `${row.file}: ${row.old} ${row.new}`).join('\n  ')
		);

	// References first, in the files' current locations; then the moves.
	const rewritten = new Map();
	for (const [file, rows] of edits) {
		const abs = path.join(ROOT, file);
		const original = fs.readFileSync(abs, 'utf8');
		const text = rewriteText(original, rows, movedRepo, file);
		fs.writeFileSync(abs, text, 'utf8');
		rewritten.set(movedRepo.get(file) || file, { file, before: original, after: text });
	}
	// The guards that quote their readers' text follow the rewrites.
	// git grep exits 1 when no file matches: no guard quotes a reader then.
	const found = spawnSync('git', ['grep', '-l', '-e', 'needles:', '--', 'tools/test'], {
		cwd: ROOT,
		encoding: 'utf8'
	});
	if (found.status !== 0 && found.status !== 1)
		throw new Error(`git grep for payload guards failed: ${found.stderr}`);
	const guards = found.stdout.split('\n').filter(Boolean);
	for (const guard of guards) {
		const abs = path.join(ROOT, guard);
		const text = fs.readFileSync(abs, 'utf8');
		const next = followGuardNeedles(text, (reader) => rewritten.get(readerPath(reader)) || null);
		if (next === text) continue;
		fs.writeFileSync(abs, next, 'utf8');
		if (!edits.has(guard)) edits.set(guard, []);
	}
	const finalRepo = new Map(
		[...map].filter(([, t]) => t).map(([o, t]) => [PREFIX + o, PREFIX + (stepMap.get(o) || o)])
	);
	for (const [oldRepo, newRepo] of movedRepo) {
		if (oldRepo.endsWith('.ahk')) {
			const abs = path.join(ROOT, oldRepo);
			const text = fs.readFileSync(abs, 'utf8');
			const next = rewriteOwnIncludes(text, oldRepo, newRepo, finalRepo);
			if (next !== text) fs.writeFileSync(abs, next, 'utf8');
		}
		fs.mkdirSync(path.dirname(path.join(ROOT, newRepo)), { recursive: true });
		git('mv', '--', oldRepo, newRepo);
	}
	for (const r of retiredRepo) git('rm', '-q', '--', r);
	const markers = writePlatformMarkers(step);
	pruneEmptyFolders([...movedRepo.keys(), ...retiredRepo]);
	// The follow-ups (repin.cjs) pair each moved file with its new path from
	// this list rather than from Git's similarity guess.
	const movesOut = (args.find((a) => a.startsWith('--moves-out=')) || '').slice(
		'--moves-out='.length
	);
	if (movesOut) fs.writeFileSync(movesOut, `${JSON.stringify([...movedRepo], null, '\t')}\n`);
	// A rewritten file this step also moved is staged at its new path: the old
	// one no longer exists once the move ran.
	gitPaths(
		['add'],
		[
			...new Set([
				...[...edits.keys()].map((f) => movedRepo.get(f) || f),
				...movedRepo.values(),
				...markers
			])
		]
	);
	console.log(
		'applied and staged; run the step gates of docs/design/structure-plan.md before committing.'
	);
}

if (require.main === module) main();

module.exports = {
	pathBatches,
	platformMarkers,
	followGuardNeedles,
	newPathToken,
	rewriteOwnIncludes,
	rewriteText,
	repairCoupled,
	pruneEmptyFolders
};
