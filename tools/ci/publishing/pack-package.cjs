// tools/ci/publishing/pack-package.cjs

/**
 * ==============================================================================
 * MODULE: Package Packer
 * DESCRIPTION:
 * Builds the tarball of one repository package exactly as npm receives it. The
 * « Publish packages » workflow uploads this file, and the tarball gate
 * (test-package-tarballs.cjs) installs the same one in an empty folder, so
 * what is tested is what is published.
 *
 * FEATURES & RATIONALE:
 * 1. A stage outside the checkout: the package is copied there with the
 *    repository's LICENSE, which a module root does not hold, and built there,
 *    so no build output ever lands in the tree.
 * 2. Types for every package: a JavaScript entry gets declarations read from
 *    its JSDoc (types/), a TypeScript entry is compiled to JavaScript and
 *    declarations (dist/), because Node refuses TypeScript below node_modules.
 * 3. Two export maps: the repository reads the sources through "exports";
 *    "publishConfig.exports" is what npm receives, and replaces it here.
 * 4. Classic scripts (globals the app's pages load with <script>) become one ES
 *    module, their scripts joined in the order a page loads them. Their data
 *    keeps only what "publishConfig.classicScripts.data.keep" names, so what
 *    may not be redistributed stays out unless someone writes its name there.
 * 5. A package that hands out a file another module owns names it in
 *    "publishConfig.include", so the repository keeps one copy; an included
 *    LICENSE replaces the repository's, for a package under another license.
 *    A path beside the package is relative; one of another part of the
 *    repository starts with an id of the paths manifest, « {lab.ui}/… ».
 * 6. "gitHead" names the commit a tarball was packed from, so any published
 *    version is compared with its sources; the command line refuses a checkout
 *    with changes, whose tarball no commit would reproduce.
 * 7. Data leaves without its indentation, which only who edits it reads: everyone
 *    who installs a package would download it. No key moves and no number changes.
 * 8. A package is prepared when its package.json has a publishConfig. It stays
 *    "private" until the maintainer releases it; packing never changes that.
 *
 * USAGE:
 *     node pack-package.cjs <package folder> <output folder>
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFile } = require('node:child_process');
const { promisify } = require('node:util');
const vm = require('node:vm');
const repoPaths = require('../../lib/repo-paths.cjs');

const execFileAsync = promisify(execFile);

// Never part of a stage: installed dependencies and what only the repository reads.
const LEFT_OUT = new Set(['node_modules', 'tests', 'docs', 'coverage']);

// A README in another language, for the site alone. It leaves here because npm adds every
// README.* of a package's root to its tarball, whatever "files" says.
const TRANSLATED_README = /^README\.[a-z]{2}\.md$/;

// The script and dependency fields that mean nothing to an installer.
const REPOSITORY_FIELDS = ['scripts', 'devDependencies', 'overrides'];

/** Where the declarations of a JavaScript package go, inside the package. */
const TYPES_DIR = 'types';

/** Where a TypeScript package is compiled to, inside the package. */
const DIST_DIR = 'dist';

/** An entry with declarations to write: a script, not a style, a data file or a folder. */
const SCRIPT_ENTRY = /(?<!\.d)\.(js|cjs|mjs|ts)$/;

/**
 * Runs a Node script and rejects with its output when it fails. Asynchronous,
 * so that the gate checks several packages at once.
 * @param {string} script The script's path.
 * @param {string[]} args Its arguments.
 * @param {string} cwd The working directory.
 * @returns {Promise<string>} Its standard output.
 */
async function runNode(script, args, cwd) {
	try {
		return (await execFileAsync(process.execPath, [script, ...args], { cwd })).stdout;
	} catch (error) {
		throw new Error(
			`${path.basename(script)} ${args.join(' ')} failed (${error.code})\n${error.stdout}${error.stderr}`
		);
	}
}

/**
 * Finds the npm that came with this Node, run through Node so that Windows
 * needs no shell.
 * @returns {string} The path of npm-cli.js.
 */
function npmCli() {
	const inPrefix = ['node_modules', 'npm', 'bin', 'npm-cli.js'];
	const bin = path.dirname(fs.realpathSync(process.execPath));
	const candidates = [path.join(bin, ...inPrefix), path.join(bin, '..', 'lib', ...inPrefix)];
	const found = candidates.find((file) => fs.existsSync(file));
	if (!found) throw new Error(`no npm beside Node: looked for ${candidates.join(' and ')}`);
	return found;
}

/**
 * Runs Git in the repository.
 * @param {...string} args Its arguments.
 * @returns {Promise<string>} Its standard output, trimmed.
 */
async function git(...args) {
	return (await execFileAsync('git', args, { cwd: repoPaths.REPO_ROOT })).stdout.trim();
}

/**
 * Lists the files an export map names.
 * @param {unknown} exportsMap A package.json "exports" value.
 * @returns {string[]} The targets, each starting with ..
 */
function exportTargets(exportsMap) {
	if (typeof exportsMap === 'string') return [exportsMap];
	if (!exportsMap || typeof exportsMap !== 'object') return [];
	return Object.values(exportsMap).flatMap(exportTargets);
}

/**
 * Arranges a tarball's files as folders, the form package-tarballs.json keeps
 * them in: a list of src/… would read as paths of the repository.
 * @param {string[]} files Paths inside the tarball.
 * @returns {object} Each folder's content by name; a file's value is true.
 */
function fileTree(files) {
	const tree = {};
	for (const file of files) {
		const folders = file.split('/');
		const name = folders.pop();
		let node = tree;
		for (const folder of folders) node = node[folder] ??= {};
		node[name] = true;
	}
	return tree;
}

/**
 * Keeps the named parts of a data object.
 * @param {object} data The whole data.
 * @param {Record<string, true|string[]>} keep Key to true for the whole value,
 *   or to the ids kept of a list.
 * @returns {object} The kept part, in the order of keep.
 */
function keepData(data, keep) {
	return Object.fromEntries(
		Object.entries(keep).map(([key, wanted]) => {
			if (!(key in data)) throw new Error(`the data has no « ${key} »`);
			if (wanted === true) return [key, data[key]];
			const kept = wanted.map((id) => {
				const item = data[key].find((candidate) => candidate.id === id);
				if (!item) throw new Error(`« ${key} » of the data has no « ${id} »`);
				return item;
			});
			return [key, kept];
		})
	);
}

/**
 * Joins classic scripts into one ES module. Its named exports are the members of
 * their global, or the globals themselves under the names « globals » gives them.
 * A CommonJS script among them (a vendored library) names in « commonjs » the global
 * its exports become, and keeps its other names to itself.
 * @param {string} stage The staged package.
 * @param {{scripts: string[], global?: string, globals?: Record<string, string>,
 *   commonjs?: Record<string, string>, data?: {script: string, global: string,
 *   keep: Record<string, true|string[]>}}} classic What publishConfig declares.
 * @returns {string} The module's path inside the package.
 */
function joinClassicScripts(stage, { scripts, global: name, globals, commonjs = {}, data }) {
	const read = (rel) => {
		const text = fs.readFileSync(path.join(stage, rel), 'utf8');
		const as = commonjs[rel];
		return as
			? `var ${as} = (function () {\nconst exports = {};\n${text}\nreturn exports;\n})();\n`
			: text;
	};
	const context = vm.createContext({});
	const parts = scripts.map(read);
	if (data) {
		vm.runInContext(read(data.script), context);
		const kept = keepData(vm.runInContext(data.global, context), data.keep);
		parts.unshift(`const ${data.global} = ${JSON.stringify(kept)};\n`);
	}
	const probe = vm.createContext({});
	vm.runInContext(parts.join('\n'), probe);
	for (const one of name ? [name] : Object.values(globals))
		if (vm.runInContext(`typeof ${one}`, probe) !== 'object')
			throw new Error(`the scripts define no ${one}`);
	const exported = name
		? `const { ${vm.runInContext(`Object.keys(${name})`, probe).join(', ')} } = ${name}`
		: `{ ${Object.entries(globals)
				.map(([as, one]) => `${one} as ${as}`)
				.join(', ')} }`;
	const entry = `${DIST_DIR}/index.mjs`;
	fs.mkdirSync(path.join(stage, DIST_DIR), { recursive: true });
	fs.writeFileSync(path.join(stage, entry), `${parts.join('\n')}\nexport ${exported};\n`);
	return entry;
}

/**
 * Compiles the stage: declarations for a JavaScript entry (beside a joined
 * one), JavaScript and declarations for a TypeScript one.
 * @param {string} stage The staged package.
 * @param {string[]} entries The entries to compile, relative to the package, the
 *   main one first: it says how all of them are compiled.
 * @returns {Promise<void>}
 */
async function compile(stage, entries) {
	const [entry] = entries;
	const typescript = entry.endsWith('.ts');
	const joined = entry.startsWith(`${DIST_DIR}/`);
	const root = typescript || joined ? path.posix.dirname(entry) : '.';
	const tsc = require.resolve('typescript/bin/tsc');
	const common = '--target ES2022 --module NodeNext --lib ES2022,DOM --skipLibCheck';
	const run = (options) =>
		runNode(tsc, [...entries, '--ignoreConfig', ...`${common} ${options}`.split(' ')], stage);
	const declarations = '--declaration --emitDeclarationOnly';
	if (typescript) {
		// A source names a neighbor « .ts », so Node runs it unbuilt.
		const strict = `--strict --rewriteRelativeImportExtensions --rootDir ${root} --outDir ${DIST_DIR}`;
		// The declarations carry the documentation; the scripts need not repeat it.
		// The caller removes the stage on a failure: no build may still write in it then.
		const builds = await Promise.allSettled([
			run(`${strict} ${declarations}`),
			run(`${strict} --removeComments`)
		]);
		const failed = builds.find(({ status }) => status === 'rejected');
		if (failed) throw failed.reason;
	} else {
		await run(
			`--allowJs ${declarations} --rootDir ${root} --outDir ${joined ? DIST_DIR : TYPES_DIR}`
		);
	}
	if (!typescript) return;
	// tsc leaves the components and their hand-written declarations behind.
	for (const name of fs.readdirSync(path.join(stage, root)))
		if (/\.svelte(\.d\.ts)?$/.test(name))
			fs.copyFileSync(path.join(stage, root, name), path.join(stage, DIST_DIR, name));
}

/**
 * The scripts of a package to compile: those npm's users load, or the TypeScript sources of
 * the repository's entries, since npm's then name files that do not exist yet.
 * @param {string} stage The staged package.
 * @param {object} pkg The repository's package.json.
 * @returns {string[]} Paths inside the package, the main one first.
 */
function scriptEntries(stage, pkg) {
	const scripts = (exportsMap) =>
		exportTargets(exportsMap)
			.filter((target) => SCRIPT_ENTRY.test(target) && fs.existsSync(path.join(stage, target)))
			.map((target) => target.replace(/^\.\//, ''));
	const published = scripts(pkg.publishConfig.exports);
	return published.length ? published : scripts(pkg.exports);
}

/** The tree packages are packed from, unless a caller has another. */
const CHECKOUT = Object.freeze({ root: repoPaths.REPO_ROOT, places: repoPaths.ids });

/**
 * Finds a file « publishConfig.include » names.
 * @param {string} dir The package's folder.
 * @param {string} owned A path relative to it, or « {id}/… » of the paths manifest.
 * @param {{root: string, places: Record<string, string>}} tree The tree it lies in.
 * @returns {string} Its absolute path.
 */
function ownedFile(dir, owned, { root, places }) {
	const match = /^\{([^}]+)\}\/(.+)$/.exec(owned);
	if (!match) return path.join(dir, owned);
	if (!places[match[1]]) throw new Error(`publishConfig.include: unknown id « ${match[1]} »`);
	return path.join(root, places[match[1]], match[2]);
}

/**
 * Takes the spaces between the values of a JSON text away, and leaves each value as it is written.
 * @param {string} text Valid JSON.
 * @returns {string} The same values, in the same order.
 */
function compactJson(text) {
	JSON.parse(text);
	return text.replace(/("(?:\\.|[^"\\])*")|\s+/g, (_, string) => string ?? '');
}

/**
 * Compacts the data of a stage; package.json is written on its own, and a tsconfig only serves the build.
 * @param {string} stage The staged package.
 */
function compactData(stage) {
	for (const entry of fs.readdirSync(stage, { recursive: true, withFileTypes: true })) {
		const file = path.join(entry.parentPath, entry.name);
		const isBuild = file === path.join(stage, 'package.json') || entry.name.startsWith('tsconfig');
		if (!entry.isFile() || !entry.name.endsWith('.json') || isBuild) continue;
		fs.writeFileSync(file, compactJson(fs.readFileSync(file, 'utf8')));
	}
}

/**
 * Rewrites the staged package.json into the one npm receives.
 * @param {object} pkg The repository's package.json.
 * @returns {object} The published one.
 */
function publishedManifest(pkg) {
	const { exports: publicExports, classicScripts, include, ...publishConfig } = pkg.publishConfig;
	const published = { ...pkg, exports: publicExports, publishConfig };
	// The repository's entry may be a driver's; an installer reads "exports" alone.
	delete published.main;
	if (classicScripts) published.type = 'module';
	for (const field of REPOSITORY_FIELDS) delete published[field];
	return published;
}

/**
 * Packs one prepared package.
 * @param {string} dir The package's folder.
 * @param {string} outDir An existing folder that receives the tarball.
 * @param {{license?: string, tree?: {root: string, places: Record<string, string>}}} [options]
 *   The license file, and the tree the package lies in with the folder of each id of its
 *   paths manifest; the repository's by default.
 * @returns {Promise<{name: string, version: string, file: string, files: string[], bytes: number}>}
 *   The tarball, the paths it holds (sorted) and its size.
 */
async function packPackage(
	dir,
	outDir,
	{ license = path.join(repoPaths.REPO_ROOT, 'LICENSE'), tree = CHECKOUT } = {}
) {
	const pkg = JSON.parse(fs.readFileSync(path.join(dir, 'package.json'), 'utf8'));
	if (!pkg.publishConfig || !pkg.publishConfig.exports)
		throw new Error(`${pkg.name}: not prepared, its package.json has no publishConfig.exports`);
	const { classicScripts } = pkg.publishConfig;
	const stage = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-pack-'));
	try {
		fs.cpSync(dir, stage, {
			recursive: true,
			filter: (source) => {
				const name = path.relative(dir, source);
				return !LEFT_OUT.has(name) && !TRANSLATED_README.test(name);
			}
		});
		fs.copyFileSync(license, path.join(stage, 'LICENSE'));
		for (const [target, owned] of Object.entries(pkg.publishConfig.include ?? {})) {
			fs.mkdirSync(path.dirname(path.join(stage, target)), { recursive: true });
			fs.copyFileSync(ownedFile(dir, owned, tree), path.join(stage, target));
		}
		const entries = classicScripts
			? [joinClassicScripts(stage, classicScripts)]
			: scriptEntries(stage, pkg);
		if (!entries.length) throw new Error(`${pkg.name}: "exports" names no entry`);
		await compile(stage, entries);
		compactData(stage);
		const published = { ...publishedManifest(pkg), gitHead: await git('rev-parse', 'HEAD') };
		fs.writeFileSync(
			path.join(stage, 'package.json'),
			`${JSON.stringify(published, null, '\t')}\n`
		);
		const missing = exportTargets(published.exports).filter(
			(target) => !target.includes('*') && !fs.existsSync(path.join(stage, target))
		);
		if (missing.length) throw new Error(`${pkg.name}: exports name no file: ${missing.join(', ')}`);
		const args = ['pack', '--json', '--ignore-scripts', '--pack-destination', path.resolve(outDir)];
		const [packed] = JSON.parse(await runNode(npmCli(), args, stage));
		return {
			name: pkg.name,
			version: pkg.version,
			file: path.join(path.resolve(outDir), packed.filename),
			files: packed.files.map((file) => file.path).sort(),
			bytes: packed.size
		};
	} finally {
		fs.rmSync(stage, { recursive: true, force: true });
	}
}

if (require.main === module) {
	const [dir, outDir, ...rest] = process.argv.slice(2);
	if (!dir || !outDir || rest.length) {
		process.stderr.write('usage: pack-package.cjs <package folder> <output folder>\n');
		process.exit(2);
	}
	const pack = async () => {
		const changes = await git('status', '--porcelain');
		if (changes) throw new Error(`commit or discard these changes first:\n${changes}`);
		fs.mkdirSync(outDir, { recursive: true });
		return packPackage(path.resolve(dir), outDir);
	};
	pack().then(
		({ file }) => process.stdout.write(`${file}\n`),
		(error) => {
			process.stderr.write(`pack-package: ${error.message}\n`);
			process.exitCode = 1;
		}
	);
}

module.exports = Object.freeze({
	TYPES_DIR,
	DIST_DIR,
	runNode,
	npmCli,
	exportTargets,
	fileTree,
	ownedFile,
	packPackage
});
