// tools/test/test-move-to-package.cjs

/**
 * ==============================================================================
 * MODULE: Package Move Test
 * DESCRIPTION:
 * A prepared package move is applied days after it was written, on a dev other
 * branches changed since. This test proves the plan of
 * move-to-package.cjs refuses what that gap can break (a file
 * no rule takes, a rule that takes nothing, two files landing on one path),
 * mounts a split folder back merged, points prose at the package at whole
 * paths only, and carries the ratchet counts of the moved files. Every move
 * prepared in the repository must also still plan on the current tree.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { readmeParts } = require('../lib/site/site-content.cjs');
const { pairReadme, printOf, stampReadme } = require('../lib/modules/readme-translation.cjs');
const {
	checkReady,
	isReady,
	ratchetBaselines,
	readMove
} = require('../maintainer/move-to-package.cjs');
const {
	assignFiles,
	declareInternal,
	editText,
	mountsOf,
	takenBy,
	ignoreMounts,
	rewriteProse,
	repointLinks,
	repointQuoted,
	rekey,
	refuseIgnored,
	refuseStrangers,
	refuseWritten,
	offerModule,
	registerFormats,
	withoutMounted
} = require('../lib/modules/package-move.cjs');

const TRACKED = ['app/common/f/data/a.json', 'app/common/f/data/b.ahk', 'app/win/f/engine/x.ahk'];
const SPLIT = [
	{ from: 'app/common/f/data', to: 'catalog/common', except: ['*.ahk'] },
	{ from: 'app/common/f/data', to: 'code/windows/data', only: ['*.ahk'] },
	{ from: 'app/win/f/engine', to: 'code/windows/engine' }
];

const files = assignFiles(SPLIT, 'pkg/f', TRACKED);
assert.deepEqual(files, [
	{ from: 'app/common/f/data/a.json', to: 'pkg/f/catalog/common/a.json' },
	{ from: 'app/common/f/data/b.ahk', to: 'pkg/f/code/windows/data/b.ahk' },
	{ from: 'app/win/f/engine/x.ahk', to: 'pkg/f/code/windows/engine/x.ahk' }
]);
assert.deepEqual(
	assignFiles([{ from: 'app/one.ahk', to: 'code/windows/one.ahk' }], 'p', ['app/one.ahk']),
	[{ from: 'app/one.ahk', to: 'p/code/windows/one.ahk' }],
	'a rule may move one file'
);
assert.throws(
	() => assignFiles(SPLIT.slice(0, 1), 'p', TRACKED),
	/b\.ahk: no move rule takes it/,
	'a file added since the preparation stops the move'
);
assert.throws(
	() => assignFiles([{ from: 'app/gone', to: 'code/common' }], 'p', TRACKED),
	/takes no tracked file/
);
assert.throws(
	() =>
		assignFiles(
			[
				{ from: 'one', to: 'code/common' },
				{ from: 'two', to: 'code/common' }
			],
			'p',
			['one/a.lua', 'two/a.lua']
		),
	/both land on p\/code\/common\/a\.lua/
);
assert.throws(
	() => assignFiles([...SPLIT, { from: 'app/win', to: 'code/other' }], 'p', TRACKED),
	/app\/win\/f\/engine\/x\.ahk: taken by two move rules/
);

assert.deepEqual(mountsOf(SPLIT, 'f'), [
	{ to: 'app/common/f/data', from: ['{f}/catalog/common', '{f}/code/windows/data'] },
	{ to: 'app/win/f/engine', from: ['{f}/code/windows/engine'] }
]);

// Generated files get one mount each, copied after the generators.
const MIXED = [
	{ from: 'app/common/f/engine', to: 'code/common', except: ['*_data.lua'] },
	{ from: 'app/common/f/engine', to: '_generated', only: ['*_data.lua'], generated: true }
];
const mixed = assignFiles(MIXED, 'pkg/f', [
	'app/common/f/engine/rule.lua',
	'app/common/f/engine/list_data.lua'
]);
assert.deepEqual(takenBy(MIXED[0], 'pkg/f', mixed), ['rule.lua']);
assert.deepEqual(takenBy(MIXED[1], 'pkg/f', mixed), ['list_data.lua']);
assert.deepEqual(mountsOf([MIXED[0], { ...MIXED[1], files: ['list_data.lua'] }], 'f'), [
	{ to: 'app/common/f/engine', from: ['{f}/code/common'] },
	{
		to: 'app/common/f/engine/list_data.lua',
		from: ['{f}/_generated/list_data.lua'],
		generated: true
	}
]);

// A moved folder may hold another package's mount: its copies are no file to move.
assert.deepEqual(
	withoutMounted(
		['app/s/a.lua', 'app/s/w/b.lua', 'app/s/one.lua', 'app/s/w2.lua'],
		['app/s/w', 'app/s/one.lua']
	),
	['app/s/a.lua', 'app/s/w2.lua']
);

// A module no user chooses gives its reason where the comparison files are required.
const LIST = "const INTERNAL_MODULES = Object.freeze({\n\tcorpus: 'Texts.'\n});\n";
assert.equal(
	declareInternal(LIST, 'tap-x', "The app's own keys."),
	"const INTERNAL_MODULES = Object.freeze({\n\t'tap-x': \"The app's own keys.\",\n\tcorpus: 'Texts.'\n});\n"
);
assert.throws(() => declareInternal('nothing', 'x', 'y'), /no INTERNAL_MODULES/);

// A prepared replacement holds wherever its lines moved, and stops when they are gone.
assert.equal(
	editText('// new\nout(a); out(a);', [['out(a)', 'out(b)']], 'g'),
	'// new\nout(b); out(b);'
);
assert.throws(
	() => editText('out(b);', [['out(a)', 'out(b)']], 'g'),
	/g: « out\(a\) » is not there/
);

// The French page prepared before its package takes the prints of the README.
const english = readmeParts('# p\n\nWhat it is.\n\n## Purpose\n\nWhy.\n', 'README.md');
const page =
	'# p\n\n<!-- translates: 0 -->\n\nLe rôle.\n\n## Rôle\n\n<!-- translates: 0 -->\n\nPourquoi.\n';
const stamped = stampReadme(english, page, 'README.fr.md');
assert.ok(
	pairReadme(english, stamped, 'p').every((p) => p.translated.print === printOf(p.english))
);
assert.throws(() => stampReadme(english, page.replace(/<!-- .* -->/, ''), 'p'), /1 prints/);

// A mount copies its whole source folder: nothing else may land there.
const LONE = [
	{ from: 'app/x', to: 'code' },
	{ from: 'app/y/b.lua', to: 'code/b.lua' }
];
const landed = assignFiles(LONE, 'pkg/f', ['app/x/a.lua', 'app/y/b.lua']);
assert.throws(() => refuseStrangers(LONE, 'pkg/f', landed), /app\/y\/b.lua would also be served/);
refuseStrangers(SPLIT, 'pkg/f', files);

// A generated file needs its own rule, or two writers fight over the old place.
assert.throws(() => refuseWritten(files, [], ['app/win/f/engine/x.ahk']), /a generator writes app/);
refuseWritten(files, ['app/win/f/engine/x.ahk'], ['app/win/f/engine/x.ahk']);

// The contributor's form offers every module, in order.
const FORM = '      label: Module\n      options:\n        - a\n        - c\n    validations:\n';
assert.equal(offerModule(FORM, 'b'), FORM.replace('- a\n', '- a\n        - b\n'));
assert.throws(() => offerModule('label: Goal\n', 'b'), /lists no module/);

// A catalogue file enters the register of formats with the version it carries.
const DATA = { 'pkg/f/catalog/common/a_b.json': { schema_version: 2 }, 'pkg/f/catalog/c.toml': {} };
const entered = registerFormats(
	{ schema: 1, formats: [{ id: 'z' }] },
	[...Object.keys(DATA), 'pkg/f/catalog/module.json', 'pkg/f/src/d.json'].map((to) => ({ to })),
	{ id: 'f', dir: 'pkg/f', formats: { 'catalog/c.toml': { data_keys: ['x'] } } },
	(file) => DATA[file]
);
assert.deepEqual(entered.formats, [
	{ id: 'f-a-b', files: ['{f}/catalog/common/a_b.json'], version: 2, field: 'schema_version' },
	{ id: 'f-c', files: ['{f}/catalog/c.toml'], version: 1, data_keys: ['x'] },
	{ id: 'z' }
]);
assert.equal(
	registerFormats({ formats: [] }, [{ to: 'pkg/f/src/d.json' }], { id: 'f', dir: 'pkg/f' }),
	null
);

const IGNORE =
	'# Package mounts: copies\n# of a package.\n**/common/a/\n# Owned elsewhere.\nb.md\n';
assert.equal(
	ignoreMounts(IGNORE, ['app/common/a/', 'app/win/f/engine/', 'app/win/one.ahk'], 'app'),
	IGNORE.replace('**/common/a/\n', '**/common/a/\n**/win/f/engine/\n**/win/one.ahk\n')
);
assert.throws(() => ignoreMounts('b.md\n', ['app/a'], 'app'), /no « # Package mounts » block/);

const folders = [{ from: 'app/win/f/engine', to: 'pkg/f/code/windows/engine' }];
const prose = (text) => rewriteProse(text, files, folders, 'app');
assert.equal(
	prose('See `app/win/f/engine/x.ahk` and `win/f/engine/`.'),
	'See `pkg/f/code/windows/engine/x.ahk` and `pkg/f/code/windows/engine/`.'
);
for (const kept of [
	'`other/win/f/engine/x.ahk`',
	'`win/f/engine_old/x.ahk`',
	'`app/common/f/data/`, split between two folders'
])
	assert.equal(prose(kept), kept, 'only whole moved paths are rewritten');

// A file from outside the app has no short form.
assert.equal(
	rewriteProse('`lib/a.lua` and `a.lua`', [{ from: 'lib/a.lua', to: 'pkg/a.lua' }], [], 'app'),
	'`pkg/a.lua` and `a.lua`'
);

const moved = new Map(files.map(({ from, to }) => [from, to]));
assert.equal(
	repointQuoted('["app/win/f/engine/x.ahk", "app/win/f/engine/x.ahk2"]', moved),
	'["pkg/f/code/windows/engine/x.ahk", "app/win/f/engine/x.ahk2"]'
);
assert.equal(prose('`src/\\win/f/engine/x.ahk`'), '`src/\\win/f/engine/x.ahk`');
// A link that led out of the moved folder leads to the web, any other stays.
const onDisk = new Set(['app/docs/a.md', 'pkg/f/near.md', 'app/win/near.md']);
assert.equal(
	repointLinks(
		'[a](../docs/a.md#x) [n](near.md) [w](https://x.org) [lost](gone.md)',
		'app/win/README.md',
		'pkg/f/README.md',
		(file) => onDisk.has(file),
		'https://host/'
	),
	'[a](https://host/app/docs/a.md#x) [n](near.md) [w](https://x.org) [lost](gone.md)'
);
const baseline = { note: 'n', files: { 'app/common/f/data/b.ahk': { slash: 2 }, 'app/z': 1 } };
assert.deepEqual(rekey(baseline, moved), {
	note: 'n',
	files: { 'app/z': 1, 'pkg/f/code/windows/data/b.ahk': { slash: 2 } }
});
assert.deepEqual(
	Object.keys(rekey({ 'app/win/f/engine/x.ahk': 1, 'bin/a': 2, zed: 3 }, moved)),
	['bin/a', 'pkg/f/code/windows/engine/x.ahk', 'zed'],
	'a sorted table stays sorted'
);
assert.deepEqual(
	Object.keys(rekey({ z: 1, 'app/common/f/data/b.ahk': 2, a: 3 }, moved)),
	['z', 'pkg/f/code/windows/data/b.ahk', 'a'],
	'a table in no order keeps its own'
);
assert.equal(rekey({ files: { 'app/z': 1 } }, moved), null);
assert.equal(rekey({ budget: 3 }, moved), null);
assert.deepEqual(
	rekey({ phase: { 'app/win/f/engine/x.ahk': 2 }, reason: { 'app/z': 1 } }, moved),
	{ phase: { 'pkg/f/code/windows/engine/x.ahk': 2 }, reason: { 'app/z': 1 } },
	'one table per rule'
);

// A tracked file Git ignores would never reach the mount: the move stops first.
assert.throws(
	() => refuseIgnored(['app/win/f/engine/x.ahk', 'old.md'], files),
	/tracked but ignored.*app\/win\/f\/engine\/x\.ahk\.$/
);
assert.doesNotThrow(() => refuseIgnored(['old.md'], files));

// The ratchets a move lowers keep their counts where it looks for them.
assert.ok(
	ratchetBaselines().includes(
		repoPaths.rel('tools.lint', 'baselines/product-name-literal-baseline.json')
	)
);

// Every prepared move still plans on today's tree.
const prepared = repoPaths.abs('tools.maintainer', 'moves/packages');
const tracked = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z']);
const waiting = fs.existsSync(prepared)
	? fs.readdirSync(prepared, { withFileTypes: true }).filter((entry) => entry.isDirectory())
	: [];
const { groups } = require('../maintainer/moves/groups.json');
const later = [];
for (const { name } of waiting) {
	assert.ok(
		groups.some(({ folder }) => folder?.endsWith(`/${name}`)),
		`${name}: groups.json gives no order for this move`
	);
	const move = readMove(path.join(prepared, name));
	// A move that needs a package still on its branch is planned once it is here.
	if (!isReady(move)) {
		later.push(`${name} waits for ${move.needs}`);
		assert.throws(() => checkReady(move, []), /apply it once the tree holds/);
		continue;
	}
	const mounts = repoPaths.manifest.mounts.map(({ to }) => repoPaths.expand(to));
	const planned = assignFiles(move.rules, move.dir, withoutMounted(tracked, mounts));
	if (move.module)
		assert.ok(
			planned.some(({ to }) => to === `${move.dir}/${move.module.entry}`),
			`${name}: the entry ${move.module.entry} is no moved file`
		);
}

console.log(`move-to-package: OK (${[`${waiting.length} prepared move(s)`, ...later].join('; ')})`);
