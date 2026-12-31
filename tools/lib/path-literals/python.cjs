// tools/lib/path-literals/python.cjs

/**
 * ==============================================================================
 * MODULE: Path Literals Of Python
 * DESCRIPTION:
 * Turns the path literals of a Python source into reads of the generated
 * repo_paths.py:
 *   "<its folder>/x.py"           rel("tools.test", "x.py")
 *   "run <its folder>/x.py"       f"run {rel('tools.test')}/x.py"
 *   parents[2]                    repo_root(), when it is the repository
 *
 * FEATURES & RATIONALE:
 * 1. A file that imports the reader keeps its import. A tool gets the two lines
 *    the other tools have; a test elsewhere climbs to the manifest first. A
 *    driver module ships alone and is left.
 * 2. A read written above the import is left: the name is not bound yet there.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { isWritten } = require('./hits.cjs');

const IMPORT =
	/^from (?:[\w.]+\.)?repo_paths import ((?:\w+(?: as \w+)?)(?:, \w+(?: as \w+)?)*)(?=\s|$)/m;
const OBJECT_IMPORT =
	/^(?:import repo_paths(?: as (\w+))?|from [\w.]+ import repo_paths(?: as (\w+))?)(?=\s|$)/m;
/** One top-level import statement, on one line or in parentheses. */
const STATEMENT = /^(?:import [^\n]+|from \S+ import (?:\([^)]*\)[^\n]*|[^\n(]+))\n/gm;

/** The bootstrap line's comment every tool writes. */
const WAIVER = '  # noqa: E402  (the generated projection)';

/** The local name of a member where the file already uses its own name for something else. */
const OTHER_NAMES = { rel: 'repo_rel', repo_root: 'find_repo_root' };

/**
 * The lines that load the reader in a file without it: a tool counts its own folders, a test
 * elsewhere climbs to the manifest, since a mounted copy of it sits at another depth.
 * @param {string} rel Repository-relative path of the file.
 * @param {string} toolsRoot The tools folder.
 * @returns {((members: string) => string[])|null} Null where no reader may be loaded: a driver
 *   module ships without the manifest.
 */
function loaderOf(rel, toolsRoot) {
	if (rel.startsWith(`${toolsRoot}/`)) {
		const up = path.posix.dirname(rel).slice(toolsRoot.length).split('/').filter(Boolean).length;
		return (members) => [
			`sys.path.insert(0, str(Path(__file__).resolve().parents[${up}] / "lib" / "_generated"))`,
			`from repo_paths import ${members}${WAIVER}`
		];
	}
	if (!/(?:^|\/)tests\//.test(rel)) return null;
	return (members) => [
		'sys.path.insert(',
		'    0,',
		'    str(',
		'        next(',
		'            folder',
		'            for folder in Path(__file__).resolve().parents',
		'            if (folder / "manifest/paths.json").is_file()',
		'        )',
		'    ),',
		')',
		`from ${toolsRoot}.lib._generated.repo_paths import ${members}${WAIVER}`,
		'',
		'sys.path.pop(0)'
	];
}

/**
 * How a file reads the generated module, and what it must add to do so.
 * @param {string} rel Its repository-relative path.
 * @param {string} text Its text.
 * @param {string} toolsRoot The tools folder.
 * @returns {{at: number, name: (member: string) => string, edits: () => object[]}|null}
 */
function makeReader(rel, text, toolsRoot) {
	const whole = OBJECT_IMPORT.exec(text);
	if (whole) {
		const object = whole[1] ?? whole[2] ?? 'repo_paths';
		return { at: whole.index, name: (member) => `${object}.${member}`, edits: () => [] };
	}
	const named = IMPORT.exec(text);
	const wanted = new Set();
	const bound = new Map(
		(named?.[1].split(', ') ?? []).map((part) => {
			const [member, local] = part.split(' as ');
			return [member, local ?? member];
		})
	);
	const localOf = (member) =>
		new RegExp(`\\b${member}\\b`).test(text) ? OTHER_NAMES[member] : member;
	const name = (member) => {
		if (!bound.has(member)) wanted.add(member);
		return bound.get(member) ?? (named ? member : localOf(member));
	};
	if (named) {
		const end = named.index + named[0].length;
		const added = () => [...wanted].map((member) => `, ${member}`).join('');
		return {
			at: named.index,
			name,
			edits: () => (wanted.size ? [{ start: end, end, text: added() }] : [])
		};
	}
	const loader = loaderOf(rel, toolsRoot);
	if (!loader) return null;
	// The statements that open the file: the first gap that is not an import ends them.
	const imports = [...text.matchAll(STATEMENT)];
	let last = null;
	for (const statement of imports) {
		if (last && /\S/.test(text.slice(last.index + last[0].length, statement.index))) break;
		last = statement;
	}
	if (!last || Object.values(OTHER_NAMES).some((other) => text.includes(other))) return null;
	const at = last.index + last[0].length;
	const has = (pattern) => pattern.test(text.slice(0, at));
	return {
		at,
		name,
		edits: () => {
			if (!wanted.size) return [];
			const members = [...wanted]
				.sort()
				.map((member) => (localOf(member) === member ? member : `${member} as ${localOf(member)}`));
			const lines = [
				...(has(/^import (?:.*, )?sys\b/m) ? [] : ['import sys']),
				...(has(/^from pathlib import (?:.*, )?Path\b/m) ? [] : ['from pathlib import Path']),
				'',
				...loader(members.join(', ')),
				''
			];
			return [{ start: at, end: at, text: lines.join('\n') }];
		}
	};
}

/** Whether a string is a statement of its own: a documentation text. */
function isDocumentation(text, region) {
	const before = text.slice(0, region.start);
	return region.open.length > 2 && /(?:^|\n)[ \t]*$/.test(before) && !/[=(,[{]\s*$/.test(before);
}

/** Whether a literal beside this one is joined to it by the language. */
function hasNeighbour(regions, index) {
	const beside = (step) => {
		let i = index + step;
		while (regions[i]?.type === 'comment' || /^\s*$/.test(regions[i]?.source ?? 'x')) i += step;
		return regions[i]?.type === 'string';
	};
	return beside(-1) || beside(1);
}

/** The text of a string that holds paths, or why it has none. */
function stringText(text, regions, index, hits, rel) {
	const region = regions[index];
	const prefix = /^[a-z]*/i.exec(region.open)[0].toLowerCase();
	const quote = region.open.slice(prefix.length);
	const body = text.slice(region.start + region.open.length, region.end - quote.length);
	const from = region.start + region.open.length;
	if (prefix.includes('b')) return { reason: 'bytes' };
	const [hit] = hits;
	const rest = body.slice(hit.match.length);
	const isPath = prefix === '' && quote.length === 1 && hits.length === 1 && hit.index === from;
	if (isPath && /^(?:\/[^]|$)/.test(rest) && !hasNeighbour(regions, index)) {
		const below = rest.slice(1);
		return {
			text: `${rel}(${quote}${hit.id}${quote}${below ? `, ${quote}${below}${quote}` : ''})`
		};
	}
	const other = quote[0] === '"' ? "'" : '"';
	const isFormatted = prefix.includes('f');
	const literal = (part) => (isFormatted ? part : part.replace(/[{}]/g, '$&$&'));
	let out = '';
	let at = from;
	for (const each of hits) {
		out += `${literal(text.slice(at, each.index))}{${rel}(${other}${each.id}${other})}`;
		at = each.index + each.match.length;
	}
	out += literal(text.slice(at, region.end - quote.length));
	const opened = isFormatted ? region.open : `${region.open.slice(0, prefix.length)}f${quote}`;
	return { text: `${opened}${out}${quote}` };
}

/** The edit of a `parents[N]` that reaches the repository. */
function parentsEdit(text, hit, rel, name) {
	const before = /Path\(__file__\)(?:\.resolve\(\))?$/.exec(
		text.slice(Math.max(0, hit.index - 60), hit.index)
	);
	const pathlib = /pathlib\.$/.test(text.slice(0, hit.index - (before?.[0].length ?? 0)));
	const levels = Number(/\d+/.exec(hit.match)[0]);
	const depth = path.posix.dirname(rel).split('/').length;
	if (!before || levels !== depth) return null;
	const start = hit.index - before[0].length - (pathlib ? 'pathlib.'.length : 0);
	return { start, end: hit.index + hit.match.length, text: `${name('repo_root')}()` };
}

/** The hits of each region, by its index. */
function byRegion(hits, regions) {
	const groups = new Map();
	for (const hit of hits) {
		const index = regions.findIndex((r) => r.start <= hit.index && hit.index < r.end);
		if (!groups.has(index)) groups.set(index, []);
		groups.get(index).push(hit);
	}
	return groups;
}

/** Why no string can take these hits, or null. */
function groupReason(group) {
	if (group.some((hit) => !hit.id))
		return group.some(isWritten)
			? 'a former path, kept on purpose or stale'
			: 'a climb in a string';
	return group.every(isWritten) ? null : 'folder names or a Windows spelling';
}

/** Plans the hits written in code: only a climb to the repository has a reader. */
function planClimbs(group, { rel, text, reader }) {
	const edits = [];
	const left = [];
	for (const hit of group) {
		const readable = reader && hit.index > reader.at && hit.kind === 'hop';
		const edit = readable ? parentsEdit(text, hit, rel, reader.name) : null;
		if (edit) edits.push(edit);
		else left.push({ hit, reason: 'a climb or folder names written in code' });
	}
	return { edits, left };
}

/** Plans the hits of one string: its edits, or the reason to leave them. */
function planString(group, index, { text, reader, sources }) {
	const region = sources[index];
	const reason = groupReason(group);
	if (reason) return { reason };
	if (isDocumentation(text, region) && !/f/i.test(region.open.replace(/['"]/g, '')))
		return {
			edits: group.map((hit) => ({
				start: hit.index,
				end: hit.index + hit.match.length,
				text: `{${hit.id}}`
			}))
		};
	if (!reader) return { reason: 'no reader here: a driver module ships without the manifest' };
	if (region.start < reader.at) return { reason: 'read above the import of the reader' };
	const result = stringText(text, sources, index, group, reader.name('rel'));
	if (result.reason) return result;
	return { edits: [{ start: region.start, end: region.end, text: result.text }] };
}

/**
 * Plans the edits of the code of one source.
 * @param {{rel: string, text: string, toolsRoot: string}} file The file.
 * @param {object[]} hits The path literals outside its comments, each with its id.
 * @param {object[]} regions The regions of the text.
 * @returns {{edits: object[], left: {hit: object, reason: string}[], done: number}}
 */
function planCode({ rel, text, toolsRoot }, hits, regions) {
	const left = [];
	const edits = [];
	const reader = makeReader(rel, text, toolsRoot);
	const sources = regions.map((r) => ({ ...r, source: text.slice(r.start, r.end) }));
	const context = { rel, text, reader, sources };
	for (const [index, group] of byRegion(hits, regions)) {
		const plan =
			regions[index].type === 'code'
				? planClimbs(group, context)
				: planString(group, index, context);
		edits.push(...(plan.edits ?? []));
		left.push(
			...(plan.left ?? (plan.reason ? group.map((hit) => ({ hit, reason: plan.reason })) : []))
		);
	}
	return { edits: [...(reader?.edits() ?? []), ...edits], left, done: hits.length - left.length };
}

module.exports = { planCode };
