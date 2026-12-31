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
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { parseArgs, PLATFORM_GATES } = require('../ci/drills/rename-drill.cjs');
const { drillTarget, fixedRoots, referencesOf } = require('../ci/drills/rename-drill-roots.cjs');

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
// refuses to move one (the corpus module once broke every drill run). The application
// alone is both: the loop above proves that its folder keeps its name.
for (const id of repoPaths.manifest.movable.filter((movable) => movable !== repoPaths.APP_ID))
	assert(!fs.existsSync(repoPaths.abs(id, 'module.json')), `${id} is a module root`);
const moduleRoot = Object.keys(repoPaths.ids).find(
	(id) => id !== repoPaths.APP_ID && fs.existsSync(repoPaths.abs(id, 'module.json'))
);
assert(moduleRoot, 'some manifest id names a module root');
assert.throws(() => drillTarget(moduleRoot, '1'), /is a module root/);

// A captured path is evidence: it does not hold its folder in place, a reference does.
const evidence = repoPaths.rel(
	'ergoptia.shared',
	'tests/corpus/menus/macos_native_root_order.json'
);
const application = repoPaths.manifest.movable
	.map((id) => repoPaths.rel(id))
	.find((root) => !servers.some((from) => root.startsWith(`${from}/`)));
assert(
	fs
		.readFileSync(
			repoPaths.abs('ergoptia.shared', 'tests/corpus/menus/macos_native_root_order.json'),
			'utf8'
		)
		.includes(application)
);
const [[, captured], [, reference]] = referencesOf([evidence, repoPaths.MANIFEST_REL]);
assert(!captured.includes(application), 'evidence ties no root to its place');
assert(reference.includes(application), 'a reference does');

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

// The scarce Apple silicon Macs are kept for what is about arm64, which this is not.
assert.match(
	fs.readFileSync(repoPaths.abs('github.workflows', 'rename-drill.yml'), 'utf8'),
	/\n    name: 'Rename drill \(macOS\)'\n(?: {4}.*\n)*? {4}runs-on: macos-15-intel\n/
);

console.log(
	`[OK] rename drill: targets of ${repoPaths.manifest.movable.length} roots, ${gates} platform gates`
);
