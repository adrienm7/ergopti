// tools/test/test-linux-published-updaters.cjs

/**
 * ==============================================================================
 * MODULE: Published Linux Updaters
 * DESCRIPTION:
 * An installed version checks a new tarball with its own code before it installs
 * it, so a file moved here can stop every installed version from updating. The
 * published checks run for real over the files the build guarantees.
 *
 * FEATURES & RATIONALE:
 * 1. The checks are frozen from their tags, never read from today's installer: a
 *    move changes today's code and its own expectation together.
 * 2. The tree holds only what the build refuses to ship without (its
 *    REQUIRED_FILES) and what the archive's probe step adds. A path an installed
 *    version needs must be one of those, or the build could drop it in silence.
 * 3. Each path a version needs is also taken away: the same check must refuse.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');

const PUBLISHED = path.join(__dirname, 'fixtures/linux-published-updaters');
const FROZEN_SHA256 = Object.freeze({
	'v1.0.10': '87bb1ab011db20845d1be9cefa96156eb274729dd0895860d57c2511a180e8c8',
	'v1.2.0': '0476875d5b74bfa7047421cab5fb141d9c735388a017ae3f15392e0cb642f36c'
});
const BUILD = repoPaths.abs('tools.build', 'linux/build-linux-driver.sh');
const PROBES = repoPaths.abs('tools.build', 'linux/add-linux-legacy-update-probes.sh');
const STAMP_WRITER = repoPaths.abs('tools.build', 'release/write_build_stamp.sh');
const VERSION = '2.0.0';
const LOCALE = '_shared/core/i18n/data/locales/en.json';
const ROOTS = ['linux', '_shared', 'bin', 'install.sh'];

const build = fs.readFileSync(BUILD, 'utf8');
const requiredList = /\nREQUIRED_FILES=\(\n([\s\S]*?)\n\)\n/.exec(build)[1];
const required = [...requiredList.matchAll(/^\t"([^"$]+)"$/gm)].map((match) => match[1]);
assert.ok(required.includes(LOCALE), 'the build guarantees the locale the probe step copies');
const stampFile = /^BUILD_STAMP_FILE="([^"]+)"$/m.exec(fs.readFileSync(STAMP_WRITER, 'utf8'))[1];
assert.match(
	build,
	/write_build_stamp\.sh" write "\$\{BUILD_DIR\}\/_shared"/,
	'the build stamps the shared tree'
);

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-published-updaters-'));
process.on('exit', () => fs.rmSync(scratch, { recursive: true, force: true }));

/** Runs a command that must succeed and returns its output. */
function output(command, args) {
	const run = spawnSync(command, args, { encoding: 'utf8' });
	assert.equal(run.status, 0, `${command}: ${run.error || run.stderr}`);
	return run.stdout;
}

/** The archive's tree with only what the build guarantees. */
function guaranteedTree() {
	const tree = path.join(scratch, 'tree');
	for (const relative of [...required, `_shared/${stampFile}`]) {
		fs.mkdirSync(path.join(tree, path.dirname(relative)), { recursive: true });
		fs.writeFileSync(path.join(tree, relative), relative);
	}
	fs.writeFileSync(path.join(tree, '_shared', stampFile), `version=${VERSION}\n`);
	output('bash', [PROBES, tree]);
	return tree;
}

// The published code between what it expects around it and one call of each check.
const BEFORE = `
local Snapshot = { BUILD_STAMP_FILE = ${JSON.stringify(stampFile)} }
function Snapshot.parse_build_version(stamp) return stamp:match("version=([^\\n]+)") end
local Version = { normalize_tag = function(tag) return (tag:gsub("^v", "")) end }
`;
const AFTER = `
local tree, names, verbose, version = ...
local function read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end
local ops = { is_file = function(path) return read(path) ~= nil end, read = read }
ops.is_dir = function(path)
	local handle = io.open(path .. "/.", "rb")
	return handle ~= nil and handle:close()
end
local ok, reason = archive_listings_canonical(read(names), read(verbose))
if ok then ok, reason = validate_candidate(tree, version, ops) end
io.write(ok and "accepted" or reason)
`;

/** What a published version answers to the tarball of a tree. */
function verdict(release, tree) {
	const frozen = fs.readFileSync(path.join(PUBLISHED, `${release}.lua.frozen`), 'utf8');
	assert.equal(
		crypto.createHash('sha256').update(frozen).digest('hex'),
		FROZEN_SHA256[release],
		`${release} is the published record`
	);
	const file = (name, text) => {
		fs.writeFileSync(path.join(scratch, name), text);
		return path.join(scratch, name);
	};
	const archive = path.join(scratch, 'bundle.tar');
	const roots = ROOTS.filter((root) => fs.existsSync(path.join(tree, root)));
	output('tar', ['-cf', archive, '-C', tree, ...roots]);
	return output('lua', [
		file('check.lua', BEFORE + frozen + AFTER),
		tree,
		file('names', output('tar', ['-tf', archive])),
		file('verbose', output('tar', ['-tvf', archive])),
		`v${VERSION}`
	]);
}

const tree = guaranteedTree();
let refusals = 0;
for (const release of Object.keys(FROZEN_SHA256)) {
	assert.equal(verdict(release, tree), 'accepted', `${release} can still update to this version`);
	const frozen = fs.readFileSync(path.join(PUBLISHED, `${release}.lua.frozen`), 'utf8');
	const needed = [...frozen.matchAll(/^\t\twork_dir \.\. "\/([^"]+)",$/gm)].map((m) => m[1]);
	assert.equal(needed.length, 4, `${release} names the files it needs`);
	for (const relative of [...needed, `_shared/${stampFile}`]) {
		const kept = path.join(scratch, 'kept');
		fs.renameSync(path.join(tree, relative), kept);
		assert.match(
			verdict(release, tree),
			/missing/,
			`${release} refuses a tree without ${relative}`
		);
		fs.renameSync(kept, path.join(tree, relative));
		refusals += 1;
	}
}
console.log(
	`published Linux updaters: ${Object.keys(FROZEN_SHA256).length} accept the build's files, ${refusals} removals refused`
);
