// tools/test/mutation/tools/build/import-sources-licence.test.js

/**
 * ==============================================================================
 * MODULE: Layout Importer Source Entry Tests
 * DESCRIPTION:
 * An import replaces the whole source entry of the layout library, so the entry
 * an importer writes must be the committed one. The importers had no licence_id
 * and no reencoded: a re-import dropped both and the codegen then refused the
 * library.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const repoPaths = require('../../../../lib/repo-paths.cjs');
const kalamine = require('../../../../build/imports/import-kalamine-layouts.cjs');
const genkey = require('../../../../build/imports/import-genkey-layouts.cjs');
const kla = require('../../../../build/imports/import-kla-layouts.cjs');

const COMMITTED = JSON.parse(
	fs.readFileSync(repoPaths.abs('analyzer', 'catalog', 'common', 'layout_library.json'), 'utf8')
).sources;

test('every source an importer owns is the committed entry, field for field', () => {
	const owned = { ...kalamine.SOURCES, genkey: genkey.SOURCE, kla: kla.SOURCE };
	for (const [id, entry] of Object.entries(owned))
		assert.deepEqual(entry, COMMITTED[id], `source ${id}`);
});
