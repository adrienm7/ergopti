// tools/test/test-hotstring-catalogue-collisions.cjs

/**
 * ==============================================================================
 * MODULE: Shipped Hotstring Catalogue Collisions
 * DESCRIPTION:
 * Fails on any override in the SHIPPED hotstring data that nobody decided: two
 * sections registering one case-folded trigger for the same completion kind
 * with different outputs, so one of them can never fire (`ordi★` gave the
 * abbreviation and silently hid the emoji). Every catalogue section and every
 * section of the Ergopti layout extension loads at once, as a user who ticks
 * them all gets them. An intended override is listed, with its winner and the
 * reason, in _shared/hotstrings/data/catalogue/collision_allowlist.json; a
 * listed override that no longer occurs fails too, so the list stays true.
 *
 * It also fails on a shipped entry that changes nothing: one whose output is
 * its trigger without its ★ (typing « c★ » would just give « c »), and one
 * whose output is exactly its trigger unless the allowlist's masks name it
 * with its reason (`arrê` hides `rrê` > `rru` inside « arrête »). A listed
 * mask that no longer occurs fails too.
 *
 * The detection is the JavaScript port of the drivers' collision report
 * (_shared/hotstrings/engine/matcher/collisions.lua, windows
 * matcher/collisions.ahk): it replays their shared corpus,
 * collision_report_vectors.json, before it reads the catalogue, and a fixture
 * with a planted duplicate proves the gate can fail.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { parse } = require('smol-toml');

const ROOT = path.resolve(__dirname, '..', '..');
const SHARED = path.join(ROOT, 'apps', 'ergoptia', 'src', '_shared');
const CATALOGUE = path.join(SHARED, 'hotstrings', 'data', 'catalogue');
const ALLOWLIST = path.join(CATALOGUE, 'collision_allowlist.json');
const CORPUS = path.join(SHARED, 'tests', 'corpus', 'hotstrings', 'collision_report_vectors.json');
const EXTENSION = path.join(ROOT, 'packages', 'layout', 'layouts', 'catalog', 'common', 'ergopti');
const LIMIT = 3;

// ==============================
// ======= 1/ Detection =========
// ==============================

const beats = (a, b) =>
	a.priority !== b.priority
		? a.priority > b.priority
		: a.tlen !== b.tlen
			? a.tlen > b.tlen
			: a.order < b.order;

const reasonOf = (winner, loser) =>
	winner.priority !== loser.priority
		? winner.personal && !loser.personal
			? 'personal'
			: 'priority'
		: 'order';

const isIdentity = (r) => r.output === r.trigger || (!r.exact && r.output.toLowerCase() === r.fold);

/**
 * Detects the overrides and masks of loaded records, as the drivers do.
 * @param {object[]} records Records (trigger, output, auto, exact, priority, label, personal, order).
 * @returns {{overrides: object[], masks: object[]}} The report, each list sorted by trigger.
 */
function detect(records) {
	const entries = records.map((r) => {
		const fold = r.trigger.toLowerCase();
		return {
			...r,
			auto: r.auto === true,
			exact: r.exact === true,
			personal: r.personal === true,
			fold,
			tlen: Array.from(r.trigger).length,
			key: `${fold}\u0000${r.auto === true ? 'a' : 'e'}`
		};
	});
	const byKey = new Map();
	for (const e of entries) {
		if (!byKey.has(e.key)) byKey.set(e.key, []);
		byKey.get(e.key).push(e);
	}
	const overrides = [];
	for (const list of byKey.values()) {
		if (list.length < 2) continue;
		const sorted = [...list].sort((a, b) => (beats(a, b) ? -1 : beats(b, a) ? 1 : 0));
		const winner = sorted[0];
		const seen = new Set([winner.label]);
		const losers = [];
		let reason = null;
		for (const e of sorted.slice(1)) {
			const conflicting =
				!(winner.exact && e.exact && winner.trigger !== e.trigger) && winner.output !== e.output;
			if (!seen.has(e.label) && conflicting) {
				seen.add(e.label);
				losers.push(e.label);
				reason ??= reasonOf(winner, e);
			}
		}
		if (losers.length)
			overrides.push({ trigger: winner.trigger, winner: winner.label, losers, reason });
	}
	const masks = [];
	for (const m of entries) {
		if (!isIdentity(m)) continue;
		const cps = Array.from(m.fold);
		for (let start = 1; start < cps.length; start++) {
			let hidden = null;
			for (const e of byKey.get(`${cps.slice(start).join('')}\u0000${m.auto ? 'a' : 'e'}`) ?? [])
				if (!isIdentity(e) && e.priority <= m.priority && (!hidden || beats(e, hidden))) hidden = e;
			if (hidden) {
				masks.push({
					trigger: m.trigger,
					label: m.label,
					hidden: hidden.trigger,
					hidden_label: hidden.label
				});
				break;
			}
		}
	}
	const bytes = (s) => Buffer.from(s, 'utf8');
	const byTrigger = (a, b) =>
		Buffer.compare(bytes(a.trigger), bytes(b.trigger)) ||
		Buffer.compare(bytes(a.winner ?? a.label), bytes(b.winner ?? b.label));
	overrides.sort(byTrigger);
	masks.sort(byTrigger);
	return { overrides, masks };
}

/**
 * Formats a report as the drivers' log line.
 * @param {{overrides: object[], masks: object[]}} report The report.
 * @returns {string} The line, empty when there is nothing to report.
 */
function format(report) {
	const total = report.overrides.length + report.masks.length;
	if (!total) return '';
	const items = [
		...report.overrides.map(
			(o) => `'${o.trigger}' ${o.winner} wins over ${o.losers.join(', ')} (${o.reason})`
		),
		...report.masks.map(
			(m) => `'${m.trigger}' ${m.label} masks '${m.hidden}' ${m.hidden_label} (mask)`
		)
	].slice(0, LIMIT);
	let line = `Hotstring collisions: ${report.overrides.length} overridden, ${report.masks.length} masked; ${items.join('; ')}`;
	if (total > items.length) line += `; +${total - items.length} more`;
	return `${line}.`;
}

// ==============================
// ======= 2/ Shipped data ======
// ==============================

/**
 * The shipped hotstring files with the group their sections belong to: the
 * catalogue in its index order, then the Ergopti extension's bound files.
 * @returns {{group: string, file: string}[]} One record per file.
 */
function shippedFiles() {
	const index = parse(fs.readFileSync(path.join(CATALOGUE, '_index.toml'), 'utf8'));
	const files = index.menu.categories_order.map((stem) => ({
		group: stem,
		file: path.join(CATALOGUE, `${stem}.toml`)
	}));
	for (const language of index.languages.order)
		for (const stem of index.languages[language].categories_order)
			files.push({
				group: `${language}_${stem}`,
				file: path.join(CATALOGUE, language, `${stem}.toml`)
			});
	const manifest = parse(fs.readFileSync(path.join(EXTENSION, 'manifest.toml'), 'utf8'));
	for (const [stem, binding] of Object.entries(manifest.extension.hotstring_bindings))
		files.push({
			group: binding.category,
			file: path.join(EXTENSION, 'hotstrings', `${stem}.toml`)
		});
	return files;
}

/**
 * Every rule of every shipped section, as records in registration order.
 * @returns {object[]} Records.
 */
function shippedRecords() {
	const records = [];
	for (const { group, file } of shippedFiles()) {
		const document = parse(fs.readFileSync(file, 'utf8'));
		for (const section of document._meta?.sections_order ?? []) {
			if (section === '-') continue;
			for (const block of document[section] ?? [])
				for (const [trigger, rule] of Object.entries(block))
					records.push({
						trigger,
						output: rule.output,
						auto: rule.auto_expand === true,
						exact: rule.is_case_sensitive_strict === true,
						priority: typeof rule.priority === 'number' ? rule.priority : 10,
						label: `${group}.${section}`,
						personal: false,
						order: records.length + 1
					});
		}
	}
	return records;
}

/**
 * The overrides a report holds that the allowlist does not describe, and the
 * allowlist entries the report no longer holds.
 * @param {object[]} overrides Detected overrides.
 * @param {object[]} allowed Allowlist entries.
 * @returns {{unlisted: object[], stale: object[]}} The differences.
 */
function compare(overrides, allowed) {
	const id = (o) => `${o.trigger}\u0000${o.winner}\u0000${o.losers.join('\u0001')}`;
	const listed = new Set(allowed.map(id));
	const found = new Set(overrides.map(id));
	return {
		unlisted: overrides.filter((o) => !listed.has(id(o))),
		stale: allowed.filter((o) => !found.has(id(o)))
	};
}

/**
 * The shipped entries that change nothing a user typed: those whose output is
 * their trigger without its ★, and the exact identities no listed mask names.
 * @param {object[]} records Records (trigger, output, label).
 * @param {object[]} masks Allowlisted masks (trigger, label).
 * @returns {{noops: object[], unlisted: object[], stale: object[]}} The findings.
 */
function noopEntries(records, masks) {
	const id = (r) => `${r.trigger}\u0000${r.label}`;
	const listed = new Set(masks.map(id));
	// A generated section is listed once, by its label alone.
	const sections = new Set(masks.filter((m) => m.trigger === undefined).map((m) => m.label));
	const identities = records.filter((r) => r.output === r.trigger);
	const found = new Set(identities.map(id));
	return {
		noops: records.filter(
			(r) => r.trigger.includes('★') && r.output === r.trigger.replaceAll('★', '')
		),
		unlisted: identities.filter((r) => !listed.has(id(r)) && !sections.has(r.label)),
		stale: masks.filter((m) =>
			m.trigger === undefined ? !identities.some((r) => r.label === m.label) : !found.has(id(m))
		)
	};
}

// ==============================
// ======= 3/ Checks ============
// ==============================

function main() {
	const corpus = JSON.parse(fs.readFileSync(CORPUS, 'utf8'));
	assert.ok(corpus.vectors.length >= 10, 'collision_report_vectors.json holds its vectors');
	for (const vector of corpus.vectors) {
		const report = detect(vector.records);
		assert.deepEqual(
			report,
			{ overrides: vector.expected.overrides, masks: vector.expected.masks },
			vector.id
		);
		assert.equal(format(report), vector.expected.line, `${vector.id}: line`);
	}

	const allowlist = JSON.parse(fs.readFileSync(ALLOWLIST, 'utf8'));
	for (const entry of allowlist.entries)
		assert.ok(
			typeof entry.why === 'string' && entry.why.length > 20,
			`${entry.trigger}: an allowed override says why`
		);

	// The gate can fail: a planted duplicate in an otherwise allowed set.
	const planted = detect([
		{ trigger: 'ordi★', output: 'ordinateur', auto: true, priority: 10, label: 'a.one', order: 1 },
		{
			trigger: 'ordi★',
			output: '💻',
			auto: true,
			exact: true,
			priority: 10,
			label: 'b.two',
			order: 2
		}
	]);
	assert.equal(
		compare(planted.overrides, allowlist.entries).unlisted.length,
		1,
		'a planted override is caught'
	);

	for (const mask of allowlist.masks)
		assert.ok(
			typeof mask.why === 'string' && mask.why.length > 20,
			`${mask.trigger}: an allowed mask says why`
		);

	// The no-op gate can fail: a ★ entry giving its bare trigger back and an
	// unlisted identity, beside a listed mask (report of 2026-12-09, « c → c »).
	const plantedNoops = noopEntries(
		[
			{ trigger: 'c★', output: 'c', label: 'a.one' },
			{ trigger: 'cest', output: 'cest', label: 'a.one' },
			{ trigger: 'arrê', output: 'arrê', label: 'magickey.repeat_corrections' },
			{ trigger: 'c★', output: 'c’est', label: 'a.two' }
		],
		allowlist.masks
	);
	assert.deepEqual(
		[plantedNoops.noops.map((r) => r.output), plantedNoops.unlisted.map((r) => r.trigger)],
		[['c'], ['cest']],
		'a planted no-op entry and an unlisted identity are caught'
	);

	const records = shippedRecords();
	const report = detect(records);
	const { unlisted, stale } = compare(report.overrides, allowlist.entries);
	const noops = noopEntries(records, allowlist.masks);
	const failures = [
		...unlisted.map(
			(o) =>
				`'${o.trigger}' ${o.winner} hides ${o.losers.join(', ')} (${o.reason}): remove one, or list it with its reason`
		),
		...stale.map((o) => `allowlisted '${o.trigger}' no longer collides: drop its entry`),
		...noops.noops.map(
			(r) => `'${r.trigger}' ${r.label} only drops its ★ ('${r.output}'): remove it`
		),
		...noops.unlisted.map(
			(r) =>
				`'${r.trigger}' ${r.label} types its trigger back: remove it, or list it as a mask with its reason`
		),
		...noops.stale.map(
			(m) => `listed mask '${m.trigger}' ${m.label} no longer occurs: drop its entry`
		)
	];
	if (failures.length) {
		console.error('\x1b[31m[FAIL] shipped hotstring catalogue collisions:\x1b[0m');
		for (const failure of failures) console.error(`    - ${failure}`);
		process.exit(1);
	}
	console.log(
		`\x1b[32m[OK] ${report.overrides.length} shipped override(s), all allowlisted; ${report.masks.length} mask(s); ` +
			`${allowlist.masks.length} listed identity mask(s), no no-op entry; ` +
			`${corpus.vectors.length} report vector(s).\x1b[0m`
	);
}

module.exports = { detect, format, compare, noopEntries };

if (require.main === module) main();
