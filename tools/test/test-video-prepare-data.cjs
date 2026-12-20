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
 * render.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/products.cjs');

const script = repoPaths.abs('video', 'src', 'common', 'scripts', 'prepare.mjs');
const output = repoPaths.abs('video', '_generated', 'driver-data.json');

const run = spawnSync(process.execPath, [script], { cwd: repoPaths.REPO_ROOT, encoding: 'utf8' });
assert.equal(run.status, 0, `the video's data step failed:\n${run.stderr}${run.stdout}`);

const data = JSON.parse(fs.readFileSync(output, 'utf8'));
assert.deepEqual(data.product, {
	name: products.name('app', 'display'),
	route: products.name('app', 'route')
});
assert.ok(data.facts.hotstringTotal > 0, 'the figures come from the sales pages');
assert.ok(data.bestOf.length > 0, 'the best-of list is not empty');
assert.ok(Object.keys(data.hotstrings).length > 0, 'the demonstrated triggers resolve');
console.log(`video data step: ok (${data.product.name}, ${data.bestOf.length} best-of entries)`);
