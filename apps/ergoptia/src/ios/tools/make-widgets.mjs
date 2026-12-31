/**
 * ==============================================================================
 * MODULE: iOS Widgets
 * DESCRIPTION:
 * Writes into out/widgets/ what iOS reads of the widgets before any code runs:
 * the list of the widgets, the choices of their menus and the texts of both.
 * All of it comes from the catalogue both phones share (widgets.json) and from
 * the translations, so that a widget added there needs no line here.
 *
 * FEATURES & RATIONALE:
 * 1. The menus of iOS take their names from literals that Xcode extracts: Swift
 *    cannot build them from the catalogue while it runs.
 * 2. iOS 16 has no such menus: it shows the same widgets with their first
 *    choices, under the same names, which an update of iOS then keeps.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import repoPaths from '#paths';

/** What each widget shows for what a phone has stored: both phones answer the same. */
const CASES = repoPaths.abs(
	'packages',
	'features/touch-keyboard/tests/common/unit/widget_vectors.json'
);
/** The languages of the texts: those of the system in English and French, English for any other. */
const LANGUAGES = ['en', 'fr'];
/** What iOS cannot do: it draws no home screen behind a widget. */
const ABSENT = ['transparency'];
/** The most widgets SwiftUI takes in one bundle. */
const MOST = 10; // system-api: WidgetBundleBuilder.buildBlock takes ten
/** The buttons of the Control Center, beside the widgets. */
const CONTROLS = '\t\tif #available(iOS 18, *) { WidgetControls().body }\n'; // system-api: controls came with iOS 18
/** The names of the numbers, which are those of their own widgets. */
const METRICS = {
	speed: 'text.speed',
	words: 'name.words',
	time: 'name.typing_time',
	accuracy: 'name.accuracy',
	saved: 'name.saved',
	streak: 'name.streak'
};

const swift = (text) => `"${text.replace(/[\\"]/g, '\\$&').replace(/\n/g, '\\n')}"`;
const pascal = (id) => id.replace(/(^|_)(\w)/g, (_, __, letter) => letter.toUpperCase());

/** The texts of a language, with those the menus need besides: a value has no key when the other phone writes it. */
function texts(catalog, all, language) {
	const own = Object.fromEntries(
		Object.entries(all)
			.filter(([key]) => key.startsWith(catalog.texts))
			.map(([key, text]) => [key.slice(catalog.texts.length), text])
	);
	const number = new Intl.NumberFormat(language);
	const { period, goal } = catalog.options;
	for (const days of period)
		own[`option.period_${days}`] =
			days === 365 ? own['text.year'] : own['text.days'].replace('{count}', number.format(days));
	for (const words of goal)
		own[`option.goal_${words}`] = `${number.format(words)} ${own['unit.words']}`;
	for (const [id, key] of Object.entries(METRICS)) own[`option.metric_${id}`] = own[key];
	Object.assign(own, { 'option.layer_shift': 'Shift', 'option.layer_altgr': 'AltGr' });
	return own;
}

/** A name that Xcode finds in the texts. */
const named = (key) => `LocalizedStringResource(${swift(key)}, table: "Widgets")`;

/** The values of a choice, as a menu of iOS. */
function menu(option, values) {
	const cases = values.map((value) => ({
		value,
		name: typeof value === 'number' ? `of${value}` : value
	}));
	const type = `${pascal(option)}Menu`;
	return `
enum ${type}: String, AppEnum {
${cases.map(({ name, value }) => `	case ${name} = ${swift(String(value))}`).join('\n')}

	static let typeDisplayRepresentation = TypeDisplayRepresentation(name: ${named(`option.${option}`)})
	static let caseDisplayRepresentations: [${type}: DisplayRepresentation] = [
${cases.map(({ name, value }) => `		.${name}: DisplayRepresentation(title: ${named(`option.${option}_${value}`)})`).join(',\n')}
	]
}
`;
}

/** The menu of the widgets that have these choices. */
function intent(options, catalog) {
	const value = (option) =>
		typeof catalog.options[option][0] === 'number'
			? `Int(${option}.rawValue)!`
			: `.init(rawValue: ${option}.rawValue)!`;
	return `
@available(iOS 17, *)
struct ${intentName(options)}: WidgetConfigurationIntent, WidgetMenu {
	static let title = ${named('page.title')}

${options.map((option) => `	@Parameter(title: ${named(`option.${option}`)}, default: .${menuCase(option, catalog)}) var ${option}: ${pascal(option)}Menu`).join('\n')}

	func choose(_ choice: inout WidgetChoice) {
${options.map((option) => `		choice.${option} = ${value(option)}`).join('\n')}
	}
}
`;
}

const menuCase = (option, { defaults }) =>
	typeof defaults[option] === 'number' ? `of${defaults[option]}` : defaults[option];
const intentName = (options) => `${options.map(pascal).join('')}Choice`;

/** Bundles of bundles: SwiftUI takes few widgets in one. */
function bundles(name, widgets, available, rest = '') {
	const parts = [];
	for (let at = 0; at < widgets.length; at += MOST) parts.push(widgets.slice(at, at + MOST));
	const part = (at) => `${name}${at + 1}`;
	return `${parts
		.map(
			(widgets, at) => `
${available}struct ${part(at)}: WidgetBundle {
	var body: some Widget {
${widgets.map((widget) => `		${widget}()`).join('\n')}
	}
}
`
		)
		.join('')}
${available}struct ${name}: WidgetBundle {
	var body: some Widget {
${parts.map((_, at) => `		${part(at)}().body`).join('\n')}
${rest}	}
}
`;
}

/**
 * Writes what the target of the widgets compiles, and its texts.
 * @param {string} folder Where, emptied by the caller.
 * @param {object} catalog The shared widgets.json.
 * @param {(language: string) => object} read The translations of a language.
 */
function writeSwift(folder, catalog, read) {
	for (const language of LANGUAGES) {
		const own = path.join(folder, `${language}.lproj`);
		fs.mkdirSync(own, { recursive: true });
		const lines = Object.entries(texts(catalog, read(language), language)).map(
			([key, text]) => `${swift(key)} = ${swift(text)};`
		);
		fs.writeFileSync(path.join(own, 'Widgets.strings'), `${lines.join('\n')}\n`);
	}
	const widgets = catalog.widgets
		.filter(({ platforms }) => platforms.includes('ios'))
		.map(({ id, options }) => ({ id, name: pascal(id), options: [...options, 'color'] }));
	const menus = Object.entries(catalog.options).filter(([option]) => !ABSENT.includes(option));
	const intents = [
		...new Map(widgets.map(({ options }) => [intentName(options), options])).values()
	];
	fs.writeFileSync(
		path.join(folder, 'AllWidgets.swift'),
		`// Written by make-widgets.mjs from widgets.json.

import AppIntents
import SwiftUI
import WidgetKit

${widgets.map(({ id, name }) => `enum ${name}Name: WidgetName { static let id = ${swift(id)} }`).join('\n')}
${menus.map(([option, values]) => menu(option, values)).join('')}${intents
			.map((options) => intent(options, catalog))
			.join('')}${bundles(
			'PlainWidgets',
			widgets.map(({ name }) => `PlainWidget<${name}Name>`),
			''
		)}${bundles(
			'ChosenWidgets',
			widgets.map(({ name, options }) => `ChosenWidget<${name}Name, ${intentName(options)}>`),
			'@available(iOS 17, *)\n',
			CONTROLS
		)}
/// iOS 17 brought the menus of the widgets and their buttons: before it they show the same with their first choices.
@main
@MainActor
enum Start {
	static func main() {
		if #available(iOS 17, *) { ChosenWidgets.main() } else { PlainWidgets.main() }
	}
}
`
	);
}

/**
 * Writes what the widgets read: the shared catalogue with the places of the keys, and what iOS asks them for.
 * @param {object} data
 * @param {(name: string) => object} data.common Reads a file both phones share.
 * @param {object} data.shapes The rows of the keys.
 * @param {string} data.warm What stands out among the marks of a chart.
 * @param {string} resources The folder of what the app and its extensions carry.
 * @param {string} out The folder of the target of the widgets, emptied by the caller.
 * @param {string} cases The folder of the cases both phones answer.
 */
export function writeWidgets({ common, shapes, warm }, resources, out, cases) {
	const catalog = common('widgets');
	const read = (id, ...parts) => JSON.parse(fs.readFileSync(repoPaths.abs(id, ...parts), 'utf8'));
	const { upper, home, lower } = shapes.rows;
	fs.writeFileSync(
		path.join(resources, 'widgets.json'),
		JSON.stringify({
			...catalog,
			fingering: read('analyzer', 'catalog/common/analysis_model.json').fingerings.standard,
			rows: { upper, home, lower },
			usualEmojis: common('emoji').usual.split(' '),
			practice: common('practice').words,
			warm
		})
	);
	writeSwift(out, catalog, (language) => read('i18n.package', 'locales', `${language}.json`));
	fs.copyFileSync(CASES, path.join(cases, path.basename(CASES)));
}
