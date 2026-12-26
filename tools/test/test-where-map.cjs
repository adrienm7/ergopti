// tools/test/test-where-map.cjs

/**
 * ==============================================================================
 * MODULE: Task-to-Path Map Gate
 * DESCRIPTION:
 * WHERE.md in the docs folder is what a newcomer reads to find where a task is done; a map
 * that names a moved folder sends them nowhere. This gate proves:
 * 1. the committed map equals a fresh render of codegen-where.cjs
 *    (the paths manifest's where list and every module.json);
 * 2. every path the map links to exists in the checkout;
 * 3. the render names each module and its recipes, refuses a manifest without
 *    a where list, and an unknown path id fails at render time.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const where = require('../codegen/repository/codegen-where.cjs');

// 3. Render self-tests on planted inputs.
const PACKAGES = repoPaths.rel('packages');
const planted = where.render(
	{ where: [{ task: 'Declare a path', path: repoPaths.MANIFEST_REL }] },
	[
		{
			name: 'zz-feature',
			dir: `${PACKAGES}/features/zz-feature`,
			kind: 'package',
			packageName: '@ergopti/zz-feature',
			description: 'A planted feature.',
			where: [{ task: 'Add a planted rule', path: 'catalog/common' }]
		}
	]
);
assert.deepEqual(where.linkedPaths(planted), [
	repoPaths.MANIFEST_REL,
	`${PACKAGES}/features/zz-feature`,
	`${PACKAGES}/features/zz-feature/catalog/common`
]);
assert.match(planted, /^### zz-feature$/m);
assert.match(planted, /^- Add a planted rule: /m);
assert.throws(() => where.render({}, []), /missing the where list/);
assert.throws(
	() => where.render({ where: [{ task: 'Nowhere', path: '{zz_unknown}/x' }] }, []),
	/unknown path id/
);

// 1. The committed map is current.
const committed = fs.readFileSync(path.join(repoPaths.REPO_ROOT, where.OUTPUT), 'utf8');
const fresh = where.renderCurrent();
assert.equal(committed, fresh, `${where.OUTPUT} is stale: run npm run gen:where`);

// 2. Every linked path exists.
const linked = where.linkedPaths(committed);
assert.ok(linked.length > 0, `${where.OUTPUT} links to no path`);
const missing = linked.filter((rel) => !fs.existsSync(path.join(repoPaths.REPO_ROOT, rel)));
assert.deepEqual(missing, [], `${where.OUTPUT} names paths that do not exist`);

console.log(`where map: ok (${linked.length} paths)`);
