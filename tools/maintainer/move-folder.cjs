// tools/maintainer/move-folder.cjs

/**
 * ==============================================================================
 * MODULE: Folder Mover
 * DESCRIPTION:
 * Moves a root or anchor of manifest/paths.json in one command (restructure
 * plan section 1.7): `git mv` of the folder, the manifest value updated (the
 * old path recorded in `former`, so the path ratchet refuses its return), the
 * literal holders (docs) rewritten, every ../ chain that crosses a moved
 * boundary re-pointed, the digests that pin a rewritten file carried along
 * (digest-follow.cjs), every generator re-run, and exactly the touched paths
 * staged. A copy that installed clients fetch from a frozen path inside the moved
 * folder stays there. It commits nothing. Dry run by default.
 *
 * USAGE:
 *   node tools/maintainer/move-folder.cjs --id <root-or-anchor> --to <path> [--contents] [--apply]
 *   node tools/maintainer/move-folder.cjs --plan moves.json [--apply]
 *     moves.json: [{ "id": "site", "to": "src/site", "contents": true }, ...], one unit
 *   --contents          move the folder's children into a target inside it (src -> src/site)
 *   --rewrite-literals  also rewrite the old path in every tracked text file outside
 *                       history (for roots whose consumers are not all derived yet)
 *   --allow-remote-break  skip the mirrors of moved remote contracts (scratch copies only:
 *                       the CI rename drill)
 *   --no-gen            skip `npm run gen`
 * A line that pins a past path ends with the comment `move-folder: history`, or
 * sits in a block opened by `move-folder: history-begin` and closed by
 * `move-folder: history-end`; the mover leaves it exactly as written.
 * docs/tooling/move-folder.md documents it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { BASELINES, globToRegExp, readText } = require('../lib/quality/literal-ratchet.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { followDigests } = require('../lib/digest-follow.cjs');

const ROOT = repoPaths.REPO_ROOT;
const MANIFEST_ABS = path.join(ROOT, repoPaths.MANIFEST_REL);

/**
 * Parses the command line.
 * @param {string[]} argv
 */
function parseArgs(argv) {
	const opts = {
		moves: [],
		apply: false,
		rewriteLiterals: false,
		allowRemoteBreak: false,
		gen: true
	};
	let id = null;
	let to = null;
	let contents = false;
	for (let i = 0; i < argv.length; i++) {
		const arg = argv[i];
		const next = () => {
			if (i + 1 >= argv.length) throw new Error(`${arg} needs a value.`);
			return argv[++i];
		};
		if (arg === '--id') id = next();
		else if (arg === '--to') to = next();
		else if (arg === '--plan')
			opts.moves.push(...JSON.parse(fs.readFileSync(path.resolve(next()), 'utf8')));
		else if (arg === '--contents') contents = true;
		else if (arg === '--apply') opts.apply = true;
		else if (arg === '--dry-run') opts.apply = false;
		else if (arg === '--rewrite-literals') opts.rewriteLiterals = true;
		else if (arg === '--allow-remote-break') opts.allowRemoteBreak = true;
		else if (arg === '--no-gen') opts.gen = false;
		else throw new Error(`Unknown argument ${arg}.`);
	}
	if (id || to) {
		if (!id || !to) throw new Error('--id and --to go together.');
		opts.moves.push(contents ? { id, to, contents } : { id, to });
	}
	if (!opts.moves.length) throw new Error('Nothing to move: give --id and --to, or --plan.');
	return opts;
}

/**
 * Computes the new manifest and the logical moves, without touching the disk.
 * @param {object} manifest The paths manifest.
 * @param {{id: string, to: string, contents?: boolean}[]} moves
 * @param {{allowRemoteBreak?: boolean}} [options]
 * @returns {{next: object, renames: {id: string, from: string, to: string, contents?: boolean}[]}}
 */
function planMoves(manifest, moves, options = {}) {
	const before = repoPaths.resolveIds(manifest);
	const next = structuredClone(manifest);
	next.former = next.former || {};
	const seen = new Set();
	for (const { id, to } of moves) {
		if (seen.has(id)) throw new Error(`"${id}" is moved twice.`);
		seen.add(id);
		const table = Object.hasOwn(next.roots, id)
			? next.roots
			: Object.hasOwn(next.anchors, id)
				? next.anchors
				: null;
		if (!table) throw new Error(`Unknown path id "${id}".`);
		if (
			typeof to !== 'string' ||
			!to ||
			to.includes('\\') ||
			to.endsWith('/') ||
			path.posix.isAbsolute(to)
		)
			throw new Error(`"${id}": the target must be a repository-relative POSIX path.`);
		table[id] = to;
		next.former[id] = [...new Set([...(next.former[id] || []), before[id]])];
	}
	const after = repoPaths.resolveIds(next);
	const renames = moves.map(({ id, contents }) =>
		contents
			? { id, from: before[id], to: after[id], contents: true }
			: { id, from: before[id], to: after[id] }
	);
	for (const r of renames) {
		if (r.from === r.to) throw new Error(`"${r.id}" already is ${r.to}.`);
		if (r.to.startsWith(`${r.from}/`) && !r.contents)
			throw new Error(`"${r.id}" cannot move inside itself; use a contents move.`);
	}
	// Every id that was below a moved folder must follow it (be templated on it).
	for (const [id, oldPath] of Object.entries(before)) {
		if (seen.has(id)) continue;
		const parent = renames.find((r) => oldPath.startsWith(`${r.from}/`));
		if (parent && after[id] === oldPath)
			throw new Error(
				`"${id}" (${oldPath}) sits inside "${parent.id}" but is spelt literally; template it on {${parent.id}} first.`
			);
	}
	return { next, renames };
}

/** Logical moves outermost first, without a move nested in another. */
function folderRenames(renames) {
	return renames
		.filter(
			(r) =>
				!renames.some(
					(o) => o !== r && r.from.startsWith(`${o.from}/`) && r.to.startsWith(`${o.to}/`)
				)
		)
		.sort((a, b) => a.from.split('/').length - b.from.split('/').length);
}

/**
 * The moves on disk: a contents move becomes one move per tracked child of
 * the old folder, so its target may sit inside it.
 * @param {{from: string, to: string, contents?: boolean}[]} renames
 * @param {string[]} tracked Repository-relative tracked files.
 * @returns {{from: string, to: string}[]}
 */
function physicalRenames(renames, tracked) {
	const out = [];
	for (const r of folderRenames(renames)) {
		if (!r.contents) {
			out.push({ from: r.from, to: r.to });
			continue;
		}
		const keep = r.to.slice(r.from.length + 1).split('/')[0];
		const children = new Set(
			tracked
				.filter((f) => f.startsWith(`${r.from}/`))
				.map((f) => f.slice(r.from.length + 1).split('/')[0])
		);
		for (const child of [...children].sort())
			if (child !== keep) out.push({ from: `${r.from}/${child}`, to: `${r.to}/${child}` });
	}
	return out;
}

/** Where a repository path lands after the physical moves. */
function mapPath(file, moves) {
	for (const m of moves)
		if (file === m.from || file.startsWith(`${m.from}/`)) return m.to + file.slice(m.from.length);
	return file;
}

/**
 * Rewrites every old path of the moves in a text, at path boundaries (a
 * leading "./" allowed), longest first.
 * @param {string} text
 * @param {{from: string, to: string}[]} moves
 * @returns {string}
 */
function rewritePaths(text, moves) {
	if (!moves.length) return text;
	const sorted = [...moves].sort((a, b) => b.from.length - a.from.length);
	const esc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
	const re = new RegExp(
		`(?:(?<![\\w@$.\\-/])|(?<=(?<![.\\w])\\./))(?:${sorted.map((r) => esc(r.from)).join('|')})(?=[/'"\`\\s,;:)\\]#*]|$)`,
		'gm'
	);
	const map = new Map(sorted.map((r) => [r.from, r.to]));
	let out = text.replace(re, (m) => map.get(m));
	// Piecewise spellings: path.join(ROOT, 'src', 'site', 'lib') keeps its quote style.
	for (const r of sorted) {
		const from = r.from.split('/');
		if (from.length < 2) continue;
		// One quote style per call: the first segment's quote must close every segment.
		const piece = new RegExp(`(['"])${from.map(esc).join('\\1\\s*,\\s*\\1')}\\1`, 'g');
		out = out.replace(piece, (m, q) => {
			return r.to
				.split('/')
				.map((seg) => `${q}${seg}${q}`)
				.join(', ');
		});
	}
	return out;
}

/**
 * Rewrites the paths a source joins to the root it found: root .. "/apps/x",
 * "$ROOT/apps/x", "${root}/apps/x", a line of .gitignore, a pattern that ends at the
 * root, and the same with backslashes. Only for paths of two segments and more, since
 * "/docs" alone is as often an address as a folder.
 * @param {string} text
 * @param {{from: string, to: string}[]} moves
 * @returns {string}
 */
function rewriteJoined(text, moves) {
	const sorted = moves
		.filter(({ from }) => from.includes('/'))
		.sort((a, b) => b.from.length - a.from.length);
	if (!sorted.length) return text;
	const esc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
	const map = new Map(sorted.map(({ from, to }) => [from, to]));
	const slashed = sorted.map(({ from }) => esc(from)).join('|');
	const joined = new RegExp(
		`(?<=(?:["'\`})]|\\$\\w+|^)/)(?:${slashed})(?=[/'"\`\\s,;:)\\]#*]|$)`,
		'gm'
	);
	const backslashed = sorted.map(({ from }) => from.split('/').map(esc).join('\\k<sep>')).join('|');
	const first = [...new Set(sorted.map(({ from }) => esc(from.split('/')[0])))].join('|');
	const windows = new RegExp(
		`(?<![\\w.-])(?=(?:${first})(?<sep>\\\\{1,2})\\w)(?:${backslashed})(?![\\w.-])`,
		'g'
	);
	return text
		.replace(joined, (path_) => map.get(path_))
		.replace(windows, (path_, sep) => map.get(path_.replaceAll(sep, '/')).replaceAll('/', sep));
}

/**
 * Re-points every ../ chain whose target or whose own file moves, so a
 * relative reference across a moved boundary keeps naming the same file.
 * @param {string} text File content.
 * @param {string} oldFile Its path before the moves.
 * @param {string} newFile Its path after the moves.
 * @param {{from: string, to: string}[]} moves Physical moves.
 * @param {(p: string) => boolean} exists True for a tracked file or folder (old layout).
 * @returns {string}
 */
function fixRelative(text, oldFile, newFile, moves, exists) {
	const oldDir = path.posix.dirname(oldFile);
	const newDir = path.posix.dirname(newFile);
	return text.replace(
		/(?<![\w.])((?:\.\.[/\\])+)([\w@.-]+(?:[/\\][\w@.-]+)*)?/g,
		(match, chain, rest = '') => {
			const sep = chain[2];
			const base = path.posix.normalize(path.posix.join(oldDir, chain.replaceAll('\\', '/')));
			if (base === '..' || base.startsWith('../')) return match;
			const parts = rest ? rest.replaceAll('\\', '/').split('/') : [];
			// A chain the moves leave pointing at the same place stays as written: a
			// file moved with the folder its chain names, or a chain that a runtime
			// resolves from another folder (AutoHotkey's A_ScriptDir) and so names
			// no file from here.
			const full = path.posix.join(base, ...parts);
			if (path.posix.relative(newDir, mapPath(full, moves)) === path.posix.relative(oldDir, full))
				return match;
			// The repository root is in no list of tracked folders: a chain naming
			// it is re-counted from the new folder. A bare « ../ » stays: it is
			// as often a token a code compares with as a path.
			if (rest && !path.posix.relative('.', full)) {
				const up = path.posix.relative(newDir, '.') || '.';
				return sep === '\\' ? up.replaceAll('/', '\\') : up;
			}
			// The deepest existing prefix is the target; the rest is carried over.
			let depth = parts.length;
			while (depth > 0 && !exists(path.posix.join(base, ...parts.slice(0, depth)))) depth--;
			if (depth === 0 && !exists(base)) return match;
			const target = path.posix.join(base, ...parts.slice(0, depth));
			const moved = mapPath(target, moves);
			if (moved === target && oldDir === newDir) return match;
			let rel = path.posix.relative(newDir, moved) || '.';
			if (!rel.startsWith('.')) rel = `./${rel}`;
			const tail = parts.slice(depth).join('/');
			let out = tail ? `${rel}/${tail}` : `${rel}${rest ? '' : '/'}`;
			if (sep === '\\') out = out.replaceAll('/', '\\');
			return out;
		}
	);
}

// A line that pins a past path (a historical hash pin, the old side of an
// inverse table) must keep naming it. Its marker is the line's whole trailing
// comment (#, //, -- or ;), so prose that quotes the marker is no marker.
const HISTORY_MARK = /(?:#|\/\/|--|;)\s*move-folder: history(-begin|-end)?\s*$/;

/**
 * Applies a rewrite to every part of a file outside its history markers: a
 * marked line, and every line from a begin marker to its end marker, stay
 * exactly as written.
 * @param {string} text File content.
 * @param {(part: string) => string} rewrite The path rewrite.
 * @param {string} file Its path, for the refusal of an unbalanced block.
 * @returns {string}
 */
function outsideHistory(text, rewrite, file) {
	const lines = text.split('\n');
	if (!lines.some((line) => HISTORY_MARK.test(line))) return rewrite(text);
	const out = [];
	let pending = [];
	let open = 0;
	const flush = () => {
		if (pending.length) out.push(rewrite(pending.join('\n')));
		pending = [];
	};
	for (const [index, line] of lines.entries()) {
		const mark = HISTORY_MARK.exec(line);
		const kind = mark ? mark[1] || 'line' : null;
		if (kind === '-begin') {
			if (open) throw new Error(`${file}:${index + 1}: a history block opens inside another.`);
			open = index + 1;
		} else if (kind === '-end') {
			if (!open) throw new Error(`${file}:${index + 1}: a history block closes without opening.`);
			open = 0;
		} else if (!open && !kind) {
			pending.push(line);
			continue;
		}
		flush();
		out.push(line);
	}
	if (open) throw new Error(`${file}:${open}: a history block is never closed.`);
	flush();
	return out.join('\n');
}

/**
 * The tracked files that still sit under a former path of the manifest: a
 * branch merged after a move can add a file under the old folder, which Git
 * leaves there when it does not detect the folder rename. A former path that
 * still holds a current root or anchor (an id moved into its parent) is skipped.
 * @param {string[]} files Repository-relative tracked files.
 * @param {object} manifest The parsed paths manifest.
 * @returns {{file: string, id: string, former: string}[]} Each stray file.
 */
function strayUnderFormer(files, manifest) {
	const current = Object.values(repoPaths.resolveIds(manifest));
	const formers = Object.entries(manifest.former || {}).flatMap(([id, olds]) =>
		[].concat(olds).map((former) => ({ id, former }))
	);
	const live = (former) =>
		current.some((value) => value === former || value.startsWith(`${former}/`));
	// A frozen path of a remote contract holds the copy its clients still fetch.
	const frozen = Object.values(manifest.remote_contracts || {}).flatMap((c) => c.frozen);
	const mirrored = (file) => frozen.some((folder) => file.startsWith(`${folder}/`));
	const stray = [];
	for (const { id, former } of formers) {
		if (live(former)) continue;
		for (const file of files)
			if (file.startsWith(`${former}/`) && !mirrored(file)) stray.push({ file, id, former });
	}
	return stray;
}

function git(args, options = {}) {
	const out = spawnSync('git', args, {
		maxBuffer: 64 * 1024 * 1024,
		cwd: ROOT,
		encoding: 'utf8',
		windowsHide: true,
		...options
	});
	if (out.error) throw out.error;
	if (out.status !== 0) throw new Error(`git ${args.join(' ')} failed: ${out.stderr}`);
	return out.stdout;
}

/**
 * The frozen copies of remote contracts a move would carry off: installed clients
 * fetch them where they are. The folder a contract lives in now is no copy.
 * @param {object} manifest The parsed paths manifest.
 * @param {{from: string, to: string}[]} moves Physical moves.
 * @param {Set<string>} known Tracked files and folders.
 * @returns {{from: string, to: string}[]} One move of each to where it is.
 */
function stayingCopies(manifest, moves, known) {
	const ids = repoPaths.resolveIds(manifest);
	return Object.entries(manifest.remote_contracts || {}).flatMap(([id, { frozen }]) =>
		frozen
			.filter((at) => known.has(at) && mapPath(at, moves) !== at)
			.filter((at) => ids[id] !== at && !ids[id].startsWith(`${at}/`))
			.map((at) => ({ from: at, to: at }))
	);
}

/**
 * Refuses a plan that would stop half way: every move is checked against what the
 * earlier ones leave, before the first one runs.
 * @param {{from: string, to: string}[]} moves Physical moves, in order.
 * @param {Set<string>} known Tracked files and folders.
 * @returns {void}
 */
function refuseBlocked(moves, known) {
	for (const [index, { from, to }] of moves.entries()) {
		const earlier = moves.slice(0, index);
		const outer = earlier.find((m) => from.startsWith(`${m.from}/`));
		if (outer) throw new Error(`${from} leaves with ${outer.from}; move it in a second run.`);
		if (!known.has(from)) throw new Error(`${from} holds no tracked file.`);
		const freed = earlier.some((m) => m.from === to);
		const taken = earlier.some((m) => m.to === to);
		if (taken || (!freed && fs.existsSync(path.join(ROOT, to))))
			throw new Error(`${to} already exists.`);
	}
}

function main() {
	const opts = parseArgs(process.argv.slice(2));
	const manifest = repoPaths.manifest;
	const { next, renames } = planMoves(manifest, opts.moves, opts);
	const tracked = gitPaths(ROOT, ['ls-files', '-z']);
	const moves = physicalRenames(renames, tracked);
	const known = new Set(tracked);
	for (const f of tracked)
		for (let d = path.posix.dirname(f); d !== '.'; d = path.posix.dirname(d)) known.add(d);
	const exists = (p) => known.has(p);
	const holders = manifest.literal_holders.map((g) => globToRegExp(repoPaths.expand(g)));
	const history = manifest.history.map((g) => globToRegExp(repoPaths.expand(g)));

	console.log(opts.apply ? 'Moving:' : 'Dry run (add --apply to act):');
	for (const r of renames)
		console.log(`  ${r.id}: ${r.from} -> ${r.to}${r.contents ? ' (contents)' : ''}`);
	const staying = stayingCopies(manifest, moves, known);
	const isStaying = (file) => staying.some(({ from }) => file.startsWith(`${from}/`));
	const mapping = [...staying, ...moves];
	const originals = new Map();
	const texts = new Map();
	for (const f of tracked) {
		if (f === repoPaths.MANIFEST_REL || history.some((re) => re.test(f))) continue;
		const text = readText(f);
		if (text === null) continue;
		originals.set(f, text);
		if (isStaying(f)) continue;
		const newFile = mapPath(f, mapping);
		let out = text;
		if (opts.rewriteLiterals || holders.some((re) => re.test(f)))
			out = outsideHistory(out, (part) => rewritePaths(part, mapping), f);
		if (opts.rewriteLiterals) out = outsideHistory(out, (part) => rewriteJoined(part, mapping), f);
		if (out.includes('..'))
			out = outsideHistory(out, (part) => fixRelative(part, f, newFile, mapping, exists), f);
		if (out !== text) texts.set(f, out);
	}
	followDigests(texts, originals);
	const rewrites = [...texts].map(([f, text]) => ({ file: mapPath(f, mapping), text }));
	console.log(`Folder moves: ${moves.map((m) => `${m.from} -> ${m.to}`).join(', ')}`);
	console.log(`Files rewritten: ${rewrites.length}`);
	for (const r of rewrites.slice(0, 40)) console.log(`  ${r.file}`);
	if (rewrites.length > 40) console.log(`  ... and ${rewrites.length - 40} more`);
	console.log(
		`Then: ${opts.gen ? 'npm run gen; ' : ''}node ${repoPaths.rel('tools.test', 'test-repo-path-literals.cjs')}`
	);
	if (!opts.apply) return;

	const dirty = git(['status', '--porcelain', '--', ...moves.map((m) => m.from)]);
	if (dirty.trim()) throw new Error(`Commit or discard these changes first:\n${dirty}`);
	refuseBlocked(moves, known);
	for (const m of moves) {
		fs.mkdirSync(path.dirname(path.join(ROOT, m.to)), { recursive: true });
		git(['mv', '--', m.from, m.to]);
	}
	for (const { from } of staying) {
		fs.mkdirSync(path.dirname(path.join(ROOT, from)), { recursive: true });
		git(['mv', '--', mapPath(from, moves), from]);
	}
	fs.writeFileSync(MANIFEST_ABS, `${JSON.stringify(next, null, '\t')}\n`);
	for (const r of rewrites) fs.writeFileSync(path.join(ROOT, r.file), r.text);
	// The ratchets key their counts by file: a moved file keeps its counts.
	for (const rel of BASELINES) {
		const abs = path.join(ROOT, rel);
		if (!fs.existsSync(abs)) continue;
		const body = JSON.parse(fs.readFileSync(abs, 'utf8'));
		const files = {};
		for (const key of Object.keys(body.files).sort((a, b) =>
			mapPath(a, mapping) < mapPath(b, mapping) ? -1 : 1
		))
			files[mapPath(key, mapping)] = body.files[key];
		body.files = files;
		fs.writeFileSync(abs, `${JSON.stringify(body, null, '\t')}\n`);
		rewrites.push({ file: rel });
	}
	const prettier = require.resolve('prettier/bin/prettier.cjs');
	spawnSync(process.execPath, [prettier, '--write', repoPaths.MANIFEST_REL], {
		cwd: ROOT,
		stdio: 'inherit'
	});
	const staged = [repoPaths.MANIFEST_REL, ...rewrites.map((r) => r.file)];
	// A moved remote contract keeps a copy at every path installed clients fetch.
	if (!opts.allowRemoteBreak) {
		const mirrors = spawnSync(
			process.execPath,
			[repoPaths.abs('tools.build', 'build-remote-mirrors.cjs')],
			{
				cwd: ROOT,
				stdio: 'inherit'
			}
		);
		if (mirrors.status !== 0) throw new Error('The remote contract mirrors could not be written.');
		for (const id of renames.map((r) => r.id))
			for (const frozen of (manifest.remote_contracts[id] || { frozen: [] }).frozen)
				staged.push(frozen);
	}
	if (opts.gen) {
		// Children read the new manifest, so the generators write the new paths.
		const gen = spawnSync(process.execPath, [repoPaths.abs('tools.build', 'gen-all.cjs')], {
			cwd: ROOT,
			stdio: 'inherit'
		});
		if (gen.status !== 0) throw new Error('npm run gen failed.');
		const outputs = spawnSync(
			process.execPath,
			[
				'-e',
				'process.stdout.write(JSON.stringify(require(process.argv[1]).allOutputs()))',
				repoPaths.abs('tools.build', 'generators.cjs')
			],
			{ cwd: ROOT, encoding: 'utf8' }
		);
		if (outputs.status === 0) staged.push(...JSON.parse(outputs.stdout));
	}
	git(['add', '-A', '--', ...new Set([...moves.map((m) => m.to), ...staged])].filter((f) => f));
	console.log(
		'Staged the moves, the manifest, the rewritten files and the generated outputs; commit nothing yet.'
	);
}

if (require.main === module) {
	try {
		main();
	} catch (error) {
		console.error(`move-folder: ${error.message}`);
		process.exitCode = 1;
	}
}

module.exports = {
	parseArgs,
	planMoves,
	folderRenames,
	physicalRenames,
	mapPath,
	rewritePaths,
	rewriteJoined,
	fixRelative,
	outsideHistory,
	strayUnderFormer
};
