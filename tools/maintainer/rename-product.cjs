// tools/maintainer/rename-product.cjs

/**
 * ==============================================================================
 * MODULE: Product Rename Command
 * DESCRIPTION:
 * Renames a product in one command (rename plan phase 0e): edits
 * manifest/products.json, moving every replaced value to the product's
 * `former` list (so the product-name ratchet keeps refusing it), rewrites every
 * replaced name in the tracked texts that still type it, moves the files and
 * the site routes named after it, regenerates everything, runs the ratchet,
 * stages the result and prints the manual checklist (`manual_actions`). History
 * and evidence stay as written (`literal_holders.exclude`), and so do the
 * repository's own folders (product-rewrite.cjs). Dry run by default. The folder migration of each driver
 * reads `former`, so the folders of the replaced name move at the next start
 * with no other edit (maintainer decisions, 2026-12-16).
 *
 * USAGE:
 *   node <this file> --product app --name Newname [--apply]
 *   (the same) --product app --to-target [--apply]
 *   (the same) --product lab --set display="New Lab" [--apply]
 *   node <this file> --reverse-dns-to-target [--apply]
 * {docs.tooling}/rename-product.md documents it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');
const { BASELINES, readText, scannedFiles } = require('../lib/quality/literal-ratchet.cjs');
const { followDigests } = require('../lib/digest-follow.cjs');
const { followIdentities } = require('../lib/source-identities.cjs');
const { restampTranslations } = require('../lib/translation-prints.cjs');
const { rewriter } = require('../lib/product-rewrite.cjs');

const GENERATE = repoPaths.rel('tools.build', 'generators/gen-all.cjs');
const SKILLS_SYNC = repoPaths.rel('tools', 'agents', 'sync-skills.cjs');
const RATCHET = repoPaths.rel('tools.test', 'test-product-name-literals.cjs');

/**
 * Parses the command line.
 * @param {string[]} argv Arguments after the script.
 * @returns {{product: string|null, name: string|null, toTarget: boolean, set: Record<string,string>,
 *   reverseDnsToTarget: boolean, reverseDns: string|null, apply: boolean}}
 */
function parseArgs(argv) {
	const opts = {
		product: null,
		name: null,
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
		else if (arg === '--name') opts.name = next();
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
	const productChange = opts.name || opts.toTarget || Object.keys(opts.set).length > 0;
	if (productChange && !opts.product)
		throw new Error('--name, --to-target and --set need --product.');
	if (opts.product && !productChange)
		throw new Error('--product needs --name, --to-target or --set.');
	if (!productChange && !opts.reverseDnsToTarget && !opts.reverseDns)
		throw new Error('Nothing to rename.');
	return opts;
}

/**
 * Every field of a product for one new name, each cased as its current value is.
 * @param {Record<string, string>} current The product's current fields.
 * @param {string} name The new name, one capitalized word.
 * @returns {Record<string, string>}
 */
function fieldsOf(current, name) {
	if (!/^[A-Z][a-z]+$/.test(name))
		throw new Error('--name takes one capitalized word; give the others field by field (--set).');
	const cased = (value) => {
		if (value === value.toUpperCase()) return name.toUpperCase();
		return value === value.toLowerCase() ? name.toLowerCase() : name;
	};
	return Object.fromEntries(Object.entries(current).map(([field, value]) => [field, cased(value)]));
}

/**
 * The fields a command line asks to rename.
 * @param {object} manifest The products manifest.
 * @param {ReturnType<typeof parseArgs>} opts
 * @returns {Record<string, string>}
 */
function wantedFields(manifest, opts) {
	const product = manifest.products[opts.product];
	if (!product) throw new Error(`Unknown product "${opts.product}".`);
	const wanted = {
		...(opts.toTarget ? product.target : {}),
		...(opts.name ? fieldsOf(product.current, opts.name) : {}),
		...opts.set
	};
	if (!Object.keys(wanted).length) throw new Error(`products.${opts.product}.target is empty.`);
	for (const [field, value] of Object.entries(wanted)) {
		if (!Object.hasOwn(product.current, field))
			throw new Error(`products.${opts.product} has no current "${field}".`);
		if (typeof value !== 'string' || value === '')
			throw new Error(`${field} must be a non-empty string.`);
	}
	return wanted;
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
		const { current, former, target } = next.products[opts.product] ?? {};
		const replaced = {};
		for (const [field, value] of Object.entries(wantedFields(manifest, opts))) {
			if (current[field] === value) continue;
			replaced[field] = current[field];
			changes.push(`products.${opts.product}.${field}: ${current[field]} -> ${value}`);
			current[field] = value;
			// The settled name is the one just given, or the documents keep the old one.
			if (field in target) target[field] = value;
		}
		if (Object.keys(replaced).length) former.push(replaced);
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
 * The literal replacements of a rename, longest first: the reverse-DNS root when
 * it changes, and each replaced value of the product. One old value that two
 * fields share must be renamed in both, to one new value: a text cannot tell
 * which field it spells.
 * @param {object} manifest The current products manifest.
 * @param {object} next The renamed manifest.
 * @param {string|null} product The renamed product id.
 * @returns {{from: string, to: string}[]}
 */
function literalPairs(manifest, next, product) {
	const pairs = new Map([[manifest.reverse_dns.current, next.reverse_dns.current]]);
	const before = product ? manifest.products[product].current : {};
	const after = product ? next.products[product].current : {};
	for (const [field, value] of Object.entries(before)) {
		if (pairs.has(value) && pairs.get(value) !== after[field])
			throw new Error(`"${value}" is renamed to both "${pairs.get(value)}" and "${after[field]}".`);
		pairs.set(value, after[field]);
	}
	return [...pairs]
		.filter(([from, to]) => from !== to)
		.map(([from, to]) => ({ from, to }))
		.sort((a, b) => b.from.length - a.from.length);
}

/**
 * The ratchet baselines after the moves: they count by path, so the counts of a
 * moved file move with it.
 * @param {Map<string, string>} moves
 * @returns {Map<string, string>} The new text of each baseline that changes.
 */
function movedBaselines(moves) {
	const texts = new Map();
	for (const rel of BASELINES) {
		const text = readText(rel);
		const moved = text.replace(/"([^"\n]+\/[^"\n]+|[^"\n]+\.\w+)"(?=:)/g, (key, name) => {
			const file = repoPaths.expand(name);
			return moves.has(file) ? `"${repoPaths.toTemplate(moves.get(file))}"` : key;
		});
		if (moved !== text) texts.set(rel, moved);
	}
	return texts;
}

/**
 * What a rename does to the tree: the tracked files outside history and
 * evidence whose text or path carries a replaced name.
 * @param {object} manifest The products manifest.
 * @param {{from: string, to: string}[]} pairs
 * @returns {{texts: Map<string, string>, moves: Map<string, string>,
 *   rewrite: (text: string) => string}} The new text of each file, the new path of
 *   each file that moves, and the rule both follow.
 */
function planTree(manifest, pairs) {
	const rewrite = rewriter(pairs, repoPaths.resolveIds(repoPaths.manifest));
	const texts = new Map();
	const originals = new Map();
	const moves = new Map();
	const files = scannedFiles({
		exemptGlobs: [...manifest.literal_holders.exclude, ...repoPaths.manifest.history],
		// The path ids are no product text: move-folder.cjs owns them. Generated files
		// stay in: some are written in part only, and the generators run after.
		exemptFiles: [products.MANIFEST_REL, repoPaths.MANIFEST_REL]
	});
	for (const rel of files) {
		const to = rewrite(rel);
		if (to !== rel) moves.set(rel, to);
		const text = readText(rel);
		if (text === null) continue;
		originals.set(rel, text);
		const renamed = rewrite(text, rel);
		if (renamed !== text) texts.set(rel, renamed);
	}
	restampTranslations(texts, originals);
	followDigests(texts, originals);
	followIdentities(texts, originals, rewrite);
	for (const [rel, text] of movedBaselines(moves)) texts.set(rel, text);
	return { texts, moves, rewrite };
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

/** Refuses to rename over work that is not committed. */
function refuseDirty() {
	const out = spawnSync('git', ['status', '--porcelain'], {
		cwd: repoPaths.REPO_ROOT,
		encoding: 'utf8',
		maxBuffer: 1 << 28
	});
	// An answer past the cap can end Git and still read as status 0: the cut text
	// would look like a clean tree.
	if (out.error) throw new Error(`git status failed: ${out.error.message}`);
	if (out.status !== 0) throw new Error(`git status failed: ${out.stderr}`);
	if (out.stdout.trim()) throw new Error(`Commit or discard these changes first:\n${out.stdout}`);
}

/** Runs one step of the rename and names it when it fails. */
function step(what, cmd, args) {
	if (run(cmd, args) !== 0) throw new Error(`${what} failed.`);
}

/** Writes the renamed tree and stages it. */
function apply(next, { texts, moves, rewrite }) {
	refuseDirty();
	const at = (rel) => path.join(repoPaths.REPO_ROOT, rel);
	// Git would stop on a taken name with the texts already rewritten. A case-only
	// rename finds its own file on macOS and Windows.
	const taken = [...moves].find(
		([rel, to]) => rel.toLowerCase() !== to.toLowerCase() && fs.existsSync(at(to))
	);
	if (taken) throw new Error(`${taken[1]} already exists.`);
	next.literal_holders.include = next.literal_holders.include.map((holder) => rewrite(holder));
	fs.writeFileSync(at(products.MANIFEST_REL), `${JSON.stringify(next, null, '\t')}\n`);
	for (const [rel, text] of texts) fs.writeFileSync(at(rel), text);
	for (const [rel, to] of moves) {
		fs.mkdirSync(path.dirname(at(to)), { recursive: true });
		step(`Moving ${rel}`, 'git', ['mv', '--', rel, to]);
	}
	// The format gate owns JSON layout: let Prettier fold what stringify expanded.
	step('Formatting', process.execPath, [
		require.resolve('prettier/bin/prettier.cjs'),
		'--write',
		products.MANIFEST_REL
	]);
	step('Regeneration', process.execPath, [GENERATE]);
	// The Claude skill mirror copies the rewritten skill Markdown.
	step('Skill mirror regeneration', process.execPath, [SKILLS_SYNC, 'write']);
	// The tree was clean, so every change in it is the rename's.
	step('Staging', 'git', ['add', '-A']);
	const ratchet = run(process.execPath, [RATCHET, '--totals']);
	console.log(`Product-name ratchet: ${ratchet === 0 ? 'ok.' : 'FAILED, see above.'}`);
	if (ratchet !== 0) process.exitCode = 1;
}

function main() {
	const opts = parseArgs(process.argv.slice(2));
	const { next, changes } = planRename(products.manifest, opts);
	const pairs = literalPairs(products.manifest, next, opts.product);
	const tree = planTree(products.manifest, pairs);
	console.log(opts.apply ? 'Renaming:' : 'Dry run (add --apply to act):');
	for (const line of changes) console.log(`  ${line}`);
	for (const [from, to] of tree.moves) console.log(`  ${from} -> ${to}`);
	console.log(`Files rewritten: ${[products.MANIFEST_REL, ...tree.texts.keys()].join(', ')}`);
	console.log(`Then: node ${GENERATE}; node ${RATCHET} --totals`);
	if (opts.apply) apply(next, tree);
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

module.exports = { parseArgs, planRename, literalPairs, planTree };
