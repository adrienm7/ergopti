// packages/features/touch-keyboard/tests/common/unit/notice_vectors.test.js

/**
 * ==============================================================================
 * MODULE: Shared Notification Vectors
 * DESCRIPTION:
 * Checks notice_vectors.json, which the suites of Android and iOS replay on
 * Notices.java and Notices.swift: each case names notifications that exist, and
 * none breaks a rule of notices.json.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { kinds, rules } = require('../../../catalog/common/notices.json');
const { defaults, options } = require('../../../catalog/common/widgets.json');
const { pages } = require('../../../catalog/common/settings/pages.json');
const vectors = require('./notice_vectors.json');

const byId = new Map(kinds.map((kind) => [kind.id, kind]));
/** A text with its facts, as a pattern: the digits of a number may stand in groups. */
const written = (text, facts) =>
	text.replace(/\{(\w+)\}/g, (all, name) => {
		assert.ok(name in facts, `${text}: ${name} is known`);
		return typeof facts[name] === 'number'
			? String(facts[name]).replace(/\B(?=(\d{3})+$)/g, '\u202f')
			: facts[name];
	});

test('each case turns on kinds that exist, with an hour and days', () => {
	assert.ok(vectors.plans.length >= 15);
	for (const { name, on, sent, facts, most } of vectors.plans) {
		assert.ok(most >= 0 && facts.length > 0, name);
		for (const id of Object.keys(sent)) assert.ok(byId.has(id), `${name}: ${id}`);
		for (const [id, { hour, days }] of Object.entries(on)) {
			assert.ok(byId.has(id), `${name}: ${id}`);
			assert.ok(hour >= 0 && hour <= 23, `${name}: ${id} at ${hour}`);
			assert.match(days, /^(?:all|work|end|[1-7])$/, `${name}: ${id}`);
		}
	}
});

test('what comes was turned on, is never in the past, and stays within the number of a day', () => {
	let came = 0;
	for (const { name, on, now, most, due, facts } of vectors.plans) {
		const today = Date.parse(`${now.slice(0, 10)}T00:00Z`);
		const perDay = new Map();
		for (const { id, at, title, text } of due) {
			came += 1;
			const day = (Date.parse(`${at.slice(0, 10)}T00:00Z`) - today) / 86_400_000;
			const known = facts[Math.min(day, facts.length - 1)];
			assert.ok(id in on && at >= now && day < rules.days, `${name}: ${id} at ${at}`);
			assert.equal(title, written(byId.get(id).title, known), name);
			assert.equal(text, written(byId.get(id).text, known), name);
			perDay.set(day, (perDay.get(day) ?? 0) + 1);
		}
		for (const count of perDay.values()) assert.ok(count <= most, name);
		assert.deepEqual(
			due.map(({ at }) => at),
			due.map(({ at }) => at).sort(),
			`${name}: the first one first`
		);
	}
	assert.ok(came >= 10, 'the cases hold notifications');
});

test('the live number leaves by itself in one case at least', () => {
	assert.ok(vectors.live.some(({ looks }) => looks.at(-1).shown === -1));
});

test('the goal told is the one the widgets begin with, and holds each of theirs', () => {
	const row = pages.notices.flatMap(({ rows }) => rows).find(({ id }) => id === 'noticeGoalWords');
	assert.equal(row.default, defaults.goal);
	assert.deepEqual([row.min, row.max], [options.goal[0], options.goal.at(-1)]);
	for (const goal of options.goal) assert.equal((goal - row.min) % row.step, 0, `${goal}`);
});
