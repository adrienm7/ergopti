// tools/ci/runner/paths-env.cjs

/**
 * ==============================================================================
 * MODULE: CI Paths Environment
 * DESCRIPTION:
 * Prints every root and anchor of manifest/paths.json as P_<ID>=<path> and
 * every current product name as PRODUCT_<PRODUCT>_<FIELD>=<value>, one per
 * line. The repo-paths action writes them to a job's environment, whose later
 * steps use ${{ env.P_ERGOPTIA_WINDOWS }} instead of a literal folder.
 * ==============================================================================
 */

'use strict';

const { ids, rel } = require('../../lib/repo-paths.cjs');
const products = require('../../lib/product/products.cjs');
const { upperName } = require('../../lib/path-literals/names.cjs');

/**
 * The environment lines of the path ids and the current product names.
 * @param {Record<string, string>} paths Each path id and its folder.
 * @param {object} naming The product manifest.
 * @returns {string} One NAME=value per line, newline-terminated.
 */
function environmentLines(paths, naming) {
	const lines = Object.entries(paths).map(([id, value]) => `P_${upperName(id)}=${value}`);
	lines.push(`PRODUCT_REVERSE_DNS=${naming.reverse_dns.current}`);
	for (const [id, product] of Object.entries(naming.products))
		for (const [field, value] of Object.entries(product.current))
			lines.push(`PRODUCT_${upperName(id)}_${upperName(field)}=${value}`);
	return `${lines.join('\n')}\n`;
}

/**
 * A text with each variable a form finds replaced by its folder; an unknown one is refused.
 * @param {string} text The text.
 * @param {RegExp} form Finds a variable, its name in the first group.
 * @param {Record<string, string>} paths Each path id and its folder.
 * @param {(folder: string, ...groups: string[]) => string} [spell] What stands in its place.
 * @returns {string}
 */
function expandForm(text, form, paths, spell = (folder) => folder) {
	const values = new Map(Object.entries(paths).map(([id, value]) => [`P_${upperName(id)}`, value]));
	return text.replace(form, (_, name, ...groups) => {
		if (!values.has(name)) throw new Error(`${name} names no path id`);
		return spell(values.get(name), ...groups);
	});
}

/**
 * A shell script with the variables of the generated table read, for a tool
 * that replays what the script does with the repository's files.
 * @param {string} text The shell text.
 * @param {Record<string, string>} [paths] Each path id and its folder.
 * @returns {string}
 */
const expandShell = (text, paths = ids) => expandForm(text, /\$\{(P_[A-Z0-9_]+)\}/g, paths);

/** A folder in a PowerShell text, with the separator of Windows. */
const IN_POWERSHELL = /\$\(\$env:(P_[A-Z0-9_]+)\.Replace\('\/', '\\'\)\)/g;
/** A folder at the start of a text inside an expression, as the codemod writes it. */
const IN_EXPRESSION = /format\('\{0\}(?=[^']*', env\.(P_[A-Z0-9_]+)\))([^'{}]*)', env\.\1\)/g;

/**
 * A workflow text with its path expressions read, as GitHub reads them before a
 * step runs: what a check of the commands of a workflow compares.
 * @param {string} text The YAML of a workflow or an action.
 * @param {Record<string, string>} [paths] Each path id and its folder.
 * @returns {string}
 */
const expandEnvironment = (text, paths = ids) =>
	expandForm(
		expandForm(
			expandForm(text, IN_POWERSHELL, paths, (folder) => folder.replaceAll('/', '\\')),
			IN_EXPRESSION,
			paths,
			(folder, rest) => `'${folder}${rest}'`
		),
		/\$\{\{ env\.(P_[A-Z0-9_]+) \}\}/g,
		paths
	);

// The one step that gives a job its paths, as the codemod writes it.
const PATHS_STEP = new RegExp(
	`^( *)- name: Read the repository paths\\n\\1  uses: \\./${rel('github', 'actions/repo-paths')}\\n(?: *\\n)?`,
	'gm'
);

/** A workflow or an action without the step that gives its paths. */
const withoutPathsStep = (text) => text.replace(PATHS_STEP, '');

/**
 * A workflow or an action as its commands run: its paths read, and without the
 * step that gives them. What a job does is the same whether it spells a folder
 * or names it, so a contract on its steps compares this text.
 * @param {string} text The YAML of a workflow or an action.
 * @returns {string}
 */
const asRun = (text) => expandEnvironment(withoutPathsStep(text));

if (require.main === module) process.stdout.write(environmentLines(ids, products.manifest));

module.exports = { asRun, environmentLines, expandEnvironment, expandShell, withoutPathsStep };
