// tools/test/mutation/tools/maintainer-live/typing.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, a Driver Used by Hand
 * DESCRIPTION:
 * A check that types real keys fails on one error in the driver's log, even when
 * every text it typed came out as expected.
 * ==============================================================================
 */

import fs from 'node:fs';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { assertVerdict } from './lib/expect.cjs';

const { vectors } = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('ergoptia.shared', 'tests', 'corpus', 'hotstrings', 'typography_vectors.json'),
		'utf8'
	)
);
const screens = [
	'the maintainer’s example',
	'quotes inside quotes',
	'signs glued to the word',
	'a quotation that ends with a sign',
	'smileys'
].map((name) => vectors.find((one) => one.name === name).screen);

test('one logged error fails a check whose typing was right', async () => {
	const edit_value = [...screens, "l'eau"].map((value) => `value=${value}`);
	await assertVerdict(
		'typography-while-typing',
		{ script: { run: { edit_value }, errors: ['boom'] } },
		'FAIL',
		'the log holds an error: boom'
	);
});
