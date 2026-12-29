// tools/test/test-parity-census.cjs

/**
 * ==============================================================================
 * MODULE: Parity Census Reconciliation Test
 * DESCRIPTION:
 * Runs the reconciliation on a scratch repository whose sources drift after two
 * campaigns, and states which files each campaign covers, how far each area
 * drifted and where an older census's areas went.
 *
 * FEATURES & RATIONALE:
 * 1. Real commits: the pins, renames and diffs are Git's own.
 * 2. The patch reader and the path-only rule are also fed line by line.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const Census = require('../audit/parity-census.cjs');
const Patch = require('../audit/parity-patch.cjs');
const { withScratchRepository } = require('./lib/scratch-repository.cjs');
const { plantCensus, CAMPAIGNS, at } = require('./lib/parity-census-fixture.cjs');
const { rel } = require('../lib/repo-paths.cjs');

/** Runs the reconciliation; the document and what went to the two streams. */
async function reconcile(repo, argv) {
	const out = [];
	const err = [];
	const writes = [process.stdout.write, process.stderr.write];
	process.stdout.write = (text) => out.push(text) > 0;
	process.stderr.write = (text) => err.push(text) > 0;
	try {
		await Census.main(argv, { root: repo.root });
	} finally {
		[process.stdout.write, process.stderr.write] = writes;
	}
	return { out: out.join(''), err: err.join('') };
}

const NO_DRIFT = { changed_members: 0, new_members: 0, lines: 0, behavioural_lines: 0 };

/** Area, members, code members, lines, status, `campaign:members`, drift. */
const AREAS = [
	['_shared/ui', 1, 0, 1, 'stable', '11-12:1', NO_DRIFT],
	['linux/dot.ted', 1, 1, 2, 'stable', '11-05:1', NO_DRIFT],
	[
		'linux/modules',
		2,
		2,
		25,
		'drifted',
		'11-05:2',
		{ changed_members: 2, new_members: 0, lines: 5, behavioural_lines: 3 }
	],
	// A folder without a driver root, or a root alone, covers nothing.
	['linux/never', 2, 2, 1, 'never-campaigned', '', undefined],
	// init.lua lies in five places and says nothing; four.lua lies in four.
	['linux/x', 2, 2, 4, 'stable', '11-05:1', NO_DRIFT],
	[
		'macos/ui',
		4,
		4,
		12,
		'drifted',
		'11-13:4',
		{ changed_members: 1, new_members: 0, lines: 1, behavioural_lines: 1 }
	],
	['macos/x', 4, 4, 8, 'stable', '11-05:2 11-06:4', NO_DRIFT],
	[
		'windows/modules/llm',
		4,
		4,
		17,
		'drifted',
		'11-05:3 11-06:1',
		{ changed_members: 1, new_members: 1, lines: 5, behavioural_lines: 5 }
	]
];

const summary = (row) => [
	row.key,
	row.members,
	row.code_members,
	row.lines,
	row.status,
	row.campaigns.map((c) => `${c.campaign.slice(5, 10)}:${c.members_named}`).join(' '),
	row.drift
];

/** The whole document for the planted history. */
async function document(repo) {
	const planted = plantCensus(repo);
	const file = (name) => path.join(repo.root, name);
	const argv = ['--census', file(planted.census), '--previous', file('previous.json')];
	const printed = await reconcile(repo, argv);
	assert.equal(
		printed.err,
		'parity-census: 8 areas (3 drifted, 1 never campaigned), 11 units (3 drifted, 1 never campaigned)\n'
	);
	assert.ok(printed.out.endsWith('}\n') && printed.out.includes('\n\t"schema_version": 1,'));
	const written = await reconcile(repo, [...argv, '--output', file('out.json')]);
	assert.equal(written.out, '');
	assert.equal(repo.read('out.json'), printed.out);
	const read = JSON.parse(printed.out);
	assert.equal(read.census_sha, planted.head);
	assert.equal(read.previous_sha, planted.between);
	assert.match(read.meaning, /Not proof of review/);
	assert.equal(read.tool, [rel('tools'), 'audit', 'parity-census.cjs'].join('/'));
	const row = (campaign, sha, source, named, scope = []) => ({
		campaign,
		sha,
		pin_source: source,
		declared_scope: scope,
		census_members_named: named
	});
	const [editors, tooltips] = [read.campaigns[2], read.campaigns[3]];
	assert.deepEqual(read.campaigns.slice(0, 2), [
		row('2026-11-05-one', planted.pin, 'pin line', 9),
		row('2026-11-06-two', planted.added, 'commit that added the report', 5)
	]);
	// Two reports that name no file have their scope declared.
	assert.equal(editors.census_members_named, 1);
	assert.equal(editors.declared_scope.length, 1);
	assert.match(editors.declared_scope[0], /^\/\^apps.+_editor\\\/\/$/);
	assert.equal(tooltips.census_members_named, 4);
	assert.deepEqual(tooltips.declared_scope.slice(0, 2), ['/\\/tooltip\\//', '/\\/wpm\\//']);
	assert.deepEqual(read.areas.map(summary), AREAS);
	const llm = read.areas.at(-1);
	assert.deepEqual([llm.latest_campaign, llm.latest_sha], ['2026-11-06-two', planted.added]);
	assert.equal(llm.campaigns[0].sha, planted.pin);
	assert.deepEqual(
		read.units.map((unit) => `${unit.key} ${unit.members}`),
		[
			'_shared/ui/prompt_editor 1',
			'linux/dot.ted 1',
			'linux/modules 2',
			'linux/never 2',
			'linux/x 2',
			'macos/ui 2',
			'macos/ui/tooltip 1',
			'macos/ui/wpm 1',
			'macos/x 4',
			'windows/modules/llm 3',
			'windows/modules/llm/deep 1'
		]
	);
	const went = (key, members, now, left_census = 0) => ({
		key,
		members,
		now: now.map(([area, count]) => ({ area, members: count })),
		left_census
	});
	assert.deepEqual(read.previous_areas, [
		went('linux/old', 3, [['linux/modules', 2]], 1),
		// The largest share first, then by name.
		went('linux/mixed', 3, [
			['linux/x', 2],
			['linux/never', 1]
		]),
		went('linux/tied', 2, [
			['linux/modules', 1],
			['linux/never', 1]
		])
	]);
	const alone = JSON.parse((await reconcile(repo, ['--census', file(planted.census)])).out);
	assert.equal(alone.previous_areas, undefined);
	assert.equal(alone.previous_sha, undefined);
}

/** What is missing or cannot be pinned is refused. */
async function refusals(repo) {
	for (const [argv, message] of [
		[[], '--census is required'],
		[['--nope', 'x'], 'usage: --census <file> [--previous <file>] [--output <file>] (got --nope)'],
		[['--census'], 'usage: --census <file> [--previous <file>] [--output <file>] (got --census)']
	])
		await assert.rejects(reconcile(repo, argv), { message });
	const planted = plantCensus(repo);
	const census = path.join(repo.root, planted.census);
	const report = `${CAMPAIGNS}/2026-11-07-new/report.md`;
	repo.write(report, 'no pin\n');
	await assert.rejects(reconcile(repo, ['--census', census]), {
		message: /2026-11-07-new: no pinned source and no adding commit$/
	});
	repo.write(report, 'Audited SHA: `0000000000`\n');
	await assert.rejects(reconcile(repo, ['--census', census]), /rev-parse/);
	// The report itself is read before the campaign's other notes.
	repo.write(report, `Audited revision: \`${planted.pin}\`\n`);
	repo.write(report.replace('report.md', 'aaa.md'), 'Audited source: `0000000000`\n');
	await reconcile(repo, ['--census', census]);
	const lost = JSON.parse(repo.read(planted.census));
	lost.audited_sha = 'f'.repeat(40);
	repo.write(planted.census, JSON.stringify(lost));
	// Git's own words are translated, so they are asked of it here too.
	const { stderr } = spawnSync('git', ['diff', planted.pin, lost.audited_sha], {
		cwd: repo.root,
		encoding: 'utf8'
	});
	assert.match(stderr, /f{40}/);
	await assert.rejects(reconcile(repo, ['--census', census]), ({ message }) => {
		assert.match(message, /^git diff [0-9a-f]+ failed \(128\): /);
		assert.equal(message.replace(/^.*?\): /, ''), stderr);
		return true;
	});
}

/** A report without a pin line leaves it to the first note beside it. */
async function notes(repo) {
	const planted = plantCensus(repo);
	const folder = `${CAMPAIGNS}/2026-11-07-new`;
	repo.write(`${folder}/report.md`, 'no pin\n');
	repo.write(`${folder}/b.md`, `Audited source: \`${planted.pin}\`\n`);
	repo.write(`${folder}/c.md`, 'Audited source: `0000000000`\n');
	// A campaign with no report at all is dated by the commit of its note.
	repo.write(`${CAMPAIGNS}/2026-11-08-bare/only.md`, 'no pin\n');
	const added = repo.commit('a bare campaign');
	const argv = ['--census', path.join(repo.root, planted.census)];
	const read = JSON.parse((await reconcile(repo, argv)).out);
	const found = (name) => {
		const row = read.campaigns.find((campaign) => campaign.campaign === name);
		return [row.sha, row.pin_source];
	};
	assert.deepEqual(found('2026-11-07-new'), [planted.pin, 'pin line']);
	assert.deepEqual(found('2026-11-08-bare'), [added, 'commit that added the report']);
}

/** A file Git has to quote in a header stops the run rather than being misread. */
async function quoted(repo) {
	const planted = plantCensus(repo);
	const census = JSON.parse(repo.read(planted.census));
	repo.write(at('linux/modules/q"uote.lua'), 'x\n');
	census.audited_sha = repo.commit('a quoted name');
	repo.write(planted.census, JSON.stringify(census));
	await assert.rejects(
		reconcile(repo, ['--census', path.join(repo.root, planted.census)]),
		/unparsed patch header: diff --git /
	);
}

/** A removed and an added line that differ only where a path stands. */
function pathOnly() {
	for (const [before, after] of [
		['require("a/b")', "require('c/d')"],
		['x = lib.old.name', 'x = lib.new.name'],
		['#Include a\\b.ahk', '#Include  c\\d.ahk'],
		['same words', 'same words']
	])
		assert.equal(Patch.pathOnlyPair(before, after), true, after);
	for (const [before, after] of [
		['require("a/b")', 'require("a/b", 1)'],
		['x = a.b', 'x = c.d'],
		['load(a/b)', 'open(a/b)'],
		['x = lib.old.name', 'x = other'],
		['x = other', 'x = lib.new.name'],
		['v = A.B.C', 'v = D.E.F']
	])
		assert.equal(Patch.pathOnlyPair(before, after), false, after);
}

/** A patch read line by line. */
function patch() {
	const parser = Patch.patchParser();
	for (const line of [
		'diff --git a/x/o ld.lua b/x/n ew.lua',
		'similarity index 90%',
		'rename from x/o ld.lua',
		'rename to x/n ew.lua',
		'--- a/x/o ld.lua',
		'+++ b/x/n ew.lua',
		'@@ -1 +1 @@',
		'-require("a/b")',
		'+require("c/d")',
		'@@ -3 +3,2 @@',
		'-one',
		'+two',
		'+three',
		// Inside a hunk these are text, not headers.
		'-rename from there',
		'+new file mode',
		'diff --git a/y b/y',
		'deleted file mode 100644',
		'@@ -1 +0,0 @@',
		'-gone',
		'\\\\ No newline at end of file',
		'diff --git a/z b/z',
		'new file mode 100644',
		'@@ -0,0 +1 @@',
		'+rename to nowhere',
		'diff --git a/p b/q',
		// The rename lines are exact where a header with spaces is not.
		'diff --git a/m b/n b/o',
		'rename from m',
		'rename to n b/o'
	])
		parser.line(line);
	const file = (from, to, more) => ({
		from,
		to,
		lines: 0,
		behaviour: 0,
		added: false,
		...more
	});
	assert.deepEqual(parser.end(), [
		file('x/o ld.lua', 'x/n ew.lua', { lines: 7, behaviour: 5 }),
		file('y', 'y', { lines: 1, behaviour: 1 }),
		file('z', 'z', { lines: 1, behaviour: 1, added: true }),
		file('p', 'q'),
		file('m', 'n b/o')
	]);
	assert.throws(() => Patch.patchParser().line('diff --git nonsense'), {
		message: 'unparsed patch header: diff --git nonsense'
	});
}

/** Braces name several files at once, nested ones too. */
function braces() {
	assert.deepEqual(Census.expandBraces('a.{lua,sh}'), ['a.lua', 'a.sh']);
	assert.deepEqual(Census.expandBraces('{a,b{c,d}}.x'), ['a.x', 'bc.x', 'a.x', 'bd.x']);
	assert.deepEqual(Census.expandBraces('plain'), ['plain']);
}

/** The command fails loudly, and loading it runs nothing. */
function command() {
	const script = require.resolve('../audit/parity-census.cjs');
	const run = (args) => spawnSync(process.execPath, args, { encoding: 'utf8' });
	const bad = run([script]);
	assert.equal(bad.status, 1);
	assert.match(bad.stderr, /^parity-census: Error: --census is required\n {4}at /);
	const absent = run([script, '--census', path.join(__dirname, 'no-such-census.json')]);
	assert.match(absent.stderr, /ENOENT.+no-such-census\.json/);
	const loaded = run(['-e', `require(${JSON.stringify(script)})`]);
	assert.deepEqual([loaded.status, loaded.stderr], [0, '']);
}

// A promise that never settles would otherwise let this process end green.
process.exitCode = 1;

(async () => {
	for (const scenario of [document, refusals, notes, quoted]) await withScratchRepository(scenario);
	pathOnly();
	patch();
	braces();
	command();
	console.log('parity census: ok');
	process.exitCode = 0;
})().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
