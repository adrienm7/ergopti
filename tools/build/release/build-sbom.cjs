// tools/build/release/build-sbom.cjs

/**
 * ==============================================================================
 * MODULE: Release SBOM Builder
 * DESCRIPTION:
 * Writes the CycloneDX 1.5 software bill of materials a release carries
 * (engineering platform item 9). It lists, from committed files only:
 * - the third-party libraries the drivers ship inside their windows
 *   (the vendor-manifest.json of the shared pages, with their
 *   SHA-256), scope "required";
 * - the npm packages the site and the workspaces install at run time
 *   (package-lock.json entries that are not dev-only), scope "required";
 * - the Python packages the macOS driver installs on the user's machine
 *   (its uv.lock and the MTPLX runtime's), scope "required";
 * - the Python packages of the maintainer tools (the root uv.lock), scope
 *   "excluded", since no release asset embeds them.
 * A package two sources list appears once, with the stronger scope.
 *
 * FEATURES & RATIONALE:
 * 1. Network-independent and reproducible: lockfiles and manifests only, no
 *    registry query, and no timestamp or random serial number, so the same
 *    commit always gives the same bytes (the serial number is derived from
 *    the content).
 * 2. Fail fast: a lock entry without a version, an asset without its hash or
 *    an unknown lockfile version stops the build; a release never carries a
 *    partial SBOM.
 * 3. Pure core: buildSbom() takes the parsed sources, so the gate feeds it
 *    planted inputs.
 *
 * USAGE:
 *   node build-sbom.cjs --version <x.y.z> --out <file>
 *   node build-sbom.cjs --check   (build in memory and validate)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { createHash } = require('node:crypto');
const products = require('../../lib/product/products.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
// The MTPLX runtime's lock, below the ai package.
const MTPLX_LOCK = ['src', 'macos', 'engine', 'runtimes', 'mtplx_python', 'uv.lock'];
const SOURCES = Object.freeze({
	vendor: repoPaths.rel('lab.ui', 'vendor', 'vendor-manifest.json'),
	npm: 'package-lock.json',
	python: Object.freeze([
		Object.freeze({ rel: repoPaths.rel('ergoptia.macos', 'uv.lock'), scope: 'required' }),
		Object.freeze({
			rel: repoPaths.rel('ai.package', ...MTPLX_LOCK),
			scope: 'required'
		}),
		Object.freeze({ rel: 'uv.lock', scope: 'excluded' })
	])
});
const SPEC_VERSION = '1.5';
const PRODUCT = products.name('app', 'slug');

/**
 * Reads the packages of a uv.lock file. The lock is TOML, but its package
 * tables only need `name`, `version` and `source`, all single-line strings
 * or inline tables, so a line reader keeps the builder free of a TOML
 * dependency.
 * @param {string} text The uv.lock content.
 * @param {string} rel The lock's path, for the error message.
 * @returns {{name: string, version: string, registry: boolean}[]} The packages.
 */
function parseUvLock(text, rel) {
	const packages = [];
	let current = null;
	for (const line of text.split('\n')) {
		if (line === '[[package]]') {
			current = {};
			packages.push(current);
			continue;
		}
		if (line.startsWith('[')) current = null;
		if (!current) continue;
		const field = /^(name|version) = "([^"]+)"$/.exec(line);
		if (field) current[field[1]] = field[2];
		if (line.startsWith('source = ')) current.registry = line.includes('registry = ');
	}
	for (const entry of packages)
		if (!entry.name || !entry.version) throw new Error(`${rel}: a package has no name or version`);
	return packages;
}

/**
 * Lists the run-time npm packages of a package-lock.json (version 2 or 3).
 * @param {object} lock The parsed lockfile.
 * @returns {{name: string, version: string}[]} The packages, sorted.
 */
function npmPackages(lock) {
	if (![2, 3].includes(lock.lockfileVersion))
		throw new Error(`${SOURCES.npm}: lockfileVersion ${lock.lockfileVersion} is not 2 or 3`);
	const found = [];
	for (const [key, entry] of Object.entries(lock.packages)) {
		if (!key.includes('node_modules/') || entry.dev || entry.link) continue;
		const name = entry.name || key.slice(key.lastIndexOf('node_modules/') + 'node_modules/'.length);
		if (typeof entry.version !== 'string') throw new Error(`${SOURCES.npm}: ${key} has no version`);
		found.push({ name, version: entry.version });
	}
	const unique = new Map(found.map((p) => [`${p.name}@${p.version}`, p]));
	return [...unique.values()].sort(
		(a, b) => a.name.localeCompare(b.name) || a.version.localeCompare(b.version)
	);
}

/**
 * Builds a package URL for npm or PyPI.
 * @param {'npm'|'pypi'} type The purl type.
 * @param {string} name The package name.
 * @param {string} version The version.
 * @returns {string} The purl.
 */
function purl(type, name, version) {
	const encoded = name.startsWith('@') ? `%40${name.slice(1)}` : name;
	return `pkg:${type}/${type === 'pypi' ? encoded.toLowerCase() : encoded}@${version}`;
}

/**
 * Builds the SBOM document.
 * @param {{version: string, vendor: object, lock: object,
 *   uvLocks: {rel: string, scope: string, text: string}[]}} input The sources.
 * @returns {object} The CycloneDX document.
 */
function buildSbom({ version, vendor, lock, uvLocks }) {
	if (!/^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?$/.test(String(version)))
		throw new Error(`release version « ${version} » is not MAJOR.MINOR.PATCH`);
	if (vendor.schema_version !== 1 || !Array.isArray(vendor.assets))
		throw new Error(`${SOURCES.vendor}: schema_version 1 with an assets list expected`);
	const components = [];
	for (const asset of vendor.assets) {
		if (!/^[0-9a-f]{64}$/.test(String(asset.sha256)))
			throw new Error(`${SOURCES.vendor}: ${asset.file} has no SHA-256`);
		components.push({
			type: 'library',
			'bom-ref': `vendor:${asset.file}`,
			name: asset.package,
			version: asset.version,
			scope: 'required',
			purl: purl('npm', asset.package, asset.version),
			hashes: [{ alg: 'SHA-256', content: asset.sha256 }],
			externalReferences: [{ type: 'distribution', url: asset.source }]
		});
	}
	for (const p of npmPackages(lock))
		components.push({
			type: 'library',
			'bom-ref': purl('npm', p.name, p.version),
			name: p.name,
			version: p.version,
			scope: 'required',
			purl: purl('npm', p.name, p.version)
		});
	const python = new Map();
	for (const { rel, scope, text } of uvLocks)
		for (const p of parseUvLock(text, rel).filter((entry) => entry.registry)) {
			const ref = purl('pypi', p.name, p.version);
			const known = python.get(ref);
			// One package, one component: a run-time lock outranks a tools lock.
			if (known && (known.scope === 'required' || scope !== 'required')) continue;
			python.set(ref, {
				type: 'library',
				'bom-ref': ref,
				name: p.name,
				version: p.version,
				scope,
				purl: ref
			});
		}
	components.push(...[...python.values()].sort((a, b) => a['bom-ref'].localeCompare(b['bom-ref'])));
	const refs = components.map((c) => c['bom-ref']);
	if (new Set(refs).size !== refs.length) throw new Error('two SBOM components share one bom-ref');
	const body = {
		bomFormat: 'CycloneDX',
		specVersion: SPEC_VERSION,
		version: 1,
		metadata: {
			component: {
				type: 'application',
				'bom-ref': `${PRODUCT}@${version}`,
				name: PRODUCT,
				version
			}
		},
		components
	};
	const digest = createHash('sha256').update(JSON.stringify(body)).digest('hex');
	// A name-based UUID shape from the content digest: same input, same serial.
	const serial = `urn:uuid:${digest.slice(0, 8)}-${digest.slice(8, 12)}-5${digest.slice(13, 16)}-a${digest.slice(17, 20)}-${digest.slice(20, 32)}`;
	return {
		$schema: 'http://cyclonedx.org/schema/bom-1.5.schema.json',
		...body,
		serialNumber: serial
	};
}

/**
 * Reads the committed sources from a repository root.
 * @param {string} root The repository root.
 * @returns {{vendor: object, lock: object, uvLocks: object[]}} The parsed sources.
 */
function readSources(root) {
	const read = (rel) => fs.readFileSync(path.join(root, rel), 'utf8');
	return {
		vendor: JSON.parse(read(SOURCES.vendor)),
		lock: JSON.parse(read(SOURCES.npm)),
		uvLocks: SOURCES.python.map(({ rel, scope }) => ({ rel, scope, text: read(rel) }))
	};
}

/**
 * Runs the builder from the command line.
 * @param {string[]} argv The arguments.
 * @returns {void}
 */
function main(argv) {
	const option = (name) => {
		const index = argv.indexOf(name);
		if (index === -1) return null;
		if (!argv[index + 1]) throw new Error(`${name} needs a value`);
		return argv[index + 1];
	};
	if (argv.includes('--check')) {
		const sbom = buildSbom({ version: '0.0.0', ...readSources(ROOT) });
		console.log(`sbom: ok (${sbom.components.length} components)`);
		return;
	}
	const version = option('--version');
	const out = option('--out');
	if (!version || !out) throw new Error('usage: build-sbom.cjs --version <x.y.z> --out <file>');
	const sbom = buildSbom({ version, ...readSources(ROOT) });
	fs.writeFileSync(out, `${JSON.stringify(sbom, null, '\t')}\n`, 'utf8');
	console.log(`sbom: wrote ${out} (${sbom.components.length} components)`);
}

if (require.main === module) {
	try {
		main(process.argv.slice(2));
	} catch (error) {
		console.error(`build-sbom: ${error.message}`);
		process.exit(1);
	}
}

module.exports = { buildSbom, parseUvLock, npmPackages, readSources, SOURCES };
