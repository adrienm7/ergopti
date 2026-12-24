// tools/lib/competitors.cjs

/**
 * ==============================================================================
 * MODULE: Competitors Registry
 * DESCRIPTION:
 * Loads the competitors.json of every module folder, validates each one
 * against manifest/competitors.schema.json and the cross-file rules, and
 * projects them for the README Competitors sections and the site comparison
 * tables. The maintainer decided on 2026-12-21 that competitors are tracked
 * per module, so this registry is the only place they are read from.
 *
 * FEATURES & RATIONALE:
 * 1. One schema, one validator: the module registry's schema-subset
 *    validator reads manifest/competitors.schema.json, so editors and the
 *    gate read one file.
 * 2. Fail closed on coverage: every user-facing module must hold a
 *    competitors.json; an internal module is exempt only with a written
 *    reason in INTERNAL_MODULES, and a stale exemption is refused too.
 * 3. One source per product: the platforms, licence, price and links of a
 *    product live in exactly one owner entry; any other module references it
 *    by id with product_ref. A feature fact stated by two modules for the same
 *    product must agree, so the comparison never shows two answers.
 * 4. Versioned facts: each product names the version compared and the day
 *    it was checked, a fact may override either, and our own column names
 *    the commit it reflects, read from Git rather than typed. Facts older
 *    than STALE_AFTER_DAYS before the commit date are reported.
 * 5. Offline: only the form of each link is checked here, because CI has no
 *    network; {tools.maintainer}/check-competitor-links.cjs fetches them on
 *    demand.
 * 6. Pure core: validateCompetitors() takes file contents, so the gate's
 *    self-tests plant broken files without touching the tree.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const repoPaths = require('./repo-paths.cjs');
const modules = require('./modules.cjs');
const productNames = require('./products.cjs');

/** The file every user-facing module folder holds. */
const COMPETITORS_FILE = 'competitors.json';

/** The schema every competitors.json follows, beside the module schema. */
const SCHEMA_REL = path.posix.join(
	path.posix.dirname(repoPaths.MANIFEST_REL),
	'competitors.schema.json'
);

/** The markers around the generated Competitors section of a README. */
const README_BEGIN = '<!-- competitors:begin (generated from competitors.json) -->';
const README_END = '<!-- competitors:end -->';

/** The command that rewrites every README section. */
const REGENERATE = `node ${repoPaths.rel('tools.codegen', 'codegen-competitors-readme.cjs')}`;

/**
 * Module folders with no module.json that still face users. The desktop app
 * is not a module yet (restructure in progress) but owns tap-hold, remapping,
 * gestures and the launcher, which have competitors of their own.
 */
const EXTRA_MODULE_DIRS = Object.freeze([repoPaths.expand('{ergoptia}')]);

/**
 * Modules with no competitor of their own, by name, with the reason. A user
 * never chooses between them and another product; their parent module's file
 * covers the comparison.
 */
const INTERNAL_MODULES = Object.freeze({
	corpus: 'Internal text corpora the analyzer and optimizer read; the analysis modules compare.',
	format: 'The internal layout file format; the layouts and editor modules compare.',
	generator: 'The build step that emits driver layout files; the layouts module compares.',
	i18n: 'The internal translation tables of every surface; nothing to choose instead.',
	'hotstrings-web': 'The browser adapter of the hotstrings engine; {hotstrings} compares.',
	emulator:
		'The website demo that joins the web adapters; the modules it emulates and the app compare.',
	'keyboard-web':
		'The browser adapter of CapsWord, the navigation layer and the repeat keys; {ergoptia} compares.',
	'tap-hold':
		'The tap-hold decisions of the drivers and the browser; {ergoptia} compares with the remappers.',
	'ergotype-engine': 'The engine of the typing trainer; {ergotype} compares.',
	'layout-optimot': "Another author's layout, published as data; the layouts module compares.",
	video: 'The promotional video sources; no user installs them.'
});

/**
 * After how many days a checked fact is reported as stale. The age is counted
 * up to the date of the checked-out commit, never the wall clock, so a CI run
 * of a given commit always gives the same verdict.
 */
const STALE_AFTER_DAYS = 180;

/** One day, in milliseconds. */
const DAY_MS = 24 * 60 * 60 * 1000;

/** The display names of the platforms, in display order. */
const PLATFORM_NAMES = Object.freeze({
	windows: 'Windows',
	macos: 'macOS',
	linux: 'Linux',
	web: 'web',
	ios: 'iOS',
	android: 'Android',
	firmware: 'keyboard firmware',
	service: 'hosted service'
});

// ---------------------------------------------------------------------------
// Validation
// ---------------------------------------------------------------------------

/**
 * Validates a value against one definition of the schema.
 * @param {unknown} value The value.
 * @param {object} schema The whole schema.
 * @param {string} def The $defs name.
 * @param {string} where JSON pointer prefix for messages.
 * @returns {string[]} Every violation.
 */
function validateDef(value, schema, def, where) {
	return modules
		.validateManifest(value, { $defs: schema.$defs, $ref: `#/$defs/${def}` })
		.map((e) => where + e.replace(/^\(root\)/u, ''));
}

/**
 * Validates one parsed competitors.json against the schema. Each entry is
 * checked against the form its keys select, so a broken entry reports its
 * real problem rather than "matches 0 of the allowed forms".
 * @param {unknown} file The parsed file.
 * @param {object} schema The parsed schema.
 * @returns {string[]} Every violation, empty when valid.
 */
function validateFile(file, schema) {
	const root = { ...schema, properties: { ...schema.properties } };
	root.properties.competitors = { type: 'array', minItems: 1 };
	const errors = modules.validateManifest(file, root);
	const entries = file && Array.isArray(file.competitors) ? file.competitors : [];
	entries.forEach((entry, i) => {
		const def =
			entry && typeof entry === 'object' && Object.hasOwn(entry, 'product_ref')
				? 'referenceEntry'
				: 'ownerEntry';
		errors.push(...validateDef(entry, schema, def, `/competitors/${i}`));
	});
	return errors;
}

/**
 * Lists the duplicates of a list.
 * @param {string[]} values The values.
 * @returns {string[]} Each value seen more than once.
 */
function duplicates(values) {
	const seen = new Set();
	const twice = new Set();
	for (const v of values) (seen.has(v) ? twice : seen).add(v);
	return [...twice];
}

/**
 * A path template: `{id}` alone or starting a path. A fact may quote a
 * product's own `{clipboard}` or `{cursor}` slot, which stays as written.
 */
const PATH_TEMPLATE = /\{([\w.]+)\}(?=\/)|^\{([\w.]+)\}$/g;

/**
 * Fills the `{id}` path templates and `{@name}` product placeholders of a
 * parsed file, so no file types a repository path or a product name and every
 * reader sees the resolved text.
 * @param {unknown} value A parsed value.
 * @returns {unknown} A copy with every string filled.
 * @throws {Error} On an unknown path id or product placeholder.
 */
function resolveText(value) {
	if (typeof value === 'string')
		return productNames.fillText(
			value.replace(PATH_TEMPLATE, (_, start, whole) => repoPaths.rel(start || whole))
		);
	if (Array.isArray(value)) return value.map(resolveText);
	if (value === null || typeof value !== 'object') return value;
	return Object.fromEntries(Object.entries(value).map(([k, v]) => [k, resolveText(v)]));
}

/**
 * Tells whether an entry owns a product that must state its price and does not.
 * @param {object} entry A competitor entry.
 * @returns {boolean} True when the price is missing and required.
 */
function lacksPrice(entry) {
	const product = entry.product;
	return Boolean(product) && product.category !== 'layout' && product.price === undefined;
}

/**
 * Lists our own notes that hold a typed figure. A number about the project is
 * generated from its sources and a competitor's own number belongs to its
 * facts or notes: typed among the differences, either would go stale unseen.
 * A digit inside a name (Optim7, X11) is no figure.
 * @param {object} entry A competitor entry.
 * @returns {string[]} The faulty notes.
 */
function typedFigures(entry) {
	return entry.differences.filter((text) => /(?<!\p{L})\d/u.test(text));
}

/**
 * Validates every competitors.json and the rules that span files.
 * @param {{dir: string, text: string | null}[]} sources Each module folder
 * that must or may hold a file, with its content (null when absent).
 * @param {{schema: object, required: Set<string>}} options The parsed schema
 * and the folders that must hold a file.
 * @returns {{dir: string, module: string, file: object}[]} The parsed files,
 * sorted by folder.
 * @throws {Error} Listing every problem when any rule is broken.
 */
function validateCompetitors(sources, { schema, required }) {
	const problems = [];
	const files = [];
	for (const { dir, text } of sources) {
		const label = `${dir}/${COMPETITORS_FILE}`;
		if (text === null) {
			if (required.has(dir))
				problems.push(
					`${label}: missing; every user-facing module lists its competitors (schema ${SCHEMA_REL})`
				);
			continue;
		}
		let file;
		try {
			file = JSON.parse(text);
		} catch (error) {
			problems.push(`${label}: invalid JSON (${error.message})`);
			continue;
		}
		const errors = validateFile(file, schema);
		if (errors.length) {
			problems.push(...errors.map((e) => `${label}: ${e}`));
			continue;
		}
		let resolved;
		try {
			resolved = resolveText(file);
		} catch (error) {
			problems.push(`${label}: ${error.message}`);
			continue;
		}
		file = resolved;
		for (const id of duplicates(file.competitors.map((c) => c.id)))
			problems.push(`${label}: competitor « ${id} » is listed twice`);
		for (const key of duplicates((file.ergopti || []).map((f) => f.key)))
			problems.push(`${label}: ergopti feature « ${key} » is listed twice`);
		for (const entry of file.competitors) {
			for (const key of duplicates(entry.features.map((f) => f.key)))
				problems.push(`${label}: ${entry.id} feature « ${key} » is listed twice`);
			for (const text of typedFigures(entry))
				problems.push(`${label}: ${entry.id} difference holds a typed figure (« ${text} »)`);
			if (lacksPrice(entry))
				problems.push(`${label}: ${entry.id} missing « price »; only a layout may omit it`);
			if (entry.product)
				for (const url of duplicates((entry.product.references || []).map((r) => r.url)))
					problems.push(`${label}: ${entry.id} reference ${url} is listed twice`);
			if (entry.product_ref === dir)
				problems.push(`${label}: ${entry.id} references its own file; hold the product block`);
		}
		files.push({ dir, module: path.posix.basename(dir), file });
	}

	const owners = new Map();
	for (const { dir, file } of files)
		for (const entry of file.competitors)
			if (entry.product) {
				const other = owners.get(entry.id);
				if (other)
					problems.push(
						`${dir}/${COMPETITORS_FILE}: ${entry.id} product facts are also held by ${other}; ` +
							`keep one product block and write product_ref: "${other}" here`
					);
				else owners.set(entry.id, dir);
			}
	const facts = new Map();
	for (const { dir, file } of files)
		for (const entry of file.competitors) {
			if (entry.product_ref !== undefined && owners.get(entry.id) !== entry.product_ref)
				problems.push(
					`${dir}/${COMPETITORS_FILE}: ${entry.id} product_ref « ${entry.product_ref} » ` +
						(owners.has(entry.id)
							? `is wrong; ${owners.get(entry.id)} owns it`
							: 'names no file that owns it')
				);
			for (const feature of entry.features) {
				const key = `${entry.id} feature ${feature.key}`;
				const shared = JSON.stringify([
					feature.support,
					feature.fact,
					feature.source,
					feature.version,
					feature.checked
				]);
				const first = facts.get(key);
				if (!first) facts.set(key, { dir, shared });
				else if (first.shared !== shared)
					problems.push(
						`${dir}/${COMPETITORS_FILE}: ${key} diverges from ${first.dir}; one product has one answer`
					);
			}
		}
	if (problems.length) throw new Error(`invalid competitors files:\n  ${problems.join('\n  ')}`);
	return files.sort((a, b) => (a.dir < b.dir ? -1 : a.dir > b.dir ? 1 : 0));
}

// ---------------------------------------------------------------------------
// Repository loader
// ---------------------------------------------------------------------------

/**
 * Lists the module folders that may hold a competitors.json and the ones that
 * must.
 * @param {ReturnType<typeof modules.loadModules>} registry The module registry.
 * @returns {{dirs: string[], required: Set<string>, problems: string[]}} The
 * candidate folders, the required ones and the stale exemptions.
 */
function scope(registry) {
	const problems = [];
	const named = registry.filter((m) => m.kind !== 'catalog');
	const names = new Set(named.map((m) => m.name));
	for (const name of Object.keys(INTERNAL_MODULES))
		if (!names.has(name))
			problems.push(`INTERNAL_MODULES names « ${name} », which is no module; remove it`);
	const dirs = [...named.map((m) => m.dir), ...EXTRA_MODULE_DIRS];
	const required = new Set([
		...named.filter((m) => !Object.hasOwn(INTERNAL_MODULES, m.name)).map((m) => m.dir),
		...EXTRA_MODULE_DIRS
	]);
	return { dirs, required, problems };
}

/**
 * Loads and validates every competitors.json of a repository checkout.
 * @param {string} [root] The repository root; the current checkout by default.
 * @returns {ReturnType<typeof validateCompetitors>} The parsed files.
 */
function loadCompetitors(root = repoPaths.REPO_ROOT) {
	const files = modules.repositoryFiles(root);
	const fileSet = new Set(files);
	const { dirs, required, problems } = scope(modules.loadModules(root, files));
	for (const dir of dirs)
		if (!required.has(dir) && fileSet.has(`${dir}/${COMPETITORS_FILE}`))
			problems.push(
				`${dir}/${COMPETITORS_FILE}: the module is exempt as internal; remove the file or the exemption`
			);
	if (problems.length) throw new Error(`invalid competitors scope:\n  ${problems.join('\n  ')}`);
	const schema = JSON.parse(fs.readFileSync(path.join(root, SCHEMA_REL), 'utf8'));
	const sources = dirs.map((dir) => {
		const rel = `${dir}/${COMPETITORS_FILE}`;
		return { dir, text: fileSet.has(rel) ? fs.readFileSync(path.join(root, rel), 'utf8') : null };
	});
	return validateCompetitors(sources, { schema, required });
}

// ---------------------------------------------------------------------------
// Projections
// ---------------------------------------------------------------------------

/**
 * Indexes the owner entry of every product.
 * @param {ReturnType<typeof validateCompetitors>} files The parsed files.
 * @returns {Map<string, object>} The product block by id.
 */
function products(files) {
	const byId = new Map();
	for (const { file } of files)
		for (const entry of file.competitors) if (entry.product) byId.set(entry.id, entry.product);
	return byId;
}

/**
 * States the version and the day a fact describes: its own override, else the
 * product's.
 * @param {object} feature The feature fact.
 * @param {object} product The product block.
 * @returns {{version: string, checked: string}} What the fact was checked against.
 */
function factContext(feature, product) {
	return {
		version: feature.version || product.version,
		checked: feature.checked || product.checked
	};
}

/**
 * Lists the facts checked more than STALE_AFTER_DAYS before a reference day.
 * @param {ReturnType<typeof validateCompetitors>} files The parsed files.
 * @param {string} referenceDate The day to count up to, YYYY-MM-DD (the commit date).
 * @param {number} [days] The threshold.
 * @returns {{where: string, what: string, checked: string, age: number}[]} The stale facts.
 */
function staleFacts(files, referenceDate, days = STALE_AFTER_DAYS) {
	const reference = Date.parse(`${referenceDate}T00:00:00Z`);
	if (Number.isNaN(reference))
		throw new Error(`staleFacts: invalid reference date « ${referenceDate} »`);
	const byId = products(files);
	const stale = [];
	const check = (where, what, checked) => {
		const age = Math.floor((reference - Date.parse(`${checked}T00:00:00Z`)) / DAY_MS);
		if (age > days) stale.push({ where, what, checked, age });
	};
	for (const { dir, file } of files) {
		const where = `${dir}/${COMPETITORS_FILE}`;
		for (const entry of file.competitors) {
			const product = byId.get(entry.id);
			if (entry.product) check(where, `${entry.id} product`, product.checked);
			for (const feature of entry.features)
				if (feature.checked) check(where, `${entry.id} feature ${feature.key}`, feature.checked);
		}
	}
	return stale;
}

/**
 * Reads the commit the checkout is at: what our own column reflects and the
 * day staleness is counted up to.
 * @param {string} [root] The repository root.
 * @returns {{commit: string, date: string}} The full hash and the commit day.
 * @throws {Error} When Git cannot answer; there is no default revision.
 */
function ownRevision(root = repoPaths.REPO_ROOT) {
	const out = execFileSync('git', ['log', '-1', '--format=%H %cI', 'HEAD'], {
		cwd: root,
		encoding: 'utf8'
	}).trim();
	const [commit, iso] = out.split(' ');
	if (!/^[0-9a-f]{40}$/u.test(commit) || !iso)
		throw new Error(`ownRevision: unexpected git output « ${out} »`);
	return { commit, date: iso.slice(0, 10) };
}

/**
 * States a product's licence and price as far as they are known.
 * @param {object} product The product block.
 * @returns {string} The licence, then the price when stated.
 */
function terms(product) {
	const licence = product.licence || 'licence not stated';
	return product.price ? `${licence}, ${product.price}` : licence;
}

/**
 * Renders the Competitors section of one module's README.
 * @param {ReturnType<typeof validateCompetitors>[number]} module The module's file.
 * @param {Map<string, object>} byId The product blocks by id.
 * @returns {string} The Markdown between the markers, markers included.
 */
function renderReadmeSection(module, byId) {
	const lines = [README_BEGIN, ''];
	lines.push(
		'Facts, sources and dates live in [competitors.json](competitors.json); edit it, then',
		`run \`${REGENERATE}\`.`,
		''
	);
	for (const entry of module.file.competitors) {
		const p = byId.get(entry.id);
		const platforms = p.platforms
			.map((k) => {
				if (!Object.hasOwn(PLATFORM_NAMES, k))
					throw new Error(`renderReadmeSection: platform « ${k} » has no display name`);
				return PLATFORM_NAMES[k];
			})
			.join(', ');
		lines.push(
			`- **[${p.name}](${p.url})**, compared with ${p.version} on ${p.checked} (${platforms}; ${terms(p)}).`
		);
		if (entry.summary) lines.push(`  - ${entry.summary}`);
		if (entry.product_ref !== undefined)
			lines.push(
				`  Shared facts: [${entry.product_ref}](${path.posix.relative(module.dir, entry.product_ref)}/${COMPETITORS_FILE}).`
			);
		for (const r of p.references || [])
			lines.push(`  - [${r.label}](${r.url})${r.why ? `: ${r.why}` : ''}`);
		for (const b of entry.better) lines.push(`  - Does better: ${b}`);
		for (const t of entry.taken) lines.push(`  - Taken: ${t.what} (${t.ref.replace(':', ' ')})`);
		for (const d of entry.differences) lines.push(`  - Deliberate difference: ${d}`);
		if (entry.notes) lines.push(`  - ${entry.notes}`);
	}
	lines.push('', README_END);
	return lines.join('\n');
}

/**
 * Replaces the generated section of a README, which must hold the markers once.
 * @param {string} readme The README text.
 * @param {string} section The rendered section.
 * @returns {string} The README with the section replaced.
 * @throws {Error} When the markers are missing or repeated.
 */
function replaceReadmeSection(readme, section) {
	const begin = readme.indexOf(README_BEGIN);
	const end = readme.indexOf(README_END);
	if (
		begin < 0 ||
		end < begin ||
		readme.indexOf(README_BEGIN, begin + 1) >= 0 ||
		readme.indexOf(README_END, end + 1) >= 0
	)
		throw new Error(`the README must hold « ${README_BEGIN} » … « ${README_END} » exactly once`);
	return readme.slice(0, begin) + section + readme.slice(end + README_END.length);
}

/**
 * Builds a comparison table for the site: one column per product, one row per
 * feature key, each cell carrying its fact and source.
 * @param {ReturnType<typeof validateCompetitors>} files The parsed files.
 * @param {{modules: string[], competitors: string[], features: string[],
 * revision: {commit: string, date: string}}} request The module names to read,
 * the product ids (columns), the feature keys (rows) and the revision our own
 * column reflects (ownRevision()).
 * @returns {{ergopti: {commit: string, date: string}, columns: object[], rows:
 * {key: string, ergopti: object | null, cells: (object | null)[]}[]}} The table;
 * each column and cell carries the version and day it was checked; a null cell
 * has no sourced fact, which the page shows as unknown rather than as a no.
 * @throws {Error} When a module, product or feature key is unknown.
 */
function comparisonTable(files, request) {
	const byId = products(files);
	const chosen = request.modules.map((name) => {
		const found = files.find((f) => f.module === name);
		if (!found) throw new Error(`comparisonTable: no competitors.json for module « ${name} »`);
		return found.file;
	});
	const columns = request.competitors.map((id) => {
		const p = byId.get(id);
		if (!p) throw new Error(`comparisonTable: no product « ${id} »`);
		return {
			id,
			name: p.name,
			url: p.url,
			version: p.version,
			checked: p.checked,
			platforms: p.platforms,
			price: p.price
		};
	});
	const rows = request.features.map((key) => {
		const own = chosen.flatMap((f) => f.ergopti || []).find((f) => f.key === key) || null;
		const cells = request.competitors.map((id) => {
			const fact = chosen
				.flatMap((f) => f.competitors.filter((c) => c.id === id))
				.flatMap((c) => c.features)
				.find((f) => f.key === key);
			return fact ? { ...fact, ...factContext(fact, byId.get(id)) } : null;
		});
		if (!own && cells.every((c) => c === null))
			throw new Error(`comparisonTable: feature « ${key} » is stated by no chosen module`);
		return { key, ergopti: own, cells };
	});
	if (!request.revision || !/^[0-9a-f]{40}$/u.test(request.revision.commit))
		throw new Error('comparisonTable: request.revision must be ownRevision()');
	return { ergopti: request.revision, columns, rows };
}

module.exports = Object.freeze({
	COMPETITORS_FILE,
	SCHEMA_REL,
	README_BEGIN,
	README_END,
	REGENERATE,
	STALE_AFTER_DAYS,
	EXTRA_MODULE_DIRS,
	INTERNAL_MODULES,
	PLATFORM_NAMES,
	resolveText,
	validateFile,
	validateCompetitors,
	loadCompetitors,
	products,
	factContext,
	staleFacts,
	ownRevision,
	renderReadmeSection,
	replaceReadmeSection,
	comparisonTable
});
