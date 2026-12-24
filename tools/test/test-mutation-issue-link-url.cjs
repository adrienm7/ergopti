// tools/test/test-mutation-issue-link-url.cjs

/**
 * ==============================================================================
 * MODULE: Issue Link URL Builder Contract
 * DESCRIPTION:
 * Pins the exact output of the shared issue link builder: the UTF-8 percent
 * encoding at every length boundary, the parameters and their order, the cut
 * order under a budget, and every refusal with its message.
 *
 * FEATURES & RATIONALE:
 * 1. The platform is the encoding oracle: encodeURIComponent and Buffer say
 *    what a value must become, so no expectation repeats the builder's bit
 *    arithmetic.
 * 2. Budgets are swept byte by byte and compared with an exhaustive search for
 *    the longest prefix that fits, so each boundary is pinned on both sides.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const paths = require('../lib/repo-paths.cjs');
const { withMutant } = require('./support/mutant-sandbox.cjs');

const SOURCE = path.join(paths.REPO_ROOT, paths.rel('lab.ui'), 'issue_link.js');
const sandbox = withMutant({ window: {} });
vm.runInContext(fs.readFileSync(SOURCE, 'utf8'), vm.createContext(sandbox), { filename: SOURCE });
const { percentEncode, buildIssueUrl } = sandbox.window.ErgoptiIssueLink;

const REPOSITORY = { owner: 'octo', repo: 'cat' };
const BASE = 'https://host.example/octo/cat/new';
const LOGIN = 'https://host.example/login?to=';
const MARKER = ' […]';

/**
 * Percent-encodes as RFC 3986 asks: encodeURIComponent, plus the five
 * characters it leaves literal although they are reserved.
 * @param {string} text Well-formed text.
 * @returns {string}
 */
function encoded(text) {
	return encodeURIComponent(text).replace(
		/[!'()*]/g,
		(ch) => '%' + ch.charCodeAt(0).toString(16).toUpperCase()
	);
}

/**
 * A templates document with one bug form.
 * @param {object} [changes] Top-level keys to replace.
 * @returns {object}
 */
function templates(changes = {}) {
	return {
		issue_new_url: 'https://host.example/{owner}/{repo}/new',
		max_url_bytes: 4000,
		truncation_marker: MARKER,
		templates: {
			bug: { file: 'bug.yml', title_prefix: '[Bug] ', fields: ['os', 'log'] }
		},
		...changes
	};
}

/**
 * The bytes of the login redirect that carries a URL encoded again.
 * @param {string} url
 * @returns {number}
 */
function redirectBytes(url) {
	return (LOGIN + encoded(url)).length;
}

// ===============================
// ===============================
// ======= 1/ The Encoding =======
// ===============================
// ===============================

for (let code = 0; code < 0x80; code++) {
	const ch = String.fromCharCode(code);
	assert.equal(percentEncode(ch), encoded(ch), `ASCII ${code}`);
}
// Both sides of each UTF-8 length step, and of the surrogate range
for (const code of [
	0x80, 0xff, 0x7ff, 0x800, 0xfff, 0x1000, 0xd7ff, 0xe000, 0xfffd, 0xffff, 0x10000, 0x1f600,
	0x3ffff, 0x40000, 0x10ffff
]) {
	const ch = String.fromCodePoint(code);
	assert.equal(percentEncode(ch), encoded(ch), `code point ${code.toString(16)}`);
}
for (const lone of ['\ud800', '\udbff', '\udc00', '\udfff']) {
	assert.equal(percentEncode(lone), '%EF%BF%BD', 'a lone surrogate is the replacement character');
}
assert.equal(percentEncode('Aé 😀-._~z'), 'A%C3%A9%20%F0%9F%98%80-._~z');
assert.equal(percentEncode(''), '');
assert.equal(percentEncode(404), '404');

// =================================
// =================================
// ======= 2/ The Parameters =======
// =================================
// =================================

const build = (values, changes, notes) =>
	buildIssueUrl(templates(changes), REPOSITORY, 'bug', values, notes);

assert.equal(build(undefined), `${BASE}?template=bug.yml`);
assert.equal(build({ title: '', os: '', log: '' }), `${BASE}?template=bug.yml`);
assert.equal(
	build({ log: 'a&b=c', os: 'Linux 6', title: 'It fails', unknown: 'x' }),
	`${BASE}?template=bug.yml&title=%5BBug%5D%20It%20fails&os=Linux%206&log=a%26b%3Dc`
);
assert.equal(build({ os: 12 }), `${BASE}?template=bug.yml&os=12`);
// Only the form's own ids are read, even when a value has no name
assert.equal(build({ undefined: 'x' }), `${BASE}?template=bug.yml`);
// An owner is data, never a replacement pattern
assert.equal(
	buildIssueUrl(templates(), { owner: "$&$'", repo: '$`$$' }, 'bug', {}),
	"https://host.example/$&$'/$`$$/new?template=bug.yml"
);

// ===============================
// ===============================
// ======= 3/ The Refusals =======
// ===============================
// ===============================

/**
 * Asserts that a build throws exactly this message.
 * @param {string} message
 * @param {...*} args Arguments of buildIssueUrl.
 */
function refuses(message, ...args) {
	let caught = null;
	try {
		buildIssueUrl(...args);
	} catch (error) {
		caught = error;
	}
	assert.ok(caught, `expected the refusal: ${message}`);
	assert.equal(caught.message, message);
}

const UNKNOWN = 'issue_link: unknown template "bug"';
refuses(UNKNOWN, undefined, REPOSITORY, 'bug', {});
refuses(UNKNOWN, {}, REPOSITORY, 'bug', {});
refuses(UNKNOWN, { templates: {} }, REPOSITORY, 'bug', {});
refuses('issue_link: unknown template "nope"', templates(), REPOSITORY, 'nope', {});
for (const repository of [undefined, {}, { owner: 'octo' }, { repo: 'cat' }]) {
	refuses(
		'issue_link: the repository needs an owner and a repo',
		templates(),
		repository,
		'bug',
		{}
	);
}
const PLACEHOLDERS = 'issue_link: issue_new_url must contain {owner} and {repo}';
for (const url of [undefined, 'https://h/new', 'https://h/{owner}/new', 'https://h/{repo}/new']) {
	refuses(PLACEHOLDERS, templates({ issue_new_url: url }), REPOSITORY, 'bug', {});
}
// A placeholder at the very start of the pattern is still there
assert.equal(build({}, { issue_new_url: '{owner}/{repo}' }), 'octo/cat?template=bug.yml');
assert.equal(build({}, { issue_new_url: '{repo}/{owner}' }), 'cat/octo?template=bug.yml');
refuses(
	'issue_link: max_redirect_bytes needs login_redirect_prefix',
	templates({ max_redirect_bytes: 5000 }),
	REPOSITORY,
	'bug',
	{}
);

const BARE = `${BASE}?template=bug.yml`;
assert.equal(build({}, { max_url_bytes: BARE.length }), BARE);
refuses(
	`issue_link: ${BARE.length} bytes left after every cut, budget ${BARE.length - 1}`,
	templates({ max_url_bytes: BARE.length - 1 }),
	REPOSITORY,
	'bug',
	{ title: 'gone', os: 'gone' }
);
const redirectBudget = (bytes) => ({ max_redirect_bytes: bytes, login_redirect_prefix: LOGIN });
assert.equal(build({}, redirectBudget(redirectBytes(BARE))), BARE);
refuses(
	`issue_link: a ${redirectBytes(BARE)}-byte login redirect left after every cut, budget ${
		redirectBytes(BARE) - 1
	}`,
	templates(redirectBudget(redirectBytes(BARE) - 1)),
	REPOSITORY,
	'bug',
	{ title: 'gone', os: 'gone' }
);

// ===========================
// ===========================
// ======= 4/ The Cuts =======
// ===========================
// ===========================

/**
 * The URL the contract asks for: every parameter whole when it fits, else the
 * last one cut to its longest prefix that fits with its ending, else dropped
 * and the one before it cut the same way.
 * @param {Array<[string, string]>} params Parameters after the template.
 * @param {function(string): boolean} fits
 * @param {Object<string, string>} notes
 * @returns {string|null} Null when the bare template URL does not fit either.
 */
function longestThatFits(params, fits, notes) {
	const url = (list) => BARE + list.map(([id, value]) => `&${id}=${encoded(value)}`).join('');
	if (fits(url(params))) return url(params);
	for (let kept = params.length - 1; kept >= 0; kept--) {
		const before = params.slice(0, kept);
		const [id, value] = params[kept];
		const points = Array.from(value);
		const ending = notes[id] ? `${MARKER}\n\n${notes[id]}` : MARKER;
		for (let count = points.length - 1; count >= 1; count--) {
			const candidate = url([...before, [id, points.slice(0, count).join('') + ending]]);
			if (fits(candidate)) return candidate;
		}
		if (fits(url(before))) return url(before);
	}
	return null;
}

const NOTES = { log: 'See the clipboard' };

/**
 * Compares the builder with the exhaustive search at every budget from the bare
 * URL to one byte above the whole one.
 * @param {Object<string, string>} values Title, os and log.
 * @param {function(string): number} measure Bytes of a URL under this budget.
 * @param {function(number): object} change Template keys of a budget.
 */
function sweep(values, measure, change) {
	const params = [
		['title', `[Bug] ${values.title}`],
		['os', values.os],
		['log', values.log]
	];
	const full = longestThatFits(params, () => true, {});
	const seen = new Set();
	for (const notes of [NOTES, {}, undefined]) {
		for (let budget = measure(BARE); budget <= measure(full) + 1; budget++) {
			const expected = longestThatFits(params, (url) => measure(url) <= budget, notes || {});
			assert.equal(build(values, change(budget), notes), expected, `budget ${budget}`);
			seen.add(expected);
		}
	}
	// The sweep covered whole, cut and dropped parameters
	assert.ok(seen.has(full) && seen.has(BARE) && seen.size > 25, `${seen.size} distinct URLs`);
	// Without a budget in reach nothing is cut
	assert.equal(build(values, { login_redirect_prefix: LOGIN }, NOTES), full);
}

// A URL budget over values where every character is encoded, and a redirect
// budget over plain letters: in each, the swept budget is the tighter one
sweep(
	{ title: 'éà@/😀 ééé', os: '/// ??? ééé é😀 ;;;;', log: '😀é&&&& "é" ééé %%% ééééé 😀😀' },
	(url) => url.length,
	(budget) => ({ max_url_bytes: budget })
);
sweep(
	{
		title: 'CrashAtTheStartOfTheProgram',
		os: 'LinuxWithALongEnoughKernelName',
		log: 'plainLettersThenALongerTailOfTextToCutOneLetterAtATime'
	},
	redirectBytes,
	redirectBudget
);

// The shape of one cut, spelled out
const ACCENTS = { log: 'é'.repeat(20) };
assert.equal(
	build(ACCENTS, { max_url_bytes: BARE.length + 35 }),
	`${BARE}&log=%C3%A9%C3%A9%20%5B%E2%80%A6%5D`
);
assert.equal(
	build(ACCENTS, { max_url_bytes: BARE.length + 42 }, { log: 'N' }),
	`${BARE}&log=%C3%A9%C3%A9%20%5B%E2%80%A6%5D%0A%0AN`
);
// The caller's objects are left as they were
const frozen = Object.freeze({ ...ACCENTS });
build(frozen, { max_url_bytes: BARE.length + 60 }, Object.freeze({ ...NOTES }));
assert.deepEqual(frozen, ACCENTS);

console.log('[OK] issue link URL builder contract');
