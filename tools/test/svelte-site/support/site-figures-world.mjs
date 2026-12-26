// tools/test/svelte-site/support/site-figures-world.mjs

/**
 * ==============================================================================
 * MODULE: Learn Drawing World
 * DESCRIPTION:
 * A keyboard, a table and a figure that answer what they were given, for the
 * modules that compose the drawings of the Learn pages.
 * ==============================================================================
 */

/** The words of a page's translator, which name their key and values. */
export const words = {
	language: 'en',
	t: (key, vars) => (vars ? `${key}${JSON.stringify(vars)}` : key),
	number: (value, options) => `${value}${options ? JSON.stringify(options) : ''}`
};

/**
 * The stand-in of learn-keyboards.server.js.
 * @param {object} given
 * @param {Record<string, Record<string, string>>} given.caps Layout to what each key prints.
 * @param {object} given.engine The analyzer's engine.
 * @param {Record<string, object>} [given.layouts] What layoutOf answers, by id.
 * @returns {{module: object, drawn: object[], figures: unknown[][], tables: unknown[][]}}
 */
export function keyboards({ caps, engine, layouts = {} }) {
	const drawn = [];
	const figures = [];
	const tables = [];
	const module = {
		ARROW: ' > ',
		BETWEEN: ' | ',
		DEEPEST_TINT: 40,
		tinted: (share) => `tint${share}`,
		engine,
		keycap: (layout, code) => caps[layout]?.[code],
		layoutOf: (id) => layouts[id] ?? { id, name: `Name ${id}` },
		drawKeyboard: (drawing) => {
			drawn.push(drawing);
			return `svg ${drawing.id}`;
		},
		figure: (...parts) => {
			figures.push(parts);
			return '[figure]';
		},
		table: (...parts) => {
			tables.push(parts);
			return '[table]';
		},
		measureCells: (values, print, bars = true) =>
			values.map((value) => ({ text: print(value), bars }))
	};
	return { module, drawn, figures, tables };
}
