// tools/maintainer/move-to-package.cjs

/**
 * ==============================================================================
 * MODULE: Package Move
 * DESCRIPTION:
 * Moves a feature of the app tree into its package and leaves
 * a module mount at each old folder (restructure plan section 9.12), from a
 * prepared folder that holds the move as data:
 *   move.json   the path id and the folders to move; for a new package also its
 *               folder and the module.json fields it declares, `internal`,
 *               the reason of a module nothing compares with, and `edits`, the
 *               replacements in the files that name a moved one by its place in
 *               the repository (a generator, a test), applied after the move;
 *               `formats` adds to the register entry of a catalogue file, such
 *               as `data_keys`, and `needs` names the package another branch must bring first;
 *   README.md   a new package's README;
 *   README.fr.md  its French page, whose prints are written here;
 *   competitors.json  for a user-facing package (manifest/competitors.schema.json),
 *               and competitors.fr.json;
 * The move is prepared while branches still edit the feature, then applied to
 * the dev of the day in minutes. move-folder.cjs moves a folder whose readers
 * follow; this tool moves code whose readers keep the old path.
 *
 * FEATURES & RATIONALE:
 * 1. Mechanical: the moved files are byte-identical; everything written besides
 *    is derived from move.json, so the same prepared move gives the same
 *    result on any later dev.
 * 2. Complete: a file under a moved folder that no rule takes stops the move,
 *    so a file a branch added since the preparation is never left behind.
 * 3. One commit: the tree is whole only once the mounts are written, and
 *    `git log --follow` crosses the move without a separate rename commit.
 * 4. Fail fast before any write: an unknown path id, a dirty source, an
 *    existing package or two files landing on one path.
 *
 * MOVE RULES (move.json `moves`): { from, to, only?, except?, generated? }. `from` is a
 * folder or a file of the app tree, `to` its place inside the package, whose
 * code folder is written {src}; `only`
 * and `except` are globs relative to `from` that split a mixed folder, whose
 * parts are then mounted back merged. A `generated` rule takes files a generator
 * writes: each gets its own mount, copied after the generators have run.
 *
 * USAGE:
 *   node move-to-package.cjs <prepared folder>            # dry run
 *   node move-to-package.cjs <prepared folder> --apply
 *
 * --apply stages exactly what it wrote and commits nothing.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const toml = require('smol-toml');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const modules = require('../lib/modules/modules.cjs');
const { globToRegExp } = require('../lib/quality/literal-ratchet.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const identifiers = require('../lib/product/identifiers.cjs');
const { MANIFEST_REL: PRODUCTS_REL } = require('../lib/product/products.cjs');
const { mountList } = require('../build/build-module-mounts.cjs');
const { allOutputs } = require('../build/generators.cjs');
const { npmCli } = require('../ci/publishing/pack-package.cjs');
const {
	assignFiles,
	declareInternal,
	editText,
	mountsOf,
	takenBy,
	ignoreMounts,
	rewriteProse,
	repointLinks,
	repointQuoted,
	rekey,
	refuseIgnored,
	refuseStrangers,
	refuseWritten,
	offerModule,
	registerFormats,
	withoutMounted
} = require('../lib/modules/package-move.cjs');
const { readmeParts } = require('../lib/site/site-content.cjs');
const { GENERATED, stampReadme } = require('../lib/modules/readme-translation.cjs');
const { README_BEGIN, README_END } = require('../lib/site/competitors/competitors-readme.cjs');

const ROOT = repoPaths.REPO_ROOT;
const MOVE_FILE = 'move.json';
const IGNORE_FILE = '.prettierignore';
const README_FILE = 'README.md';
const FRENCH_README = 'README.fr.md';
const COMPETITORS_FILE = 'competitors.json';
/** The ratchets that count paths and names: a move lowers them, never raises them. */
const RATCHETS = Object.freeze(['test-repo-path-literals.cjs', 'test-product-name-literals.cjs']);
/** The package's code folder, written {src} in move.json. */
const CODE_DIR = 'src';
/** Counted where the application holds the file, its mount, so a move leaves it alone. */
const MOUNT_BASELINE = 'baselines/hex-literal-baseline.json';
/** The issue form a contributor names a module in. */
const CONTRIBUTOR_FORM = Object.freeze(['ISSUE_TEMPLATE', 'contributor_task.yml']);
/** The register of versioned formats, the shapes recorded for it and its gate. */
const FORMATS_REL = 'manifest/formats.json';
const SHAPES_REL = 'manifest/format-shapes.json';
const FORMATS_GATE = repoPaths.abs('tools.test', 'test-format-versions.cjs');
/** Where the repository's owner and name are written, and the branch links read. */
const REPOSITORY_FILE = Object.freeze(['updater', 'data', 'defaults.json']);
const DEV_BRANCH = 'dev';
/** Prepared files copied to the package root when present. */
const OPTIONAL_FILES = Object.freeze(['README.fr.md', 'competitors.json', 'competitors.fr.json']);

/**
 * Reads and checks a prepared move.
 * @param {string} folder The prepared folder.
 * @returns {object} The parsed move, its expanded rules and package folder.
 */
function readMove(folder) {
	const text = fs.readFileSync(path.join(folder, MOVE_FILE), 'utf8');
	const move = JSON.parse(text.replaceAll('{src}', CODE_DIR));
	for (const key of ['id', 'moves'])
		if (!move[key]) throw new Error(`${MOVE_FILE}: missing "${key}".`);
	const known = repoPaths.resolveIds(repoPaths.manifest)[move.id];
	if (move.module && !move.dir) throw new Error(`${MOVE_FILE}: a new module needs its "dir".`);
	if (move.dir && known) throw new Error(`"${move.id}" is a path id already.`);
	if (!move.dir && !known) throw new Error(`"${move.id}" is no path id: give its "dir".`);
	const dir = known ?? repoPaths.expand(move.dir);
	const rules = move.moves.map((rule) => ({ ...rule, from: repoPaths.expand(rule.from) }));
	if (move.dir && !move.module && !fs.existsSync(path.join(ROOT, dir)))
		throw new Error(`${dir} does not exist: describe its "module".`);
	return { ...move, dirTemplate: move.dir, dir, rules };
}

/**
 * Runs a command in the repository and stops on its failure.
 * @param {string} command The program.
 * @param {string[]} args Its arguments.
 * @returns {string} Its output.
 */
function run(command, args) {
	const done = spawnSync(command, args, {
		cwd: ROOT,
		encoding: 'utf8',
		maxBuffer: 64 * 1024 * 1024
	});
	if (done.error) throw done.error;
	if (done.status !== 0)
		throw new Error(
			`${command} ${args.slice(0, 3).join(' ')} failed:\n${done.stdout}${done.stderr}`
		);
	return done.stdout;
}

/**
 * Writes JSON with the repository's indentation.
 * @param {string} rel Repository-relative file.
 * @param {object} value The value.
 * @returns {void}
 */
function writeJson(rel, value) {
	fs.mkdirSync(path.dirname(path.join(ROOT, rel)), { recursive: true });
	fs.writeFileSync(path.join(ROOT, rel), `${JSON.stringify(value, null, '\t')}\n`);
}

/**
 * Whether the tree holds what a move was prepared on.
 * @param {{needs?: string}} move The move.
 * @returns {boolean} False while the package it needs is on another branch.
 */
function isReady({ needs }) {
	return !needs || needs in repoPaths.resolveIds(repoPaths.manifest);
}

/**
 * Refuses a move the tree is not ready for, before anything is written.
 * @param {{dir: string, module?: object, rules: {from: string}[]}} move The move.
 * @param {{to: string}[]} files The planned file moves.
 * @returns {void}
 */
function checkReady(move, files) {
	if (!isReady(move)) throw new Error(`apply it once the tree holds the package "${move.needs}".`);
	// The folder itself may exist: a package can hold another, such as its catalogue.
	if (move.module && fs.existsSync(path.join(ROOT, move.dir, modules.MODULE_FILE)))
		throw new Error(`${move.dir} is a module already.`);
	const inside = (a, b) => a === b || a.startsWith(`${b}/`);
	for (const { from } of move.rules)
		if (mountList().some(({ to }) => inside(from, to)))
			throw new Error(`${from} is a module mount already.`);
	for (const { to } of files)
		if (fs.existsSync(path.join(ROOT, to))) throw new Error(`${to} already exists.`);
	const sources = new Set(move.rules.map((rule) => rule.from));
	const dirty = run('git', ['status', '--porcelain', '--', ...sources]);
	if (dirty.trim()) throw new Error(`commit or discard these changes first:\n${dirty}`);
}

/**
 * Writes the files a new package has besides the moved ones.
 * @param {object} move The move.
 * @param {string} prepared The prepared folder.
 * @returns {string[]} The files written.
 */
function writeModuleFiles({ dir, module, changelog }, prepared) {
	const name = path.posix.basename(dir);
	const npmName = `${modules.NPM_SCOPE}/${name}`;
	const { description, entry, test, platforms, where } = module;
	const identity = { schema: 1, name, kind: 'package', description, entry, test };
	writeJson(`${dir}/${modules.MODULE_FILE}`, { ...identity, platforms, where });
	writeJson(`${dir}/package.json`, {
		name: npmName,
		version: '0.0.0',
		private: true,
		description,
		license: 'MIT',
		main: entry
	});
	fs.writeFileSync(
		path.join(ROOT, dir, 'CHANGELOG.md'),
		`<!-- ${dir}/CHANGELOG.md -->\n\n# ${npmName}\n\n## Unreleased\n\n- ${changelog}\n`
	);
	const copied = [README_FILE, ...OPTIONAL_FILES].filter(
		(file) => file === README_FILE || fs.existsSync(path.join(prepared, file))
	);
	for (const file of copied) fs.copyFileSync(path.join(prepared, file), path.join(ROOT, dir, file));
	if (copied.includes(COMPETITORS_FILE)) {
		const readme = path.join(ROOT, dir, README_FILE);
		const text = fs.readFileSync(readme, 'utf8').trimEnd();
		if (!text.includes(README_BEGIN))
			fs.writeFileSync(readme, `${text}\n\n## ${GENERATED}\n\n${README_BEGIN}\n${README_END}\n`);
	}
	return [modules.MODULE_FILE, 'package.json', 'CHANGELOG.md', ...copied].map((f) => `${dir}/${f}`);
}

/**
 * Carries the ratchet counts and the prose of the moved files.
 * @param {object} move The move.
 * @param {{from: string, to: string}[]} files The file moves.
 * @param {string[]} tracked Every tracked file before the move.
 * @returns {string[]} The files rewritten.
 */
function followReferences(move, files, tracked) {
	const written = [IGNORE_FILE];
	const appDir = path.posix.dirname(repoPaths.rel('ergoptia.shared'));
	const ignored = fs.readFileSync(path.join(ROOT, IGNORE_FILE), 'utf8');
	// A macOS application is a folder whose name has an extension: ask the files.
	const folder = (mount) => files.some(({ from }) => from.startsWith(`${mount}/`));
	const mounts = [...new Set(move.rules.map((rule) => rule.from))].map((mount) =>
		folder(mount) ? `${mount}/` : mount
	);
	fs.writeFileSync(path.join(ROOT, IGNORE_FILE), ignoreMounts(ignored, mounts, appDir));
	const byFile = new Map(files.map(({ from, to }) => [from, to]));
	// The files that must spell the product's name are listed one by one.
	const products = fs.readFileSync(path.join(ROOT, PRODUCTS_REL), 'utf8');
	const followed = repointQuoted(products, byFile);
	if (followed !== products) {
		fs.writeFileSync(path.join(ROOT, PRODUCTS_REL), followed);
		written.push(PRODUCTS_REL);
	}
	const lint = repoPaths.rel('tools.lint');
	const counted = (f) =>
		f.startsWith(`${lint}/`) && f.endsWith('.json') && f !== `${lint}/${MOUNT_BASELINE}`;
	for (const file of tracked.filter(counted)) {
		const next = rekey(JSON.parse(fs.readFileSync(path.join(ROOT, file), 'utf8')), byFile);
		if (!next) continue;
		writeJson(file, next);
		written.push(file);
	}
	const whole = move.rules
		.filter((rule) => move.rules.filter((other) => other.from === rule.from).length === 1)
		.map(({ from, to }) => ({ from, to: `${move.dir}/${to}` }));
	const { history } = repoPaths.manifest;
	// History, plans and changelogs tell the past; the skill mirror follows its source.
	const kept = [
		...history,
		'{docs.plans}/**',
		'**/CHANGELOG.md',
		'.claude/**',
		// Tables written from a coverage file that names the application's place.
		'{docs.tooling}/*-field-report-coverage.md'
	].map((glob) => globToRegExp(repoPaths.expand(glob)));
	// A new path changes no sentence: a French page in step with its README stays so.
	const inStep = tracked
		.filter((file) => path.posix.basename(file) === FRENCH_README && !byFile.has(file))
		.filter((file) => tiedFrenchPage(path.posix.dirname(file)).current);
	for (const file of tracked) {
		if (!file.endsWith('.md') || byFile.has(file) || kept.some((re) => re.test(file))) continue;
		const text = fs.readFileSync(path.join(ROOT, file), 'utf8');
		const next = rewriteProse(text, files, whole, appDir);
		if (next === text) continue;
		fs.writeFileSync(path.join(ROOT, file), next);
		written.push(file);
	}
	const { owner, repo } = JSON.parse(
		fs.readFileSync(repoPaths.abs(...REPOSITORY_FILE), 'utf8')
	).github;
	const holds = (file) => fs.existsSync(path.join(ROOT, file));
	for (const { from, to } of files.filter((file) => file.to.endsWith('.md'))) {
		const text = fs.readFileSync(path.join(ROOT, to), 'utf8');
		const web = `https://${identifiers.hosts.github}/${owner}/${repo}/blob/${DEV_BRANCH}/`;
		fs.writeFileSync(path.join(ROOT, to), repointLinks(text, from, to, holds, web));
	}
	const pages = inStep.map((file) => path.posix.dirname(file));
	return [...written, ...pages.filter(tieFrenchPage).map((dir) => `${dir}/${FRENCH_README}`)];
}

/**
 * The changes a prepared move makes to the files that stay: its edits, and the
 * lists a new module or an internal one is entered in.
 * @param {object} move The move.
 * @returns {{file: string, change: (text: string) => string}[]} In order.
 */
function changesOf(move) {
	const spelled = (text) => text.replace(/@\{([\w.]+)\}/g, (_, id) => repoPaths.rel(id));
	const changes = [];
	if (move.internal)
		changes.push({
			file: repoPaths.rel('tools.lib', 'site/competitors/competitors.cjs'),
			change: (text) => declareInternal(text, path.posix.basename(move.dir), move.internal)
		});
	if (move.module)
		changes.push({
			file: repoPaths.rel('github', ...CONTRIBUTOR_FORM),
			change: (text) => offerModule(text, path.posix.basename(move.dir))
		});
	for (const { file, replace } of move.edits ?? []) {
		const target = repoPaths.expand(file);
		// @{id} is the place of a path id, where the text spells it whole.
		const texts = replace.map(([old, next]) => [spelled(old), next]);
		changes.push({ file: target, change: (text) => editText(text, texts, target) });
	}
	return changes;
}

/**
 * Refuses, while nothing is written yet, a change that would fail once the files
 * have moved: a text a branch removed since the preparation. A file the move
 * writes or rewrites first can only be checked when it is.
 * @param {object} move The move.
 * @param {{from: string, to: string}[]} files The planned file moves.
 * @returns {void}
 */
function refuseStaleChanges(move, files) {
	const sources = new Map(files.map(({ from, to }) => [to, from]));
	const lint = `${repoPaths.rel('tools.lint')}/`;
	const texts = new Map();
	for (const { file, change } of changesOf(move)) {
		if (file.endsWith('.md') || file === PRODUCTS_REL || file.startsWith(lint)) continue;
		const at = path.join(ROOT, sources.get(file) ?? file);
		if (!texts.has(file) && !fs.existsSync(at)) continue;
		texts.set(file, change(texts.get(file) ?? fs.readFileSync(at, 'utf8')));
	}
}

/**
 * Applies the prepared edits of the files that stay, and the reason of a module
 * that has no comparison file.
 * @param {object} move The move.
 * @returns {string[]} The files edited.
 */
function applyChanges(move) {
	return changesOf(move).map(({ file, change }) => {
		const text = fs.readFileSync(path.join(ROOT, file), 'utf8');
		fs.writeFileSync(path.join(ROOT, file), change(text));
		return file;
	});
}

/**
 * Enters the moved data files in the register of versioned formats.
 * @param {object} move The move.
 * @param {{from: string, to: string}[]} files The file moves.
 * @returns {string[]} The register and its record, when they changed.
 */
function enterFormats(move, files) {
	const register = JSON.parse(fs.readFileSync(path.join(ROOT, FORMATS_REL), 'utf8'));
	const read = (file) => {
		const text = fs.readFileSync(path.join(ROOT, file), 'utf8');
		return file.endsWith('.toml') ? toml.parse(text) : JSON.parse(text);
	};
	const next = registerFormats(register, files, move, read);
	if (!next) return [];
	writeJson(FORMATS_REL, next);
	return [FORMATS_REL, SHAPES_REL];
}

/**
 * Reads the French page of a package, with the prints of its README of today.
 * @param {string} dir The package folder.
 * @returns {{current: boolean, tied: string}} Whether it holds them already.
 */
function tiedFrenchPage(dir) {
	const text = fs.readFileSync(path.join(ROOT, dir, FRENCH_README), 'utf8');
	const readme = fs.readFileSync(path.join(ROOT, dir, README_FILE), 'utf8');
	const english = readmeParts(readme, `${dir}/${README_FILE}`);
	const tied = stampReadme(english, text, `${dir}/${FRENCH_README}`);
	return { current: tied === text, tied };
}

/**
 * Ties the French page of a package to its README.
 * @param {string} dir The package folder.
 * @returns {boolean} Whether the page changed.
 */
function tieFrenchPage(dir) {
	const { current, tied } = tiedFrenchPage(dir);
	if (!current) fs.writeFileSync(path.join(ROOT, dir, FRENCH_README), tied);
	return !current;
}

/**
 * Runs npm through Node: on Windows its command is a script Node cannot spawn.
 * @param {...string} args Its arguments.
 * @returns {string} Its output.
 */
function npm(...args) {
	return run(process.execPath, [npmCli(), ...args]);
}

/**
 * Lowers the ratchets that count paths and names to what the moved tree holds.
 * They read the index, so this runs once the move is staged.
 * @param {string} prettier Prettier's command file.
 * @returns {void}
 */
function lowerRatchets(prettier) {
	for (const test of RATCHETS)
		run(process.execPath, [repoPaths.abs('tools.test', test), '--shrink']);
	const lint = repoPaths.rel('tools.lint');
	run(process.execPath, [prettier, '--write', '--log-level', 'warn', `${lint}/*-baseline.json`]);
	run('git', ['add', '-u', '--', lint]);
}

/**
 * Regenerates every projection of the moved tree.
 * @returns {string[]} The generated paths and the lockfile.
 */
function regenerate() {
	npm('install', '--package-lock-only', '--ignore-scripts', '--no-audit', '--no-fund');
	run(process.execPath, [
		repoPaths.abs('tools.codegen', 'repository/codegen-competitors-readme.cjs')
	]);
	run(process.execPath, [repoPaths.abs('tools.build', 'gen-all.cjs')]);
	npm('run', '-s', 'sync:agent-skills');
	const list = 'process.stdout.write(JSON.stringify(require(process.argv[1]).allOutputs()))';
	const registry = repoPaths.abs('tools.build', 'generators.cjs');
	const outputs = JSON.parse(run(process.execPath, ['-e', list, registry]));
	return [...outputs, 'package-lock.json', '.claude/skills'];
}

/**
 * Applies or prints a prepared move.
 * @param {string[]} argv Command-line arguments.
 * @returns {void}
 */
function main(argv) {
	const folders = argv.filter((arg) => !arg.startsWith('--'));
	const unknown = argv.filter((arg) => arg.startsWith('--') && arg !== '--apply');
	if (folders.length !== 1 || unknown.length)
		throw new Error('usage: move-to-package.cjs <prepared folder> [--apply]');
	const prepared = path.resolve(folders[0]);
	const move = readMove(prepared);
	const tracked = gitPaths(ROOT, ['ls-files', '-z']);
	if (!isReady(move)) checkReady(move, []);
	// A folder may hold the mount of another package: those copies stay where they are.
	const files = assignFiles(
		move.rules,
		move.dir,
		withoutMounted(
			tracked,
			mountList().map(({ to }) => to)
		)
	);
	checkReady(move, files);
	refuseStrangers(move.rules, move.dir, files);
	refuseIgnored(gitPaths(ROOT, ['ls-files', '-z', '-i', '-c', '--exclude-standard']), files);
	const rules = move.moves.map((rule, index) =>
		rule.generated ? { ...rule, files: takenBy(move.rules[index], move.dir, files) } : rule
	);
	// The mount of a generated file is written after the generators, and one of
	// them may read it there: the old copy stays until then.
	const stays = new Set(
		rules.flatMap((rule, index) =>
			(rule.files ?? []).map((file) => [move.rules[index].from, file].filter(Boolean).join('/'))
		)
	);
	refuseWritten(files, [...stays], allOutputs());
	refuseStaleChanges(move, files);
	console.log(`${files.length} files into ${move.dir}:`);
	for (const { from, to } of move.rules) console.log(`  ${from} -> ${to}`);
	if (!argv.includes('--apply')) return console.log('Dry run (add --apply to act).');

	for (const { from, to } of files) {
		const [source, target] = [path.join(ROOT, from), path.join(ROOT, to)];
		fs.mkdirSync(path.dirname(target), { recursive: true });
		if (stays.has(from)) fs.copyFileSync(source, target);
		else fs.renameSync(source, target);
	}
	const manifest = structuredClone(repoPaths.manifest);
	// Only a new package: one that exists keeps the path id it has.
	if (move.dirTemplate) manifest.anchors[move.id] = move.dirTemplate;
	manifest.mounts.push(...mountsOf(rules, move.id));
	writeJson(repoPaths.MANIFEST_REL, manifest);
	// Never the moved files: they stay byte-identical, so only these are formatted.
	const written = [
		repoPaths.MANIFEST_REL,
		...(move.module ? writeModuleFiles(move, prepared) : []),
		...followReferences(move, files, tracked),
		...applyChanges(move),
		...enterFormats(move, files)
	];
	const prettier = require.resolve('prettier/bin/prettier.cjs');
	run(process.execPath, [
		prettier,
		'--write',
		'--log-level',
		'warn',
		...written.filter((file) => /\.(json|md|cjs)$/.test(file))
	]);
	// A new page, or one whose two languages the prepared edits changed together.
	if (written.includes(`${move.dir}/${FRENCH_README}`)) tieFrenchPage(move.dir);
	if (written.includes(FORMATS_REL)) run(process.execPath, [FORMATS_GATE, '--record']);
	const outputs = regenerate();
	const preparedRel = path.relative(ROOT, prepared).split(path.sep).join('/');
	fs.rmSync(prepared, { recursive: true });
	if (tracked.some((file) => file.startsWith(`${preparedRel}/`))) written.push(preparedRel);
	const moved = files.flatMap(({ from, to }) => [from, to]);
	run('git', ['add', '-A', '--', ...new Set([...moved, ...written, ...outputs])]);
	lowerRatchets(prettier);
	console.log('Staged the move; run the gates, then commit it as one commit.');
}

if (require.main === module) {
	try {
		main(process.argv.slice(2));
	} catch (error) {
		console.error(`move-to-package: ${error.message}`);
		process.exitCode = 1;
	}
}

module.exports = { checkReady, isReady, readMove };
