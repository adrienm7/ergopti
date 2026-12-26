// tools/test/test-hotstring-template-vectors.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Template Vectors (JavaScript port)
 * DESCRIPTION:
 * Replays _shared/tests/corpus/hotstrings/template_vectors.json through the
 * JavaScript port of the template engine (_shared/ui/hotstring_template.js) that
 * powers the personal hotstrings editor. The shared Lua engine replays the same
 * file in the macOS and Linux suites
 * (_shared/tests/lua/hotstrings/template_vectors_contract.lua), so the three
 * ports cannot drift.
 *
 * FEATURES & RATIONALE:
 * 1. Every parse and render vector must give the corpus verdict: the same
 *    refusal reason and position, or the same operation list and commits.
 * 2. The corpus covers the registry: every variable, every filter, every parse
 *    refusal and every render refusal of template_variables.json appears in at
 *    least one vector, so a new name without a vector fails here.
 * 3. The registry examples and insert snippets the editor offers must parse.
 * ==============================================================================
 */

'use strict';

const assert = require('assert');
const fs = require('fs');
const { shared } = require('../lib/paths.cjs');
const { loadTemplatePage } = require('./lib/hotstring-template-scripts.cjs');

const read = (relative) => JSON.parse(fs.readFileSync(shared(relative), 'utf8'));
const registry = read('hotstrings/data/template_variables.json');
const corpus = read('tests/corpus/hotstrings/template_vectors.json');
const several = read('tests/corpus/hotstrings/template_results_vectors.json');
const { Template, Results } = loadTemplatePage();
const engine = Template.create(registry);

/** The text of a provider value entry (a repeat spec expands). */
function valueOf(raw) {
	if (raw && typeof raw === 'object') return raw.repeat[0].repeat(raw.repeat[1]);
	return raw;
}

/** The env of one render vector: the base merged with its overrides. */
function envOf(overrides) {
	const spec = {
		...corpus.env,
		...overrides,
		values: { ...corpus.env.values, ...(overrides.values || {}) }
	};
	let draws = 0;
	return {
		os: spec.os,
		now: spec.now,
		timestamp: spec.timestamp,
		lang: spec.lang,
		provider: (name, argument) => {
			const entry = spec.values[Template.providerKey(name, argument)];
			if (!entry) return { reason: 'unavailable' };
			return entry.value !== undefined ? valueOf(entry.value) : { reason: entry.reason };
		},
		uuid: () => spec.uuid,
		random: (low, high) => low + (spec.random_offset % (high - low + 1)),
		secureRandom: (low, high) => {
			if (spec.secure_step === false) return null;
			draws++;
			return low + ((spec.secure_step * draws) % (high - low + 1));
		},
		counter: (name) =>
			spec.counters && spec.counters[name] !== undefined ? spec.counters[name] : null
	};
}

// The engine runs in another realm: compare plain data.
const plain = (value) => JSON.parse(JSON.stringify(value));

let checked = 0;

// A large result carries no noise of its binary form (the Lua engine's twin of
// these cases lives in the Linux template tests).
for (const [expression, printed] of [
	['1234567.89', '1234567.89'],
	['100000000.3', '100000000.3'],
	['123456789012345', '123456789012345'],
	['1/2048', '0.0004882813'],
	['9000000000000000000+9000000000000000000', '18000000000000000000']
]) {
	const compiled = engine.compile(`{calc:${expression}}`);
	const rendered = engine.render(compiled, envOf({}));
	assert.deepStrictEqual(
		plain(rendered.ops),
		[{ text: printed }],
		`{calc:${expression}} types ${printed}`
	);
	checked += 1;
}

// 1. Parse vectors.
assert.ok(corpus.parse.length >= 60, 'the corpus lists its parse vectors');
for (const vector of corpus.parse) {
	const result = engine.compile(vector.template, vector.os ? { os: vector.os } : undefined);
	if (vector.ok) {
		assert.strictEqual(
			result.ok,
			true,
			`${vector.name}: expected a valid template, got ${result.reason}`
		);
	} else {
		assert.strictEqual(result.ok, false, `${vector.name}: expected the refusal ${vector.reason}`);
		assert.strictEqual(result.reason, vector.reason, `${vector.name}: reason`);
		assert.strictEqual(result.pos, vector.pos, `${vector.name}: position`);
		assert.strictEqual(result.name, vector.name_hint, `${vector.name}: offending name`);
	}
	checked++;
}

// 2. Render vectors.
assert.ok(corpus.render.length >= 120, 'the corpus lists its render vectors');
for (const vector of corpus.render) {
	const compiled = engine.compile(vector.template, vector.os ? { os: vector.os } : undefined);
	assert.strictEqual(
		compiled.ok,
		true,
		`${vector.name}: the template must compile, got ${compiled.reason}`
	);
	const result = engine.render(
		compiled,
		envOf({ ...(vector.env || {}), ...(vector.os ? { os: vector.os } : {}) })
	);
	if (vector.refusal) {
		assert.strictEqual(result.ok, false, `${vector.name}: expected the refusal ${vector.refusal}`);
		assert.strictEqual(result.reason, vector.refusal, `${vector.name}: reason`);
		assert.strictEqual(result.name, vector.name_hint, `${vector.name}: offending name`);
	} else {
		assert.strictEqual(result.ok, true, `${vector.name}: rendered with refusal ${result.reason}`);
		assert.deepStrictEqual(plain(result.ops), vector.ops, `${vector.name}: operations`);
		assert.deepStrictEqual(plain(result.commits), vector.commits, `${vector.name}: commits`);
	}
	checked++;
}

assert.strictEqual(engine.compile('a{password|upper}').secret, true, 'a password is secret');
assert.strictEqual(engine.compile('{short_id}').secret, false, 'an identifier is not');

// 2b. Entries with several results, their draws and their previews.
for (const vector of several.admit) {
	// An action is refused by the entry loader before its results are read.
	if (vector.entry.action !== undefined) continue;
	const result = Results.compile(engine, vector.entry, { os: 'linux' });
	if (vector.reason) {
		assert.deepStrictEqual(
			[result.ok, result.reason, result.pos, result.name, result.result],
			[false, vector.reason, vector.pos, vector.name_hint, vector.result],
			`${vector.name}: refusal`
		);
	} else {
		assert.deepStrictEqual(
			[result.ok, result.results.length, result.pick, result.secret],
			[true, vector.count, vector.pick, vector.secret === true],
			`${vector.name}: admission`
		);
	}
	checked++;
}
for (const [index, vector] of several.draw.entries()) {
	const random = (low, high) => low + (vector.offset % (high - low + 1));
	assert.strictEqual(
		Results.draw(vector.count, vector.last, random),
		vector.index,
		`draw ${index}`
	);
	checked++;
}
for (const vector of several.preview) {
	const compiled = engine.compile(vector.template, { os: 'linux' });
	const values = { clipboard: 'clip', app: '' };
	const asked = plain(engine.previewRequirements(compiled)).map((need) => need.name);
	assert.ok(
		asked.every((name) => name in values),
		`${vector.name}: reads ${asked}`
	);
	const base = envOf({});
	const forbidden = () => assert.fail(`${vector.name}: a preview draws nothing`);
	const result = engine.preview(compiled, {
		...base,
		provider: (name) => values[name],
		random: forbidden,
		secureRandom: forbidden,
		uuid: forbidden,
		counter: forbidden
	});
	assert.strictEqual(result.text, vector.text, `${vector.name}: preview`);
	assert.strictEqual(result.reason, vector.reason, `${vector.name}: preview refusal`);
	checked++;
}

// 3. The corpus covers the registry.
const templates = [...corpus.parse, ...corpus.render].map((vector) => vector.template).join('\n');
const parseReasons = new Set(corpus.parse.map((vector) => vector.reason).filter(Boolean));
const renderReasons = new Set(corpus.render.map((vector) => vector.refusal).filter(Boolean));
let covered = 0;
for (const variable of registry.variables) {
	if (variable.reason === 'deferred') continue;
	const used =
		new RegExp(`\\{(/?)${variable.id}[:|}]`).test(templates) ||
		templates.includes(`{${variable.id}}`);
	assert.ok(used, `no vector uses the variable {${variable.id}}`);
	covered++;
}
for (const filter of registry.filters) {
	assert.ok(
		new RegExp(`\\|${filter.id}[:|}]`).test(templates),
		`no vector uses the filter |${filter.id}`
	);
	covered++;
}
for (const reason of registry.parse_refusals) {
	assert.ok(parseReasons.has(reason), `no parse vector refuses with ${reason}`);
	covered++;
}
for (const reason of registry.render_refusals) {
	assert.ok(renderReasons.has(reason), `no render vector refuses with ${reason}`);
	covered++;
}
assert.ok(covered >= 100, 'the registry coverage scan matched the registry');

// 4. What the editor offers must parse.
let offered = 0;
for (const variable of registry.variables) {
	if (variable.reason === 'deferred') continue;
	for (const snippet of [variable.insert, variable.example]) {
		// `{else}` only exists inside an `{if}` block.
		const whole =
			variable.id === 'else' && snippet === variable.insert
				? `{if:clipboard}${snippet}{/if}`
				: snippet;
		const result = engine.compile(whole);
		assert.ok(result.ok, `{${variable.id}} offers "${snippet}": ${result.reason}`);
		offered++;
	}
}
for (const filter of registry.filters) {
	for (const snippet of [`{clipboard${filter.insert}}`, filter.example]) {
		const result = engine.compile(snippet);
		assert.ok(result.ok, `|${filter.id} offers "${snippet}": ${result.reason}`);
		offered++;
	}
}
assert.ok(offered >= 100, 'the offered snippets scan matched the registry');

// 5. The registry is well formed.
for (const [key, value] of Object.entries(registry.limits)) {
	assert.ok(Number.isSafeInteger(value) && value > 0, `limit ${key} must be a positive integer`);
}
for (const list of [
	registry.parse_refusals,
	registry.render_refusals,
	registry.draw_refusals,
	registry.keys,
	registry.date_tokens
]) {
	assert.strictEqual(new Set(list).size, list.length, 'a registry list holds a duplicate');
}
// A token that prefixes another must come after it, or the longer one never matches.
registry.date_tokens.forEach((token, index) => {
	for (const later of registry.date_tokens.slice(index + 1)) {
		assert.ok(
			!later.startsWith(token),
			`date token ${token} shadows ${later}: list the longer one first`
		);
	}
});

console.log(
	`hotstring template vectors: ${checked} vectors, ${covered} registry entries covered, ${offered} snippets parsed`
);
