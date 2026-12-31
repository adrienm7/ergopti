// apps/ergoptia/src/android/tools/make-widgets.cjs

/**
 * ==============================================================================
 * MODULE: Android Home Screen Widgets
 * DESCRIPTION:
 * What Android wants of each widget before any code runs, made from the shared
 * catalogue: a receiver of its own, so that each has its place in the picker of the
 * launcher, its name in every language, and its sizes. And the texts the app reads.
 *
 * FEATURES & RATIONALE:
 * 1. Two widgets with the same sizes share one file: each file costs its entry.
 * 2. The picker says what a private widget shows before it is added.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const repoPaths = require('#paths');
const { OUT } = require('./run-tool.cjs');

/** Where the build writes the receivers: the lint finds a class by the folders of its package. */
const CLASSES = path.join(OUT, 'gen', 'widgets', 'keyboard', 'widgets');
const LOCALES = repoPaths.abs('i18n.package', 'locales');
/** The folders of the languages Android names otherwise: the old code of Hebrew, both written forms of Norwegian. */
const FOLDERS = Object.freeze({ en: [''], he: ['-iw'], no: ['-nb', '-nn'] });
/** How the keys of the names begin. */
const NAMES = 'name.';
/** The resource by which the picker warns that a widget is private, before it is added. */
const WARNING = 'widget_private';
/** What Say.java parts the blocks of its file by. */
const BLOCK = '\n\n';
/** Where a widget goes, by the numbers of Android: the packaged tools do not know the name of the second. */
const HOME = 1; // system-api: AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN
const NOT_KEYGUARD = 8; // system-api: AppWidgetProviderInfo.WIDGET_CATEGORY_NOT_KEYGUARD
const XML_HEAD = '<?xml version="1.0" encoding="utf-8"?>\n'; // system-api: how an XML file begins
const XML = 'xmlns:android="http://schemas.android.com/apk/res/android"';
/** The dp a launcher asks for a number of cells, by Android's own rule. */
const least = (cells) => 70 * cells - 30;

let read = null;
/** The shared catalogue, read once a build asks for it: the other tools load this file too. */
const shared = () =>
	(read ??= JSON.parse(
		fs.readFileSync(
			repoPaths.abs('packages', 'features/touch-keyboard/catalog/common/widgets.json'),
			'utf8'
		)
	));
const widgets = () => shared().widgets.filter(({ platforms }) => platforms.includes('android'));

const languages = () =>
	fs
		.readdirSync(LOCALES)
		.filter((file) => /^[a-z]+\.json$/.test(file))
		.map((file) => path.basename(file, '.json'));

/** The texts of a language, by their names without the prefix. */
function texts(language) {
	const all = JSON.parse(fs.readFileSync(path.join(LOCALES, `${language}.json`), 'utf8'));
	return new Map(
		Object.entries(all)
			.filter(([key]) => key.startsWith(shared().texts))
			.map(([key, text]) => [key.slice(shared().texts.length), text])
	);
}

const escaped = (text) =>
	text
		.replace(/&/g, '&amp;')
		.replace(/</g, '&lt;')
		.replace(/(['"\\])/g, '\\$1');

/** The least and the most cells of a widget, and those it is added with. */
function cells(widget) {
	const all = widget.sizes.map((size) => size.split('x').map(Number));
	const of = (pick, i) => pick(...all.map((size) => size[i]));
	const first = widget.sizes.includes('2x2') ? [2, 2] : all[0];
	return {
		least: [of(Math.min, 0), of(Math.min, 1)],
		most: [of(Math.max, 0), of(Math.max, 1)],
		first
	};
}

function info(widget) {
	const { least: small, most, first } = cells(widget);
	const dp = (count) => `${least(count)}dp`;
	const attributes = {
		minWidth: dp(first[0]),
		minHeight: dp(first[1]),
		minResizeWidth: dp(small[0]),
		minResizeHeight: dp(small[1]),
		maxResizeWidth: dp(most[0] + 1),
		maxResizeHeight: dp(most[1] + 1),
		targetCellWidth: first[0],
		targetCellHeight: first[1],
		// The day changes by our own clock, which wakes nobody.
		updatePeriodMillis: 0,
		resizeMode: 'horizontal|vertical',
		// The screen of a locked phone shows none that is private, on Android 16 and later.
		widgetCategory: widget.private ? HOME | NOT_KEYGUARD : HOME,
		configure: 'keyboard.Notepad',
		widgetFeatures: 'reconfigurable|configuration_optional',
		initialLayout: '@layout/widget',
		previewImage: '@drawable/widget_preview',
		...(widget.private && { description: `@string/${WARNING}` })
	};
	const written = Object.entries(attributes).map(([name, value]) => `android:${name}="${value}"`);
	return `${XML_HEAD}<appwidget-provider ${XML} ${written.join(' ')}/>\n`;
}

/** Each distinct description once, with the widgets it serves. */
const infos = () => Map.groupBy(widgets(), info);

/** The resources: the names of the picker in each language, and the sizes. */
function files() {
	const names = languages().flatMap((language) => {
		const all = texts(language);
		const line = (name, key) => `<string name="${name}">${escaped(all.get(key))}</string>`;
		const lines = [
			line(WARNING, 'page.private'),
			...widgets().map(({ id }) => line(`widget_${id}`, NAMES + id))
		];
		const file = `${XML_HEAD}<resources>\n${lines.join('\n')}\n</resources>\n`;
		return (FOLDERS[language] ?? [`-${language}`]).map((folder) => [
			`values${folder}/widget_names.xml`,
			file
		]);
	});
	return [...names, ...[...infos()].map(([text, [{ id }]]) => [`xml/widget_${id}.xml`, text])];
}

/** The receivers of the manifest. */
const receivers = () =>
	[...infos().values()]
		.flatMap(([first, ...others]) => [first, ...others].map(({ id }) => ({ id, info: first.id })))
		.map(
			({ id, info }) =>
				`    <receiver android:name="keyboard.widgets.${id}" android:label="@string/widget_${id}" android:exported="false">` + // system-api: the words of Android’s manifest
				'<intent-filter><action android:name="android.appwidget.action.APPWIDGET_UPDATE"/></intent-filter>' + // system-api: the words of Android’s manifest
				`<meta-data android:name="android.appwidget.provider" android:resource="@xml/widget_${info}"/></receiver>` // system-api: the words of Android’s manifest
		)
		.join('\n');

/** One empty class for each: Android tells two widgets apart by the class of their receiver alone. */
const classes = () =>
	widgets().map(({ id }) => [
		`${id}.java`,
		`package keyboard.widgets;\n\npublic final class ${id} extends keyboard.Widget {}\n`
	]);

/** How many bytes a text takes in the APK. */
const packed = (text) =>
	zlib.deflateSync(text, { level: zlib.constants.Z_BEST_COMPRESSION }).length;

/** How far back the compression looks for what it has already seen, in characters. */
const REMEMBERED = 2 ** zlib.constants.Z_DEFAULT_WINDOWBITS;

/** The languages, each after those it shares the most words with: the file is then a fifth smaller. */
function neighbors(blocks) {
	const left = new Map(blocks);
	const order = [];
	while (left.size > 0) {
		const before = order
			.map((language) => blocks.get(language))
			.join(BLOCK)
			.slice(-REMEMBERED);
		const alone = packed(before);
		const cost = (text) => packed(before + BLOCK + text) - alone - packed(text);
		const [language] = [...left].reduce((best, next) =>
			cost(next[1]) < cost(best[1]) ? next : best
		);
		order.push(language);
		left.delete(language);
	}
	return order;
}

/**
 * The texts drawn in the widgets, in one file: the languages, the names of the texts, then the texts of each language
 * in that order.
 */
function assets() {
	// The names of the widgets are resources already, which the picker needs.
	const names = [...texts('en').keys()].filter((name) => !name.startsWith(NAMES));
	const blocks = new Map(
		languages().map((language) => {
			const all = texts(language);
			const lines = names.map((name) => all.get(name));
			if (lines.some((line) => !line || line.includes('\n')))
				throw new Error(`${language}: a text of the widgets is missing or has two lines`);
			return [language, lines.join('\n')];
		})
	);
	const order = neighbors(blocks);
	return [
		order.join('\n'),
		names.join('\n'),
		...order.map((language) => blocks.get(language))
	].join(BLOCK);
}

module.exports = { CLASSES, assets, classes, files, receivers, widgets };
