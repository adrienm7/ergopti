// tools/test/mutation/tools/test_runners/driver_folders.test.js

/**
 * ==============================================================================
 * MODULE: The Folders Of The App On Each System
 * DESCRIPTION:
 * The tests read the folders the drivers use from the shared table, with the names
 * of the product, and refuse a table or a list that is not there.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { data, folderName, segments } = require('../../../lib/app-dirs.cjs');

test('Linux has its lower case folder, the others the name of the app', () => {
	const { folder_name: name, linux_folder_name: lower } = data.app;
	assert.notEqual(name, lower);
	assert.deepEqual(
		['macos', 'windows', 'linux'].map((os) => folderName(os)),
		[name, name, lower]
	);
});

test('the segments of a table have the names of the product', (t) => {
	const { folder_name: name, linux_folder_name: lower } = data.app;
	data.sample = {
		deep: { segments: ['a', '{app}'], other: ['{xdg_app}/x'], none: [], text: 'x', one: ['y'] },
		leaf: 'text',
		empty: null
	};
	t.after(() => delete data.sample);
	assert.deepEqual(segments('sample.deep', 'windows'), ['a', name]);
	assert.deepEqual(segments('sample.deep', 'linux'), ['a', lower]);
	assert.deepEqual(segments('sample.deep', 'windows', 'other'), [`${lower}/x`]);
	assert.deepEqual(segments('sample.deep', 'windows', 'one'), ['y']);
	for (const table of ['nowhere', 'nowhere.deep', 'sample.leaf', 'sample.empty', 'sample.empty.x'])
		assert.throws(() => segments(table, 'windows'), {
			message: `app_dirs.toml has no [${table}] table`
		});
	for (const key of ['none', 'text', 'missing'])
		assert.throws(() => segments('sample.deep', 'windows', key), {
			message: `app_dirs.toml [sample.deep] ${key} must be a non-empty list`
		});
});
