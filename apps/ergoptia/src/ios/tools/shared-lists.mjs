/**
 * ==============================================================================
 * MODULE: Shared Lists, for the iOS Keyboard
 * DESCRIPTION:
 * Two lists of the shared data in the form the iOS keyboard reads: the pairs of
 * signs that go around a selection, and the ready-made profiles. Pure: the
 * caller reads the files.
 * ==============================================================================
 */

/** What the name of a group of pairs begins with in the catalog. */
const WRAP_TEXT = 'menu.shortcuts.wrap_group_';
/** The modes of the keyboard, which end the names of what each has of its own; « * » stands for the three. */
const MODES = ['Fold', 'Open', 'Whole'];

/**
 * The pairs that go around a selection.
 * @param {{ i18n: string, pairs: { left: string, right: string }[] }[]} groups Those of the catalog.
 * @returns {{ name: string, pairs: string[][] }[]} The same, by their short names.
 */
export const wrapGroups = (groups) =>
	groups.map(({ i18n, pairs }) => ({
		name: i18n.slice(WRAP_TEXT.length),
		pairs: pairs.map(({ left, right }) => [left, right])
	}));

/** What « setting=value » of a profile holds: a switch, a number or a text. */
function held(text) {
	if (text === 'true' || text === 'false') return text === 'true';
	return /^\d+$/.test(text) ? Number(text) : text;
}

/** The settings of one line of a profile. */
function lineOf(line) {
	const at = line.indexOf('=');
	const [name, value] = [line.slice(0, at), held(line.slice(at + 1))];
	return name.endsWith('*')
		? MODES.map((mode) => [name.slice(0, -1) + mode, value])
		: [[name, value]];
}

/**
 * The ready-made profiles, with the names Android gives the settings; the core knows how iOS calls them.
 * @param {{ id: string, name: string, help: string, set: string[] }[]} all The shared ones.
 * @param {Record<string, string>} helps What iOS says of some of them.
 * @returns {{ id: string, name: string, help: string, values: object }[]} The profiles.
 */
export function profilesOf(all, helps) {
	const wrong = Object.keys(helps).filter((id) => !all.some((one) => one.id === id));
	if (wrong.length) throw new Error(`settings.toml: no profile is called ${wrong}`);
	return all.map(({ id, name, help, set }) => ({
		id,
		name,
		help: helps[id] ?? help,
		values: Object.fromEntries(set.flatMap(lineOf))
	}));
}
