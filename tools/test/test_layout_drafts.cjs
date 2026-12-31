// tools/test/test_layout_drafts.cjs

/**
 * ==============================================================================
 * MODULE: Layout Drafts Test
 * DESCRIPTION:
 * The drafts that led to Ergopti are kept as .keylayout files, with drafts.json
 * for the keys a .keylayout has no place for. Rebuilt from both, each draft
 * must say exactly what its source said: every key, every layer, every finger.
 *
 * ROOT CAUSE ENCODED:
 * The sources (KLAnext files, and seven pictures for Optimot) left the tree
 * once converted. A key an ErgoDox has and macOS does not number (a thumb key,
 * an outer column) would vanish from a .keylayout without a word: the
 * fingerprint of the source, taken before its removal, tells.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const drafts = require('../lib/layouts/layout_drafts.cjs');

/** The series and how many drafts each has: Optimot v1 to v7, Optim7 v1 to v37, then its ISO files. */
const SERIES = Object.freeze({ optimot_ergodox: 7, optim7_ergodox: 37, optim7_iso: 23 });
const EXTENSION = '.keylayout';

async function main() {
	const reader = await drafts.loadReader();
	const data = drafts.loadData();
	const told = (draft, text) => drafts.fingerprint(drafts.readDraft(draft, data, reader, text));

	const files = fs
		.readdirSync(drafts.DRAFTS_DIR)
		.filter((file) => file.endsWith(EXTENSION))
		.map((file) => path.basename(file, EXTENSION));
	assert.deepEqual(files.sort(), data.drafts.map(({ id }) => id).sort(), 'files and drafts.json');
	for (const [series, count] of Object.entries(SERIES))
		assert.equal(files.filter((id) => id.startsWith(`${series}_`)).length, count, series);

	for (const draft of data.drafts) assert.equal(told(draft), draft.fingerprint, draft.id);

	// The proof can fail: one character changed in a file, one key gone from drafts.json.
	for (const draft of data.drafts) {
		const text = fs.readFileSync(drafts.fileOf(draft.id), 'utf8');
		const changed = text.replace('output="a"', 'output="z"');
		assert.notEqual(changed, text, `${draft.id}: no key types « a »`);
		assert.notEqual(
			told(draft, changed),
			draft.fingerprint,
			`${draft.id}: a changed key is not seen`
		);
		const [first] = Object.keys(draft.keys);
		const { [first]: _gone, ...keys } = draft.keys;
		assert.notEqual(
			told({ ...draft, keys }),
			draft.fingerprint,
			`${draft.id}: a lost key is not seen`
		);
	}
	console.log(`test_layout_drafts: OK (${data.drafts.length} drafts equal their sources)`);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
