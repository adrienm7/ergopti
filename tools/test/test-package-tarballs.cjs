// tools/test/test-package-tarballs.cjs

/**
 * ==============================================================================
 * MODULE: Package Tarballs Gate
 * DESCRIPTION:
 * Packs every prepared package (a package.json with a publishConfig) as the
 * publishing workflow does, installs the tarball in an empty folder outside
 * the repository, with no network, and uses it as a stranger would.
 *
 * FEATURES & RATIONALE:
 * 1. The README's example runs from the installed package and prints exactly
 *    what the README says, and it type-checks in strict mode under Node's and
 *    the bundlers' module resolution. Every other JavaScript entry is imported.
 * 2. The tarball holds exactly the files package-tarballs.json lists, within
 *    its size, with the licence, and no address of a person.
 * 3. publint, pinned, finds no problem in the installed package.
 * 4. No link of the README to the site, the repository or a file is dead.
 * 5. Self-tests plant a good package, then break it in each way the gate must
 *    refuse, because no real package shows that a refusal can fire.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { loadModules } = require('../lib/modules/modules.cjs');
const { readExample } = require('../lib/modules/package-example.cjs');
const Links = require('../lib/modules/package-links.cjs');
const Packer = require('../ci/publishing/pack-package.cjs');
const LEDGER = require('../ci/publishing/package-tarballs.json').packages;

const SCOPE = '@ergopti/';
// The domains RFC 2606 reserves for examples; any other address is a person's.
const EXAMPLE_DOMAIN = /(^|\.)example(\.(com|net|org))?$/;
// What reads as an address and is none: the example of a Teams link, a GNOME extension's id.
const NOT_A_PERSON = new Set(['foo@bar.com', 'focus@ergopti.fr']);
// The addresses a license obliges a package to publish: AGID asks for its copyright notice in
// every copy, and its authors wrote theirs in it. Allowed by the maintainer (2026-12-27) for
// these exact addresses in this exact file; every other one stays refused.
const AGID_NOTICE = 'catalog/common/dictionaries/en_agid_licence.txt';
const LICENSE_ADDRESSES = new Map([
	[
		`${SCOPE}dictionary/${AGID_NOTICE}`,
		new Set(['kevina@users.sourceforge.net', 'grady@netcom.com', 'grady@northcoast.com'])
	]
]);
const ADDRESS = /[\w.+-]+@([a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,})\b/gi;
// How a package may be resolved: by Node itself and by every bundler.
const RESOLUTIONS = [
	['NodeNext', 'NodeNext'],
	['ESNext', 'Bundler']
];

/**
 * Installs tarballs in an empty project, offline.
 * @param {string} project An empty folder.
 * @param {string[]} tarballs The package and its @ergopti dependencies.
 * @returns {Promise<void>}
 */
async function install(project, tarballs) {
	fs.writeFileSync(path.join(project, 'package.json'), '{ "private": true, "type": "module" }\n');
	await Packer.runNode(
		Packer.npmCli(),
		['install', '--offline', '--ignore-scripts', '--no-audit', '--no-fund', ...tarballs],
		project
	);
}

/**
 * Imports the JavaScript entries of the installed package, and compiles its
 * Svelte ones as an application would.
 * @param {string} project The consumer project.
 * @param {string} installed The installed package's folder.
 * @param {object} pkg Its package.json.
 * @returns {Promise<void>}
 */
async function checkEntries(project, installed, pkg) {
	const specifiers = [];
	for (const [subpath, target] of Object.entries(pkg.exports)) {
		if (subpath.includes('*')) continue;
		const file = Packer.exportTargets(target).at(-1);
		if (/\.[cm]?js$/.test(file)) specifiers.push(path.posix.join(pkg.name, subpath));
		if (!file.endsWith('.svelte')) continue;
		const source = fs.readFileSync(path.join(installed, file), 'utf8');
		const { js } = require('svelte/compiler').compile(source, { filename: file });
		assert.ok(js.code.length > 0, `${pkg.name}: ${file} compiles to nothing`);
	}
	assert.ok(specifiers.length > 0, `${pkg.name} exports no JavaScript entry`);
	const code = specifiers.map((name) => `await import(${JSON.stringify(name)});`).join('\n');
	fs.writeFileSync(path.join(project, 'entries.mjs'), code);
	await Packer.runNode(path.join(project, 'entries.mjs'), [], project);
}

/**
 * Runs the README's example and type-checks it.
 * @param {string} project The consumer project.
 * @param {string} installed The installed package's folder.
 * @param {string} name The package's name.
 * @returns {Promise<void>}
 */
async function checkExample(project, installed, name) {
	const example = readExample(fs.readFileSync(path.join(installed, 'README.md'), 'utf8'));
	const file = path.join(project, 'example.mjs');
	fs.writeFileSync(file, example.code);
	const printed = await Packer.runNode(file, [], project);
	assert.equal(printed, example.output, `${name}: the README example prints something else`);
	const tsc = require.resolve('typescript/bin/tsc');
	// An example that reads a file needs Node's own declarations, the repository's.
	const typeRoots = path.dirname(path.dirname(require.resolve('@types/node/package.json')));
	const nodeTypes = /from 'node:/.test(example.code)
		? ['--types', 'node', '--typeRoots', typeRoots]
		: [];
	for (const [module, resolution] of RESOLUTIONS) {
		const options = `--noEmit --allowJs --checkJs --strict --target ES2022 --lib ES2022,DOM --module ${module} --moduleResolution ${resolution}`;
		await Packer.runNode(
			tsc,
			['example.mjs', '--ignoreConfig', ...nodeTypes, ...options.split(' ')],
			project
		);
	}
}

/**
 * Refuses the address of a person, which must never reach a public registry.
 * @param {string} installed The installed package's folder.
 * @param {string[]} files The tarball's files.
 * @param {string} name The package's name.
 * @returns {void}
 */
function checkPrivacy(installed, files, name) {
	for (const file of files) {
		const text = fs.readFileSync(path.join(installed, file), 'utf8');
		const inLicense = LICENSE_ADDRESSES.get(`${name}/${file}`);
		for (const [address, domain] of text.matchAll(ADDRESS))
			if (!NOT_A_PERSON.has(address) && !inLicense?.has(address))
				assert.match(domain.toLowerCase(), EXAMPLE_DOMAIN, `${name}: ${file} holds an address`);
	}
}

/**
 * Checks one packed package end to end.
 * @param {Awaited<ReturnType<typeof Packer.packPackage>>} packed The tarball.
 * @param {string[]} dependencies The tarballs of its @ergopti dependencies.
 * @param {{files: object, max_bytes: number}|null|undefined} expected Its ledger entry.
 * @returns {Promise<void>}
 */
async function checkTarball(packed, dependencies, expected) {
	assert.ok(expected, `${packed.name} is prepared but package-tarballs.json does not list it`);
	assert.deepEqual(
		Packer.fileTree(packed.files),
		expected.files,
		`${packed.name}: the tarball's files changed`
	);
	assert.ok(
		packed.bytes <= expected.max_bytes,
		`${packed.name}: ${packed.bytes} bytes, over its ${expected.max_bytes} budget`
	);
	for (const file of ['LICENSE', 'README.md', 'CHANGELOG.md'])
		assert.ok(packed.files.includes(file), `${packed.name}: the tarball lacks ${file}`);
	const project = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-consumer-'));
	try {
		await install(project, [packed.file, ...dependencies]);
		const installed = path.join(project, 'node_modules', ...packed.name.split('/'));
		const pkg = JSON.parse(fs.readFileSync(path.join(installed, 'package.json'), 'utf8'));
		assert.match(String(pkg.gitHead), /^[0-9a-f]{40}$/, `${packed.name} names no commit`);
		checkPrivacy(installed, packed.files, packed.name);
		await checkEntries(project, installed, pkg);
		await checkExample(project, installed, packed.name);
		const { publint } = await import('publint');
		const { messages } = await publint({ pkgDir: installed, strict: true, pack: false });
		assert.deepEqual(messages, [], `${packed.name}: publint reports a problem`);
	} finally {
		fs.rmSync(project, { recursive: true, force: true });
	}
}

/**
 * Lists the tarballs a package needs: its @ergopti dependencies and peers, and theirs.
 * @param {string} name The package's name.
 * @param {Map<string, {packed: {file: string}, pkg: object}>} all Every packed package.
 * @param {Set<string>} [seen] The names already listed.
 * @returns {string[]} The tarballs, the package's own left out.
 */
function dependencyTarballs(name, all, seen = new Set([name])) {
	const found = [];
	const { dependencies, peerDependencies } = all.get(name).pkg;
	for (const [dependency, version] of Object.entries({ ...peerDependencies, ...dependencies })) {
		if (!dependency.startsWith(SCOPE) || seen.has(dependency)) continue;
		seen.add(dependency);
		const target = all.get(dependency);
		assert.ok(target, `${name} depends on ${dependency}, which is not prepared for npm`);
		assert.equal(version, target.pkg.version, `${name} depends on another ${dependency}`);
		found.push(target.packed.file, ...dependencyTarballs(dependency, all, seen));
	}
	return found;
}

// The planted package's entry, relative to it; the template's code folder is
// spelled once, as it is also a former root of the repository.
const SRC = 'src';
const ENTRY = `${SRC}/web/index.js`;
const DECLARATIONS = `${Packer.TYPES_DIR}/${SRC}/web/index.d.ts`;

/** A small package that passes; each self-test breaks one thing in it. */
const PLANTED = {
	'package.json': JSON.stringify({
		name: `${SCOPE}zz-planted`,
		version: '0.1.0',
		private: true,
		description: 'A planted package.',
		license: 'MIT',
		type: 'module',
		exports: { '.': `./${ENTRY}` },
		files: [SRC, Packer.TYPES_DIR, 'README.md', 'CHANGELOG.md'],
		publishConfig: {
			exports: { '.': { types: `./${DECLARATIONS}`, default: `./${ENTRY}` } }
		}
	}),
	'README.md':
		"# Planted\n\n<!-- example -->\n\n```js\nimport { twice } from '@ergopti/zz-planted';\nconsole.log(twice(2));\n```\n\n```text\n4\n```\n",
	// Read by the site alone: the ledger below proves that it is left out.
	'README.fr.md': '# Planté\n',
	'CHANGELOG.md': '# Planted\n',
	[ENTRY]:
		'/**\n * Doubles.\n * @param {number} n A number.\n * @returns {number} Twice it.\n */\nexport function twice(n) {\n\treturn 2 * n;\n}\n'
};
const PLANTED_LEDGER = {
	files: Packer.fileTree([
		'CHANGELOG.md',
		'LICENSE',
		'README.md',
		'package.json',
		ENTRY,
		DECLARATIONS
	]),
	max_bytes: 4000
};

/**
 * Packs and checks the planted package after some changes.
 * @param {string} work A temporary folder.
 * @param {Record<string, (text: string) => string>} [edits] File to change.
 * @param {object} [ledger] Its ledger entry.
 * @returns {Promise<void>}
 */
async function plant(work, edits = {}, ledger = PLANTED_LEDGER) {
	const dir = fs.mkdtempSync(path.join(work, 'planted-'));
	for (const [file, text] of Object.entries(PLANTED)) {
		fs.mkdirSync(path.dirname(path.join(dir, file)), { recursive: true });
		const changed = edits[file] ? edits[file](text) : text;
		assert.ok(!edits[file] || changed !== text, `the self-test did not change ${file}`);
		fs.writeFileSync(path.join(dir, file), changed);
	}
	await checkTarball(await Packer.packPackage(dir, dir), [], ledger);
}

/**
 * Proves that the gate passes a good package and refuses each broken one.
 * @param {string} work A temporary folder.
 * @returns {Promise<void>}
 */
async function selfTest(work) {
	await plant(work);
	const owned = path.join(work, 'owned.txt');
	fs.writeFileSync(owned, 'A licence of its own, someone@mail.invalid.fr\n');
	const including = (target) => ({
		'package.json': (text) =>
			text.replace(
				'"publishConfig":{',
				`"publishConfig":{"include":{"${target}":"../${path.basename(owned)}"},`
			)
	});
	await Promise.all([
		// The included licence is the one published, and it is read like any other file.
		assert.rejects(plant(work, including('LICENSE')), /LICENSE holds an address/),
		// "files" lists what is published, an included file too.
		plant(work, including('unlisted.txt')),
		assert.rejects(plant(work, {}, null), /does not list it/),
		assert.rejects(
			plant(work, {}, { ...PLANTED_LEDGER, files: { LICENSE: true } }),
			/the tarball's files changed/
		),
		assert.rejects(plant(work, {}, { ...PLANTED_LEDGER, max_bytes: 1 }), /over its 1 budget/),
		assert.rejects(
			plant(work, { [ENTRY]: (text) => text.replace('2 * n', '3 * n') }),
			/prints something else/
		),
		assert.rejects(
			plant(work, { [ENTRY]: (text) => `import '${'../'.repeat(3)}outside.js';\n${text}` }),
			/outside\.js/
		),
		assert.rejects(
			plant(work, { [ENTRY]: (text) => text.replace('{number} n', '{string} n') }),
			/not assignable to parameter/
		),
		assert.rejects(
			plant(work, { 'CHANGELOG.md': (text) => `${text}someone@mail.invalid.fr\n` }),
			/CHANGELOG\.md holds an address/
		),
		assert.rejects(
			plant(work, {
				'package.json': (text) => text.replace(DECLARATIONS, `other/${DECLARATIONS}`)
			}),
			/exports name no file/
		)
	]);
}

/**
 * Proves that an address a license imposes passes in its own file alone.
 * @param {string} work A temporary folder.
 * @returns {void}
 */
function selfTestLicenseAddresses(work) {
	const dir = fs.mkdtempSync(path.join(work, 'addresses-'));
	const check = (name, file, text) => {
		fs.mkdirSync(path.dirname(path.join(dir, file)), { recursive: true });
		fs.writeFileSync(path.join(dir, file), text);
		checkPrivacy(dir, [file], name);
	};
	const dictionary = `${SCOPE}dictionary`;
	const notice = [...LICENSE_ADDRESSES.get(`${dictionary}/${AGID_NOTICE}`)].join('\n');
	check(dictionary, AGID_NOTICE, notice);
	for (const [name, file, text] of [
		[dictionary, 'README.md', notice],
		[`${SCOPE}zz-planted`, AGID_NOTICE, notice],
		[dictionary, AGID_NOTICE, `${notice}\nsomeone@mail.invalid.fr`]
	])
		assert.throws(() => check(name, file, text), /holds an address/);
}

/**
 * Proves that joined classic scripts export their global's members, and that
 * their data holds what the package names and nothing else.
 * @param {string} work A temporary folder.
 * @returns {Promise<void>}
 */
async function selfTestClassicScripts(work) {
	const pack = async (keep, exported = { global: 'ENGINE' }) => {
		const dir = fs.mkdtempSync(path.join(work, 'classic-'));
		const classicScripts = {
			scripts: ['engine.js'],
			...exported,
			data: { script: 'data.js', global: 'DATA', keep }
		};
		const target = './dist/index.mjs';
		const pkg = { name: 'zz-classic', version: '0.1.0', files: ['dist'] };
		pkg.publishConfig = { exports: { '.': target }, classicScripts };
		fs.writeFileSync(path.join(dir, 'package.json'), JSON.stringify(pkg));
		fs.writeFileSync(
			path.join(dir, 'library.js'),
			"function helper() { return 'library'; }\nexports.name = helper();\n"
		);
		fs.writeFileSync(
			path.join(dir, 'user.js'),
			'var ENGINE = { ids: () => [LIBRARY.name], keys: () => [typeof helper] };\n'
		);
		fs.writeFileSync(
			path.join(dir, 'data.js'),
			"var DATA = { list: [{ id: 'ours' }, { id: 'theirs' }], secret: 1, unit: 2 };\n"
		);
		fs.writeFileSync(
			path.join(dir, 'engine.js'),
			'var ENGINE = { ids: () => DATA.list.map((item) => item.id), keys: () => Object.keys(DATA) };\n'
		);
		const project = fs.mkdtempSync(path.join(work, 'classic-user-'));
		await install(project, [(await Packer.packPackage(dir, dir)).file]);
		const file = path.join(project, 'use.mjs');
		fs.writeFileSync(
			file,
			exported.global
				? "import { ids, keys } from 'zz-classic';\nconsole.log(ids().join(), keys().join());\n"
				: "import { engine } from 'zz-classic';\nconsole.log(engine.ids().join());\n"
		);
		return Packer.runNode(file, [], project);
	};
	assert.equal(await pack({ unit: true, list: ['ours'] }), 'ours unit,list\n');
	assert.equal(await pack({ list: ['ours'] }, { globals: { engine: 'ENGINE' } }), 'ours\n');
	// A CommonJS library's exports become a global; a name of its own stays its own.
	const commonjs = { 'library.js': 'LIBRARY' };
	const library = { scripts: ['library.js', 'user.js'], global: 'ENGINE', commonjs };
	assert.equal(await pack({ list: ['ours'] }, library), 'library undefined\n');
	await assert.rejects(
		pack({ list: ['ours'] }, { globals: { engine: 'GONE' } }),
		/the scripts define no GONE/
	);
	await assert.rejects(pack({ gone: true }), /has no « gone »/);
	await assert.rejects(pack({ list: ['gone'] }), /has no « gone »/);
}

/**
 * Proves that each kind of dead link is refused, and its live twin accepted.
 * @param {string} work A temporary folder.
 * @returns {void}
 */
function selfTestLinks(work) {
	const dir = fs.mkdtempSync(path.join(work, 'links-'));
	fs.writeFileSync(path.join(dir, 'package.json'), '{}');
	fs.writeFileSync(path.join(dir, 'here.md'), '');
	const page = Links.REPOSITORY_PAGE;
	const raw = page.replace('github.com', 'raw.githubusercontent.com');
	const dead = (link) => {
		fs.writeFileSync(path.join(dir, 'README.md'), `A [link](${link}).\n`);
		return Links.deadLinks(dir, {
			isPage: (address) => ['/', '/here'].includes(address),
			root: dir
		}).length;
	};
	for (const [live, gone] of [
		['here.md#part', 'gone.md'],
		[Links.SITE, `${Links.SITE}/gone`],
		[`${Links.SITE}/here/#part`, `${Links.SITE}/en/here`],
		[`${page}/blob/main/here.md`, `${page}/blob/main/gone.md`],
		[`${raw}/main/here.md`, `${raw}/dev/here.md`],
		[`${page}/issues`, `${page}/wiki`]
	]) {
		assert.equal(dead(live), 0, `${live} is live`);
		assert.equal(dead(gone), 1, `${gone} is dead`);
	}
	assert.equal(dead('https://gone.example/x'), 0, 'another project is not checked offline');
	for (const [address, served] of [
		['/', true],
		['/learn', true],
		['/fr/learn', false],
		['/studio', false]
	])
		assert.equal(Links.isSitePage(address), served, `the site and ${address}`);
}

(async () => {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-tarballs-'));
	try {
		selfTestLinks(work);
		selfTestLicenseAddresses(work);
		await Promise.all([selfTest(work), selfTestClassicScripts(work)]);
		const all = new Map();
		for (const { dir, kind } of loadModules(repoPaths.REPO_ROOT)) {
			if (kind === 'app') continue;
			const folder = path.join(repoPaths.REPO_ROOT, dir);
			const pkg = JSON.parse(fs.readFileSync(path.join(folder, 'package.json'), 'utf8'));
			if (!pkg.publishConfig) continue;
			assert.deepEqual(Links.deadLinks(folder), [], `${pkg.name} has dead links`);
			all.set(pkg.name, { pkg, packed: await Packer.packPackage(folder, work) });
		}
		assert.deepEqual(
			Object.keys(LEDGER).filter((name) => !all.has(name)),
			[],
			'package-tarballs.json lists a package that is not prepared'
		);
		await Promise.all(
			[...all].map(([name, { packed }]) =>
				checkTarball(packed, dependencyTarballs(name, all), LEDGER[name])
			)
		);
		process.stdout.write(
			`\u001b[32m[OK] package tarballs: ${all.size} prepared packages install, run their README example and type-check outside the repository.\u001b[0m\n`
		);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
})().catch((error) => {
	process.stderr.write(`${error.stack}\n`);
	process.exit(1);
});
