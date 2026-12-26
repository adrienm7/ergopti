// tools/maintainer/new-module.cjs

/**
 * ==============================================================================
 * MODULE: Module Scaffold
 * DESCRIPTION:
 * `npm run new:module -- <group>/<name> "<description>"` creates a module on
 * the universal template (restructure plan section 9.9): module.json,
 * package.json named @ergopti/<name>, README.md from
 * the module-readme.md template, CHANGELOG.md, the public entry
 * (src, common, index.js) and the empty tests/common/{unit,integration,e2e}/
 * folders. <group> is one of the four package groups, `app` for an app, or
 * `<group>/<module>/catalog` for a module's nested catalog package.
 *
 * FEATURES & RATIONALE:
 * 1. The only way a module is born (maintainer decision, 2026-12-18), so the
 *    module gates pass from its first commit.
 * 2. Fail fast: an unknown group, an invalid name, a short description or an
 *    existing folder is refused before any file is written.
 * 3. Pure planning: plan() returns the files, so the gate scaffolds into a
 *    temporary folder and runs the module gates on the result.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const modules = require('../lib/modules/modules.cjs');
const readme = require('../lib/modules/module-readme.cjs');

/** Kept in empty folders, since Git tracks no empty folder. */
const KEEP = '.gitkeep';

/**
 * Resolves the target of a scaffold request.
 * @param {string} target `<group>/<name>`, `app/<name>` or `<group>/<module>/catalog`.
 * @returns {{dir: string, name: string, kind: string}} The module folder, name and kind.
 */
function resolveTarget(target) {
	const parts = String(target || '').split('/');
	const packages = repoPaths.rel('packages');
	let dir;
	if (parts.length === 2 && parts[0] === 'app') dir = `${modules.APPS_DIR}/${parts[1]}`;
	else if (parts.length === 2 || (parts.length === 3 && parts[2] === 'catalog'))
		dir = `${packages}/${parts.join('/')}`;
	else
		throw new Error(
			`target « ${target} »: write <${modules.PACKAGE_GROUPS.join('|')}>/<name>, app/<name> or <group>/<module>/catalog`
		);
	const location = modules.locationOf(dir);
	if (!location) throw new Error(`target « ${target} »: unknown group « ${parts[0]} »`);
	const name = location.kind === 'catalog' ? `${parts[1]}-catalog` : parts[parts.length - 1];
	if (!/^[a-z][a-z0-9]*(-[a-z0-9]+)*$/.test(name))
		throw new Error(`target « ${target} »: a module name is kebab-case`);
	return { dir, name, kind: location.kind };
}

/**
 * Plans the files of a new module.
 * @param {string} target The scaffold target.
 * @param {string} description One English sentence.
 * @returns {{dir: string, name: string, files: Record<string, string>}} The
 * module folder and its files, keyed by repository-relative path.
 */
function plan(target, description) {
	if (typeof description !== 'string' || description.trim().length < 10)
		throw new Error('give the module a description of one sentence (10 characters or more)');
	const { dir, name, kind } = resolveTarget(target);
	const packageName = `${modules.NPM_SCOPE}/${name}`;
	const isCatalog = kind === 'catalog';
	const entry = isCatalog ? 'catalog/common/index.json' : modules.DEFAULT_ENTRY;
	const rootEntry = isCatalog ? 'common/index.json' : entry;
	const test = `npm test --workspace ${packageName}`;
	const manifest = {
		schema: 1,
		name,
		kind,
		description: description.trim(),
		entry: isCatalog ? rootEntry : entry,
		test,
		platforms: Object.fromEntries(modules.DECLARED_PLATFORMS.map((p) => [p, true]))
	};
	const files = {
		[`${dir}/${modules.MODULE_FILE}`]: `${JSON.stringify(manifest, null, '\t')}\n`,
		[`${dir}/package.json`]: `${JSON.stringify(
			{
				name: packageName,
				version: '0.0.0',
				private: true,
				description: description.trim(),
				license: 'MIT',
				type: 'commonjs',
				main: rootEntry,
				scripts: { test: 'node --test --test-reporter=spec' }
			},
			null,
			'\t'
		)}\n`,
		[`${dir}/README.md`]: readme.renderReadme(`${dir}/README.md`, {
			package: packageName,
			description: description.trim(),
			entry: rootEntry,
			test
		}),
		[`${dir}/CHANGELOG.md`]: `<!-- ${dir}/CHANGELOG.md -->\n\n# ${packageName}\n\n## Unreleased\n\n- Created.\n`
	};
	if (isCatalog) files[`${dir}/${rootEntry}`] = '{}\n';
	else {
		files[`${dir}/${entry}`] = [
			`// ${dir}/${entry}`,
			'',
			'/**',
			' * ==============================================================================',
			` * MODULE: ${packageName}`,
			' * DESCRIPTION:',
			` * The public entry of ${packageName}: ${description.trim()}`,
			' * ==============================================================================',
			' */',
			'',
			"'use strict';",
			'',
			'module.exports = Object.freeze({});',
			''
		].join('\n');
		for (const level of ['unit', 'integration', 'e2e'])
			files[`${dir}/tests/common/${level}/${KEEP}`] = '';
	}
	return { dir, name, files };
}

/**
 * Writes a planned module, refusing an existing folder.
 * @param {string} root The repository root.
 * @param {ReturnType<typeof plan>} planned The planned module.
 * @returns {void}
 */
function write(root, planned) {
	const dir = path.join(root, planned.dir);
	if (fs.existsSync(dir)) throw new Error(`${planned.dir} already exists`);
	for (const [rel, text] of Object.entries(planned.files)) {
		const file = path.join(root, rel);
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, text, 'utf8');
	}
}

/**
 * Runs the scaffold from the command line.
 * @returns {void}
 */
function main() {
	const [target, ...words] = process.argv.slice(2);
	const planned = plan(target, words.join(' '));
	write(repoPaths.REPO_ROOT, planned);
	console.log(`created ${planned.dir} (${modules.NPM_SCOPE}/${planned.name}):`);
	for (const rel of Object.keys(planned.files)) console.log(`  ${rel}`);
	console.log(
		'Fill in the README sections and the platforms of module.json, then run npm install (it records the new workspace in package-lock.json) and npm run gen.'
	);
}

if (require.main === module) {
	try {
		main();
	} catch (error) {
		console.error(`new:module: ${error.message}`);
		process.exit(1);
	}
}

module.exports = { resolveTarget, plan, write };
