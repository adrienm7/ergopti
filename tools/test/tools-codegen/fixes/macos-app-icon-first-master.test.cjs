// tools/test/tools-codegen/fixes/macos-app-icon-first-master.test.cjs

/**
 * ==============================================================================
 * MODULE: macOS App Icon First Master Regression
 * DESCRIPTION:
 * A run that wrote the icon master ended with « ROOT is not defined » and exit
 * code 1: the success line named a constant the script never declared.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const { sandbox } = require('../helpers/script-tree-icons.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/app/codegen-macos-app-icon.cjs`;
const LOGO = `${repoPath('{site_img}')}/logo/logo_simple_square.svg`;
const MASTER = `${repoPath('{site_img}')}/logo/logo_macos_app_icon.png`;

test('writing the master succeeds and names the written file', (t) => {
	const box = sandbox((cleanup) => t.after(cleanup), [SCRIPT]);
	box.write(
		LOGO,
		'<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8" viewBox="0 0 8 8"><rect width="8" height="8"/></svg>'
	);
	const run = box.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(run.stdout, `[OK] Generated ${MASTER}.\n`);
});
