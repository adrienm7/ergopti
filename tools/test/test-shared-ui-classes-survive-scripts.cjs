// tools/test/test-shared-ui-classes-survive-scripts.cjs

/**
 * ==============================================================================
 * TEST: App Window Scripts Keep The Classes Their Stylesheet Selects
 * DESCRIPTION:
 * The app windows are styled by class, never by ID. A script that writes a
 * state with `element.className = 'failed'` erases the class the element is
 * styled by, and the window silently loses its look in that one state. For
 * every element a script fetches by its ID, an assignment to className must
 * spell each class index.html gives that element; anything else uses classList.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { shared } = require('../lib/paths.cjs');

const UI = shared('ui');
const LOOKUP = String.raw`(?:document\.getElementById|el|\$id|\$)\(\s*['"]([\w-]+)['"]\s*\)`;
const DIRECT = new RegExp(LOOKUP + String.raw`\.className\s*=(?!=)([^;]*);`, 'g');
const NAMED = new RegExp(String.raw`(?:var|let|const)\s+(\w+)\s*=\s*` + LOOKUP, 'g');

/** The classes of every element of a page that has an ID, by ID. */
function classesById(html) {
	const out = new Map();
	for (const [tag] of html.matchAll(/<[a-z][^<>]*>/gi)) {
		const id = /\sid="([\w-]+)"/.exec(tag);
		const classes = /\sclass="([^"]*)"/.exec(tag);
		if (id) out.set(id[1], classes ? classes[1].split(/\s+/).filter(Boolean) : []);
	}
	return out;
}

/** Every className assignment on an element fetched by ID: its ID and the assigned expression. */
function assignments(script) {
	const out = [...script.matchAll(DIRECT)].map((m) => ({ id: m[1], value: m[2] }));
	for (const m of script.matchAll(NAMED)) {
		// The variable is read up to its next declaration: another function's own.
		const rest = script.slice(m.index + m[0].length);
		const again = rest.search(new RegExp(String.raw`\b(?:var|let|const)\s+${m[1]}\b`));
		const scope = again === -1 ? rest : rest.slice(0, again);
		const written = new RegExp(String.raw`\b${m[1]}\.className\s*=(?!=)([^;]*);`, 'g');
		for (const w of scope.matchAll(written)) out.push({ id: m[2], value: w[1] });
	}
	return out;
}

/** The classes an assignment erases. */
function erased(html, script) {
	const classes = classesById(html);
	return assignments(script).flatMap(({ id, value }) =>
		(classes.get(id) || [])
			.filter((name) => !new RegExp(`(?<![\\w-])${name}(?![\\w-])`).test(value))
			.map((name) => `#${id} loses its class « ${name} »`)
	);
}

// The check sees both forms, and accepts an assignment that keeps the class.
const PAGE = '<p id="panel" class="panel wide"></p>';
assert.equal(erased(PAGE, "document.getElementById('panel').className = 'failed';").length, 2);
assert.equal(erased(PAGE, "var p = el('panel');\np.className = ok ? 'panel' : '';").length, 1);
assert.deepEqual(erased(PAGE, "var p = el('panel');\np.className = 'panel wide ' + kind;"), []);
assert.deepEqual(erased(PAGE, "var p = el('panel');\np.classList.add('failed');"), []);
assert.deepEqual(
	erased(PAGE, "var p = el('panel');\nvar p = make('li');\np.className = 'row';"),
	[]
);

const failures = [];
let pages = 0;
let seen = 0;
for (const entry of fs.readdirSync(UI, { withFileTypes: true })) {
	const page = path.join(UI, entry.name, 'index.html');
	if (!entry.isDirectory() || !fs.existsSync(page)) continue;
	pages += 1;
	const html = fs.readFileSync(page, 'utf8');
	for (const file of fs.readdirSync(path.dirname(page)).filter((name) => name.endsWith('.js'))) {
		const script = fs.readFileSync(path.join(path.dirname(page), file), 'utf8');
		seen += assignments(script).length;
		for (const failure of erased(html, script)) failures.push(`${entry.name}/${file}: ${failure}`);
	}
}
assert.ok(pages > 20, `only ${pages} app window(s) read`);
assert.ok(seen > 0, 'no className assignment read: the patterns match nothing');
assert.deepEqual(failures, [], 'use classList for a state class');
console.log(`[OK] ${seen} className assignment(s) in ${pages} app windows keep their classes.`);
