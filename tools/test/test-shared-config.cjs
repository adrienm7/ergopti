// tools/test/test-shared-config.cjs

/**
 * ==============================================================================
 * MODULE: Shared Tooling Configuration Gate
 * DESCRIPTION:
 * Engineering platform item 7: lint, format and TypeScript settings live once
 * at the root and every module extends them, as a ratchet that refuses a
 * new copy rather than a rewrite of the tree.
 * 1. Prettier has one configuration, .prettierrc: no module keeps its own
 *    file or a `prettier` key in its package.json.
 * 2. ESLint and Biome have no configuration: the conventions linter
 *    (lint-conventions.js) and Prettier are the repository's
 *    linters, so a module-level one would split the rules.
 * 3. Every tsconfig.json extends tsconfig.base.json by its correct relative
 *    path and repeats none of the options the base sets.
 * 4. .editorconfig is the root one and agrees with the formatters: tabs as
 *    .prettierrc's useTabs, ruff's spaces for Python, AutoHotkey's BOM; and
 *    ruff wraps at .prettierrc's printWidth.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { repositoryFiles } = require('../lib/modules/modules.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const BASE_REL = 'tsconfig.base.json';
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
const files = repositoryFiles(ROOT).filter((rel) => fs.existsSync(path.join(ROOT, rel)));
const failures = [];

const PRETTIER = /(^|\/)(\.prettierrc[^/]*|prettier\.config\.[a-z]+)$/;
const FOREIGN_LINTERS = /(^|\/)(\.eslintrc[^/]*|eslint\.config\.[a-z]+|biome\.jsonc?)$/;
for (const rel of files) {
	if (PRETTIER.test(rel) && rel !== '.prettierrc')
		failures.push(`${rel}: Prettier is configured once, in .prettierrc`);
	if (FOREIGN_LINTERS.test(rel))
		failures.push(
			`${rel}: the repository lints through lint-conventions and Prettier, at the root`
		);
	if (
		path.posix.basename(rel) === 'package.json' &&
		Object.hasOwn(JSON.parse(read(rel)), 'prettier')
	)
		failures.push(`${rel}: a prettier key would override .prettierrc for this module`);
}

const base = JSON.parse(read(BASE_REL)).compilerOptions;
const tsconfigs = files.filter((rel) => /(^|\/)tsconfig\.json$/.test(rel));
if (tsconfigs.length === 0) failures.push('no tsconfig.json found: the scan read nothing');
for (const rel of tsconfigs) {
	const config = JSON.parse(read(rel));
	const expected = path.posix.relative(path.posix.dirname(rel), BASE_REL);
	if (config.extends !== expected) failures.push(`${rel}: extends must be « ${expected} »`);
	for (const option of Object.keys(config.compilerOptions || {}))
		if (Object.hasOwn(base, option))
			failures.push(
				`${rel}: ${option} repeats ${BASE_REL}; keep only the options this module changes`
			);
}

const editorconfig = read('.editorconfig');
const prettier = JSON.parse(read('.prettierrc'));
const section = (glob) => {
	const match = new RegExp(
		`^\\[${glob.replace(/[.*{}[\]]/g, '\\$&')}\\]\\n((?:[^[\\n].*\\n?)*)`,
		'm'
	).exec(editorconfig);
	return match ? match[1] : '';
};
if (!/^root = true$/m.test(editorconfig)) failures.push('.editorconfig: root = true');
if (prettier.useTabs !== true || !/^indent_style = tab$/m.test(section('*')))
	failures.push('.editorconfig: [*] indents with tabs, as .prettierrc useTabs');
if (!/^end_of_line = lf$/m.test(section('*')))
	failures.push('.editorconfig: [*] ends lines with LF');
if (!/^indent_style = space$/m.test(section('*.py')))
	failures.push('.editorconfig: Python indents with spaces (ruff)');
if (!/^charset = utf-8-bom$/m.test(section('*.ahk')))
	failures.push('.editorconfig: AutoHotkey keeps its UTF-8 BOM');
const ruffWidth = /^\[tool\.ruff\]\n(?:.*\n)*?line-length = (\d+)$/m.exec(read('pyproject.toml'));
if (!ruffWidth || Number(ruffWidth[1]) !== prettier.printWidth)
	failures.push(
		`pyproject.toml: ruff's line-length must equal .prettierrc printWidth (${prettier.printWidth})`
	);

if (failures.length > 0) {
	for (const failure of failures) console.error(`FAIL ${failure}`);
	process.exit(1);
}
console.log(
	`shared config: ok (${tsconfigs.length} tsconfig(s) extend ${BASE_REL}, one Prettier config, .editorconfig agrees)`
);
