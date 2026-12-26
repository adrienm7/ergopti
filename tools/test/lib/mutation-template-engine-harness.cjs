// tools/test/lib/mutation-template-engine-harness.cjs

/**
 * ==============================================================================
 * MODULE: Template Engine Behavior Harness
 * DESCRIPTION:
 * What the test-mutation-template-engine-*.cjs checks share: the engine loaded
 * as the editor page loads it, a render environment with fixed values, and the
 * conversion of a result to plain data of this realm, so a whole structure can
 * be compared, `undefined` fields, sets and maps included.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const { loadTemplatePage } = require('./hotstring-template-scripts.cjs');

const page = loadTemplatePage();

/** A result of the vm realm as data of this one; `undefined` fields are kept. */
function host(value) {
	if (value === null || typeof value !== 'object') return value;
	if (Array.isArray(value)) return Array.from(value, host);
	const tag = Object.prototype.toString.call(value);
	if (tag === '[object Set]') return new Set(Array.from(value, host));
	if (tag === '[object Map]') return new Map(Array.from(value, host));
	return Object.fromEntries(Object.keys(value).map((key) => [key, host(value[key])]));
}

/** An engine over the page's registry, with some limits or whole keys replaced. */
function engineWith({ limits, ...keys } = {}) {
	return page.Template.create({
		...page.registry,
		...keys,
		limits: { ...page.registry.limits, ...limits }
	});
}

const engine = engineWith();

/** The civil time every render reads: a Thursday of ISO week 10. */
const NOW = Object.freeze({ year: 2026, month: 3, day: 5, hour: 7, min: 8, sec: 9 });

/** A render environment; `values` maps `name:argument` to what the provider answers. */
function env({ values = {}, ...overrides } = {}) {
	return {
		os: 'linux',
		lang: 'en',
		now: NOW,
		timestamp: 1772694489,
		provider: (name, argument) => {
			const key = `${name}:${argument || ''}`;
			return Object.prototype.hasOwnProperty.call(values, key)
				? values[key]
				: { reason: 'unavailable' };
		},
		uuid: () => 'uuid-1',
		random: (low) => low,
		secureRandom: (low) => low,
		counter: () => null,
		...overrides
	};
}

const compile = (template, options, over = engine) => host(over.compile(template, options));

/** Renders a template that must compile. */
function render(template, environment = {}, over = engine) {
	const compiled = over.compile(template);
	assert.strictEqual(compiled.ok, true, `${template} must compile, got ${compiled.reason}`);
	return host(over.render(compiled, env(environment)));
}

/** Asserts the whole refusal of a compilation. */
function refusesParse(template, reason, pos, name, options, over = engine) {
	assert.deepStrictEqual(
		compile(template, options, over),
		{ ok: false, reason, pos, name },
		`parse of ${JSON.stringify(template.slice(0, 80))}`
	);
}

/** Asserts that a template compiles. */
function parses(template, options, over = engine) {
	const result = compile(template, options, over);
	assert.strictEqual(
		result.ok,
		true,
		`${JSON.stringify(template.slice(0, 80))} must compile, got ${result.reason}`
	);
	return result;
}

/** The one variable node a template of one tag parses to. */
function nodeOf(template, options) {
	const { nodes } = parses(template, options);
	assert.strictEqual(nodes.length, 1, `${template} is one node`);
	return nodes[0];
}

const variable = (name, extra = {}, pos = 1, filters = []) => ({
	t: 'var',
	name,
	pos,
	filters,
	...extra
});

/** Asserts the exact operations and commits of a render. */
function renders(template, ops, environment, over, commits = []) {
	assert.deepStrictEqual(
		render(template, environment, over),
		{ ok: true, ops, commits },
		`render of ${JSON.stringify(template.slice(0, 80))}`
	);
}

/** Asserts that a template types exactly one text. */
function types(template, text, environment, over) {
	renders(template, text === '' ? [] : [{ text }], environment, over);
}

/** Asserts the whole refusal of a render. */
function refusesRender(template, reason, name, environment, over) {
	assert.deepStrictEqual(
		render(template, environment, over),
		{ ok: false, reason, name },
		`render of ${JSON.stringify(template.slice(0, 80))}`
	);
}

module.exports = {
	page,
	host,
	engine,
	engineWith,
	env,
	NOW,
	compile,
	render,
	parses,
	nodeOf,
	variable,
	refusesParse,
	renders,
	types,
	refusesRender
};
