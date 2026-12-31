// tools/test/test-corpus-replayed.cjs

/**
 * ==============================================================================
 * MODULE: Shared Tables Are Replayed By Every OS
 * DESCRIPTION:
 * A shared table of cases (common/tests/corpus, tests/common/unit of a package)
 * says that several implementations agree. This gate asks who reads each one: some
 * check must, and the tests of every OS must, or corpus-replay-ledger.json says why
 * an OS does not. An entry that is no longer true fails, so the ledger only shrinks.
 *
 * ROOT CAUSE ENCODED:
 * The rule that keeps a model identifier off a download command line, and its table,
 * both said the macOS and Linux suites replayed it. On 2026-12-24 neither did, and
 * two other tables were read by nothing at all.
 *
 * RATIONALE:
 * 1. A test reads a table when it names its file, or loads a shared Lua contract that
 *    does. A name in a comment counts as well: the gate finds a table nobody thought
 *    of, it does not judge a test that lies.
 * 2. The tables of menu/ and menus/ freeze declarations that test-menu-manifest.cjs
 *    compiles for every OS at once: one reader is enough.
 * 3. The exports of other tools (<format>/input/) are read by folder, through the
 *    table beside them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const { repositoryFiles } = require('../lib/modules/modules.cjs');
const { mountFiles } = require('../build/mounts/build-module-mounts.cjs');

const LEDGER = JSON.parse(
	fs.readFileSync(path.join(__dirname, 'corpus-replay-ledger.json'), 'utf8')
);
const ROOTS = {
	windows: repoPaths.rel('ergoptia.windows'),
	macos: repoPaths.rel('ergoptia.macos'),
	linux: repoPaths.rel('ergoptia.linux')
};
const SYSTEMS = Object.keys(ROOTS);
const CORPUS = repoPaths.rel('ergoptia.shared', 'tests', 'corpus');
const COMMON_UNIT = /\/tests\/common\/unit\/.*\.json$/;
const SOURCE = /\.(?:ahk|lua|cjs|js|mjs|ts|py|go|swift)$/;
const DECLARED = /^menus?\//;

/** A table as the ledger names it: from the corpus, or by its whole path. */
const nameOf = (file) => (file.startsWith(`${CORPUS}/`) ? file.slice(CORPUS.length + 1) : file);

/**
 * Whether a text names a table: its file, its quoted stem, or its folder and stem. A
 * file written after another folder is that folder's table, whatever it is called.
 * @param {string} text Source of a test.
 * @param {string} table Path of the table.
 * @returns {boolean}
 */
function names(text, table) {
	const stem = path.posix.basename(table, '.json');
	const folder = path.posix.basename(path.posix.dirname(table));
	for (let at = text.indexOf(stem); at !== -1; at = text.indexOf(stem, at + 1)) {
		const [, above, joint] = /([\w.-]*)([\\/]*)$/.exec(text.slice(Math.max(0, at - 200), at));
		const after = text.slice(at + stem.length);
		if (joint === '' && above !== '') continue;
		if (joint !== '' && above === folder && !/^[\w-]/.test(after)) return true;
		if (after.startsWith('.json') && (joint === '' || above === '')) return true;
		if (joint === '' && ['"', "'"].some((mark) => text[at - 1] === mark && after[0] === mark))
			return true;
	}
	return false;
}

/**
 * The words of the sources, each with the files that hold it: a table is looked for in
 * a few files instead of all of them.
 * @param {Map<string, string>} sources Text by path.
 * @returns {{sources: Map<string, string>, holding: Map<string, string[]>}}
 */
function indexed(sources) {
	const holding = new Map();
	for (const [file, text] of sources)
		for (const word of new Set(text.match(/[\w.-]+/g) ?? []))
			if (holding.has(word)) holding.get(word).push(file);
			else holding.set(word, [file]);
	return { sources, holding };
}

/**
 * Who reads a table.
 * @param {string} table Path of the table.
 * @param {Record<string, ReturnType<typeof indexed>>} tests The tests of each OS, the
 *   shared Lua contracts (`shared`) and the other checks (`other`).
 * @returns {Set<string>} OS names, and `other`.
 */
function readersOf(table, tests) {
	const stem = path.posix.basename(table, '.json');
	const readIn = ({ sources, holding }) =>
		[...new Set([stem, `${stem}.json`].flatMap((word) => holding.get(word) ?? []))].filter((file) =>
			names(sources.get(file), table)
		);
	const contracts = readIn(tests.shared).map((file) => path.posix.basename(file, '.lua'));
	const loading = ({ holding }, contract) =>
		[...holding].flatMap(([word, files]) => (word.endsWith(`.${contract}`) ? files : []));
	// A contract may register others: the drivers then load the first alone.
	for (const contract of contracts)
		for (const file of loading(tests.shared, contract)) {
			const above = path.posix.basename(file, '.lua');
			if (!contracts.includes(above)) contracts.push(above);
		}
	const loadsContract = (group) =>
		contracts.some((contract) => loading(group, contract).length > 0);
	const readers = new Set(
		SYSTEMS.filter(
			(system) =>
				readIn(tests[system]).length > 0 || (contracts.length > 0 && loadsContract(tests[system]))
		)
	);
	if (readIn(tests.other).length > 0) readers.add('other');
	return readers;
}

// 1/ The rule itself, on tables planted for it.
const planted = {
	windows: indexed(new Map([['a.ahk', 'Read("x\\tables.json")']])),
	macos: indexed(new Map([['a.lua', 'require("tests.lua.x.tables_contract").register(helpers)']])),
	linux: indexed(new Map([['a.lua', 'require("tests.lua.x.other_contract")']])),
	shared: indexed(new Map([['x/tables_contract.lua', 'shared("tests/corpus/x/tables.json")']])),
	other: indexed(new Map())
};
assert.deepEqual([...readersOf('c/x/tables.json', planted)], ['windows', 'macos']);
assert.deepEqual([...readersOf('c/x/unread.json', planted)], []);
planted.shared = indexed(
	new Map([
		['x/tables_contract.lua', 'shared("tests/corpus/x/tables.json")'],
		['x/other_contract.lua', 'require("tests.lua.x.tables_contract")']
	])
);
assert.deepEqual(
	[...readersOf('c/x/tables.json', planted)],
	['windows', 'macos', 'linux'],
	'through a contract that registers another'
);
assert.ok(names("read('tables')", 'c/x/tables.json') && names('x/tables', 'c/x/tables.json'));
for (const other of ['more_tables', 'more_tables.json', 'x/tables_more'])
	assert.ok(!names(other, 'c/x/tables.json'), `${other}: a longer name is another table`);
for (const other of ['corpus/y/tables.json', '"corpus\\\\y\\\\tables.json"'])
	assert.ok(!names(other, 'c/x/tables.json'), `${other}: the same name in another folder`);
for (const own of ['corpus\\x\\tables.json', 'folder .. "/tables.json"', '`${folder}/tables.json`'])
	assert.ok(names(own, 'c/x/tables.json'), `${own}: names the table`);

// 2/ The tables of the repository.
const files = repositoryFiles();
const mounted = new Set(mountFiles().map(({ source }) => source));
const tables = files.filter(
	(file) =>
		file.endsWith('.json') &&
		!file.includes('/input/') &&
		!file.endsWith('.schema.json') &&
		(file.startsWith(`${CORPUS}/`) || (COMMON_UNIT.test(file) && !mounted.has(file)))
);
assert.ok(tables.length > 300, `only ${tables.length} tables found`);
const sharedContracts = repoPaths.rel('ergoptia.shared', 'tests', 'lua');
const groupOf = (file) => {
	const system = SYSTEMS.find(
		(name) => file.startsWith(`${ROOTS[name]}/`) || file.includes(`/tests/${name}/`)
	);
	if (system) return /\/(?:tests|Tests)\//.test(file) ? system : null;
	if (file.startsWith(`${sharedContracts}/`)) return 'shared';
	return /(?:^tools\/|\/tests\/|_test\.go$)/.test(file) ? 'other' : null;
};
const texts = Object.fromEntries([...SYSTEMS, 'shared', 'other'].map((name) => [name, new Map()]));
for (const file of files.filter((name) => SOURCE.test(name))) {
	const group = groupOf(file);
	if (group && path.basename(file) !== path.basename(__filename))
		texts[group].set(file, fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8'));
}

const tests = Object.fromEntries(
	Object.entries(texts).map(([name, sources]) => [name, indexed(sources)])
);

const found = {};
const unread = [];
const readers = new Map(tables.map((table) => [table, readersOf(table, tests)]));
for (const table of tables) {
	const by = readers.get(table);
	// A table may only be named by another one, as the keymaps of a set of vectors are.
	const viaTable = () =>
		tables.some(
			(other) =>
				other !== table &&
				readers.get(other).size > 0 &&
				path.posix.dirname(table).startsWith(path.posix.dirname(other)) &&
				fs
					.readFileSync(path.join(repoPaths.REPO_ROOT, other), 'utf8')
					.includes(`${path.posix.basename(table)}"`)
		);
	if (by.size === 0) {
		if (!viaTable()) unread.push(nameOf(table));
		continue;
	}
	const missing = SYSTEMS.filter((system) => !by.has(system));
	if (missing.length > 0 && !DECLARED.test(nameOf(table))) found[nameOf(table)] = missing;
}
assert.deepEqual(unread, [], 'no check reads these tables: replay them or remove them');

// 3/ The ledger says exactly what is missing, and why.
const recorded = {};
for (const [reason, { why, tables: held }] of Object.entries(LEDGER.reasons)) {
	assert.ok(why.length > 20, `${reason} says why`);
	for (const [table, missing] of Object.entries(held)) {
		assert.ok(!(table in recorded), `${table} has one reason`);
		recorded[table] = missing;
	}
}
const lines = (map) =>
	Object.entries(map)
		.map(([table, missing]) => `${table}: ${missing.join(', ')}`)
		.sort();
const [now, before] = [lines(found), lines(recorded)];
assert.deepEqual(
	{
		'replay these on the OS named, or write why in corpus-replay-ledger.json': now.filter(
			(line) => !before.includes(line)
		),
		'the ledger is out of date, take these away': before.filter((line) => !now.includes(line))
	},
	{
		'replay these on the OS named, or write why in corpus-replay-ledger.json': [],
		'the ledger is out of date, take these away': []
	}
);
console.log(
	`[OK] ${tables.length} shared tables: every one is read, ${now.length} not on every OS, each with its reason.`
);
