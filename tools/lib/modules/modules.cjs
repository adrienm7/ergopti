// tools/lib/modules/modules.cjs

/**
 * ==============================================================================
 * MODULE: Module Registry
 * DESCRIPTION:
 * Finds every module.json of the repository, validates each one against
 * manifest/module.schema.json and returns the module registry: the one list
 * of apps and packages (restructure plan section 9.9). The commit scopes,
 * the WHERE.md map, the structure gate and the scaffold all read this registry,
 * so no module list is ever kept by hand.
 *
 * FEATURES & RATIONALE:
 * 1. Schema as the single source: the validator interprets the subset of JSON
 *    Schema the schema file uses, so editors and this loader read one file.
 * 2. Location rules: an app lives at apps/<name>, a package at
 *    packages/<group>/<name> with one of the four groups, a catalog at
 *    <module>/catalog named <module>-catalog, a package's own engine for the
 *    browser at <package>/web named <package>-web; the folder name is the name.
 * 3. Fail fast: an invalid manifest, a duplicate name, a missing entry,
 *    README or package.json throws with every problem listed, never skipped.
 * 4. Pure core: validateModules() takes file contents, so the gate's
 *    self-tests feed it planted manifests without touching the tree.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../repo-paths.cjs');
const { gitPaths } = require('../host/git-paths.cjs');

/** The manifest file name every module folder holds. */
const MODULE_FILE = 'module.json';

/** The schema every module.json follows, beside the paths manifest. */
const SCHEMA_REL = path.posix.join(
	path.posix.dirname(repoPaths.MANIFEST_REL),
	'module.schema.json'
);

/** The folder holding the apps (restructure plan section 9.1). */
const APPS_DIR = 'apps';

/** The package groups (restructure plan section 9.1; core holds the shared Rust core, 2026-12-27). */
const PACKAGE_GROUPS = Object.freeze(['analysis', 'core', 'features', 'layout', 'services']);
/** The folder of a package that may hold a package of its own: its engine for the browser. */
const NESTED_WEB = 'web';

/** The npm scope of every published module. */
const NPM_SCOPE = '@ergopti';

/** The public entry the scaffold gives a code module: what all platforms share. */
const DEFAULT_ENTRY = ['src', 'common', 'index.js'].join('/');

/** The platforms every module declares its parity for, in display order. */
const DECLARED_PLATFORMS = Object.freeze(['windows', 'macos', 'linux', 'web']);

/**
 * Every platform a module may hold code for. The phone keyboard takes few modules, so only
 * those that run on Android name it in their module.json.
 */
const PLATFORMS = Object.freeze([...DECLARED_PLATFORMS, 'android', 'ios']);

// ---------------------------------------------------------------------------
// Schema subset validator
// ---------------------------------------------------------------------------

/**
 * Resolves a local `$ref` such as `#/$defs/support`.
 * @param {object} root The whole schema.
 * @param {string} ref The reference.
 * @returns {object} The referenced sub-schema.
 */
function resolveRef(root, ref) {
	if (!ref.startsWith('#/')) throw new Error(`${SCHEMA_REL}: unsupported $ref « ${ref} »`);
	let node = root;
	for (const key of ref.slice(2).split('/')) {
		node = node[key];
		if (node === undefined) throw new Error(`${SCHEMA_REL}: unresolved $ref « ${ref} »`);
	}
	return node;
}

/**
 * Names the JSON type of a value as JSON Schema does.
 * @param {unknown} value Any parsed JSON value.
 * @returns {string} One of object, array, string, integer, number, boolean, null.
 */
function jsonType(value) {
	if (value === null) return 'null';
	if (Array.isArray(value)) return 'array';
	if (Number.isInteger(value)) return 'integer';
	return typeof value;
}

/** The keywords the validator understands; any other one in the schema throws. */
const KNOWN_KEYWORDS = new Set([
	'$schema',
	'$comment',
	'$defs',
	'$ref',
	'title',
	'description',
	'type',
	'const',
	'enum',
	'pattern',
	'minLength',
	'minItems',
	'required',
	'properties',
	'additionalProperties',
	'items',
	'oneOf'
]);

/**
 * Validates a value against a schema node, collecting every violation.
 * @param {unknown} value The value to check.
 * @param {object} node The schema node.
 * @param {object} root The whole schema, for $ref.
 * @param {string} where JSON pointer of the value, for messages.
 * @param {string[]} errors Collected violations.
 * @returns {void}
 */
function validateNode(value, node, root, where, errors) {
	for (const key of Object.keys(node))
		if (!KNOWN_KEYWORDS.has(key)) throw new Error(`${SCHEMA_REL}: unsupported keyword « ${key} »`);
	if (node.$ref) return validateNode(value, resolveRef(root, node.$ref), root, where, errors);
	if (node.oneOf) {
		const matching = node.oneOf.filter((option) => {
			const sub = [];
			validateNode(value, option, root, where, sub);
			return sub.length === 0;
		});
		if (matching.length !== 1)
			errors.push(`${where}: matches ${matching.length} of the allowed forms`);
		return;
	}
	if (Object.hasOwn(node, 'const') && value !== node.const)
		errors.push(`${where}: must be ${JSON.stringify(node.const)}`);
	if (node.enum && !node.enum.includes(value))
		errors.push(`${where}: must be one of ${node.enum.join(', ')}`);
	if (node.type) {
		const actual = jsonType(value);
		if (actual !== node.type && !(node.type === 'number' && actual === 'integer')) {
			errors.push(`${where}: must be of type ${node.type}`);
			return;
		}
	}
	if (typeof value === 'string') {
		if (node.minLength !== undefined && value.length < node.minLength)
			errors.push(`${where}: must hold at least ${node.minLength} characters`);
		if (node.pattern && !new RegExp(node.pattern, 'u').test(value))
			errors.push(`${where}: must match ${node.pattern}`);
	}
	if (Array.isArray(value) && node.minItems !== undefined && value.length < node.minItems)
		errors.push(`${where}: must hold at least ${node.minItems} items`);
	if (Array.isArray(value) && node.items)
		value.forEach((item, i) => validateNode(item, node.items, root, `${where}/${i}`, errors));
	if (jsonType(value) === 'object') {
		for (const key of node.required || [])
			if (!Object.hasOwn(value, key)) errors.push(`${where}: missing « ${key} »`);
		const properties = node.properties || {};
		for (const [key, child] of Object.entries(value)) {
			if (Object.hasOwn(properties, key))
				validateNode(child, properties[key], root, `${where}/${key}`, errors);
			else if (node.additionalProperties === false) errors.push(`${where}: unknown key « ${key} »`);
		}
	}
}

/**
 * Validates one parsed module.json against the schema.
 * @param {unknown} manifest The parsed file.
 * @param {object} schema The parsed schema.
 * @returns {string[]} Every violation, empty when valid.
 */
function validateManifest(manifest, schema) {
	const errors = [];
	validateNode(manifest, schema, schema, '', errors);
	return errors.map((e) => (e.startsWith(':') ? `(root)${e}` : e));
}

// ---------------------------------------------------------------------------
// Registry
// ---------------------------------------------------------------------------

/**
 * Derives the kind and group a module folder's location implies.
 * @param {string} dir Repository-relative POSIX folder of the module.
 * @returns {{kind: string, group: string | null, parent: string | null} | null}
 * The implied location, or null for a folder outside every module location.
 */
function locationOf(dir) {
	const parts = dir.split('/');
	const packages = repoPaths.rel('packages');
	// The path manifest may move the application, which stays the one it names.
	const isApplication = dir === repoPaths.rel(repoPaths.APP_ID);
	if (isApplication || (parts.length === 2 && parts[0] === APPS_DIR))
		return { kind: 'app', group: null, parent: null };
	if (parts.length === 3 && parts[0] === packages && PACKAGE_GROUPS.includes(parts[1]))
		return { kind: 'package', group: parts[1], parent: null };
	if (parts[parts.length - 1] === 'catalog') {
		const parentDir = parts.slice(0, -1).join('/');
		const parent = locationOf(parentDir);
		if (parent && parent.kind !== 'catalog')
			return { kind: 'catalog', group: parent.group, parent: parentDir };
	}
	// A feature's engine for the browser, published apart from the feature itself.
	if (parts.at(-1) === NESTED_WEB) {
		const parentDir = parts.slice(0, -1).join('/');
		const parent = locationOf(parentDir);
		if (parent?.kind === 'package' && parent.parent === null)
			return { kind: 'package', group: parent.group, parent: parentDir };
	}
	return null;
}

/**
 * The paths a manifest names inside its module that no file bears out.
 * @param {{where?: {path: string}[], programs?: string[]}} manifest
 * @param {string} dir The module's folder.
 * @param {Set<string>} files Every repository file.
 * @returns {string[]} One message per missing path.
 */
function missingPaths({ where = [], programs = [] }, dir, files) {
	const holds = (at) =>
		[...files].some((f) => f === `${dir}/${at}` || f.startsWith(`${dir}/${at}/`));
	return [
		...where.map(({ path: at }) => ['where path', at]),
		...programs.map((at) => ['program', at])
	]
		.filter(([, at]) => !holds(at))
		.map(([what, at]) => `${what} « ${at} » does not exist`);
}

/**
 * What is wrong with the files a manifest says its systems start.
 * @param {{kind: string, starts?: Record<string, string>}} manifest
 * @param {string} dir The module's folder.
 * @param {Set<string>} files Every repository file.
 * @returns {string[]} One message per refused file.
 */
function wrongStarts({ kind, starts = {} }, dir, files) {
	const named = Object.entries(starts);
	if (named.length && kind !== 'app') return ['only an application has « starts »'];
	return named
		.filter(([side, at]) => at.split('/')[1] !== side || !files.has(`${dir}/${at}`))
		.map(([side, at]) => `${side} starts « ${at} », which is no file of its own folder`);
}

/**
 * Validates every module from its files and returns the registry.
 * @param {{dir: string, manifest: string, files: Set<string>}[]} sources One
 * entry per module.json: its folder, raw text, and the repository-relative
 * files that exist (to check the entry, README and package.json).
 * @param {{schema: object, readPackage: (rel: string) => string | null}} io
 * The parsed schema and a reader returning a package.json text or null.
 * @returns {{name: string, dir: string, kind: string, group: string | null,
 * parent: string | null, packageName: string, description: string,
 * entry: string, starts: Record<string, string>, test: string, platforms: Record<string, true | string>,
 * where: {task: string, path: string}[]}[]} Modules sorted by name.
 */
function validateModules(sources, io) {
	const problems = [];
	const modules = [];
	const names = new Map();
	for (const { dir, manifest: text, files } of sources) {
		const label = `${dir}/${MODULE_FILE}`;
		let manifest;
		try {
			manifest = JSON.parse(text);
		} catch (error) {
			problems.push(`${label}: invalid JSON (${error.message})`);
			continue;
		}
		const errors = validateManifest(manifest, io.schema);
		if (errors.length) {
			for (const e of errors) problems.push(`${label}: ${e}`);
			continue;
		}
		const location = locationOf(dir);
		const folder = dir.split('/').pop();
		if (!location) {
			problems.push(
				`${label}: a module lives at ${APPS_DIR}/<name>, ${repoPaths.rel('packages')}/<${PACKAGE_GROUPS.join('|')}>/<name>, <module>/catalog or <package>/${NESTED_WEB}`
			);
			continue;
		}
		if (manifest.kind !== location.kind)
			problems.push(
				`${label}: kind « ${manifest.kind} » but its folder makes it « ${location.kind} »`
			);
		const expectedName =
			location.parent === null ? folder : `${location.parent.split('/').pop()}-${folder}`;
		if (manifest.name !== expectedName)
			problems.push(`${label}: name « ${manifest.name} » must be « ${expectedName} »`);
		if (names.has(manifest.name))
			problems.push(
				`${label}: name « ${manifest.name} » is also declared by ${names.get(manifest.name)}`
			);
		names.set(manifest.name, label);
		if (!files.has(`${dir}/${manifest.entry}`))
			problems.push(`${label}: entry « ${manifest.entry} » does not exist`);
		if (!files.has(`${dir}/README.md`)) problems.push(`${label}: the module has no README.md`);
		const packageName = `${NPM_SCOPE}/${manifest.name}`;
		const packageText = io.readPackage(`${dir}/package.json`);
		if (packageText === null) problems.push(`${label}: the module has no package.json`);
		else {
			let pkg = null;
			try {
				pkg = JSON.parse(packageText);
			} catch (error) {
				problems.push(`${dir}/package.json: invalid JSON (${error.message})`);
			}
			if (pkg && pkg.name !== packageName)
				problems.push(`${dir}/package.json: name « ${pkg.name} » must be « ${packageName} »`);
		}
		const refused = [...missingPaths(manifest, dir, files), ...wrongStarts(manifest, dir, files)];
		problems.push(...refused.map((text) => `${label}: ${text}`));
		modules.push({
			name: manifest.name,
			dir,
			kind: manifest.kind,
			group: location.group,
			parent: location.parent,
			packageName,
			description: manifest.description,
			entry: manifest.entry,
			test: manifest.test,
			platforms: manifest.platforms,
			programs: manifest.programs || [],
			starts: manifest.starts || {},
			where: manifest.where || []
		});
	}
	if (problems.length) throw new Error(`invalid module manifests:\n  ${problems.join('\n  ')}`);
	return modules.sort((a, b) => (a.name < b.name ? -1 : 1));
}

/**
 * Lists the repository's files, tracked and not ignored, as POSIX paths.
 * @param {string} root The repository root.
 * @returns {string[]} Repository-relative paths.
 */
function repositoryFiles(root) {
	// Git lists a deleted tracked file as cached; asking Git for the deletions
	// costs one call where a per-file stat took seconds on Windows.
	const deleted = new Set(gitPaths(root, ['ls-files', '-z', '--deleted']));
	return gitPaths(root, ['ls-files', '-z', '--cached', '--others', '--exclude-standard']).filter(
		(f) => !deleted.has(f)
	);
}

/**
 * Loads and validates every module.json of a repository checkout.
 * @param {string} [root] The repository root; the current checkout by default.
 * @param {string[]} [files] Its files, when the caller already listed them.
 * @returns {ReturnType<typeof validateModules>} The module registry.
 */
function loadModules(root = repoPaths.REPO_ROOT, files = repositoryFiles(root)) {
	const fileSet = new Set(files);
	const schema = JSON.parse(fs.readFileSync(path.join(root, SCHEMA_REL), 'utf8'));
	const sources = files
		.filter((f) => path.posix.basename(f) === MODULE_FILE)
		.map((f) => ({
			dir: path.posix.dirname(f),
			manifest: fs.readFileSync(path.join(root, f), 'utf8'),
			files: fileSet
		}));
	return validateModules(sources, {
		schema,
		readPackage: (rel) => (fileSet.has(rel) ? fs.readFileSync(path.join(root, rel), 'utf8') : null)
	});
}

module.exports = Object.freeze({
	MODULE_FILE,
	SCHEMA_REL,
	APPS_DIR,
	PACKAGE_GROUPS,
	NESTED_WEB,
	NPM_SCOPE,
	DEFAULT_ENTRY,
	DECLARED_PLATFORMS,
	PLATFORMS,
	validateManifest,
	validateModules,
	locationOf,
	repositoryFiles,
	loadModules
});
