// tools/test/test-shared-ui-theme.cjs

/**
 * ==============================================================================
 * MODULE: Shared UI Theme Guard
 * DESCRIPTION:
 * Holds the shared pages to `_shared/ui/theme.css`, the one place their
 * recurring colours are written.
 *
 * ROOT CAUSE ENCODED:
 * Every page typed its own palette: the accent was declared 19 times with five
 * values, the system red appeared in fourteen files, and the three dialog
 * pages carried the same eleven colours each. A colour tuned in one page
 * silently drifted from its siblings. The theme fixes the values once; this
 * guard keeps them fixed:
 * 1. A palette colour typed as a literal in a page is a second copy of it.
 * 2. A token a page uses but the theme does not declare resolves to nothing,
 *    and the browser paints the property's initial value with no error.
 * 3. A page that uses a token without linking the theme gets the same silent
 *    fallback. The link must keep the spelling the macOS and Linux builders
 *    inline (`<link rel="stylesheet" href="…" />`), or those drivers drop it.
 * 4. A page redeclaring a theme token forks the theme for itself.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const postcss = require('postcss');
const { shared } = require('../lib/paths.cjs');

const UI = shared('ui');
const THEME = path.join(UI, 'theme.css');
const THEME_LINK = '<link rel="stylesheet" href="../theme.css" />';
const SCALE_LINK = '<link rel="stylesheet" href="../_generated/theme_scale.css" />';

/** Text without CSS block comments. */
function code(css) {
	return css.replace(/\/\*[\s\S]*?\*\//g, '');
}

/**
 * Lists the shared stylesheets other than the theme, as paths under ui/. The
 * generated colour scale is left out: it is computed from its base hues, and
 * test-web-theme-scale.cjs holds its source instead.
 */
function pageStylesheets() {
	const out = [];
	for (const entry of fs.readdirSync(UI, { withFileTypes: true })) {
		if (!entry.isDirectory() || entry.name === 'vendor' || entry.name === '_generated') continue;
		// A folder inside a page's own (layout_analysis/board) holds sheets too.
		for (const file of fs.readdirSync(path.join(UI, entry.name), { recursive: true })) {
			const name = file.split(path.sep).join('/');
			if (name.endsWith('.css') && !name.includes('_generated/')) out.push(`${entry.name}/${name}`);
		}
	}
	return out.sort();
}

const themeCss = code(fs.readFileSync(THEME, 'utf8'));
// The generated scale flips the looks that read it, by the same two blocks.
const scaleCss = code(fs.readFileSync(path.join(UI, '_generated', 'theme_scale.css'), 'utf8'));
const declared = new Set([...themeCss.matchAll(/(--theme-[\w-]+)\s*:/g)].map((m) => m[1]));
assert.ok(declared.size > 0, 'theme.css declares no --theme- token');

// The palette: every token whose light value is a bare hex literal.
const palette = new Map();
const firstRoot = /:root\s*\{([^}]*)\}/.exec(themeCss);
assert.ok(firstRoot, 'theme.css has no palette block');
for (const match of firstRoot[1].matchAll(/(--theme-[\w-]+)\s*:\s*(#[0-9a-fA-F]{3,8})\s*;/g)) {
	palette.set(match[2].toLowerCase(), match[1]);
}
assert.ok(palette.size >= 5, `the palette holds ${palette.size} colour(s); its block was not read`);

const stylesheets = pageStylesheets();
assert.ok(stylesheets.length > 10, `only ${stylesheets.length} shared stylesheet(s) found`);

const failures = [];

// A comment inside a selector list hides that the list goes on: a stray
// « button:focus-visible, » above a commented rule stretched every focused
// button of the model browser to the whole width.
const listsWithComment = (css) => {
	const found = [];
	postcss.parse(css).walkRules((rule) => {
		if (rule.raws.selector && rule.raws.selector.raw.includes('/*')) found.push(rule.selector);
	});
	return found;
};
assert.equal(
	listsWithComment('a:focus,\n/* The next rule */\nb { width: 100%; }').length,
	1,
	'a comment inside a selector list must be seen'
);
for (const sheet of stylesheets) {
	for (const selector of listsWithComment(fs.readFileSync(path.join(UI, sheet), 'utf8')))
		failures.push(`${sheet}: a comment splits the selector list « ${selector} »`);
}

const used = new Set();
const tokenSheets = new Set();
const HEX = /(?<![&\w])#(?:[0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{3})(?![\w-])/g;

for (const sheet of stylesheets) {
	const css = code(fs.readFileSync(path.join(UI, sheet), 'utf8'));
	for (const match of css.matchAll(/var\((--theme-[\w-]+)/g)) {
		used.add(match[1]);
		tokenSheets.add(sheet);
		if (!declared.has(match[1]))
			failures.push(`${sheet}: uses ${match[1]}, which theme.css does not declare`);
	}
	for (const match of css.matchAll(/(--theme-[\w-]+)\s*:/g)) {
		failures.push(`${sheet}: redeclares the theme token ${match[1]}`);
	}
	for (const match of css.matchAll(HEX)) {
		const token = palette.get(match[0].toLowerCase());
		if (token) failures.push(`${sheet}: types ${match[0]}, which is the theme's ${token}`);
	}
}

// Scripts read the palette through ThemeTokens.color('name') (theme_tokens.js),
// which cannot use var(): their names are uses too, and must be declared.
const TOKEN_CALL = /ThemeTokens\.color\('([\w-]+)'\)/g;
const scriptUsers = new Set();
function scriptFiles(dir) {
	const out = [];
	for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
		const full = path.join(dir, entry.name);
		if (entry.isDirectory()) {
			if (!['vendor', '_generated'].includes(entry.name)) out.push(...scriptFiles(full));
		} else if (entry.name.endsWith('.js') && entry.name !== 'theme_tokens.js') out.push(full);
	}
	return out;
}
for (const file of [...scriptFiles(UI), ...scriptFiles(shared('core', 'ui', 'data', 'tooltip'))]) {
	const relative = path.relative(UI, file).split(path.sep).join('/');
	for (const match of fs.readFileSync(file, 'utf8').matchAll(TOKEN_CALL)) {
		used.add(`--theme-${match[1]}`);
		scriptUsers.add(relative);
		if (!declared.has(`--theme-${match[1]}`))
			failures.push(`${relative}: reads --theme-${match[1]}, which theme.css does not declare`);
	}
}

// The theme's own tokens may build on each other.
for (const match of themeCss.matchAll(/var\((--theme-[\w-]+)/g)) used.add(match[1]);
for (const token of declared) {
	if (!used.has(token)) failures.push(`theme.css: ${token} is used by no page`);
}

// Every page whose stylesheets use a token links the theme, before them.
let linked = 0;
for (const entry of fs.readdirSync(UI, { withFileTypes: true })) {
	const page = path.join(UI, entry.name, 'index.html');
	if (!entry.isDirectory() || !fs.existsSync(page)) continue;
	const html = fs.readFileSync(page, 'utf8');
	const links = [...html.matchAll(/<link\b[^>]*rel="stylesheet"[^>]*>/g)].map((m) => m[0]);
	const sheets = links
		.map((tag) => /href="([^"?#]+)/.exec(tag))
		.filter(Boolean)
		.map((m) => path.posix.normalize(path.posix.join(entry.name, m[1])));
	const needsTheme = sheets.some((sheet) => tokenSheets.has(sheet));
	const themeAt = links.indexOf(THEME_LINK);
	if (needsTheme && themeAt === -1) {
		failures.push(`${entry.name}/index.html: uses theme tokens but does not link ${THEME_LINK}`);
	} else if (themeAt > 0) {
		failures.push(`${entry.name}/index.html: links the theme after another stylesheet`);
	}
	if (themeAt !== -1) linked += 1;
	// The looks of theme.css read the generated scale: without it a page has no
	// colour at all (the Studio's five framed pages, 2026-12-22).
	if (themeAt !== -1 && links[themeAt + 1] !== SCALE_LINK)
		failures.push(`${entry.name}/index.html: links the theme without ${SCALE_LINK} right after it`);
	// A page whose scripts read tokens loads the theme and theme_tokens.js, in that order.
	const scripts = [...html.matchAll(/<script\b[^>]*src="([^"?#]+)"/g)].map((m) =>
		path.posix.normalize(path.posix.join(entry.name, m[1]))
	);
	if (scripts.some((script) => scriptUsers.has(script))) {
		const helperAt = scripts.indexOf('theme_tokens.js');
		const firstUser = scripts.findIndex((script) => scriptUsers.has(script));
		if (themeAt === -1)
			failures.push(
				`${entry.name}/index.html: scripts read theme tokens but the theme is not linked`
			);
		if (helperAt === -1 || helperAt > firstUser)
			failures.push(
				`${entry.name}/index.html: must load ../theme_tokens.js before the scripts that read tokens`
			);
	}
}
assert.ok(linked > 0, 'no shared page links the theme');

// (studio-chosen-theme) A page framed by the site follows the visitor's chosen
// theme: each dark block applies to the system's dark appearance unless light
// was chosen, and its :root[data-theme='dark'] twin holds the same values, so
// a chosen dark theme cannot drift from the system's.
{
	const bodies = (pattern) =>
		[...`${themeCss}\n${scaleCss}`.matchAll(pattern)].map((m) =>
			m[1]
				.split('\n')
				.map((line) => line.trim())
				.filter(Boolean)
				.join('\n')
		);
	const system = bodies(
		/@media \(prefers-color-scheme: dark\) \{\s*:root:not\(\[data-theme='light'\]\) \{([^}]*)\}/g
	);
	const chosen = bodies(/:root\[data-theme='dark'\] \{([^}]*--(?:theme|scale)-[^}]*)\}/g);
	if (system.length === 0) failures.push('no dark block yields to a chosen light theme');
	// The generated scale owns every flip: a colour of theme.css reads it, or is
	// the same in both appearances.
	if (/prefers-color-scheme/.test(themeCss))
		failures.push('theme.css: a dark block of its own; give the colour to web_theme_scale.toml');
	if (/@media \(prefers-color-scheme: dark\) \{\s*:root \{/.test(themeCss))
		failures.push('a dark block ignores the chosen theme');
	if (JSON.stringify(system) !== JSON.stringify(chosen))
		failures.push("the :root[data-theme='dark'] twins differ from the dark blocks");
}

// Every window follows the system's appearance (maintainer, 2026-12-22): no page
// pins one, and the root says it has both, or the browser draws light scrollbars,
// drop-downs and check boxes on a dark page.
{
	const root = themeCss.match(/(?:^|\n):root \{([^}]*)\}/)[1];
	if (!/\bcolor-scheme: light dark;/.test(root))
		failures.push('theme.css: the root must say color-scheme: light dark');
	const pages = fs
		.readdirSync(shared('ui'), { withFileTypes: true })
		.filter((entry) => entry.isDirectory())
		.map((entry) => shared('ui', entry.name, 'index.html'))
		.filter((file) => fs.existsSync(file));
	if (pages.length === 0) failures.push('no app page found');
	for (const file of pages)
		if (/<html [^>]*data-theme=/.test(fs.readFileSync(file, 'utf8')))
			failures.push(`${file}: pins an appearance instead of following the system`);
}

// theme_tokens.js answers a declared token and raises for an unknown one: no fallback colour.
{
	const vm = require('node:vm');
	const { installThemeTokens } = require('./support/theme-tokens.cjs');
	const context = vm.createContext({});
	installThemeTokens(context);
	const read = (code) => vm.runInContext(code, context);
	if (read("ThemeTokens.color('white')") !== '#ffffff')
		failures.push('ThemeTokens.color(white) is not #ffffff');
	let raised = false;
	try {
		read("ThemeTokens.color('no-such-token')");
	} catch (error) {
		raised = /theme token missing: --theme-no-such-token/.test(String(error));
	}
	if (!raised) failures.push('ThemeTokens.color must raise for a token the theme does not declare');
}

if (failures.length > 0) {
	console.error('\x1b[31m[FAIL] the shared pages and theme.css disagree:\x1b[0m');
	for (const failure of failures) console.error(`  - ${failure}`);
	process.exit(1);
}

console.log(
	`\x1b[32m[OK] shared UI theme: ${declared.size} token(s), ${tokenSheets.size} stylesheet(s) use them, ` +
		`${linked} page(s) link the theme; no palette colour is retyped.\x1b[0m`
);
