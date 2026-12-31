// tools/test/mutation/tools/build/ios-widgets.test.js

/**
 * ==============================================================================
 * MODULE: iOS Widgets Tests
 * DESCRIPTION:
 * Runs make-widgets.mjs ({ergoptia.ios}/tools) on a small catalogue: the list of
 * the widgets, the choices of their menus and the texts of both.
 *
 * ROOT CAUSE ENCODED:
 * No Swift reads these files before a Mac does. A menu that names a text nobody
 * wrote shows its key on a phone, and a widget left out of the list is one that
 * iOS never offers.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { pathToFileURL } from 'node:url';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { sandbox, toolOf } from './lib/phone-tools.js';

const TOOL = path.join(repoPaths.REPO_ROOT, toolOf('ios', 'make-widgets.mjs'));
const { writeWidgets } = await import(pathToFileURL(TOOL).href);

const both = ['android', 'ios'];
const many = Array.from({ length: 10 }, (_, i) => ({
	...{ id: `plain_${String.fromCharCode(97 + i)}`, options: [], platforms: both }
}));
const CATALOG = {
	texts: 'phone_widgets.',
	widgets: [
		{ id: 'goal', options: ['period', 'goal', 'metric'], platforms: both },
		{ id: 'apps', options: [], platforms: ['android'] },
		...many
	],
	options: {
		metric: ['speed', 'words', 'time', 'accuracy', 'saved', 'streak'],
		period: [7, 365],
		goal: [200, 1000],
		layer: ['base', 'shift', 'altgr'],
		color: ['theme', 'light'],
		transparency: [0, 50]
	},
	defaults: { metric: 'words', period: 7, goal: 1000, layer: 'base', color: 'theme' }
};
const FILES = { widgets: CATALOG, emoji: { usual: 'a b' }, practice: { words: ['un'] } };
const ROWS = { upper: ['KeyQ'], home: ['KeyA'], lower: ['KeyZ'] };

/** Writes everything in a folder of the test, and reads it back. */
function written(t) {
	const box = sandbox(t);
	const folders = ['carried', 'widgets', 'cases'].map((name) => box.at(name));
	for (const folder of folders) fs.mkdirSync(folder);
	const shapes = { rows: { ...ROWS, compact: 'enter' } };
	writeWidgets({ common: (name) => FILES[name], shapes, warm: '#e08020' }, ...folders);
	const texts = (language) =>
		Object.fromEntries(
			box
				.read(`widgets/${language}.lproj/Widgets.strings`)
				.split('\n')
				.filter(Boolean)
				.map((line) => {
					const [, key, text] = /^("(?:[^"\\]|\\.)*") = ("(?:[^"\\]|\\.)*");$/.exec(line);
					return [JSON.parse(key), JSON.parse(text)];
				})
		);
	return { box, swift: box.read('widgets/AllWidgets.swift'), texts };
}

test('the widgets carry the catalogue with the keys, the emojis and the words they draw', (t) => {
	const { box } = written(t);
	const { fingering, ...carried } = box.json('carried/widgets.json');
	assert.deepEqual(carried, {
		...{ ...CATALOG, rows: ROWS, usualEmojis: ['a', 'b'] },
		...{ practice: ['un'], warm: '#e08020' }
	});
	assert.equal(typeof fingering.KeyA, 'string');
	assert.deepEqual(fs.readdirSync(box.at('cases')), ['widget_vectors.json']);
});

test('iOS is offered each of its widgets once, before iOS 17 and since', (t) => {
	const { swift } = written(t);
	const offered = (kind) =>
		[...swift.matchAll(new RegExp(`\\t${kind}Widget<(\\w+)Name`, 'g'))].map(([, name]) => name);
	const names = ['Goal', ...many.map(({ id }) => `Plain${id.at(-1).toUpperCase()}`)];
	assert.deepEqual(offered('Plain'), names);
	assert.deepEqual(offered('Chosen'), names);
	assert.ok(!swift.includes('AppsName'), 'a widget of the other phone is left out');
	assert.ok(swift.includes('enum PlainAName: WidgetName { static let id = "plain_a" }'));
	// SwiftUI takes ten in one bundle: the eleventh begins another, and both are in the whole.
	for (const kind of ['Plain', 'Chosen']) {
		const [first, second] = [1, 2].map(
			(at) => swift.split(`struct ${kind}Widgets${at}: WidgetBundle`)[1].split('\n}\n')[0]
		);
		assert.equal(first.match(new RegExp(`${kind}Widget<`, 'g')).length, 10);
		assert.equal(second.match(new RegExp(`${kind}Widget<`, 'g')).length, 1);
		const whole = swift.split(`struct ${kind}Widgets: WidgetBundle`)[1].split('\n}\n')[0];
		assert.deepEqual(whole.match(/\w+\(\)\.body/g).slice(0, 2), [
			...[`${kind}Widgets1().body`, `${kind}Widgets2().body`]
		]);
		assert.equal(whole.includes('WidgetControls'), kind === 'Chosen');
	}
});

test('a menu has the choices of its widget, with the default of the catalogue', (t) => {
	const { swift } = written(t);
	const intent = swift.split('struct PeriodGoalMetricColorChoice:')[1].split('\n}\n')[0];
	assert.match(intent, /default: \.of7\) var period: PeriodMenu/);
	assert.match(intent, /default: \.of1000\) var goal: GoalMenu/);
	assert.match(intent, /default: \.words\) var metric: MetricMenu/);
	assert.match(intent, /choice\.period = Int\(period\.rawValue\)!/);
	assert.match(intent, /choice\.metric = \.init\(rawValue: metric\.rawValue\)!/);
	assert.equal(swift.match(/struct ColorChoice:/g).length, 1, 'the same menu is written once');
	assert.match(
		swift,
		/enum GoalMenu: String, AppEnum \{\n\tcase of200 = "200"\n\tcase of1000 = "1000"/
	);
	assert.ok(!/transparency/i.test(swift), 'iOS draws no home screen behind a widget');
});

test('every text a menu names is written, in both languages', (t) => {
	const { swift, texts } = written(t);
	const named = new Set([...swift.matchAll(/Resource\("([^"]+)"/g)].map(([, key]) => key));
	assert.ok(named.has('option.goal_1000'));
	for (const language of ['en', 'fr']) {
		const own = texts(language);
		assert.deepEqual(
			[...named].filter((key) => !own[key]),
			[],
			language
		);
		assert.equal(own['option.metric_speed'], own['text.speed']);
		assert.equal(own['option.period_365'], own['text.year']);
		assert.ok(!own['option.period_7'].includes('{'));
		assert.match(own['option.period_7'], /7/);
	}
	assert.match(texts('en')['option.goal_1000'], /^1,000 /);
	assert.deepEqual(Object.keys(texts('en')), Object.keys(texts('fr')));
});
