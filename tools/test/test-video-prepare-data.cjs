// tools/test/test-video-prepare-data.cjs

/**
 * ==============================================================================
 * MODULE: Video Data Step Gate
 * DESCRIPTION:
 * Runs the promotional video's data step (the video app's prepare.mjs), which reads
 * the site's build-time loaders and the driver files, and checks what it hands
 * the scenes: the application's current display name and route from
 * manifest/products.json, the figures, and a best-of list. The step needs only
 * the repository's own dependencies, not Remotion, so it runs wherever Node
 * does; a site or driver change that breaks it fails here, not at a release
 * render. It runs the step with --data-only, so the check never hard-links
 * the repository's files into the app's public folder.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { spawnSync } = require('node:child_process');
const { pathToFileURL } = require('node:url');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');

const script = repoPaths.abs('video', 'src', 'common', 'scripts', 'prepare.mjs');
const output = repoPaths.abs('video', '_generated', 'driver-data.json');

// A file the public mirror would hard-link: the gate must leave its link count
// alone, or the checkout's own tests that refuse aliased sources fail after it.
const mirrored = repoPaths.abs(
	'site_img',
	fs
		.readdirSync(repoPaths.abs('site_img'))
		.find((name) => fs.statSync(repoPaths.abs('site_img', name)).isFile())
);
const linksBefore = fs.statSync(mirrored).nlink;
const run = spawnSync(process.execPath, [script, '--data-only'], {
	cwd: repoPaths.REPO_ROOT,
	encoding: 'utf8'
});
assert.equal(run.status, 0, `the video's data step failed:\n${run.stderr}${run.stdout}`);

assert.equal(fs.statSync(mirrored).nlink, linksBefore, 'the data step hard-linked a source');

const data = JSON.parse(fs.readFileSync(output, 'utf8'));
assert.deepEqual(data.product, {
	name: products.name('app', 'display'),
	route: products.name('app', 'route')
});
assert.ok(data.facts.hotstringTotal > 0, 'the figures come from the sales pages');
assert.ok(data.bestOf.length > 0, 'the best-of list is not empty');
assert.ok(Object.keys(data.hotstrings).length > 0, 'the demonstrated triggers resolve');
// Each shortcut a scene shows is one the data holds: the slots were renamed by
// role on Windows and macOS, the list came out empty, and the film no longer
// rendered (2026-12-23).
const scenes = repoPaths.abs('video', 'src', 'common', 'scenes');
const shown = fs
	.readdirSync(scenes)
	.flatMap((name) => [
		...fs.readFileSync(`${scenes}/${name}`, 'utf8').matchAll(/\bshortcut\('([a-z_]+)'\)/g)
	])
	.map((match) => match[1]);
assert.ok(shown.length > 0, 'the scenes show shortcuts by action');
const offered = data.shortcuts.map((slot) => slot.action);
assert.deepEqual(
	shown.filter((action) => !offered.includes(action)),
	[],
	'every shortcut a scene shows is recommended'
);
assert.ok(
	data.shortcuts.some((slot) => slot.macos !== null),
	'the macOS twins resolve'
);

/** The film's hotstring editor is given its system, which that window requires. */
async function checkEditorHost() {
	const host = repoPaths.abs('site', 'lib', 'js', 'driverWindowHost.js');
	const { hotstringEditorDemo } = await import(pathToFileURL(host).href);
	assert.equal(typeof hotstringEditorDemo('en').platform, 'string', 'the demo names its system');
}

checkEditorHost().then(
	() =>
		console.log(
			`video data step: ok (${data.product.name}, ${data.bestOf.length} best-of entries)`
		),
	(error) => {
		console.error(error);
		process.exitCode = 1;
	}
);
