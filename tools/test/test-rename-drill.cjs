// tools/test/test-rename-drill.cjs

/**
 * ==============================================================================
 * MODULE: Rename Drill Test
 * DESCRIPTION:
 * The rename drill must move a root the public map serves inside the
 * folder that serves it (so URL generators still resolve it) and any other
 * root under zz_drill/, refuse an unknown platform or a moved tree without
 * one, and name only platform
 * gates that exist: each gate runs from a manifest id and its script or
 * package is tracked there.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { parseArgs, PLATFORM_GATES } = require('../ci/drills/rename-drill.cjs');
const { drillTarget, fixedRoots } = require('../ci/drills/rename-drill-roots.cjs');

// A served root stays below its longest serving folder; an unserved one leaves it.
const servers = repoPaths.manifest.public.map((entry) => repoPaths.rel(entry.from));
for (const id of repoPaths.manifest.movable) {
	const root = repoPaths.rel(id);
	const target = drillTarget(id, '42');
	const server = servers
		.filter((from) => root.startsWith(`${from}/`))
		.sort((a, b) => b.length - a.length)[0];
	assert(target.includes(`_42`), `${id}: the run suffix makes ${target} unique`);
	if (server) assert.equal(path.posix.dirname(target), server, `${id} stays served`);
	else assert.equal(target, `zz_drill_42/${path.posix.basename(root)}`, `${id} keeps its name`);
	assert(!target.startsWith(`${root}/`), `${id} does not move into itself`);
}
// Both kinds occur, so neither branch passes vacuously.
const kinds = new Set(
	repoPaths.manifest.movable.map((id) => drillTarget(id, '1').startsWith('zz_drill_1/'))
);
assert.equal(kinds.size, 2, 'the movable roots include served and unserved ones');

// A module root's folder is its name, so no movable root is one, and the drill
// refuses to move one (the corpus module once broke every drill run).
for (const id of repoPaths.manifest.movable)
	assert(!fs.existsSync(repoPaths.abs(id, 'module.json')), `${id} is a module root`);
const moduleRoot = Object.keys(repoPaths.ids).find((id) =>
	fs.existsSync(repoPaths.abs(id, 'module.json'))
);
assert(moduleRoot, 'some manifest id names a module root');
assert.throws(() => drillTarget(moduleRoot, '1'), /is a module root/);

// Every other root says why it cannot move, and the application itself is no such root.
const fixed = fixedRoots();
assert.deepEqual(
	[...Object.keys(fixed), ...repoPaths.manifest.movable].sort(),
	Object.keys(repoPaths.manifest.roots).sort(),
	'each root moves in the drill or has its reason'
);
assert(repoPaths.manifest.movable.includes(repoPaths.APP_ID), 'the application moves');

assert.throws(() => parseArgs(['--platform', 'amiga']), /--platform must be one of/);
assert.equal(parseArgs(['--platform', 'macos']).platform, 'macos');
// The Windows and macOS jobs only run gates in a tree a Linux drill moved.
assert.throws(() => parseArgs(['--moved', 'moved.tar']), /--moved needs --platform/);
assert.throws(
	() => parseArgs(['--moved', 'a.tar', '--emit', 'b.tar', '--platform', 'windows']),
	/exclude each other/
);

// Every gate runs where its id points and names a tracked script or package.
let gates = 0;
for (const [platform, list] of Object.entries(PLATFORM_GATES)) {
	for (const [id, command, args] of list) {
		assert(Object.hasOwn(repoPaths.ids, id), `${platform}: ${id} is a manifest id`);
		const cwd = repoPaths.abs(id);
		const target =
			command === 'swift'
				? path.join(args[2], 'Package.swift')
				: args.find((a) => /\.(ps1|ahk|lua)$/.test(a));
		assert(target, `${platform}: ${command} ${args.join(' ')} names its script`);
		assert(fs.existsSync(path.join(cwd, target)), `${platform}: ${target} exists under ${id}`);
		gates++;
	}
}
assert(gates >= 6, `the platform gates are listed (${gates})`);

// Every tree is received whole or not at all: download-artifact once stopped halfway and
// answered 0.
const drill = fs.readFileSync(repoPaths.abs('github.workflows', 'rename-drill.yml'), 'utf8');
assert.doesNotMatch(drill, /uses: actions\/download-artifact/);
const received = [...drill.matchAll(/actions\/download-file\n {8}with:\n((?: {10}.*\n)+)/g)].map(
	(match) => match[1].replace(/ {10}/g, '')
);
const tree = (name) =>
	`name: rename-drill-${name}-tree\npath: \${{ runner.temp }}/${name}\nfile: ${name}.tar\nsha256: \${{ needs.move.outputs.${name} }}\n`;
const trees = ['moved', 'renamed'].map(tree);
assert.deepEqual(received, [...trees, ...trees], 'Windows, then macOS');
for (const name of ['moved', 'renamed']) {
	assert(
		drill.includes(`      ${name}: \${{ steps.${name}.outputs.sha256 }}\n`),
		`${name}: its digest leaves the job`
	);
	assert(
		drill.includes(
			`id: ${name}\n        run: node ${repoPaths.rel('tools.ci')}/runner/file-digest.cjs "$RUNNER_TEMP/${name}.tar"\n`
		),
		`${name}: its digest is taken`
	);
}

// The digest tells half a file, and none, from the whole one.
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'file-digest-'));
try {
	const [file, output] = ['tree.tar', 'output'].map((name) => path.join(scratch, name));
	const digest = (...args) =>
		spawnSync(
			process.execPath,
			[path.join(repoPaths.abs('tools.ci'), 'runner', 'file-digest.cjs'), ...args],
			{
				encoding: 'utf8',
				env: { ...process.env, GITHUB_OUTPUT: output }
			}
		);
	fs.writeFileSync(file, 'the whole tree');
	assert.equal(digest(file).status, 0);
	const sha256 = /^sha256=([0-9a-f]{64})\n$/.exec(fs.readFileSync(output, 'utf8'))[1];
	assert.equal(digest(file, sha256).status, 0, 'the whole file');
	assert.match(digest(file, '').stderr, /is no sha256/, 'a job that gave no digest');
	fs.truncateSync(file, 7);
	const half = digest(file, sha256);
	assert.equal(half.status, 1);
	assert.match(half.stderr, /is not whole: 7 bytes/);
	fs.rmSync(file);
	assert.equal(digest(file, sha256).status, 1, 'no file at all');
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}

// The scarce Apple silicon Macs are kept for what is about arm64, which this is not.
assert.match(
	drill,
	/\n    name: 'Rename drill \(macOS\)'\n(?: {4}.*\n)*? {4}runs-on: macos-15-intel\n/
);

console.log(
	`[OK] rename drill: targets of ${repoPaths.manifest.movable.length} roots, ${gates} platform gates`
);
