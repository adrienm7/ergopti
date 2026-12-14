// tools/maintainer/rename-product.cjs

/**
 * ==============================================================================
 * MODULE: Product Rename Command
 * DESCRIPTION:
 * Renames a product in one command (rename plan phase 0e): edits
 * manifest/products.json, moving every replaced value to the product's
 * `former` list (so the product-name ratchet keeps refusing it), regenerates
 * the projections, runs the ratchet, stages exactly the files it wrote and
 * prints the manual checklist (`manual_actions`). Dry run by default.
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
const products = require('../lib/products.cjs');
const { OUTPUTS } = require('../codegen/codegen-repo-paths.cjs');

const CODEGEN = repoPaths.rel('tools.codegen', 'codegen-repo-paths.cjs');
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
	const touched = [products.MANIFEST_REL, ...Object.values(OUTPUTS)];
	console.log(opts.apply ? 'Renaming:' : 'Dry run (add --apply to act):');
	for (const line of changes) console.log(`  ${line}`);
	console.log(`Files written: ${touched.join(', ')}`);
	console.log(`Then: node ${CODEGEN}; node ${RATCHET}`);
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
		if (run(process.execPath, [CODEGEN]) !== 0) throw new Error('Regeneration failed.');
		if (run('git', ['add', '--', ...touched]) !== 0) throw new Error('Staging failed.');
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

module.exports = { parseArgs, planRename };
