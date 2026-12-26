// tools/maintainer/rename-product.cjs

/**
 * ==============================================================================
 * MODULE: Product Rename Command
 * DESCRIPTION:
 * Renames a product in one command (rename plan phase 0e): edits
 * manifest/products.json, moving every replaced value to the product's
 * `former` list (so the product-name ratchet keeps refusing it), regenerates
 * the projections (the repository paths and the application folders), rewrites
 * every replaced value in the declared literal holders (`literal_holders`:
 * Markdown, shipped helpers and corpora that must spell the name) and the
 * module mount copies of the rewritten package files, runs the ratchet, stages exactly the files it wrote and prints the manual checklist
 * (`manual_actions`). Dry run by default. The folder migration of each driver
 * reads `former`, so the folders of the replaced name move at the next start
 * with no other edit (maintainer decisions, 2026-12-16).
 *
 * USAGE:
 *   node tools/maintainer/rename-product.cjs --product app --to-target [--apply]
 *   node tools/maintainer/rename-product.cjs --product app --set display=Ergoptia --set slug=ergoptia [--apply]
 *   node tools/maintainer/rename-product.cjs --reverse-dns-to-target [--apply]
 * docs/tooling/rename-product.md documents it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');
const { OUTPUTS } = require('../codegen/repository/codegen-repo-paths.cjs');

const { execFileSync } = require('node:child_process');
const { globToRegExp } = require('../lib/quality/literal-ratchet.cjs');
const { GENERATORS } = require('../build/generators/generators.cjs');
const { mountList, mountFiles, writeMounts } = require('../build/mounts/build-module-mounts.cjs');
const CODEGEN = repoPaths.rel('tools.codegen', 'repository/codegen-repo-paths.cjs');
const APP_DIRS_CODEGEN = repoPaths.rel('tools.codegen', 'app/codegen-app-dirs.cjs');
const SKILLS_SYNC = repoPaths.rel('tools', 'agents', 'sync-skills.cjs');
// The generated mirror of the agent skills, staged with the rename.
const SKILLS_MIRROR = '.claude/skills';
const RATCHET = repoPaths.rel('tools.test', 'test-product-name-literals.cjs');

/**
 * Parses the command line.
 * @param {string[]} argv Arguments after the script.
 * @returns {{product: string|null, toTarget: boolean, set: Record<string,string>,
 *   reverseDnsToTarget: boolean, reverseDns: string|null, apply: boolean}}
 */
function parseArgs(argv) {
	const opts = {
		product: null,
		toTarget: false,
		set: {},
		reverseDnsToTarget: false,
		reverseDns: null,
		apply: false
	};
	for (let i = 0; i < argv.length; i++) {
		const arg = argv[i];
		const next = () => {
			if (i + 1 >= argv.length) throw new Error(`${arg} needs a value.`);
			return argv[++i];
		};
		if (arg === '--product') opts.product = next();
		else if (arg === '--to-target') opts.toTarget = true;
		else if (arg === '--set') {
			const [field, ...rest] = next().split('=');
			if (!field || !rest.length || rest.join('=') === '')
				throw new Error('--set needs field=value.');
			opts.set[field] = rest.join('=');
		} else if (arg === '--reverse-dns-to-target') opts.reverseDnsToTarget = true;
		else if (arg === '--reverse-dns') opts.reverseDns = next();
		else if (arg === '--apply') opts.apply = true;
		else if (arg === '--dry-run') opts.apply = false;
		else throw new Error(`Unknown argument ${arg}.`);
	}
	const productChange = opts.toTarget || Object.keys(opts.set).length > 0;
	if (productChange && !opts.product) throw new Error('--to-target and --set need --product.');
	if (opts.product && !productChange) throw new Error('--product needs --to-target or --set.');
	if (!productChange && !opts.reverseDnsToTarget && !opts.reverseDns)
		throw new Error('Nothing to rename.');
	return opts;
}

/**
 * Computes the renamed manifest without touching the disk.
 * @param {object} manifest The current products manifest.
 * @param {ReturnType<typeof parseArgs>} opts
 * @returns {{next: object, changes: string[]}} The new manifest and one line per change.
 */
function planRename(manifest, opts) {
	const next = structuredClone(manifest);
	const changes = [];
	if (opts.product) {
		const product = next.products[opts.product];
		if (!product) throw new Error(`Unknown product "${opts.product}".`);
		const wanted = opts.toTarget ? { ...product.target, ...opts.set } : { ...opts.set };
		if (!Object.keys(wanted).length) throw new Error(`products.${opts.product}.target is empty.`);
		const replaced = {};
		for (const [field, value] of Object.entries(wanted)) {
			if (!Object.hasOwn(product.current, field))
				throw new Error(`products.${opts.product} has no current "${field}".`);
			if (typeof value !== 'string' || value === '')
				throw new Error(`${field} must be a non-empty string.`);
			if (product.current[field] === value) continue;
			replaced[field] = product.current[field];
			changes.push(`products.${opts.product}.${field}: ${product.current[field]} -> ${value}`);
			product.current[field] = value;
		}
		if (Object.keys(replaced).length) product.former.push(replaced);
	}
	const dns = opts.reverseDnsToTarget ? next.reverse_dns.target : opts.reverseDns;
	if (dns && dns !== next.reverse_dns.current) {
		changes.push(`reverse_dns: ${next.reverse_dns.current} -> ${dns}`);
		next.reverse_dns.former.push(next.reverse_dns.current);
		next.reverse_dns.current = dns;
	}
	if (!changes.length) throw new Error('Every requested value is already current.');
	return { next, changes };
}

/**
 * The literal replacements of a rename: each replaced current value of the
 * product becomes its new value, longest first. One old value given two new
 * values (two fields that shared it renamed apart) is refused, since a literal
 * holder cannot tell which field it spells.
 * @param {object} manifest The current products manifest.
 * @param {object} next The renamed manifest.
 * @param {string|null} product The renamed product id.
 * @returns {{from: string, to: string}[]}
 */
function literalPairs(manifest, next, product) {
	if (!product) return [];
	const pairs = new Map();
	const before = manifest.products[product].current;
	const after = next.products[product].current;
	for (const [field, value] of Object.entries(before)) {
		if (after[field] === value) continue;
		if (pairs.has(value) && pairs.get(value) !== after[field])
			throw new Error(`"${value}" is renamed to both "${pairs.get(value)}" and "${after[field]}".`);
		pairs.set(value, after[field]);
	}
	return [...pairs]
		.map(([from, to]) => ({ from, to }))
		.sort((a, b) => b.from.length - a.from.length);
}

/**
 * Rewrites the replaced values in one text: a hit is the old value not glued
 * to a letter before it nor to a lower case letter after it, as the
 * product-name ratchet counts it.
 * @param {string} text
 * @param {{from: string, to: string}[]} pairs
 * @returns {string}
 */
function rewriteLiterals(text, pairs) {
	if (!pairs.length) return text;
	const esc = (value) => value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
	const to = new Map(pairs.map((pair) => [pair.from, pair.to]));
	const re = new RegExp(
		`(?<![A-Za-z])(?:${pairs.map((pair) => esc(pair.from)).join('|')})(?![a-z])`,
		'g'
	);
	return text.replace(re, (hit) => to.get(hit));
}

/**
 * The tracked files the manifest declares as literal holders, history excluded.
 * @param {object} manifest The products manifest.
 * @returns {string[]} Repository-relative paths.
 */
function literalHolders(manifest) {
	const holders = manifest.literal_holders;
	if (!holders || !Array.isArray(holders.include) || !Array.isArray(holders.exclude))
		throw new Error(`${products.MANIFEST_REL}: literal_holders needs include and exclude lists.`);
	const include = holders.include.map(globToRegExp);
	const exclude = [...holders.exclude, ...repoPaths.manifest.history.map(repoPaths.expand)].map(
		globToRegExp
	);
	return execFileSync('git', ['ls-files', '-z'], { cwd: repoPaths.REPO_ROOT, maxBuffer: 1 << 28 })
		.toString()
		.split('\0')
		.filter(Boolean)
		.filter((rel) => include.some((re) => re.test(rel)) && !exclude.some((re) => re.test(rel)));
}

/**
 * The module mount copies of literal holders that a package owns. A holder in
 * a package reaches the app tree through a generated mount, so the rename
 * rewrites the copy with its source or the shipped tree keeps the old name.
 * @param {string[]} holders Repository-relative paths of the rewritten holders.
 * @returns {string[]} Repository-relative paths of their mount copies.
 */
function mountCopies(holders) {
	const bySource = new Map();
	for (const { source, mount } of mountFiles(mountList())) {
		const copies = bySource.get(source) || [];
		copies.push(mount);
		bySource.set(source, copies);
	}
	return holders.flatMap((rel) => bySource.get(rel) || []);
}

/** The outputs of the application folders generator. */
function appDirsOutputs() {
	const entry = GENERATORS.find(
		(generator) => generator.script === 'codegen/app/codegen-app-dirs.cjs'
	);
	if (!entry) throw new Error('The application folders generator is not registered.');
	return entry.outputs.map(repoPaths.expand);
}

/** Runs a command at the repository root and throws on failure. */
function run(cmd, args) {
	const result = spawnSync(cmd, args, {
		cwd: repoPaths.REPO_ROOT,
		stdio: 'inherit',
		windowsHide: true
	});
	if (result.error) throw result.error;
	return result.status;
}

/** Refuses when a path the command writes already has staged or unstaged changes. */
function refuseDirty(files) {
	const out = spawnSync('git', ['status', '--porcelain', '--', ...files], {
		cwd: repoPaths.REPO_ROOT,
		encoding: 'utf8'
	});
	if (out.status !== 0) throw new Error(`git status failed: ${out.stderr}`);
	if (out.stdout.trim()) throw new Error(`Commit or discard these changes first:\n${out.stdout}`);
}

function main() {
	const opts = parseArgs(process.argv.slice(2));
	const { next, changes } = planRename(products.manifest, opts);
	const pairs = literalPairs(products.manifest, next, opts.product);
	const holders = literalHolders(products.manifest).filter((rel) => {
		const text = fs.readFileSync(path.join(repoPaths.REPO_ROOT, rel), 'utf8');
		return rewriteLiterals(text, pairs) !== text;
	});
	const copies = mountCopies(holders);
	const touched = [
		products.MANIFEST_REL,
		...Object.values(OUTPUTS),
		...appDirsOutputs(),
		...holders,
		...copies
	];
	console.log(opts.apply ? 'Renaming:' : 'Dry run (add --apply to act):');
	for (const line of changes) console.log(`  ${line}`);
	console.log(`Files written: ${touched.join(', ')}`);
	console.log(`Literal holders rewritten: ${holders.length}`);
	console.log(`Then: node ${CODEGEN}; node ${APP_DIRS_CODEGEN}; node ${RATCHET}`);
	if (opts.apply) {
		refuseDirty(touched);
		fs.writeFileSync(
			path.join(repoPaths.REPO_ROOT, products.MANIFEST_REL),
			`${JSON.stringify(next, null, '\t')}\n`
		);
		// The format gate owns JSON layout: let Prettier fold what stringify expanded.
		if (
			run(process.execPath, [
				require.resolve('prettier/bin/prettier.cjs'),
				'--write',
				products.MANIFEST_REL
			]) !== 0
		)
			throw new Error('Formatting failed.');
		for (const rel of holders) {
			const file = path.join(repoPaths.REPO_ROOT, rel);
			fs.writeFileSync(file, rewriteLiterals(fs.readFileSync(file, 'utf8'), pairs));
		}
		// The mounts were in sync (refuseDirty), so only the holders' copies may change.
		const expected = new Set(copies);
		for (const pass of ['sources', 'generated']) {
			const { written, removed } = writeMounts(repoPaths.REPO_ROOT, mountList(), pass);
			const stray = [...written.filter((rel) => !expected.has(rel)), ...removed];
			if (stray.length) throw new Error(`The module mounts were out of date: ${stray.join(', ')}`);
		}
		if (run(process.execPath, [CODEGEN]) !== 0) throw new Error('Regeneration failed.');
		if (run(process.execPath, [APP_DIRS_CODEGEN]) !== 0)
			throw new Error('Application folders regeneration failed.');
		// The Claude skill mirror copies the rewritten skill Markdown.
		if (run(process.execPath, [SKILLS_SYNC, 'write']) !== 0)
			throw new Error('Skill mirror regeneration failed.');
		if (run('git', ['add', '--', ...touched, SKILLS_MIRROR]) !== 0)
			throw new Error('Staging failed.');
		const ratchet = run(process.execPath, [RATCHET]);
		console.log(
			ratchet === 0 ? 'Product-name ratchet: ok.' : 'Product-name ratchet: FAILED, see above.'
		);
		if (ratchet !== 0) process.exitCode = 1;
	}
	console.log('\nManual actions after a rename:');
	for (const action of products.manifest.manual_actions) console.log(`  - ${action}`);
}

if (require.main === module) {
	try {
		main();
	} catch (error) {
		console.error(`rename-product: ${error.message}`);
		process.exitCode = 1;
	}
}

module.exports = {
	parseArgs,
	planRename,
	literalPairs,
	rewriteLiterals,
	literalHolders,
	mountCopies
};
