// tools/test/mutation/tools/lib/structure-plan-world.cjs

/**
 * ==============================================================================
 * MODULE: An In-Memory Repository For The Plan
 * DESCRIPTION:
 * Loads the plan generator over a Git index and files that exist only in the
 * test: a rule is then one line in and one line out, in milliseconds, where a
 * planted repository takes a second to commit.
 * ==============================================================================
 */

'use strict';

const childProcess = require('node:child_process');
const fs = require('node:fs');
const { createRequire } = require('node:module');
const path = require('node:path');
const { REPO_ROOT, rel } = require('../../../../lib/repo-paths.cjs');
const { TREES_REL } = require('../../../../lib/paths.cjs');

// While a module hook is set (a mutation run), the require of a file an ES module
// imports has no cache to load the plan again from.
const load = createRequire(__filename);
const Edits = load('../../../../audit/structure/edits.cjs');
const Rules = load('../../../../audit/structure/rules.cjs');
const PLAN = load.resolve('../../../../audit/structure/plan.cjs');
const CENSUS = load.resolve('../../../../audit/structure/census.cjs');

/** The repository path of a tree-relative one. */
const at = (treePath) => `${TREES_REL}/${treePath}`;

// What the plan reads to tell a module name from a setting or a text.
const KEYS_GENERATOR = rel('tools.codegen', 'settings', 'codegen-config-keys.cjs');
const KEYS = at('linux/_generated/config_keys.lua');
const VOCABULARY = {
	[KEYS_GENERATOR]: `const LUA_OUTPUT = '${KEYS}';\n`,
	[KEYS]: 'return { A = "llm.profile" }\n',
	[at('_shared/i18n/locales/en.json')]: '{ "failure.title": "x" }\n'
};

// The migration's own tables name files of the real tree: a test gives its own.
const EDIT_TABLES = [
	'FOLDER_EDITS',
	'SYNTHETIC_PATHS',
	'PLATFORM_MARKERS',
	'PUBLISHED_RECORDS',
	'MODULE_NAME_FILES',
	'MODULE_MEMBER_FILES',
	'DRIVER_SECTION_FILES'
];
const RULE_TABLES = ['RUNTIME_EDITS', 'RUNTIME_PREFIXES'];

const real = {
	execFileSync: childProcess.execFileSync,
	readFileSync: fs.readFileSync,
	existsSync: fs.existsSync,
	statSync: fs.statSync
};
const RULES = { mapPath: Rules.mapPath, pinnedModules: Rules.pinnedModules };
let current = {};

/** The text the running world holds at an absolute path, or undefined. */
function planted(file) {
	if (typeof file !== 'string' || !path.isAbsolute(file)) return undefined;
	return current[path.relative(REPO_ROOT, file).split(path.sep).join('/')];
}

childProcess.execFileSync = (command, args, options) => {
	if (command !== 'git' || args[0] !== 'ls-files') return real.execFileSync(command, args, options);
	const folder = args.includes('--') ? `${args.at(-1)}/` : '';
	const listed = Object.keys(current).filter((file) => file.startsWith(folder));
	return listed.map((file) => `${file}\0`).join('');
};
/** The planted text, or the error of a file the disk no longer has. */
function present(file, text) {
	if (text === null) throw Object.assign(new Error(`no such file: ${file}`), { code: 'ENOENT' });
	return text;
}
fs.readFileSync = (file, encoding) => {
	const text = planted(file);
	if (text === undefined) return real.readFileSync(file, encoding);
	return encoding ? String(present(file, text)) : Buffer.from(present(file, text));
};
fs.existsSync = (file) => {
	const text = planted(file);
	return text === undefined ? real.existsSync(file) : text !== null;
};
fs.statSync = (file, options) => {
	const text = planted(file);
	if (text === undefined) return real.statSync(file, options);
	return { size: Buffer.byteLength(present(file, text)) };
};

/**
 * Loads the plan over an index.
 * @param {Record<string, string>} files The tracked files, by repository path;
 *   a null text is a file Git lists and the disk no longer has.
 * @param {object} [tables] Entries of the migration's tables, and the functions
 *   of its rules (mapPath, pinnedModules) a test answers itself.
 * @returns {object} The exports of plan.cjs.
 */
function openPlan(files, tables = {}) {
	for (const [name, rule] of Object.entries(RULES)) Rules[name] = tables[name] || rule;
	current = { ...VOCABULARY, ...files };
	for (const name of EDIT_TABLES) Edits[name] = tables[name] || [];
	for (const name of RULE_TABLES) Rules[name] = tables[name] || [];
	delete load.cache[PLAN];
	delete load.cache[CENSUS];
	return load(PLAN);
}

/**
 * A world of one move map, and the rewrites the plan makes there.
 * @param {Record<string, string|null>} moves Tree-relative old path to target;
 *   a file that stays is given its own path, a retired one null.
 * @param {{tables?: object, files?: Record<string, string>}} [more] Tables of the
 *   migration, and files of the repository outside the map.
 * @returns {{plan: object, map: Map, scan: Function, rewrites: Function}}
 */
function planWorld(moves, { tables, files = {} } = {}) {
	const map = new Map(Object.entries(moves));
	const own = Object.fromEntries([...map.keys()].map((file) => [at(file), '']));
	const plan = openPlan({ ...own, ...files }, tables);
	const context = plan.referenceContext(map);
	const scan = (file, text) => plan.scanFile(file, text, context);
	/** Each rewrite of a text: its kind, what it replaces and by what. */
	const rewrites = (file, text) => scan(file, text).map((row) => [row.kind, row.old, row.new]);
	return { plan, map, context, scan, rewrites };
}

module.exports = { at, openPlan, planWorld };
