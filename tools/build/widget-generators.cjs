// tools/build/widget-generators.cjs

/**
 * ==============================================================================
 * MODULE: Widget Generators
 * DESCRIPTION:
 * The generators of the widgets of the desktop: their catalogue, their colors, their engine
 * for Windows and the drawings of their page. generators.cjs lists them among the others and
 * describes the format.
 * ==============================================================================
 */

'use strict';

/** @type {{script: string, outputs: string[]}[]} */
const WIDGET_GENERATORS = [
	{
		script: 'codegen/widgets/codegen-widgets.cjs',
		outputs: [
			'{widgets.package}/_generated/widget_catalogue.lua',
			'{widgets.package}/_generated/widget_catalogue.ahk',
			'{widgets.package}/_generated/widget_figures.ahk',
			'{widgets.package}/_generated/widget_shapes.ahk',
			'{widgets.package}/_generated/widget_words.ahk',
			'{widgets.package}/_generated/widget_charts.ahk',
			'{widgets.package}/_generated/widget_sums.ahk',
			'{widgets.package}/_generated/widget_keyboard.ahk',
			'{widgets.package}/_generated/widget_drawing.ahk',
			'{widgets.package}/_generated/widget_places.ahk',
			'{widgets.package}/_generated/widget_facts.ahk',
			'{widgets.package}/_generated/widget_choices.ahk',
			'{widgets.package}/_generated/widget_board.ahk',
			'{widgets.package}/_generated/widget_page.ahk',
			'{widgets.package}/_generated/widget_owner.ahk'
		]
	},
	{
		script: 'codegen/widgets/codegen-widget-examples.cjs',
		outputs: ['{ergoptia.shared}/ui/_generated/widget_examples.js']
	}
];

module.exports = { WIDGET_GENERATORS };
