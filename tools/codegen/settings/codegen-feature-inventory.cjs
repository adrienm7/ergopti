// tools/codegen/settings/codegen-feature-inventory.cjs

/**
 * ============================================================================
 * MODULE: Feature Inventory Projection
 * DESCRIPTION:
 * Projects the shared configuration, action and menu catalogues to a review queue; the website's
 * content reads the actions from the same rows (codegen-site-content.cjs).
 * A missing manifest entry is not proof that the user-facing capability is absent.
 * ============================================================================
 */

'use strict';

const fs = require('fs');
const { execFileSync } = require('child_process');
const path = require('path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { derived } = require('../../lib/host/derived-cache.cjs');
const { fillCatalogue } = require('../../lib/product/products.cjs');
const toml = require('smol-toml');
const { loadFeatureModel } = require('../../build/generators/build-features-manifest.js');
const { loadBehaviors } = require('../../lib/features/behavior-capabilities.cjs');

const ROOT = path.resolve(__dirname, '../../..');
const OUT_MD = repoPaths.rel('ergoptia.docs', '_generated/feature-inventory.md');
const OUT_BEHAVIOR_MD = repoPaths.rel('ergoptia.docs', '_generated/behavior-inventory.md');
const OS = { windows: 'ahk', macos: 'hs', linux: 'linux' };

const OUT_HIDDEN_REASONS = repoPaths.expand('{ergoptia.shared}/menu/data/hidden_row_reasons.json');

/**
 * The relative link from a generated Markdown file to a repository file.
 * @param {string} from Repository path of the Markdown file.
 * @param {string} target Repository path of the linked file.
 * @returns {string} Link target.
 */
function linkFrom(from, target) {
	return path.posix.relative(path.posix.dirname(from), target);
}

// The reason of every hidden restricted menu row, keyed by `section` or `section.row`.
function loadHiddenReasons() {
	return JSON.parse(fs.readFileSync(path.join(ROOT, OUT_HIDDEN_REASONS), 'utf8'));
}

// A section reason applies only when it describes precisely the same drivers.
function withSectionReasons(features, sections) {
	return features.map((feature) => {
		if (feature.reason_key) return feature;
		const parts = feature.section.split('.');
		while (parts.length) {
			let section = sections;
			for (const part of parts) section = section?.[part];
			if (section?.reason_key && Array.isArray(section.platforms)) {
				const same =
					section.platforms.length === feature.platforms.length &&
					section.platforms.every((platform) => feature.platforms.includes(platform));
				if (same) return { ...feature, reason_key: section.reason_key };
				return feature;
			}
			parts.pop();
		}
		return feature;
	});
}

/** The settings, each with its platforms and why one lacks it. */
function featureRows(features, locales) {
	if (features.length < 300) throw new Error('Feature inventory unexpectedly small');
	const seen = new Set();
	return features.map((feature) => {
		if (seen.has(feature.path)) throw new Error(`Duplicate path: ${feature.path}`);
		seen.add(feature.path);
		if (
			!feature.platforms.length ||
			feature.platforms.some((p) => !Object.values(OS).includes(p))
		) {
			throw new Error(`Invalid platforms: ${feature.path}`);
		}
		if (
			feature.platforms.length < Object.keys(OS).length &&
			(!feature.reason_key || !locales.en[feature.reason_key] || !locales.fr[feature.reason_key])
		) {
			throw new Error(`Missing translated platform reason: ${feature.path}`);
		}
		const labels = Object.fromEntries(
			['fr', 'en'].map((lang) => [lang, locales[lang][feature.description_key] || feature.path])
		);
		return {
			path: feature.path,
			family: feature.family,
			labels,
			platforms: Object.fromEntries(
				Object.entries(OS).map(([os, key]) => [os, feature.platforms.includes(key)])
			),
			reason_key: feature.reason_key || null,
			reason: feature.reason_key
				? Object.fromEntries(
						['fr', 'en'].map((lang) => [lang, locales[lang][feature.reason_key] || ''])
					)
				: null
		};
	});
}

/** The actions a key or a gesture runs, one platform's reason and equivalents where it lacks one. */
function catalogueRows(actions, locales) {
	const rows = [];
	for (const family of ['sg_actions', 'ax_actions']) {
		for (const [id, action] of Object.entries(actions[family])) {
			const platforms = action.platform === 'all' ? Object.values(OS) : action.platform.split(',');
			if (!platforms.length || platforms.some((key) => !Object.values(OS).includes(key)))
				throw new Error(`Invalid action platforms: ${id}`);
			const reasons = {};
			for (const [os, key] of Object.entries(OS)) {
				if (!platforms.includes(key)) {
					const reason = action[`reason_${key}`];
					if (!reason || !locales.en[reason]) throw new Error(`Missing action reason: ${id} ${os}`);
					reasons[os] = {
						en: locales.en[reason],
						fr: locales.fr[reason] || locales.en[reason],
						equivalents: action[`equivalent_${key}`] || []
					};
				}
			}
			rows.push({
				path: `${family}.${id}`,
				labels: Object.fromEntries(
					['fr', 'en'].map((lang) => [lang, locales[lang][`${family}.${id}`] || id])
				),
				platforms: Object.fromEntries(
					Object.entries(OS).map(([os, key]) => [os, platforms.includes(key)])
				),
				reasons
			});
		}
	}
	return rows;
}

/** What a layer key can do. */
function layerRows(layers, locales) {
	const rows = [];
	for (const family of ['actions', 'modifiers', 'source_kinds', 'parameters']) {
		for (const [id, entry] of Object.entries(layers[family] || {})) {
			const available =
				entry.platforms ||
				Object.keys(OS).filter((os) => entry[os] !== undefined || entry.all !== undefined);
			if (!available.length || available.some((os) => !Object.hasOwn(OS, os)))
				throw new Error(`Invalid layer platforms: ${family}.${id}`);
			const reasons = {};
			for (const os of Object.keys(OS).filter((os) => !available.includes(os))) {
				if (!entry.reason_key || !locales.en[entry.reason_key])
					throw new Error(`Missing layer reason: ${family}.${id}`);
				reasons[os] = {
					en: locales.en[entry.reason_key],
					fr: locales.fr[entry.reason_key] || locales.en[entry.reason_key],
					equivalents: []
				};
			}
			rows.push({
				path: `layers.${family}.${id}`,
				labels: Object.fromEntries(
					['fr', 'en'].map((lang) => [lang, locales[lang][`sg_actions.${id}`] || id])
				),
				platforms: Object.fromEntries(Object.keys(OS).map((os) => [os, available.includes(os)])),
				reasons
			});
		}
	}
	return rows;
}

// The menu rows a person can use; a separator or a title is left out unless it is gray.
const INTERACTIVE_ROWS = new Set([
	'command',
	'action',
	'group',
	'list',
	'toggle',
	'check',
	'choice',
	'feature',
	'letter_picker'
]);

/** Whether some platform misses this menu entry, hidden or gray. */
const isRestricted = ({ platforms, unavailable, type }) =>
	Array.isArray(platforms) &&
	platforms.length < Object.keys(OS).length &&
	(unavailable === 'grey' || INTERACTIVE_ROWS.has(type));

/**
 * Why a platform misses a menu entry. A hidden row carries no reason_key in the menu (its
 * validator forbids one), so its reason lives in the hidden-row registry, by row identity
 * then by section.
 * @returns {{key: string, registered: string|null}} The locale key, and the registry entry used.
 */
function reasonOf(entry, section, locales, hiddenReasons) {
	const path = `${section}.${entry.id || entry.path}`;
	const registered = entry.reason_key ? null : hiddenReasons[path] ? path : section;
	const key = entry.reason_key || hiddenReasons[registered];
	if (!key || !locales.en[key] || !locales.fr[key])
		throw new Error(`Restricted menu entry has no translated reason: ${path}`);
	return { key, registered };
}

/** One menu entry as a row of the inventory. */
function menuRow(entry, section, reasonKey, locales) {
	const id = entry.id || entry.path;
	if (!id) throw new Error(`Unavailable menu entry has no identity: ${section}`);
	if (entry.platforms.some((key) => !Object.values(OS).includes(key)))
		throw new Error(`Invalid menu platforms: ${section}`);
	const shown = Object.entries(OS).map(([os, key]) => [os, entry.platforms.includes(key)]);
	return {
		path: `${section}.${id}`,
		visibility: entry.unavailable || 'hide',
		labels: Object.fromEntries(['fr', 'en'].map((lang) => [lang, locales[lang][entry.i18n] || id])),
		platforms: Object.fromEntries(shown),
		reasons: Object.fromEntries(
			shown
				.filter(([, isShown]) => !isShown)
				.map(([os]) => [os, { en: locales.en[reasonKey], fr: locales.fr[reasonKey] }])
		)
	};
}

/** The menu entries some platform does not show, hidden or gray. */
function restrictedMenuRows(menu, locales, hiddenReasons) {
	const used = new Set();
	const rows = Object.entries(menu)
		.filter(([, entries]) => Array.isArray(entries))
		.flatMap(([section, entries]) =>
			entries.filter(isRestricted).map((entry) => {
				const { key, registered } = reasonOf(entry, section, locales, hiddenReasons);
				used.add(registered);
				return menuRow(entry, section, key, locales);
			})
		);
	if (!rows.length) throw new Error('Unavailable menu inventory unexpectedly empty');
	const stale = Object.keys(hiddenReasons).find((key) => !used.has(key));
	if (stale) throw new Error(`Stale hidden-row reason: ${stale}`);
	return rows;
}

/** The physical keys a tap-hold can sit on, by their native names. */
function physicalKeyRows(tapHolds, locales) {
	return (tapHolds.tap_hold?.catalog?.keys || []).map((entry) => ({
		path: `tap_hold.${entry.id}`,
		labels: Object.fromEntries(
			['fr', 'en'].map((lang) => [lang, locales[lang][`key_name.${entry.id}`] || entry.id])
		),
		platforms: Object.fromEntries(
			Object.entries(OS).map(([os, driver]) => [os, typeof entry[driver] === 'string'])
		),
		native_ids: Object.fromEntries(
			Object.entries(OS).map(([os, driver]) => [os, entry[driver] || null])
		),
		reasons: {}
	}));
}

/**
 * The rows of every catalogue, checked: a platform without its reason throws.
 * @returns {{features: object[], actions: object[], menu: object[], inputs: object[], behaviors: object[]}}
 */
function project(
	features,
	locales,
	actions,
	menu,
	layers = {},
	tapHolds = {},
	behaviors = loadBehaviors(ROOT, locales),
	hiddenReasons = loadHiddenReasons()
) {
	const actionRows = [...catalogueRows(actions, locales), ...layerRows(layers, locales)];
	if (actionRows.length < 200) throw new Error('Action inventory unexpectedly small');
	return {
		features: featureRows(features, locales),
		actions: actionRows,
		menu: restrictedMenuRows(menu, locales, hiddenReasons),
		inputs: physicalKeyRows(tapHolds, locales),
		behaviors
	};
}

/**
 * The review queue and the behavior table, from the arguments of project.
 * @returns {Record<string, string>} Each file's text by its repository path.
 */
function render(...sources) {
	const {
		features: rows,
		actions: actionRows,
		menu: menuRows,
		inputs: inputRows,
		behaviors
	} = project(...sources);
	const lines = [
		repoPaths.expand(
			'<!-- Generated by {tools.codegen}/settings/codegen-feature-inventory.cjs. Do not edit. -->'
		),
		'',
		'# Configuration, action and unavailable menu inventory',
		'',
		'These are complete projections of the shared configuration and action catalogues and the platform-restricted interactive menu entries, not a complete inventory of all product capabilities. An absent path or action may have an equivalent on another OS, be intentional, or be a real gap. Inclusion is a declaration, not proof of runtime behavior. Review the source, tests, and platform reason before implementing anything.',
		'',
		repoPaths.expand(
			'Each unchecked row is a triage item, not a confirmed missing feature. To update this queue, edit the manifest and run `node {tools.codegen}/settings/codegen-feature-inventory.cjs`; the Linux parity gate checks for stale outputs.'
		),
		''
	];
	for (const os of Object.keys(OS)) {
		const absent = rows.filter((row) => !row.platforms[os]);
		lines.push(`## ${os} — ${absent.length} paths not declared`, '');
		for (const row of absent) {
			const available = Object.keys(OS)
				.filter((name) => row.platforms[name])
				.join(', ');
			lines.push(
				`- [ ] \`${row.path}\` (${row.family}; declared: ${available}${row.reason_key ? `; reason: \`${row.reason_key}\`` : '; reason: review section/platform implementation'})`
			);
		}
		lines.push('');
	}
	for (const os of Object.keys(OS)) {
		const absent = actionRows.filter((row) => !row.platforms[os]);
		lines.push(`## ${os} — ${absent.length} actions not declared`, '');
		for (const row of absent) {
			const reason = row.reasons[os];
			lines.push(
				`- [ ] \`${row.path}\`: ${reason.en}${reason.equivalents.length ? ` Equivalent actions: ${reason.equivalents.map((id) => `\`${id}\``).join(', ')}.` : ''}`
			);
		}
		lines.push('');
	}
	for (const os of Object.keys(OS)) {
		lines.push(`## ${os} — restricted menu entries`, '');
		for (const row of menuRows.filter((entry) => !entry.platforms[os]))
			lines.push(`- [ ] \`${row.path}\` (${row.visibility}): ${row.reasons[os].en}`);
		lines.push('');
	}
	lines.push(
		'## Tap-hold physical key identities',
		'',
		'These are native key identities, not missing-capability claims: Command/Option and Win/AltGr differ between keyboards. Hold-action picker contents are reviewed separately in the platform parity audit.',
		'',
		'| Key | Windows | macOS | Linux |',
		'| --- | --- | --- | --- |'
	);
	for (const row of inputRows)
		lines.push(
			`| ${row.path} | ${row.native_ids.windows || '—'} | ${row.native_ids.macos || '—'} | ${row.native_ids.linux || '—'} |`
		);
	lines.push('');
	const markdown = formatOwnedOutput(`${lines.join('\n')}\n`, OUT_MD);
	const behaviorLines = [
		repoPaths.expand(
			'<!-- Generated by {tools.codegen}/settings/codegen-feature-inventory.cjs. Do not edit. -->'
		),
		'',
		'# Reviewed behavior declarations',
		'',
		'This supplementary catalogue covers explicitly reviewed behaviors that need no separate setting or action. It is not an exhaustive product inventory or a native application delivery certificate. A declared behavior may have a documented limitation. Application Undo and automatic Backspace restoration are distinct.',
		'',
		'Edit `common/settings/data/features/behaviors.json` after reviewing the named owners, then run `npm run codegen:feature-inventory`. Any changed owner file blocks generation until its source receipt is explicitly reviewed; generation never updates review hashes. These conservative whole-file hashes detect source drift, not semantic correctness or an unlisted capability.',
		'',
		'| Behavior | Windows | macOS | Linux |',
		'| --- | --- | --- | --- |'
	];
	for (const behavior of behaviors) {
		behaviorLines.push(
			`| ${behavior.labels.en} | ${Object.keys(OS)
				.map(
					(os) =>
						`${behavior.platforms[os] ? 'Declared' : 'Not declared'}: ${behavior.notes[os].en}`
				)
				.join(' | ')} |`
		);
	}
	for (const behavior of behaviors) {
		behaviorLines.push('', `## ${behavior.path}`, '');
		for (const os of Object.keys(OS)) {
			behaviorLines.push(
				`- ${os}: ${behavior.evidence[os].map((owner) => `[${owner.file}](${linkFrom(OUT_BEHAVIOR_MD, owner.file)}) — \`${owner.symbol}\`, SHA-256 \`${owner.sha256}\``).join('; ')}.`
			);
		}
	}
	return {
		[OUT_BEHAVIOR_MD]: formatOwnedOutput(`${behaviorLines.join('\n')}\n`, OUT_BEHAVIOR_MD),
		[OUT_MD]: markdown
	};
}

/**
 * Format owned outputs without applying the manual formatter's ignore policy.
 * One output takes the formatter about half a second and one verification asks
 * for the same ones dozens of times, so the text is kept per formatter version,
 * configuration and source.
 */
function formatOwnedOutput(source, filepath) {
	const formatter = JSON.parse(
		fs.readFileSync(require.resolve('prettier/package.json'), 'utf8')
	).version;
	const configuration = fs.readFileSync(path.join(ROOT, '.prettierrc'), 'utf8');
	return derived('formatted-outputs', [formatter, configuration, filepath, source], () =>
		runFormatter(source, filepath)
	);
}

/** Runs the formatter over one text. */
function runFormatter(source, filepath) {
	return execFileSync(
		process.execPath,
		[
			'--input-type=module',
			'-e',
			`import * as prettier from 'prettier';
process.stdin.setEncoding('utf8');
let source = '';
for await (const chunk of process.stdin) source += chunk;
const filepath = process.argv[1];
const config = await prettier.resolveConfig(filepath);
process.stdout.write(await prettier.format(source, { ...config, filepath }));`,
			filepath
		],
		{ cwd: ROOT, input: source, encoding: 'utf8' }
	);
}

/** The arguments of project, read from the repository. */
function readSources() {
	const locales = Object.fromEntries(
		['fr', 'en'].map((lang) => [
			lang,
			fillCatalogue(
				JSON.parse(fs.readFileSync(repoPaths.abs('i18n', `data/locales/${lang}.json`), 'utf8'))
			)
		])
	);
	const actions = toml.parse(
		fs.readFileSync(repoPaths.abs('ergoptia.shared', 'shortcuts/data/actions/actions.toml'), 'utf8')
	);
	const menu = JSON.parse(
		fs.readFileSync(repoPaths.abs('ergoptia.shared', 'menu/_generated/menu_manifest.json'), 'utf8')
	);
	const layers = toml.parse(
		fs.readFileSync(repoPaths.abs('ergoptia.shared', 'layouts/data/layer_actions.toml'), 'utf8')
	);
	const tapHolds = toml.parse(
		fs.readFileSync(repoPaths.abs('ergoptia.shared', 'tap_hold/data/defaults.toml'), 'utf8')
	);
	const model = loadFeatureModel();
	return [
		withSectionReasons(model.features, model.manifest.sections),
		locales,
		actions,
		menu,
		layers,
		tapHolds
	];
}

const outputs = () => render(...readSources());

function check() {
	for (const [name, expected] of Object.entries(outputs())) {
		if (
			!fs.existsSync(path.join(ROOT, name)) ||
			fs.readFileSync(path.join(ROOT, name), 'utf8') !== expected
		) {
			throw new Error(
				`${name} is stale; run node ${repoPaths.expand('{tools.codegen}')}/settings/codegen-feature-inventory.cjs`
			);
		}
	}
}

if (require.main === module) {
	if (process.argv.includes('--check')) check();
	else
		for (const [name, content] of Object.entries(outputs())) {
			fs.mkdirSync(path.dirname(path.join(ROOT, name)), { recursive: true });
			fs.writeFileSync(path.join(ROOT, name), content);
		}
}

module.exports = { project, readSources, render, check, linkFrom, withSectionReasons };
