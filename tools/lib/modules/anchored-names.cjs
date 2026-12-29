// tools/lib/modules/anchored-names.cjs

/**
 * ==============================================================================
 * MODULE: Anchored Names
 * DESCRIPTION:
 * Follows the files a split moved where a script names one by its bare name and
 * says elsewhere which folder holds it: a Python file beside another (an import,
 * `with_name`, `.parent / 'a.py'`), a variable that holds the folder
 * (`HERE / 'a.py'`, `"$SCRIPT_DIR/a.sh"`, `path.join(BUILD, 'a.cjs')`), or a test
 * helper that takes a tool by name (`load('a.cjs')`). path-rewrites.cjs follows
 * the spellings that carry a path; split-folder.cjs runs both.
 *
 * FEATURES & RATIONALE:
 * 1. The folder variable keeps its folder: a moved script's `HERE` still means the
 *    crowded folder, so everything else built on it stays right, and only the names
 *    below it gain their new folder.
 * 2. Nothing is guessed: a variable counts only when its value is spelled as the
 *    crowded folder in the same file, or in the sibling it is imported from.
 * 3. Runs again: a name that already has its folder is no bare name.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');

const posix = path.posix;
const OWN = String.raw`(?:pathlib\.)?Path\(__file__\)(?:\.resolve\(\))?`;
const NAME = String.raw`[\w@.-]+`;

const escapeRegExp = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/** The pattern of each folder already asked for. */
const callsOf = new Map();

/**
 * The words that can name a moved file: its name, and its module name in Python.
 * @param {Map<string, string>} places Old to new.
 * @returns {Set<string>}
 */
function movedWords(places) {
	const words = new Set();
	for (const file of places.keys()) {
		const name = posix.basename(file);
		words.add(name);
		if (name.endsWith('.py')) words.add(name.slice(0, -'.py'.length));
	}
	return words;
}

/**
 * The spellings of a folder in one language, as the end of a regular expression.
 * @param {string} folder The crowded folder.
 * @param {Record<string, string>} ids Path ids and their folders.
 * @returns {string} An alternation.
 */
function folderCalls(folder, ids) {
	const known = callsOf.get(folder);
	if (known?.ids === ids) return known.pattern;
	const calls = [`['"]${escapeRegExp(folder)}['"]`];
	for (const [id, dir] of Object.entries(ids)) {
		if (dir !== folder && !folder.startsWith(`${dir}/`)) continue;
		const segments = dir === folder ? [] : folder.slice(dir.length + 1).split('/');
		const joined = segments.length ? [`['"]${escapeRegExp(segments.join('/'))}['"]`] : [];
		const listed = segments.map((s) => `['"]${escapeRegExp(s)}['"]`).join(String.raw`\s*,\s*`);
		for (const rest of segments.length ? [...joined, listed] : [''])
			calls.push(
				String.raw`(?:[\w.]+\.)?(?:rel|abs|repo)\(['"]${escapeRegExp(id)}['"]${rest && String.raw`\s*,\s*${rest}`}\)`
			);
	}
	const parts = folder.split('/').map((s) => `['"]${escapeRegExp(s)}['"]`);
	calls.push(parts.join(String.raw`\s*[,/]\s*`));
	const pattern = `(?:${calls.join('|')})`;
	callsOf.set(folder, { ids, pattern });
	return pattern;
}

/**
 * A Python text with the inside of its triple-quoted strings blanked, each
 * character at its place, so a docstring or an embedded program is not read as code.
 * A backslash has one reading only: with two, a quote that never closes took hours.
 * @param {string} text
 * @returns {string}
 */
const codeOnly = (text) =>
	text.replace(/(\"\"\"|''')(?:\\[^]|(?!\1)[^\\])*\1/g, (match) => match.replace(/[^\n"']/g, '~'));

/** The place of a bare name of the crowded folder below it, or null when it did not move. */
function below(context, folder, name) {
	const to = context.places.get(`${folder}/${name}`);
	return to && to.startsWith(`${folder}/`) && to !== `${folder}/${name}`
		? to.slice(folder.length + 1)
		: null;
}

/**
 * The variables of a text that hold the crowded folder.
 * @param {string} text
 * @param {string} folder
 * @param {{ids: Record<string, string>, ownVariables?: string[]}} context
 * @returns {Set<string>}
 */
function folderVariables(text, folder, context) {
	const calls = folderCalls(folder, context.ids);
	const found = new Set(context.ownVariables || []);
	const direct = new RegExp(
		String.raw`^[ \t]*(?:const |let |var |self\.)?(\w+)\s*=\s*\(?(?:[^\n;=]*?(?:/|\(|,)\s*)?(?:str\()?${calls}\)*;?[ \t]*(?:#.*)?$`,
		'gm'
	);
	for (const [, name] of text.matchAll(direct)) found.add(name);
	// ROOT / BUILD, path.join(ROOT, BUILD): a variable built on one that is known.
	for (let grew = true; grew; ) {
		grew = false;
		for (const [, name, last] of text.matchAll(
			/^[ \t]*(?:const |let |var |self\.)?(\w+)\s*=\s*(?:path\.join\()?[\w.]+\s*[/,]\s*(\w+)\)?;?[ \t]*$/gm
		))
			if (found.has(last) && !found.has(name)) {
				found.add(name);
				grew = true;
			}
	}
	return found;
}

/**
 * Follows the bare names joined to a folder variable or passed to a folder call.
 * @param {string} text
 * @param {string} folder The crowded folder.
 * @param {Set<string>} variables The variables that hold it.
 * @param {{ids: Record<string, string>, places: Map<string, string>}} context
 * @returns {string}
 */
function followJoined(text, folder, variables, context) {
	const calls = folderCalls(folder, context.ids);
	const names = [...variables].map(escapeRegExp).join('|');
	const holder = names ? String.raw`(?:(?:\b(?:self\.)?(?:${names})\b)|${calls})` : calls;
	const forms = [
		// VAR / 'a.py', join(VAR, 'a.cjs'), VAR + '/a.py'
		String.raw`(${holder}\)?\s*(?:/|,|\+)\s*f?(['"])/?)(${NAME})(?=\2)`,
		// f"{VAR}/a.py", `${VAR}/a.cjs`
		String.raw`(\{\s*(?:str\()?${holder}\)?\s*\}/)()(${NAME})`
	];
	let out = text;
	for (const form of forms)
		out = out.replace(new RegExp(form, 'g'), (match, head, _quote, name) => {
			const to = below(context, folder, name);
			return to ? head + to : match;
		});
	return out;
}

/**
 * The variables of a Python file that climb from it to the crowded folder.
 * @param {string} text
 * @param {string} newFile
 * @param {string} folder
 * @returns {string[]}
 */
function climbingVariables(text, newFile, folder) {
	const found = [];
	const climbs = new RegExp(
		String.raw`^[ \t]*(\w+) = ${OWN}(?:\.parents\[(\d+)\]|((?:\.parent)+))[ \t]*$`,
		'gm'
	);
	for (const [, name, level, chain] of text.matchAll(climbs))
		if (climb(newFile, level, chain) === folder) found.push(name);
	return found;
}

/** The folder a climb from a file leads to: `.parents[level]` or a chain of `.parent`. */
function climb(file, level, chain) {
	const hops = level === undefined ? chain.length / '.parent'.length : Number(level) + 1;
	return file.split('/').slice(0, -hops).join('/');
}

/**
 * Follows the bare names joined to a climb that ends on the crowded folder.
 * @param {string} text
 * @param {string} newFile
 * @param {string} folder
 * @param {object} context
 * @returns {string}
 */
function followClimbs(text, newFile, folder, context) {
	const joined = new RegExp(
		String.raw`(${OWN}(?:\.parents\[(\d+)\]|((?:\.parent)+))\)?\s*/\s*(['"]))(${NAME})(?=\4)`,
		'g'
	);
	return text.replace(joined, (match, head, level, chain, _quote, name) => {
		if (climb(newFile, level, chain) !== folder) return match;
		const to = below(context, folder, name);
		return to ? head + to : match;
	});
}

/**
 * The first line where a statement may be put before the one at an offset:
 * the start of that line.
 */
const lineStart = (text, at) => text.lastIndexOf('\n', at - 1) + 1;

/**
 * Follows what a Python file reaches beside itself.
 * @param {string} text
 * @param {string} oldFile Its path before the split.
 * @param {string} newFile Its path after it.
 * @param {string} folder The crowded folder.
 * @param {object} context
 * @returns {{text: string, variables: string[]}} `variables` hold the crowded folder.
 */
function followBeside(text, oldFile, newFile, folder, context) {
	const oldDir = posix.dirname(oldFile);
	const newDir = posix.dirname(newFile);
	if (oldDir !== folder || !newFile.endsWith('.py')) return { text, variables: [] };
	const up = newDir.split('/').length - oldDir.split('/').length;
	const target = (name) => {
		const old = `${oldDir}/${name}`;
		return context.places.get(old) ?? (context.exists(old) ? old : null);
	};
	const variables = [];
	let out = text;
	// HERE = Path(__file__).resolve().parent: the variable keeps the crowded folder.
	out = out.replace(
		new RegExp(String.raw`^([ \t]*)(\w+)( = ${OWN})\.parent([ \t]*)$`, 'gm'),
		(match, indent, name, head, tail) => {
			variables.push(name);
			return `${indent}${name}${head}.parents[${up}]${tail}`;
		}
	);
	const reach = (head, name, slashed) => {
		const to = target(name);
		if (!to || posix.dirname(to) === newDir) return null;
		const hops = posix.relative(newDir, to).split('/');
		const climbs = hops.filter((hop) => hop === '..').length;
		const rest = hops.slice(climbs).join('/');
		return `${head}${climbs ? `.parents[${climbs}]` : '.parent'} / "${rest}"${slashed}`;
	};
	out = out.replace(
		new RegExp(String.raw`(${OWN})\.with_name\((['"])(${NAME})\2\)(\s*/)?`, 'g'),
		(match, own, _quote, name, slash = '', at, whole) => {
			const done = reach(own, name, slash);
			if (done === null) return match;
			// A member read on the result needs the join closed.
			const isRead = /^[.[]/.test(whole.slice(at + match.length));
			return isRead ? `(${done})` : done;
		}
	);
	out = out.replace(
		new RegExp(
			String.raw`(${OWN})\.parent(\)?)\s*/\s*(['"])(${NAME})(?=\3|/)((?:/[\w@./-]+)?)\3`,
			'g'
		),
		(match, own, close, _quote, name, rest) => {
			const done = reach(own, name, '');
			if (done === null) return match;
			const cut = done.lastIndexOf(' / ');
			return `${done.slice(0, cut)}${close} / ${done.slice(cut + 3, -1)}${rest}"`;
		}
	);
	// sys.path takes the script's own folder: it meant the crowded one.
	out = out.replace(
		new RegExp(String.raw`(sys\.path\.insert\(0, str\(${OWN})\.parent\)\)`, 'g'),
		(match, head) => `${head}.parents[${up}]))`
	);
	return { text: out, variables };
}

/**
 * The modules of the crowded folder a Python file imports, and where each import stands.
 * @param {string} text
 * @param {(name: string) => string|null} find The old path of a module of that name.
 * @returns {{at: number, old: string}[]}
 */
function siblingImports(text, find) {
	const found = [];
	for (const match of codeOnly(text).matchAll(
		/^([ \t]*)(?:from (\w+) import\b|import (\w+(?:[ \t]*,[ \t]*\w+)*))/gm
	))
		for (const name of (match[2] || match[3]).split(/\s*,\s*/)) {
			const old = find(name);
			// An import inside a function may run after another that needs the same folder.
			if (old) found.push({ at: match[1] ? headEnd(text) : match.index, old });
		}
	return found;
}

/**
 * Lets a Python file import the siblings the split moved to other folders: each
 * folder is put on sys.path once, before the first import that needs it.
 * @param {string} text
 * @param {string} newFile
 * @param {string} oldDir The folder it imported from.
 * @param {object} context
 * @returns {string}
 */
function followImports(text, newFile, oldDir, context) {
	if (!newFile.endsWith('.py')) return text;
	const newDir = posix.dirname(newFile);
	const find = (name) => {
		const old = `${oldDir}/${name}.py`;
		return context.places.has(old) || context.exists(old) ? old : null;
	};
	const needed = siblingImports(text, find);
	// A sibling loaded by its path finds its own siblings only from its folder.
	for (const old of context.places.keys())
		if (posix.dirname(old) === oldDir && old.endsWith('.py') && context.importsSiblings(old)) {
			const base = posix.basename(old);
			const named = new RegExp(String.raw`(?<![\w-])${escapeRegExp(base)}['"]`).exec(text);
			if (named) needed.push({ at: headEnd(text), old });
		}
	// A module named twice in a file resolves from the folder put on the path first.
	const inserts = new Map();
	for (const { at, old } of needed) {
		const dir = posix.dirname(context.places.get(old) ?? old);
		if (dir === newDir || inserts.has(dir)) continue;
		inserts.set(dir, { at });
	}
	let out = text;
	const lines = [...inserts].map(([dir, spot]) => {
		const hops = posix.relative(newDir, dir).split('/');
		const climbs = hops.filter((hop) => hop === '..').length;
		const rest = hops.slice(climbs).join('/');
		const base = `Path(__file__).resolve()${climbs ? `.parents[${climbs}]` : '.parent'}`;
		return { ...spot, line: `sys.path.insert(0, str(${base}${rest ? ` / "${rest}"` : ''}))` };
	});
	for (const { at, line } of lines
		.filter(({ line }) => !text.includes(line))
		.sort((a, b) => b.at - a.at))
		out = `${out.slice(0, lineStart(out, at + 1))}${line}\n${out.slice(lineStart(out, at + 1))}`;
	if (out === text) return text;
	return withModules(out);
}

/**
 * The end of the imports that open a Python file.
 * @param {string} source
 * @returns {number}
 */
function headEnd(source) {
	const text = codeOnly(source);
	const first = text.search(/^(?!import |from |sys\.path)[A-Za-z_@][\w.]*(?: |\(|\.|:)/m);
	const head = first < 0 ? text : text.slice(0, first);
	const last = [
		...head.matchAll(/^(?:import [^\n]+|from [\w.]+ import (?:\([^)]*\)|[^\n(]+)[^\n]*)$/gm)
	].at(-1);
	return last ? last.index + last[0].length + 1 : first < 0 ? text.length : first;
}

/**
 * Gives a Python file the two modules its sys.path line needs, before that line.
 * @param {string} text
 * @returns {string}
 */
function withModules(text) {
	const code = codeOnly(text);
	const first = code.search(/^sys\.path\.insert\(/m);
	const before = first < 0 ? code : code.slice(0, first);
	const missing = [];
	if (!/^import (?:[\w.]+(?: as \w+)?, )*sys\b/m.test(before)) missing.push('import sys');
	if (!/^from pathlib import .*\bPath\b/m.test(before)) missing.push('from pathlib import Path');
	if (!missing.length || first < 0) return text;
	// Beside the imports that stand above when there are some.
	const above = [
		...before.matchAll(/^(?:import [\w., ]+|from (?!__future__)[\w.]+ import [\w., ]+)$/gm)
	].at(-1);
	const at = above ? above.index + above[0].length + 1 : first;
	const block = `${missing.join('\n')}\n${above ? '' : '\n'}`;
	const left = above
		? withoutLate(text.slice(at), missing)
		: withoutLate(text.slice(first), missing);
	return text.slice(0, at) + block + left;
}

/** Drops the same import further down the head of the file, now given above. */
const withoutLate = (text, lines) =>
	lines.reduce(
		(rest, line) => rest.replace(new RegExp(`^${escapeRegExp(line)}\\n`, 'm'), ''),
		text
	);

/**
 * Follows the bare names of one file.
 * @param {string} text
 * @param {string} oldFile Its path before the split.
 * @param {string} newFile Its path after it.
 * @param {object} context `places` (old to new), `exists`, `ids`, `folders` (the
 *   crowded ones), `helpers` (names of functions that take a tool of a folder by
 *   its bare name, with the folder) and `exported` (a sibling module to its variables).
 * @returns {string}
 */
function followNames(text, oldFile, newFile, context) {
	context.words ??= movedWords(context.places);
	const isNamed = (text.match(/[\w@.-]+/g) || []).some((word) => context.words.has(word));
	if (oldFile === newFile && !isNamed) return text;
	let out = text;
	for (const folder of context.folders) {
		const beside = context.late
			? { text: out, variables: [] }
			: followBeside(out, oldFile, newFile, folder, context);
		out = beside.text;
		const imported = importedVariables(out, folder, context);
		const variables = folderVariables(out, folder, {
			...context,
			ownVariables: [...beside.variables, ...imported]
		});
		if (newFile.endsWith('.py') && posix.dirname(oldFile) === folder)
			for (const [, name] of out.matchAll(
				new RegExp(String.raw`^[ \t]*(\w+) = ${OWN}\.parent[ \t]*$`, 'gm')
			))
				if (posix.dirname(newFile) === folder) variables.add(name);
		if (newFile.endsWith('.py')) {
			for (const name of climbingVariables(out, newFile, folder)) variables.add(name);
			out = followClimbs(out, newFile, folder, context);
		}
		out = followJoined(out, folder, variables, context);
		if (/\.(?:sh|ya?ml|ps1)$/.test(newFile)) out = followShell(out, oldFile, folder, context);
		if (posix.dirname(oldFile) === folder && !context.late)
			out = followImports(out, newFile, folder, context);
		else if (
			new RegExp(
				String.raw`^sys\.path\.insert\(0, str\((?:[^\n]*?/ )?(?:${[...variables, '(?!)'].join('|')}|${folderCalls(folder, context.ids)})\)\)`,
				'm'
			).test(out)
		)
			out = followImports(out, newFile, folder, context);
	}
	return followHelpers(out, oldFile, context);
}

/** The folder variables a Python file imports from a sibling. */
function importedVariables(text, folder, context) {
	const found = [];
	for (const [, module, names] of text.matchAll(/^from (\w+) import (\([^)]*\)|[^\n]*)/gm)) {
		const known = context.exported?.get(`${folder}/${module}.py`);
		if (known) for (const name of names.match(/\w+/g) || []) if (known.has(name)) found.push(name);
	}
	return found;
}

/** A shell or PowerShell script that names a neighbor through its own folder. */
function followShell(text, oldFile, folder, context) {
	if (posix.dirname(oldFile) !== folder) return text;
	const newDir = posix.dirname(context.places.get(oldFile) ?? oldFile);
	const near = (name) => {
		const to =
			context.places.get(`${folder}/${name}`) ??
			(context.exists(`${folder}/${name}`) ? `${folder}/${name}` : null);
		return to && posix.dirname(to) !== newDir ? posix.relative(newDir, to) : null;
	};
	return text
		.replace(
			new RegExp(String.raw`(\$\{?(?:SCRIPT_DIR|HERE|script_dir|here)\}?/)(${NAME})`, 'g'),
			(match, head, name) => {
				const to = near(name);
				return to ? head + to : match;
			}
		)
		.replace(
			new RegExp(String.raw`(\$PSScriptRoot\s+')(${NAME})(?=')`, 'g'),
			(match, head, name) => {
				const to = near(name);
				return to ? head + to : match;
			}
		);
}

/**
 * Follows the tools a test names by their bare name: in a helper call, in a
 * constant, and as the keys of its fake modules, which repeat how the tool under
 * test requires them. A helper without a call is a list of tools: each whole name
 * between quotes is one.
 * @param {string} text
 * @param {string} oldFile
 * @param {object} context
 * @returns {string}
 */
function followHelpers(text, oldFile, context) {
	let out = text;
	for (const { files, call, folder } of context.helpers || []) {
		if (!files.test(oldFile)) continue;
		let subject = null;
		const before = call
			? String.raw`(?:(?:\b(?:${call})\(\s*(?:\w+,\s*)?)|(?:\bconst \w+ = ))`
			: '';
		out = out.replace(
			new RegExp(String.raw`(${before}(['"]))(${NAME})(?=\2)`, 'g'),
			(match, head, _quote, name) => {
				const to = below(context, folder, name);
				subject ??= to && posix.dirname(`${folder}/${to}`);
				return to ? head + to : match;
			}
		);
		if (!call || !subject || context.late) continue;
		out = out.replace(/(['"])(\.\.?\/[\w@./-]+)\1(?=\]?\s*:)/g, (match, quote, link) => {
			const old = posix.join(folder, link);
			const to = context.places.get(old) ?? (context.exists(old) ? old : null);
			if (!to) return match;
			const next = posix.relative(subject, to);
			return quote + (next.startsWith('.') ? next : `./${next}`) + quote;
		});
	}
	return out;
}

module.exports = { folderVariables, followNames };
