// tools/test/mutation/tools/mutation-lanes/sandbox-links.test.js

/**
 * ==============================================================================
 * MODULE: Linked Packages of a Checkout
 * DESCRIPTION:
 * A second worktree may share its packages through a link. Git lists that link
 * as an untracked file, since an ignore rule for a folder does not match it, so
 * the list of files to copy holds it. The copy must still get its own link.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { openSandboxes } from '../../../../mutation/sandbox.cjs';

test('a list holding the packages folder gives each copy one link to it', () => {
	const modules = path.join(repoPaths.REPO_ROOT, 'node_modules');
	const { roots, dispose } = openSandboxes(2, ['package.json', 'node_modules']);
	try {
		for (const root of roots) {
			assert.equal(fs.existsSync(path.join(root, 'package.json')), true);
			const link = fs.lstatSync(path.join(root, 'node_modules'), { throwIfNoEntry: false });
			assert.equal(Boolean(link?.isSymbolicLink()), fs.existsSync(modules));
		}
	} finally {
		dispose();
	}
});
