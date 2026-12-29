/**
 * ==============================================================================
 * MODULE: A Packed Layout
 * DESCRIPTION:
 * Writes and reads one layout of the library as the packs of the phone keyboard hold it
 * (Packs.java, Layout.carried): signs no text holds stand between its values, its lists and
 * its parts. The Android build writes them, the iOS build reads them again as JSON.
 *
 * ROOT CAUSE ENCODED:
 * The reader lived in the iOS build alone. A last part added by Android stopped that build,
 * and no check of a host without Swift had said so.
 * ==============================================================================
 */

/** A value that starts with this character names a dead key (Layout.java isDead). */
export const DEAD = '\u0001';

const [NOTHING, PART, LIST, VALUE] = ['\u001c', '\u001d', '\u001e', '\u001f'];
const LEVELS = 4;
/** A last part, which few have: made for a keyboard without a key after the left Shift. */
const ANSI = 'ansi';

/** One layout as Layout.carried() reads it. */
export function writeLayout({ name, language, rows, dead, ansi }) {
	const checked = (text) => {
		// The mark of a dead key is the one sign of this kind a value may hold.
		if ([...text].some((c) => c < ' ' && c !== DEAD))
			throw new Error(`${name}: a sign that parts values`);
		return text;
	};
	const list = (values) => values.map((v) => (v === null ? NOTHING : checked(v))).join(VALUE);
	const keys = Object.entries(rows).map(([code, levels]) =>
		list([code, ...Array.from({ length: LEVELS }, (_, i) => levels[i] ?? null)])
	);
	const tables = Object.entries(dead).map(([key, table]) =>
		list([key, ...Object.entries(table).flat()])
	);
	const parts = [checked(name), checked(language), keys.join(LIST), tables.join(LIST)];
	return [...parts, ...(ansi ? [ANSI] : [])].join(PART);
}

/** The layout that writeLayout wrote; a part it does not know is refused, never lost. */
export function readLayout(text) {
	const [name, language, rows, dead, ...last] = text.split(PART);
	const ansi = last.length === 1 && last[0] === ANSI;
	if (dead === undefined || (last.length > 0 && !ansi))
		throw new Error(`${name}: these are not the parts of a layout`);
	const lists = (part) =>
		part
			.split(LIST)
			.filter(Boolean)
			.map((list) => list.split(VALUE).map((value) => (value === NOTHING ? null : value)));
	const table = (pairs) =>
		Object.fromEntries(pairs.flatMap((sign, i) => (i % 2 ? [] : [[sign, pairs[i + 1]]])));
	return {
		name,
		language,
		rows: Object.fromEntries(lists(rows).map(([code, ...levels]) => [code, levels])),
		dead: Object.fromEntries(lists(dead).map(([key, ...pairs]) => [key, table(pairs)])),
		...(ansi ? { ansi } : {})
	};
}
