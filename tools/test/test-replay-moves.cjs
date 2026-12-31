// tools/test/test-replay-moves.cjs

/**
 * ==============================================================================
 * MODULE: Move Replay Test
 * DESCRIPTION:
 * The libraries behind replay-moves must follow a moved script named by its bare
 * name, and leave every name whose folder is not said; carry the hash pins of the
 * files a move changed, chains and earlier texts included, and no pin that was
 * already stale; and refuse a listed replacement that no longer fits. The list of
 * the moves must be readable, and each map must place files under its own folder.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { followNames } = require('../lib/modules/anchored-names.cjs');
const {
	applyEdits,
	carryDerivedPins,
	followQuotes,
	nodeProjection,
	quotedLines,
	resealCopied,
	resealPins,
	respelledLines,
	snapshot
} = require('../lib/modules/move-fixups.cjs');
const { parseMap } = require('../lib/modules/path-moves.cjs');
const { loadInventory } = require('./lib/change-features.cjs');

const sha256 = (text) => crypto.createHash('sha256').update(text).digest('hex');

// Bare names, from a script of the crowded folder kit/box that moved or stayed.
const places = new Map([
	['kit/box/run.py', 'kit/box/one/run.py'],
	['kit/box/part.py', 'kit/box/two/part.py'],
	['kit/box/go.sh', 'kit/box/one/go.sh'],
	['kit/box/note.txt', 'kit/box/two/note.txt'],
	['kit/box/tool.cjs', 'kit/box/one/tool.cjs']
]);
const known = new Set([...places.keys(), 'kit/box/stay.py', 'kit/box/stay.sh']);
const context = () => ({
	places,
	folders: ['kit/box'],
	ids: { kit: 'kit', 'kit.box': 'kit/box' },
	exists: (file) => known.has(file),
	importsSiblings: () => false,
	helpers: [
		{ files: /^checks\//, call: 'load', folder: 'kit/box' },
		{ files: /^lists\//, folder: 'kit/box' }
	]
});
const follow = (text, file) => followNames(text, file, places.get(file) ?? file, context());

const own = 'Path(__file__).resolve()';
const script = follow(
	`from pathlib import Path\nHERE = ${own}.parent\nHERE / "note.txt"\n`,
	[...places.keys()][0]
);
assert.match(script, /HERE = Path\(__file__\)\.resolve\(\)\.parents\[1\]\n/, 'HERE keeps the box');
assert.match(script, /HERE \/ "two\/note\.txt"/);

const importer = follow('"""Say import part."""\nimport json\nimport part\n', 'kit/box/run.py');
assert.match(importer, /^"""Say import part\."""\nimport json\n/, 'a docstring is no import');
assert.match(
	importer,
	/import sys\nfrom pathlib import Path\n+sys\.path\.insert\(0, str\(Path\(__file__\)\.resolve\(\)\.parents\[1\] \/ "two"\)\)\nimport part\n/
);
assert.equal(
	follow(`${own}.with_name("note.txt")\n`, 'kit/box/run.py'),
	`${own}.parents[1] / "two/note.txt"\n`
);
assert.equal(
	follow('bash "$SCRIPT_DIR/stay.sh"\n', 'kit/box/go.sh'),
	'bash "$SCRIPT_DIR/../stay.sh"\n'
);
assert.equal(
	follow("const BOX = repo('kit.box');\npath.join(BOX, 'tool.cjs');\n", 'main.cjs'),
	"const BOX = repo('kit.box');\npath.join(BOX, 'one/tool.cjs');\n"
);
assert.equal(follow("load('tool.cjs');\n", 'checks/a.cjs'), "load('one/tool.cjs');\n");
assert.equal(
	follow("['kit', 'tool.cjs', 'the tool.cjs', 'stay.py']\n", 'lists/a.cjs'),
	"['kit', 'one/tool.cjs', 'the tool.cjs', 'stay.py']\n",
	'a list names its tools alone'
);
for (const silent of ["load('tool.cjs');\n", "say('tool.cjs');\nOTHER / 'note.txt'\n"])
	assert.equal(follow(silent, 'main.cjs'), silent, 'no folder said, nothing guessed');

// An unclosed triple quote full of backslashes once never ended.
const unclosed = `'''${'\\n'.repeat(5000)}\nimport part\n`;
assert.ok(follow(unclosed, 'kit/box/run.py').includes('import part'));

// The pins, on real files.
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'replay-moves-'));
try {
	const write = (rel, text) => fs.writeFileSync(path.join(root, rel), text);
	const read = (rel) => fs.readFileSync(path.join(root, rel), 'utf8');
	const base = 'keep\nextra line\nsee old/a\n';
	const earlier = 'keep\nsee old/a\n';
	const stale = sha256('gone long ago');
	const files = ['base.txt', 'middle.txt', 'top.txt'];
	write('base.txt', base);
	write('middle.txt', `base ${sha256(base)}\nearlier ${sha256(earlier)}\n`);
	write('top.txt', `middle ${sha256(read('middle.txt'))}\nstale ${stale}\n`);
	const projections = [{ of: 'base.txt', steps: [{ dropLine: 'extra line' }] }];
	const before = snapshot(root, files, projections);
	write('base.txt', base.replace('old/a', 'new/a'));
	assert.equal(
		resealPins(root, before, (rel) => rel),
		3
	);
	assert.equal(
		read('middle.txt'),
		`base ${sha256(read('base.txt'))}\nearlier ${sha256('keep\nsee new/a\n')}\n`
	);
	assert.equal(read('top.txt'), `middle ${sha256(read('middle.txt'))}\nstale ${stale}\n`);
	assert.equal(
		resealPins(root, before, (rel) => rel),
		0,
		'nothing left to write'
	);
	assert.throws(
		() => snapshot(root, files, [{ of: 'base.txt', steps: [{ dropLine: 'no such line' }] }]),
		/no longer fits/
	);
	assert.throws(() => snapshot(root, files, [{ of: 'none.txt', steps: [] }]), /0 files are named/);

	// A pin that names a copy follows the text its builder writes, not the former one.
	write('source.lua', 'old/a');
	write('copy.lua', 'old/a');
	write('receipt.json', sha256('old/a'));
	const copied = ['copy.lua', 'receipt.json'];
	const mounted = snapshot(root, copied, []);
	write('source.lua', 'new/a');
	const copy = () => write('copy.lua', read('source.lua'));
	assert.equal(
		resealCopied(root, mounted, (rel) => rel, copy),
		1
	);
	assert.equal(read('receipt.json'), sha256('new/a'), 'a pin of a copy waits for its builder');

	// A roster keeps the byte count after the hash, and a projection may be a Python
	// function; a name two folders hold is told apart by its folder.
	for (const dir of ['live', 'copy']) fs.mkdirSync(path.join(root, dir));
	write('keep.py', "def keep(text):\n    return text.replace('probe ', '')\n");
	write('live/head.hpp', '// old/head.hpp\nprobe é\n');
	write('copy/head.hpp', '// other\n');
	const row = (text) => `("${sha256(text)}",\n ${Buffer.byteLength(text)},\n)`;
	const pins = (text) => `${row(text)}\n${sha256(text.replace('probe ', ''))}\n`;
	write('roster.py', pins(read('live/head.hpp')));
	const heads = ['keep.py', 'live/head.hpp', 'copy/head.hpp', 'roster.py'];
	const steps = [{ python: 'keep.py', call: 'keep' }];
	const named = (text) => `"sha256": "${sha256(text)}",\n"bytes": ${Buffer.byteLength(text)},\n`;
	write('sources.json', named(read('live/head.hpp')));
	heads.push('sources.json');
	const rows = snapshot(root, heads, [{ of: 'head.hpp', under: 'live', steps }]);
	write('live/head.hpp', '// folder/new/head.hpp\nprobe é\n');
	resealPins(root, rows, (rel) => rel);
	assert.equal(read('roster.py'), pins(read('live/head.hpp')));
	assert.equal(read('sources.json'), named(read('live/head.hpp')), 'a count under a key');
	assert.throws(() => snapshot(root, heads, [{ of: 'head.hpp', steps }]), /2 files are named/);

	// A value computed over several files is renewed where its holder went.
	write('new-seal.json', '{"seal":"AA11"}');
	write('stale-seal.json', '{"seal":"CC33"}');
	const went = (rel) => rel.replace(/^old-/, 'new-');
	const sealed = { 'old-seal.json': 'AA11', 'stale-seal.json': 'DD44' };
	carryDerivedPins(root, sealed, { 'new-seal.json': 'BB22', 'stale-seal.json': 'EE55' }, went);
	assert.equal(read('new-seal.json'), '{"seal":"BB22"}');
	assert.equal(read('stale-seal.json'), '{"seal":"CC33"}', 'a stale pin is left for its gate');
	assert.throws(() => carryDerivedPins(root, sealed, {}, went), /no longer computed/);

	write('text.txt', 'one two two');
	applyEdits(root, [{ file: 'text.txt', old: 'one', new: '1' }]);
	applyEdits(root, [{ file: 'text.txt', old: 'two', new: '2', all: true }]);
	assert.equal(read('text.txt'), '1 2 2');
	assert.throws(() => applyEdits(root, [{ file: 'text.txt', old: '2', new: '' }]), /found 2 times/);
	write('list.ahk', 'a\n#Include x/1\nb\n#Include x/2\n');
	const drop = { files: '*.ahk', pattern: '^#Include x/.*\\n', new: '' };
	applyEdits(root, [drop], ['list.ahk', 'text.txt']);
	assert.equal(read('list.ahk'), 'a\nb\n', 'a pattern follows every line of its kind');
	assert.throws(() => applyEdits(root, [drop], ['list.ahk']), /no file matches/);
	assert.throws(() => applyEdits(root, [{ file: 'text.txt', old: 'one', new: '' }]), /found 0/);
	assert.throws(() => applyEdits(root, [{ file: 'none.txt', old: 'a', new: 'b' }]), /not there/);
	applyEdits(root, [{ file: 'none.txt', old: 'a', new: 'b', mayBeGone: true }]);
	const misfits = ['none.txt', 'text.txt'].map((file) => ({ file, old: 'one', new: '' }));
	assert.throws(() => applyEdits(root, misfits), /not there\.\n.*found 0/, 'every misfit is named');

	// A list a check wants in order leaves it when a move respells one of its rows.
	const roster = (...paths) =>
		JSON.stringify({ rows: paths.map((at) => ({ at })) }, null, 2) + '\n';
	const inOrder = { file: 'rows.json', sort: 'rows', by: 'at' };
	write('rows.json', roster('_new/B', 'C', 'a'));
	applyEdits(root, [inOrder]);
	assert.equal(read('rows.json'), roster('C', '_new/B', 'a'));
	assert.throws(() => applyEdits(root, [inOrder]), /already in order/);
	write('rows.json', '{"rows": [{"at": "b"}, {"at": "a"}]}');
	assert.throws(() => applyEdits(root, [inOrder]), /layout/, 'no byte but the order changes');
	assert.throws(() => applyEdits(root, [{ ...inOrder, file: 'no.json' }]), /not there/);

	// A pin of a source whose settings are named by constant is the pin of the names written out.
	write(
		'keys.lua',
		'local x = require("settings._generated.keys").COMMAND.PERSONAL_SECTION_TOGGLE\n'
	);
	const [spelled] = snapshot(
		root,
		['keys.lua'],
		[{ of: 'keys.lua', steps: [{ luaKeys: true }] }]
	).projected;
	assert.equal(spelled.pin, sha256('local x = "personal_section_toggle"\n'));

	// A tool the move itself rewrote is read as it stands, not as this process loaded it.
	write('names.cjs', "exports.name = (text) => text + 'settings._generated.keys';\n");
	assert.equal(
		nodeProjection(path.join(root, 'names.cjs'), 'name', 'é '),
		'é settings._generated.keys'
	);
	write('names.cjs', "exports.name = (text) => text + 'settings._generated.keys';\n");
	assert.equal(
		nodeProjection(path.join(root, 'names.cjs'), 'name', 'é '),
		'é settings._generated.keys'
	);

	// A check that quotes a respelled line follows it, however it writes the line.
	const former = `-- the "plaine" row's own caption`;
	const pairs = respelledLines(
		`diff --git a/x b/x\n--- a/x\n+++ b/x\n@@ -3 +3 @@ f()\n-\t${former}\n+\t${former.replace('plaine', 'plain')}\n` +
			'diff --git a/y b/y\n--- a/y\n+++ b/y\n@@ -1 +1 @@\n-plaine\n+plain\n@@ -9,2 +9 @@\n-one line that is long enough\n-two\n+one\n'
	);
	assert.deepEqual(
		[...pairs],
		[[former, former.replace('plaine', 'plain')]],
		'whole long lines only'
	);
	const json = JSON.stringify(`a\n${former}\nb`);
	const single = `'a\\n${former.replace("'", "\\'")}\\nb'`;
	fs.writeFileSync(path.join(root, 'quotes.cjs'), `${json}\n${single}\n// a plaine row\n`);
	followQuotes(root, ['quotes.cjs'], quotedLines(pairs));
	assert.equal(
		read('quotes.cjs'),
		`${json}\n${single}\n`.replaceAll('plaine', 'plain') + '// a plaine row\n',
		'every writing of the line follows, and nothing else'
	);
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}

// On a tree that already moved, only what another branch wrote since is found.
const lateRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'replay-late-'));
try {
	const file = path.join(lateRoot, 'late.lua');
	fs.writeFileSync(file, 'require("a.old")\n');
	const edits = [
		{ files: '**/*.lua', pattern: 'a\\.old', new: 'a.new' },
		{ files: '**/*.lua', pattern: '^(require.*)$', new: '$1\n$1' },
		{ files: '**/*.py', pattern: 'nowhere', new: 'x' },
		{ file: 'late.lua', old: 'once', new: 'applied' }
	];
	applyEdits(lateRoot, edits, ['late.lua'], true);
	assert.equal(fs.readFileSync(file, 'utf8'), 'require("a.new")\n');
	applyEdits(lateRoot, edits, ['late.lua'], true);
	assert.equal(fs.readFileSync(file, 'utf8'), 'require("a.new")\n', 'a second run changes nothing');
	assert.throws(() => applyEdits(lateRoot, edits, ['late.lua']), /no file matches/);
} finally {
	fs.rmSync(lateRoot, { recursive: true, force: true });
}

// The list itself.
const moves = repoPaths.abs('tools.maintainer', 'moves');
const { groups, names, observed } = JSON.parse(
	fs.readFileSync(path.join(moves, 'groups.json'), 'utf8')
);
const checks = new Set(loadInventory(repoPaths.REPO_ROOT).checks.map(({ id }) => id));
for (const id of observed) assert.ok(checks.has(id), `${id} is a check of the suite`);
for (const id of Object.values(names))
	assert.ok(repoPaths.rel(id), `${id} is a path of the manifest`);
assert.equal(new Set(groups.map(({ id }) => id)).size, groups.length, 'one name per group');
for (const group of groups.filter(({ kind }) => kind === 'split')) {
	const rows = parseMap(fs.readFileSync(path.join(moves, group.map), 'utf8'));
	assert.ok(rows.length > 0, `${group.map} places something`);
}
for (const group of groups.filter(({ edits }) => edits)) {
	for (const edit of JSON.parse(fs.readFileSync(path.join(moves, group.edits), 'utf8'))) {
		const [needed] = [
			edit.files && edit.pattern,
			edit.sort && edit.by,
			edit.old !== edit.new && edit.old
		].filter(Boolean);
		assert.ok(needed, `${group.edits}: ${edit.file || edit.files}`);
	}
}

const tool = fs.readFileSync(repoPaths.abs('tools', 'maintainer/replay-moves.cjs'), 'utf8');
const { scripts } = JSON.parse(fs.readFileSync(path.join(repoPaths.REPO_ROOT, 'package.json')));
const ratchets = tool.match(/'test:[\w-]+'/g).map((name) => name.slice(1, -1));
assert.ok(ratchets.length >= 4);
for (const name of ratchets) assert.match(scripts[name] ?? '', /^node /, `${name} runs a ratchet`);

console.log('replay-moves: bare names, pins, replacements and the list of moves hold.');
