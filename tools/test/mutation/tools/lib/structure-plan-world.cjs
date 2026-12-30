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

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const Module = require('node:module');
const path = require('node:path');
const { REPO_ROOT, rel } = require('../../../../lib/repo-paths.cjs');
const { TREES_REL } = require('../../../../lib/paths.cjs');

// While a module hook is set (a mutation run), the require of a file an ES module
// imports has no cache to load the plan again from.
const load = Module.createRequire(__filename);
const Edits = load('../../../../audit/structure/edits.cjs');
const Rules = load('../../../../audit/structure/rules.cjs');
const PLAN = load.resolve('../../../../audit/structure/plan.cjs');
const FORMAT = load.resolve('../../../../lint/format.cjs');
const CENSUS = load.resolve('../../../../audit/structure/census.cjs');

/** The repository path of a tree-relative one. */
const at = (treePath) => `${TREES_REL}/${treePath}`;

// In a table, the folder of the four trees is written « ~/ », the other folders by
// their anchor of the paths manifest: « {tools}/x.cjs ».
const TREES = at('');
const long = (text) =>
	text.replaceAll('~/', TREES).replace(/\{(tools|docs|github\.workflows)\}/g, (_, id) => rel(id));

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
	assert.ok(args.includes('-z'), 'Git quotes a name with an accent unless -z is given');
	const output = Buffer.from(listed.map((file) => `${file}\0`).join(''));
	return options.encoding ? output.toString(options.encoding) : output;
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
 *   a null text is a file Git lists and the disk no longer has, an undefined one a
 *   file of the vocabulary below this world does not have.
 * @param {object} [tables] Entries of the migration's tables, and the functions
 *   of its rules (mapPath, pinnedModules) a test answers itself.
 * @returns {object} The exports of plan.cjs.
 */
function openPlan(files, tables = {}) {
	for (const [name, rule] of Object.entries(RULES)) Rules[name] = tables[name] || rule;
	const named = Object.entries(files).map(([file, text]) => [long(file), text]);
	const index = { ...VOCABULARY, ...Object.fromEntries(named) };
	current = Object.fromEntries(Object.entries(index).filter(([, text]) => text !== undefined));
	for (const name of EDIT_TABLES) Edits[name] = tables[name] || [];
	for (const name of RULE_TABLES) Rules[name] = tables[name] || [];
	delete load.cache[PLAN];
	delete load.cache[CENSUS];
	return load(PLAN);
}

/**
 * Runs the plan as the command it is, over an index.
 * @param {Record<string, string>} files The tracked files, by repository path.
 * @param {string[]} args Its arguments.
 * @param {object} [tables] As for openPlan.
 * @returns {{printed: string[], written: Record<string, string>, formatted: string[]}}
 */
function runPlan(files, args, tables) {
	openPlan(files, tables);
	delete load.cache[PLAN];
	const seen = { printed: [], written: {}, formatted: [] };
	const folders = new Set();
	const kept = {
		argv: process.argv,
		main: process.mainModule,
		log: console.log,
		write: process.stdout.write,
		mkdir: fs.mkdirSync,
		save: fs.writeFileSync,
		format: load.cache[FORMAT]
	};
	const named = (file) => path.relative(REPO_ROOT, file).split(path.sep).join('/');
	process.argv = [process.execPath, PLAN, ...args];
	console.log = (line) => seen.printed.push(line);
	process.stdout.write = (text) => seen.printed.push(text);
	fs.mkdirSync = (folder, options) => options.recursive && folders.add(folder);
	fs.writeFileSync = (file, text, encoding) => {
		// The hook of a mutation run keeps its own log, outside the checkout.
		if (named(file).startsWith('..')) return kept.save(file, text, encoding);
		assert.ok(folders.has(path.dirname(file)), `the folder of ${file} exists`);
		assert.equal(encoding, 'utf8');
		seen.written[named(file)] = text;
	};
	load.cache[FORMAT] = { exports: { prettierWrite: (list) => seen.formatted.push(...list) } };
	try {
		Module._load(PLAN, null, true);
	} finally {
		process.argv = kept.argv;
		process.mainModule = kept.main;
		console.log = kept.log;
		process.stdout.write = kept.write;
		fs.mkdirSync = kept.mkdir;
		fs.writeFileSync = kept.save;
		if (kept.format) load.cache[FORMAT] = kept.format;
		else delete load.cache[FORMAT];
	}
	return seen;
}

const short = (text) => text.replaceAll(TREES, '~/');

/** One rewrite as a line: « kind: old => new (how it was read; what it names) ». */
function line({ kind, old, new: fresh, resolution }) {
	const { form, lead, keep, oldRepo, newRepo, loadOnly, listed } = resolution || {};
	const facts = [
		form,
		lead && `after ${lead}`,
		keep && `keeping ${keep}`,
		oldRepo,
		newRepo && newRepo !== fresh && `now ${newRepo}`,
		loadOnly && 'read as a load',
		listed && 'in a listed table'
	];
	return short(`${kind}: ${old} => ${fresh} (${facts.filter(Boolean).join('; ')})`);
}

/**
 * A world of one move map, and the rewrites the plan makes there.
 * @param {Record<string, string|null>} moves Tree-relative old path to target;
 *   a file that stays is given its own path, a retired one null.
 * @param {{tables?: object, files?: Record<string, string>}} [more] Tables of the
 *   migration, and files of the repository outside the map.
 * @returns {{plan: object, map: Map, context: object, rewrites: Function}}
 */
function planWorld(moves, { tables, files = {} } = {}) {
	const map = new Map(Object.entries(moves));
	const planned = Object.fromEntries([...map.keys()].map((file) => [at(file), '']));
	const plan = openPlan({ ...planned, ...files }, tables);
	const context = plan.referenceContext(map);
	const rewrites = (file, text) => plan.scanFile(long(file), long(text), context).map(line);
	return { plan, map, context, rewrites };
}

/**
 * One test per case: a line of a file, and the rewrites it must give.
 * @param {Function} test The test function of the runner.
 * @param {Function} open Opens the world the cases share.
 * @param {string[][]} cases A title, a file, its text, then each rewrite.
 */
function table(test, open, cases) {
	let world;
	for (const [title, file, text, ...expected] of cases)
		test(title, () => {
			world ||= open();
			assert.deepEqual(world.rewrites(file, text), expected);
		});
}

module.exports = { at, long, openPlan, planWorld, runPlan, table };
