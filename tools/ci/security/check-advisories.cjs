// tools/ci/security/check-advisories.cjs

/**
 * ==============================================================================
 * MODULE: Known Advisories Of The Pinned Dependencies
 * DESCRIPTION:
 * Asks osv.dev about every version the repository pins: the npm and uv lock
 * files, the Swift packages, the Go toolchain, uv, the managed Python, Ollama,
 * the browser libraries shipped as files, the Python packages a workflow
 * installs by name and the libraries shipped as Windows binaries. GitHub's own alerts read
 * the default branch, weeks behind dev, and no ecosystem of theirs covers the
 * standard library our relay is compiled with.
 *
 * It fails on an advisory that accepted-advisories.json does not
 * explain, on an accepted one that a release now fixes, and on an accepted one
 * that applies to nothing any more. The CI lanes stay network-independent: the
 * workflow dependency-advisories.yml runs this, every day and on a new pin.
 *
 * USAGE:
 *     npm run check:advisories
 * ==============================================================================
 */

'use strict';

const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { parse } = require('smol-toml');
const identifiers = require('../../lib/product/identifiers.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const REGISTER = path.join(__dirname, '../../data/accepted-advisories.json');
const OSV = 'https://api.osv.dev/v1';
// The most queries osv.dev takes in one batch.
const BATCH = 1000;

// The third-party libraries shipped as Windows binaries that osv.dev knows.
const BINARIES = [
	['Bitnami', 'sqlite', 'sqlite3.dll'],
	['NuGet', 'Microsoft.Web.WebView2', '64bit', 'WebView2Loader.dll']
];

/** Tracked files with a name, or with an extension when the name is one. */
function tracked(name) {
	return execFileSync('git', ['ls-files', '-z', `*${name}`], {
		maxBuffer: 64 * 1024 * 1024,
		cwd: ROOT,
		encoding: 'utf8'
	})
		.split('\0')
		.filter((file) => path.basename(file) === name || path.extname(file) === name);
}

const read = (file) => fs.readFileSync(path.join(ROOT, file), 'utf8');

/** The registry packages of an npm lock file. */
function npmPackages(text) {
	return Object.entries(JSON.parse(text).packages)
		.filter(([key, one]) => key.includes('node_modules/') && one.version && !one.link)
		.map(([key, one]) => [one.name ?? key.split('node_modules/').at(-1), one.version]);
}

/** The registry packages of a uv lock file. */
function uvPackages(text) {
	return parse(text)
		.package.filter((one) => one.source.registry)
		.map((one) => [one.name, one.version]);
}

/** The released packages of a Swift resolution. */
function swiftPackages(text) {
	return JSON.parse(text)
		.pins.filter((pin) => pin.state.version)
		.map((pin) => [
			pin.location.replace(/^https:\/\//, '').replace(/\.git$/, ''),
			pin.state.version
		]);
}

/** The browser libraries we ship as files. */
function vendoredPackages(text) {
	return JSON.parse(text).assets.map((asset) => [asset.package, asset.version]);
}

/** The Python packages a workflow installs at an exact version, under their PyPI names. */
function workflowPackages(text) {
	return [...text.matchAll(/\bpip install [^\n]*?([\w.-]+)==(\d[\w.]*)/g)].map(
		([, name, version]) => [name.toLowerCase(), version]
	);
}

/** The product version a Windows binary carries in its resources. */
function binaryVersion(file) {
	const text = fs.readFileSync(path.join(ROOT, file)).toString('utf16le');
	const version = /ProductVersion\0+(\d+(?:\.\d+)+)\0/.exec(text)?.[1];
	if (!version) throw new Error(`${file} carries no product version`);
	return version;
}

/** Every pinned dependency, once, with the files that pin it. */
function pinnedDependencies() {
	const pins = new Map();
	const add = (ecosystem, file, packages) => {
		for (const [name, version] of packages) {
			const key = JSON.stringify([ecosystem, name, version]);
			if (!pins.has(key)) pins.set(key, { ecosystem, name, version, files: [] });
			pins.get(key).files.push(file);
		}
	};
	for (const file of tracked('package-lock.json')) add('npm', file, npmPackages(read(file)));
	for (const file of tracked('uv.lock')) add('PyPI', file, uvPackages(read(file)));
	for (const file of tracked('Package.resolved')) add('SwiftURL', file, swiftPackages(read(file)));
	for (const file of tracked('vendor-manifest.json'))
		add('npm', file, vendoredPackages(read(file)));
	for (const file of tracked('.yml').filter((one) => one.startsWith(`${repoPaths.rel('github')}/`)))
		add('PyPI', file, workflowPackages(read(file)));
	const go = repoPaths.rel('ai', 'data', 'managed_ollama_runtime.json');
	add('Go', go, [['stdlib', JSON.parse(read(go)).go_version.replace(/^go/, '')]]);
	const python = repoPaths.rel('ai', 'data', 'managed_python_release.json');
	const release = JSON.parse(read(python));
	add('PyPI', python, [['uv', release.uv_release]]);
	const [{ major, minor, patch }] = Object.values(release.downloads);
	add('Bitnami', python, [['python', `${major}.${minor}.${patch}`]]);
	const ollama = repoPaths.rel('ai', 'data', 'ollama_release.json');
	add('Go', ollama, [
		[`${identifiers.hosts.github}/ollama/ollama`, JSON.parse(read(ollama)).version]
	]);
	for (const [ecosystem, name, ...parts] of BINARIES) {
		const file = repoPaths.rel('ergoptia.windows', 'vendor', ...parts);
		add(ecosystem, file, [[name, binaryVersion(file)]]);
	}
	return [...pins.values()];
}

/** One answer of osv.dev; anything but a success is an error. */
async function ask(route, body) {
	const response = await fetch(`${OSV}/${route}`, {
		method: body ? 'POST' : 'GET',
		body: body && JSON.stringify(body)
	});
	if (!response.ok) throw new Error(`osv.dev answered ${response.status} to ${route}`);
	return response.json();
}

/** The values an advisory gives a package for one kind of range event. */
function eventsOf(advisory, name, kind) {
	return (advisory.affected ?? [])
		.filter((one) => one.package?.name === name)
		.flatMap((one) => one.ranges ?? [])
		.flatMap((range) => range.events)
		.flatMap((event) => (event[kind] ? [event[kind]] : []));
}

const isBefore = (one, other) => one.localeCompare(other, 'en', { numeric: true }) < 0;

/**
 * What touches the version we pin. The binaries' feed also lists flaws of other
 * branches and other distributions, without a fix for ours: there an advisory
 * counts once our branch of Python, or any SQLite, has the fix. The Go feed
 * leaves some ranges open that GitHub's own record of the flaw closes.
 */
function actionable({ ecosystem, name, version, fixed, lastAffected = [] }) {
	if (lastAffected.length && lastAffected.every((last) => isBefore(last, version))) return false;
	if (ecosystem !== 'Bitnami') return true;
	const branch = name === 'python' ? version.replace(/\d+$/, '') : '';
	return fixed.some((release) => release.startsWith(branch));
}

/**
 * Asks which advisories touch the pinned dependencies.
 * @param {{ecosystem: string, name: string, version: string, files: string[]}[]} pins
 * @returns {Promise<object[]>} One record per advisory and dependency.
 */
async function advisoriesOf(pins) {
	const found = [];
	for (let start = 0; start < pins.length; start += BATCH) {
		const part = pins.slice(start, start + BATCH);
		const { results } = await ask('querybatch', {
			queries: part.map(({ ecosystem, name, version }) => ({
				package: { ecosystem, name },
				version
			}))
		});
		if (results.length !== part.length) throw new Error('osv.dev left queries unanswered');
		results.forEach((result, index) => {
			if (result.next_page_token) throw new Error(`Too many advisories for ${part[index].name}`);
			for (const { id } of result.vulns ?? []) found.push({ ...part[index], id });
		});
	}
	const details = new Map();
	const reviewed = new Map();
	for (const id of new Set(found.map((one) => one.id))) {
		const advisory = await ask(`vulns/${id}`);
		details.set(id, advisory);
		const alias = id.startsWith('GO-') && advisory.aliases?.find((one) => one.startsWith('GHSA-'));
		if (alias) reviewed.set(id, await ask(`vulns/${alias}`));
	}
	return found
		.filter(({ id }) => !details.get(id).withdrawn)
		.map((one) => ({
			...one,
			fixed: eventsOf(details.get(one.id), one.name, 'fixed'),
			lastAffected: eventsOf(reviewed.get(one.id) ?? {}, one.name, 'last_affected')
		}))
		.filter(actionable);
}

/**
 * Compares what osv.dev knows with what the repository accepted.
 * @param {object[]} found Records of advisoriesOf.
 * @param {object[]} accepted The register's advisories.
 * @returns {string[]} What somebody has to do; empty when all is explained.
 */
function judge(found, accepted) {
	const explains = (entry, one) =>
		entry.id === one.id && entry.ecosystem === one.ecosystem && entry.package === one.name;
	const named = ({ id, name, version, files }) => `${id}: ${name} ${version} (${files.join(', ')})`;
	return [
		...found
			.filter((one) => !accepted.some((entry) => explains(entry, one)))
			.map(
				(one) =>
					`${named(one)}, ${one.fixed.length ? `fixed in ${one.fixed.join(', ')}` : 'no fixed release'}`
			),
		...found
			.filter((one) => one.fixed.length && accepted.some((entry) => explains(entry, one)))
			.map((one) => `${named(one)} is accepted, but ${one.fixed.join(', ')} fixes it: update`),
		...accepted
			.filter((entry) => !found.some((one) => explains(entry, one)))
			.map((entry) => `${entry.id}: ${entry.package} is no longer touched: drop its entry`)
	];
}

async function main() {
	const pins = pinnedDependencies();
	const { advisories } = JSON.parse(fs.readFileSync(REGISTER, 'utf8'));
	const problems = judge(await advisoriesOf(pins), advisories);
	for (const problem of problems) console.error(`[FAIL] ${problem}`);
	if (problems.length) process.exitCode = 1;
	else
		console.log(
			`[OK] ${pins.length} pinned dependencies, ${advisories.length} accepted advisory without a fix.`
		);
}

module.exports = {
	REGISTER,
	actionable,
	advisoriesOf,
	judge,
	npmPackages,
	pinnedDependencies,
	swiftPackages,
	uvPackages
};

if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
