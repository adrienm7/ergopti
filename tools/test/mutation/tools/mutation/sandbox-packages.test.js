// tools/test/mutation/tools/mutation/sandbox-packages.test.js

/**
 * ==============================================================================
 * MODULE: Packages a Sandbox Shares
 * DESCRIPTION:
 * A sandbox borrows the checkout's packages through links. A mutated script
 * that removes or replaces one must lose the sandbox's link, never the files
 * of the checkout, a scope folder's packages included.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { NodeSandbox } from '../../../../mutation/node-sandbox.cjs';
import { copyTree, repository, write } from '../mutation-lanes/lib/repository.js';

const PACKAGES = {
	'node_modules/plain/index.js': 'plain',
	'node_modules/@scope/first/index.js': 'first',
	'node_modules/@scope/second/index.js': 'second'
};

test('what a check removes among the packages stays in the checkout', () => {
	const { base, source, dispose } = repository({ '.gitignore': 'node_modules\n' });
	try {
		write(source, PACKAGES);
		const root = copyTree(source, path.join(base, 'copy'));
		fs.rmSync(path.join(root, 'node_modules'), { recursive: true });
		new NodeSandbox(source, root);
		const inside = path.join(root, 'node_modules');
		assert.equal(fs.readFileSync(path.join(inside, '@scope/second/index.js'), 'utf8'), 'second');
		// What a package manager does: it empties the folders it finds.
		for (const folder of ['@scope', '.']) {
			for (const name of fs.readdirSync(path.join(inside, folder)))
				if (name !== '.cache' && name !== '@scope')
					fs.rmSync(path.join(inside, folder, name), { recursive: true, force: true });
		}
		for (const [file, text] of Object.entries(PACKAGES))
			assert.equal(fs.readFileSync(path.join(source, file), 'utf8'), text, file);
	} finally {
		dispose();
	}
});
