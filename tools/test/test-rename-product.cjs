// tools/test/test-rename-product.cjs

/**
 * ==============================================================================
 * MODULE: Product Rename Command Test
 * DESCRIPTION:
 * tools/maintainer/rename-product.cjs must move every replaced value to
 * `former` (so the product-name ratchet keeps refusing the old spelling),
 * refuse unknown products and fields, write nothing in a dry run, and name
 * only the manifest and the generated projections as the files it writes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/products.cjs');
const { parseArgs, planRename } = require('../maintainer/rename-product.cjs');
const { makeCounter } = require('./test-product-name-literals.cjs');

const SCRIPT = repoPaths.abs('tools.maintainer', 'rename-product.cjs');
const MANIFEST = path.join(repoPaths.REPO_ROOT, products.MANIFEST_REL);

// A fake rename moves the old values to former and keeps every other field.
const { next, changes } = planRename(
	products.manifest,
	parseArgs(['--product', 'app', '--set', 'display=Zzz Fake', '--set', 'file_stem=ZzzFake'])
);
const oldApp = products.manifest.products.app.current;
assert.equal(changes.length, 2);
assert.equal(next.products.app.current.display, 'Zzz Fake');
assert.equal(next.products.app.current.slug, oldApp.slug);
assert.deepEqual(next.products.app.former.at(-1), {
	display: oldApp.display,
	file_stem: oldApp.file_stem
});
assert.notEqual(
	products.manifest.products.app.current.display,
	'Zzz Fake',
	'the plan must not mutate its input'
);

// After the rename both the new and the former spellings stay ratcheted.
const count = makeCounter(products.spellings(next));
assert.deepEqual(count('x', `Zzz Fake ${oldApp.display} ZzzFake ${oldApp.file_stem}`), { app: 4 });

// The settled target applies in one call.
// A fixture keeps a pending target, since the committed manifest may already
// have applied it.
const pending = structuredClone(products.manifest);
pending.products.app.current = { ...pending.products.app.current, display: 'Zzz Old' };
pending.reverse_dns.current = 'zz.old';
const target = planRename(pending, parseArgs(['--product', 'app', '--to-target']));
assert.equal(target.next.products.app.current.display, pending.products.app.target.display);
const dns = planRename(pending, parseArgs(['--reverse-dns-to-target']));
assert.deepEqual(dns.next.reverse_dns.former.at(-1), 'zz.old');

// Refusals.
assert.throws(
	() => planRename(products.manifest, parseArgs(['--product', 'nope', '--set', 'display=x'])),
	/Unknown product/
);
assert.throws(
	() => planRename(products.manifest, parseArgs(['--product', 'app', '--set', 'colour=x'])),
	/no current/
);
assert.throws(() => parseArgs(['--set', 'display=x']), /need --product/);
assert.throws(() => parseArgs([]), /Nothing to rename/);

// A dry run writes nothing and names only the manifest and generated outputs.
const before = fs.readFileSync(MANIFEST);
const dry = spawnSync(process.execPath, [SCRIPT, '--product', 'app', '--set', 'display=Zzz Fake'], {
	encoding: 'utf8'
});
assert.equal(dry.status, 0, dry.stderr);
assert.deepEqual(fs.readFileSync(MANIFEST), before);
const written = /Files written: (.*)/.exec(dry.stdout)[1].split(', ');
const { OUTPUTS } = require('../codegen/codegen-repo-paths.cjs');
assert.deepEqual(written, [products.MANIFEST_REL, ...Object.values(OUTPUTS)]);

console.log('rename-product: ok');
