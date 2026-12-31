// tools/test/test-linux-bundle-payload.cjs

/**
 * ==============================================================================
 * MODULE: Linux Bundle Payload Guard
 * DESCRIPTION:
 * Judges what linux-bundle-manifest.json leaves out of every Linux
 * package, against the sources the package keeps, and runs the real copier on a
 * fixture repository.
 *
 * ROOT CAUSE ENCODED:
 * The Linux bundle builder excluded a root folder `corpus`. The shared-tree move
 * put the corpora below `_shared/tests/`, the exclusion then matched nothing and
 * said so nowhere, and every package shipped the test suites: 26 MB unpacked,
 * 5 to 7 MB to download. A pattern that matches no file must fail the build, and
 * a file left out must not be one the runtime opens.
 * ==============================================================================
 */

'use strict';

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync, spawnSync } = require('node:child_process');
const { REPO_ROOT } = require('../lib/paths.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const PayloadExclusions = require('../lib/host/payload-exclusions.cjs');
const { isContributorTable } = require('./lib/contributor-tables.cjs');

const COPIER = repoPaths.abs('tools.build', 'mounts/copy-tracked-tree.cjs');
const MANIFEST = repoPaths.abs('tools.build', 'linux/linux-bundle-manifest.json');
// Each copied tree of the repository, and the folder it takes in the bundle.
const TREES = [
	{ source: repoPaths.rel('ergoptia.linux'), target: 'linux' },
	{ source: repoPaths.rel('ergoptia.shared'), target: '_shared' }
];
// The bundle files whose text can name a file to open.
const READERS = /\.(?:lua|sh|py|js|html|css)$/;
// A whole-line comment names files for the reader of the source, not for the runtime.
const COMMENT_LINE = /^\s*(?:--|#|\/\/|\/?\*).*$/gm;
// A reference is judged from two path segments on: « README.md » alone names no place.
const PATH_LITERAL = /["']((?:[\w.@-]+\/)+[\w.@-]+\.\w+)["']/g;
// The files of an extension pack are found by listing its folder, and the code names them relative
// to any pack: « shortcuts/menu.lua » says nothing of the demonstration pack left out.
const PACK_FILE = `_shared/${repoPaths.rel('ergoptia.extensions').slice(repoPaths.rel('ergoptia.shared').length + 1)}/`;
const REQUIRE_CALL = /\brequire\s*\(?\s*["']([\w.]+)["']/g;

/**
 * Splits the tracked trees into what the bundle keeps and what it leaves out.
 * @param {object[]} groups Compiled exclusion groups.
 * @returns {{kept: Map<string, string>, dropped: Map<string, string>, hits: Set<string>}}
 *     Bundle target → repository path, and the patterns that matched.
 */
function splitTrees(groups) {
	const kept = new Map();
	const dropped = new Map();
	const hits = new Set();
	for (const tree of TREES) {
		const tracked = execFileSync('git', ['-C', REPO_ROOT, 'ls-files', '-z', '--', tree.source], {
			encoding: 'utf8',
			maxBuffer: 64 * 1024 * 1024
		})
			.split('\0')
			.filter(Boolean);
		assert.ok(tracked.length > 100, `${tree.source}: the scan found almost no tracked file`);
		for (const source of tracked) {
			const target = `${tree.target}/${source.slice(tree.source.length + 1)}`;
			const excluded = PayloadExclusions.exclusionFor(groups, target);
			if (excluded) {
				hits.add(excluded.pattern);
				dropped.set(target, source);
			} else kept.set(target, source);
		}
	}
	return { kept, dropped, hits };
}

/**
 * The references of kept sources that only a file left out would answer.
 * @param {Map<string, string>} kept Bundle target → repository path.
 * @param {Map<string, string>} dropped Bundle target → repository path.
 * @param {(source: string) => string} read Reads one repository file.
 * @returns {string[]} One line per broken reference.
 */
function brokenReferences(kept, dropped, read) {
	const roots = TREES.map((tree) => tree.target);
	const modules = (name) => {
		const relative = name.replaceAll('.', '/');
		return roots.flatMap((root) => [`${root}/${relative}.lua`, `${root}/${relative}/init.lua`]);
	};
	const droppedPaths = [...dropped.keys()].filter((file) => !file.startsWith(PACK_FILE));
	const keptPaths = [...kept.keys()];
	const broken = [];
	for (const [target, source] of kept) {
		if (!READERS.test(target)) continue;
		const text = read(source).replace(COMMENT_LINE, '');
		for (const [, name] of text.matchAll(REQUIRE_CALL)) {
			const candidates = modules(name);
			if (candidates.some((file) => dropped.has(file)) && !candidates.some((f) => kept.has(f)))
				broken.push(`${target}: require("${name}")`);
		}
		for (const [, literal] of text.matchAll(PATH_LITERAL)) {
			const names = (file) => file.endsWith(`/${literal}`);
			if (droppedPaths.some(names) && !keptPaths.some(names))
				broken.push(`${target}: "${literal}"`);
		}
	}
	return broken;
}

// ======================================
// ======= 1/ The real manifest =========
// ======================================

const groups = PayloadExclusions.compileExclusionGroups(
	JSON.parse(fs.readFileSync(MANIFEST, 'utf8')).exclude
);
const { kept, dropped, hits } = splitTrees(groups);
PayloadExclusions.requireLiveExclusions(groups, hits, [...kept.keys()]);

const read = (source) => fs.readFileSync(path.join(REPO_ROOT, source), 'utf8');
assert.deepEqual(brokenReferences(kept, dropped, read), [], 'a kept file opens one left out');
assert.equal(
	[...kept.keys()].find((target) => target.split('/').includes('tests')),
	undefined,
	'no test tree may ship in a Linux package'
);
assert.deepEqual(
	[...kept.keys()].filter(isContributorTable),
	[],
	'the contributors’ tables stay out'
);
assert.ok(kept.has('_shared/ui/vendor/LICENSES.md'), 'the vendored licence notices must ship');

// The scan itself must see both kinds of reference, or the assertion above is empty.
assert.deepEqual(
	brokenReferences(
		new Map([['linux/a.lua', 'a']]),
		new Map([
			['linux/tests/helpers.lua', 'h'],
			['_shared/tests/corpus/x.json', 'x']
		]),
		() => 'local h = require("tests.helpers")\n-- "corpus/x.json"\nopen("corpus/x.json")\n'
	),
	['linux/a.lua: require("tests.helpers")', 'linux/a.lua: "corpus/x.json"']
);
assert.deepEqual(
	brokenReferences(
		new Map([['linux/a.lua', 'a']]),
		new Map(
			[`${PACK_FILE}demo/shortcuts/menu.lua`, '_shared/other/shortcuts/item.lua'].map((f) => [f, f])
		),
		() => 'open("shortcuts/menu.lua", "shortcuts/item.lua")\n'
	),
	['linux/a.lua: "shortcuts/item.lua"'],
	'only the pack is named relative to itself'
);

// ======================================
// ======= 2/ The real copier ===========
// ======================================

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-linux-payload-'));
try {
	const write = (name, text) => {
		fs.mkdirSync(path.dirname(path.join(scratch, name)), { recursive: true });
		fs.writeFileSync(path.join(scratch, name), text);
	};
	for (const name of ['tree/main.lua', 'tree/README.md', 'tree/tests/corpus/x.json'])
		write(name, name);
	execFileSync('git', ['-C', scratch, 'init', '-q']);
	execFileSync('git', ['-C', scratch, 'add', '--', 'tree']);
	const copy = (output, patterns) => {
		write('manifest.json', JSON.stringify({ exclude: [{ group: 'left', reason: 'r', patterns }] }));
		return spawnSync(
			process.execPath,
			[
				COPIER,
				scratch,
				path.join(scratch, 'tree'),
				path.join(scratch, output),
				'--exclude-groups',
				path.join(scratch, 'manifest.json'),
				'--target',
				'app'
			],
			{ encoding: 'utf8' }
		);
	};
	const good = copy('good', ['app/tests/**', '**/*.md']);
	assert.equal(good.status, 0, good.stderr);
	assert.deepEqual(fs.readdirSync(path.join(scratch, 'good')), ['main.lua']);
	// The rule that shipped the corpora: its folder moved, so it matches nothing.
	const stale = copy('stale', ['app/corpus/**']);
	assert.notEqual(stale.status, 0, 'a pattern that matches no tracked file must fail the copy');
	assert.match(stale.stderr, /app\/corpus\/\*\* matches no tracked file/);
	const targetless = spawnSync(
		process.execPath,
		[
			COPIER,
			scratch,
			path.join(scratch, 'tree'),
			path.join(scratch, 'targetless'),
			'--exclude-groups',
			path.join(scratch, 'manifest.json')
		],
		{ encoding: 'utf8' }
	);
	assert.notEqual(targetless.status, 0, 'groups without their target folder would match nothing');
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}

console.log(
	`[OK] Linux bundle payload: ${kept.size} files ship, ${dropped.size} stay out, no kept file opens one of them.`
);
