// tools/test/test-site-design.cjs

/**
 * ==============================================================================
 * MODULE: Site Design Gate
 * DESCRIPTION:
 * Holds the site's new pages to the maintainer's styling rules (skill website).
 *
 * WHAT IS CHECKED:
 * 1. Both themes keep AAA contrast for every text, control and key colour while
 *    the hue goes round the circle, so one number re-themes the site safely.
 * 2. The generated stylesheet is the one the tokens give.
 * 3. Every style of the site holds no px, no !important, no typed color (hexadecimal,
 *    function or name: the design tokens are the only ones) and no ID selector, and
 *    every rule sits in a cascade layer.
 * 4. The pages of the (site) group ship no client script, but the search page's one.
 * 5. No text types a system's release status: it comes from the generated data.
 * 6. The code sample shown on the home page runs and draws a keyboard.
 * 7. The French catalogue has every text of the English one, with the same slots, and
 *    the pages in every language are exactly those the links take for such.
 * 8. Each style check refuses a broken sample, so none passes vacuously.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { addressedWords } = require('../lib/text/french-voice.cjs');
const { pathToFileURL } = require('node:url');

const products = require('../lib/product/products.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const tokensGenerator = require('../codegen/site/codegen-site-tokens.cjs');

const SITE = repoPaths.abs('site');
const DESIGN = path.join(SITE, 'lib', 'design');
/** The route group of the new pages. */
const SITE_PAGES = path.join(SITE, 'routes', '(site)');
/** Every folder of the site that can hold a style. */
const STYLED = ['lib', 'routes', 'content', 'static'].map((folder) => path.join(SITE, folder));
/** A color written in a style instead of read from a design token; `black` only shapes a mask. */
const TYPED_COLOUR =
	/\b(?:rgba?|hsla?|hwb|lab|lch|oklab|oklch|color)\(|(?<![\w-])(?:white|(?<!gradient\([^;]*)black|gr[ae]y|silver|navy|blue|cyan|teal|green|lime|olive|yellow|gold|orange|brown|red|maroon|pink|magenta|fuchsia|purple|violet|indigo)(?![\w-])(?=[^{}]*[;}])/i;
const HUE_STEP = 5;
const TEXT_AAA = 7;
const CONTROL_MIN = 3;
/** Under the first a dead key's stripes are not seen; over the second they cut its letter. */
const STRIPE_SEEN = 1.08;
const STRIPE_SOFT = 1.6;
const GROUNDS = ['bg', 'surface', 'raised', 'tint'];

/** Every file under a folder with one of the extensions, generated ones left out. */
function filesOf(folder, extensions) {
	return fs
		.readdirSync(folder, { recursive: true, withFileTypes: true })
		.filter((entry) => entry.isFile() && extensions.includes(path.extname(entry.name)))
		.map((entry) => path.join(entry.parentPath, entry.name))
		.filter((file) => !file.includes('_generated'));
}

/** The stylesheet of a file: its text, or a component's style block. */
function styleOf(file) {
	const text = fs.readFileSync(file, 'utf8');
	if (file.endsWith('.css')) return text;
	const match = /<style>([\s\S]*?)<\/style>/.exec(text);
	return match ? match[1] : '';
}

/**
 * The styling rules a stylesheet breaks.
 * @param {string} css The stylesheet.
 * @returns {string[]} One line per broken rule.
 */
function styleProblems(css) {
	const text = css.replace(/\/\*[\s\S]*?\*\//g, '');
	const problems = [];
	const refuse = (pattern, what) => {
		const found = pattern.exec(text);
		if (found) problems.push(`${what}: ${found[0].trim()}`);
	};
	refuse(/\b\d*\.?\d+px\b/, 'a px length');
	refuse(/!important/, '!important');
	refuse(/#[0-9a-f]{3,8}\b(?=\s*[;,)])/i, 'a typed colour');
	refuse(TYPED_COLOUR, 'a typed color');
	refuse(/(?:^|[\s,}])#[a-z][\w-]*[^;{}]*\{/i, 'an ID selector');
	// What is left at the top level once every layer block is cut out.
	let depth = 0;
	let outside = '';
	for (const char of text) {
		if (char === '{') depth++;
		if (depth === 0) outside += char;
		if (char === '}') depth--;
	}
	const loose = outside
		.replace(/@import[^;]+layer\([^;]+;/g, '')
		.split(/[}\n]/)
		.map((line) => line.trim())
		.filter((line) => line && !/^@(?:layer|font-face)\b/.test(line));
	if (loose.length) problems.push(`a rule outside every layer: ${loose[0]}`);
	return problems;
}

/** The contrast each colour must keep, for one theme's palette. */
function contrastProblems(colours, contrast) {
	const problems = [];
	const hold = (front, back, minimum) => {
		const ratio = contrast(colours[front], colours[back]);
		if (ratio < minimum) problems.push(`${front} on ${back} is ${ratio.toFixed(2)}:1`);
	};
	for (const ground of GROUNDS) {
		for (const text of ['ink', 'muted', 'accent', 'good', 'bad']) hold(text, ground, TEXT_AAA);
		for (const drawn of ['edge', 'good-mark', 'bad-mark']) hold(drawn, ground, CONTROL_MIN);
	}
	hold('on-action', 'action', TEXT_AAA);
	// A hovered button turns to the ink with the page's ground as its text.
	hold('bg', 'ink', TEXT_AAA);
	const fingers = Object.keys(colours).filter((name) => name.startsWith('finger-'));
	assert.equal(fingers.length, 8, 'one key colour per finger');
	for (const finger of fingers) hold('ink', finger, TEXT_AAA);
	return problems;
}

/**
 * A dead key's stripes, over every finger's key: its own color a little darker, seen from
 * the key without cutting its letter, whose contrast holds on both bands.
 */
function stripeProblems(colours, { strength, of }, contrast) {
	const channels = (hex) => [1, 3, 5].map((at) => parseInt(hex.slice(at, at + 2), 16));
	const problems = [];
	for (const finger of Object.keys(colours).filter((name) => name.startsWith('finger-'))) {
		const key = channels(colours[finger]);
		const laid = channels(colours[of ?? finger.replace('finger', 'glow')]);
		const band = `#${key
			.map((part, at) => Math.round(part + (laid[at] - part) * strength))
			.map((part) => part.toString(16).padStart(2, '0'))
			.join('')}`;
		const step = contrast(band, colours[finger]);
		if (step < STRIPE_SEEN || step > STRIPE_SOFT)
			problems.push(`a stripe of ${finger} is ${step.toFixed(2)}:1 from its key`);
		if (contrast(band, colours.shade) >= contrast(colours[finger], colours.shade) && of)
			problems.push(`a stripe of ${finger} is lighter than its key`);
		const letter = contrast(colours.ink, band);
		if (letter < TEXT_AAA) problems.push(`ink on a stripe of ${finger} is ${letter.toFixed(2)}:1`);
	}
	return problems;
}

/** The only scripts of the new pages: the frame's and those of the live parts. */
function checkScripts() {
	const components = path.join(SITE, 'lib', 'components', 'site');
	const files = [...filesOf(components, ['.svelte']), ...filesOf(SITE_PAGES, ['.svelte'])];
	const scripts = files.sort().flatMap((file) => {
		const found = fs.readFileSync(file, 'utf8').match(/<script\b[^>]*\bsrc=[^>]*>/g) ?? [];
		return found.map(
			(tag) => `${path.basename(path.dirname(file))}/${path.basename(file)}: ${tag}`
		);
	});
	assert.deepEqual(
		scripts,
		[
			'site/Board.svelte: <script type="module" src={asset(\'js/board.js\')}>',
			'site/Dashboards.svelte: <script type="module" src={asset(\'js/dashboards.js\')}>',
			'site/Downloads.svelte: <script type="module" src={asset(\'js/downloads.js\')}>',
			'site/EntryFinder.svelte: <script type="module" src={asset(\'js/find.js\')}>',
			'site/FileSteps.svelte: <script type="module" src={asset(\'js/downloads.js\')}>',
			'site/Film.svelte: <script type="module" src={asset(\'js/film.js\')}>',
			'site/LayeredBoard.svelte: <script type="module" src={asset(\'js/board.js\')}>',
			'site/LinuxChooser.svelte: <script type="module" src={asset(\'js/downloads.js\')}>',
			'site/LinuxChooser.svelte: <script type="module" src={asset(\'js/distribution.js\')}>',
			'site/LiveBoard.svelte: <script type="module" src={asset(\'js/keyviz.js\')}>',
			'site/TapHold.svelte: <script type="module" src={asset(\'js/taphold.js\')}>',
			'(site)/+layout.svelte: <script type="module" src={asset(\'js/site.js\')}>',
			'variables/+page.svelte: <script type="module" src={asset(\'js/variables.js\')}>',
			'lab/+layout.svelte: <script type="module" src={asset(\'js/lab.js\')}>',
			'playground/+page.svelte: <script type="module" src={asset(\'js/playground.js\')}>',
			'search/+page.svelte: <script type="module" src={asset(\'js/search.js\')}>'
		],
		'the frame, the keys to press, the dashboards, the downloads, the abbreviations and their variables, the layered keyboard, the tap-hold keys, the keyboard package, the search page, the Lab and the playground have the only scripts'
	);
}

/** One address for the Discord server, wherever the site writes it (navigation.js, an article). */
function checkDiscord() {
	const written = filesOf(SITE, ['.svelte', '.js', '.md', '.json']).flatMap(
		(file) => fs.readFileSync(file, 'utf8').match(/https:\/\/discord\.gg\/\w+/g) ?? []
	);
	assert.equal(new Set(written).size, 1, `Discord addresses: ${[...new Set(written)].join(', ')}`);
}

/** The slots of a text, or of every text of a list or a plural, as « {name} » in order. */
const slotsOf = (value) => [...new Set(JSON.stringify(value).match(/\{@?\w+\}/g) ?? [])].sort();

/**
 * The French texts of the site that say « vous »: the pages on a person's data and rights, where
 * naming that person is clearer (maintainer, 2026-12-23), and a letter that the variables page
 * shows as an example.
 */
const ADDRESSED_PAGES = Object.freeze(['contact.md', 'licences.md', 'privacy.md']);
const ADDRESSED_KEYS = Object.freeze(['legal.stored', 'variables.own.start']);

/** The French texts of the site address nobody, but for those named above. */
function checkVoice(french, keys, at) {
	const folder = path.join(SITE, 'content', 'legal', 'fr');
	const texts = [
		...keys
			.filter((key) => !ADDRESSED_KEYS.includes(key))
			.map((key) => [key, JSON.stringify(at(french, key))]),
		...fs
			.readdirSync(folder)
			.filter((name) => !ADDRESSED_PAGES.includes(name))
			.map((name) => [name, fs.readFileSync(path.join(folder, name), 'utf8')])
	];
	assert.deepEqual(
		texts.map(([name, text]) => [name, addressedWords(text)]).filter(([, words]) => words.length),
		[],
		'a French text addresses the reader (content/learn/TRANSLATING.md, « Voice »)'
	);
	for (const key of ADDRESSED_KEYS)
		assert.ok(addressedWords(JSON.stringify(at(french, key))).length, `${key} needs no exception`);
	for (const name of ADDRESSED_PAGES)
		assert.ok(
			addressedWords(fs.readFileSync(path.join(folder, name), 'utf8')).length,
			`${name} needs no exception`
		);
}

/** Both catalogues have the same keys and slots, and the folder of translated pages is the links' list. */
async function checkLanguages() {
	const lib = (file) => import(pathToFileURL(path.join(SITE, 'lib', 'i18n', file)).href);
	const { catalogueKeys } = await lib('core.js');
	const { isTranslated } = await lib('languages.js');
	const [english, french] = ['en', 'fr'].map((code) =>
		JSON.parse(fs.readFileSync(path.join(SITE, 'lib/i18n/locales', `${code}.json`), 'utf8'))
	);
	const keys = catalogueKeys(english);
	assert.deepEqual(catalogueKeys(french), keys, 'French has the keys of English, in order');
	const at = (catalogue, key) => key.split('.').reduce((node, part) => node[part], catalogue);
	checkVoice(french, keys, at);
	for (const key of keys) {
		const [source, translation] = [at(english, key), at(french, key)];
		const lost = slotsOf(translation).filter((slot) => !slotsOf(source).includes(slot));
		assert.deepEqual(lost, [], `${key} asks for a value English does not have`);
		assert.equal(Array.isArray(translation), Array.isArray(source), `${key} keeps its shape`);
		if (Array.isArray(source)) assert.equal(translation.length, source.length, `${key} is whole`);
	}

	const folder = '[[lang=language]]';
	for (const file of filesOf(SITE_PAGES, ['.svelte'])) {
		if (path.basename(file) !== '+page.svelte') continue;
		const parts = path.relative(SITE_PAGES, path.dirname(file)).split(path.sep);
		const route = `/${parts.filter((part) => part !== folder).join('/')}`;
		assert.equal(isTranslated(route), parts[0] === folder, `${route} is where its links think`);
	}
}

/** Every style of the pages keeps to the tokens, and each kind of departure is refused. */
function checkStyles() {
	const styled = STYLED.flatMap((folder) => filesOf(folder, ['.css', '.svelte']));
	assert.ok(styled.length >= 10, 'the new pages are where this check reads them');
	for (const file of styled)
		assert.deepEqual(styleProblems(styleOf(file)), [], path.relative(SITE, file));
	for (const broken of [
		'@layer page { a { margin: 4px } }',
		'@layer page { a { margin: 0 !important } }',
		'@layer page { a { color: #fff; } }',
		'@layer page { a { color: rgb(2 28 78); } }',
		'@layer page { a { background: linear-gradient(hsl(207 100% 20%), var(--bg)) } }',
		'@layer page { a { color: white } }',
		'@layer page { #top { margin: 0 } }',
		'a { margin: 0 }'
	])
		assert.equal(styleProblems(broken).length, 1, `refused: ${broken}`);
	return styled.length;
}

/** The code the page for developers shows draws a keyboard. */
async function checkSample() {
	const keyviz = await import('@ergopti/keyviz');
	const sample = fs.readFileSync(path.join(SITE, 'content', 'samples', 'draw-layout.txt'), 'utf8');
	const [, names, body] = /^import \{([^}]+)\} from '@ergopti\/keyviz';\n([\s\S]+)$/.exec(sample);
	const layout = fs.readFileSync(
		repoPaths.abs('layouts.registry', 'ergopti', 'ergopti.keylayout'),
		'utf8'
	);
	const imported = names.split(',').map((name) => name.trim());
	const run = new Function('file', ...imported, `${body}\nreturn svg;`);
	assert.match(run(layout, ...imported.map((name) => keyviz[name])), /^<svg[\s\S]+<\/svg>$/);
}

async function main() {
	const { palette, contrast } = await import(pathToFileURL(path.join(DESIGN, 'palette.js')).href);
	const tokens = JSON.parse(fs.readFileSync(path.join(DESIGN, 'tokens.json'), 'utf8'));

	const apart = tokens.hues.neutral - tokens.hues.accent;
	for (let accent = 0; accent < 360; accent += HUE_STEP)
		for (const theme of ['light', 'dark']) {
			const hues = { ...tokens.hues, accent, neutral: (accent + apart + 360) % 360 };
			const colours = palette(tokens, theme, hues);
			const problems = [
				...contrastProblems(colours, contrast),
				...stripeProblems(colours, tokens.stripe[theme], contrast)
			];
			assert.deepEqual(problems, [], `${theme} theme at hue ${accent}`);
		}
	const faded = { ...palette(tokens, 'light'), muted: '#8a8a8a' };
	assert.ok(contrastProblems(faded, contrast).length > 0, 'a faint text is refused');
	for (const stripe of [{ strength: 0.02 }, { strength: 0.9 }])
		assert.ok(
			stripeProblems(palette(tokens, 'light'), stripe, contrast).length > 0,
			`a stripe of ${stripe.strength} is refused`
		);

	assert.equal(
		fs.readFileSync(path.join(repoPaths.REPO_ROOT, tokensGenerator.OUTPUT), 'utf8'),
		await tokensGenerator.build(),
		'the colour stylesheet is stale: run npm run gen'
	);

	const styled = checkStyles();

	const group = SITE_PAGES;
	assert.match(
		fs.readFileSync(path.join(group, '+layout.js'), 'utf8'),
		/export const csr = false;/
	);
	for (const file of filesOf(group, ['.js']))
		if (path.dirname(file) !== group || path.basename(file) !== '+layout.js')
			assert.doesNotMatch(
				fs.readFileSync(file, 'utf8'),
				/\bcsr\b/,
				`${file} keeps the group's rule`
			);

	checkScripts();
	checkDiscord();
	await checkLanguages();

	const catalogues = filesOf(path.join(SITE, 'lib', 'i18n', 'locales'), ['.json']);
	for (const file of [...catalogues, ...filesOf(group, ['.svelte', '.js'])])
		assert.doesNotMatch(
			fs.readFileSync(file, 'utf8'),
			/\b(?:alpha|beta)\b/i,
			`${path.relative(SITE, file)} types a release status`
		);

	await checkSample();

	console.log(`test-site-design: OK (${styled} styled files, ${360 / HUE_STEP} hues)`);
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
