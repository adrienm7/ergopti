// tools/test/analyzer-formats/layout_formats.fixes.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Formats Reader Regressions
 * DESCRIPTION:
 * One case per reader bug: a KLC comment holding a Unicode line separator, and
 * Kalamine dead keys whose names give the same identifier.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

const F = load('layout_formats.js', 'LAYOUT_FORMATS');

/** (klc-comment-line-separator) A comment is stripped to the end of its line. */
function klcCommentLineSeparator() {
	// Only \n ends a KLC line, so U+2028 and U+2029 belong to the comment.
	for (const separator of ['\u2028', '\u2029']) {
		const text = `SHIFTSTATE\n// a${separator}b\n0\nLAYOUT\n1e A 0 a`;
		const { layout } = F.fromKlc(text, { '1e': 'KeyA' });
		assert.deepStrictEqual(layout.rows.KeyA, ['a', null, null, null]);
	}
}

/** (kalamine-dead-key-collision) Distinct dead keys keep their state and rules. */
function kalamineDeadKeyCollision() {
	// Names that slug to nothing, then names differing only by case or accent.
	for (const [one, two] of [
		['*?', '*!'],
		['*x', '*X'],
		['*e', '*é']
	]) {
		const { layout } = F.fromKalamineJson({
			keymap: { KeyA: [one], KeyB: [two] },
			deadkeys: { [one]: { a: '1' }, [two]: { a: '2' } }
		});
		const first = layout.rows.KeyA[0].dead;
		const second = layout.rows.KeyB[0].dead;
		assert.notEqual(first, second);
		assert.equal(layout.dead[first].a, '1');
		assert.equal(layout.dead[second].a, '2');
	}
}

/** (kalamine-dead-key-numbering) A numbered state never takes a named one. */
function kalamineNumberedState() {
	const { layout } = F.fromKalamineJson({ keymap: { KeyA: ['*?', '*!', '*@'] } });
	const states = layout.rows.KeyA.slice(0, 3).map((cell) => cell.dead);
	assert.equal(new Set(states).size, 3, states.join());
	// The later ones are numbered from two.
	assert.deepStrictEqual(states, ['dead', 'dead_2', 'dead_3']);
}

/** (kalamine-toml-dead-key-collision) The TOML reader keeps them apart too. */
function kalamineTomlDeadKeyCollision() {
	const lines = Array(8).fill('');
	lines[2] = `${' '.repeat(7)}*?    *!`;
	const toml = F.fromKalamineToml({ full: `\n${lines.join('\n')}` });
	const states = Object.values(toml.layout.rows)
		.filter((row) => row[0]?.dead)
		.map((row) => row[0]?.dead);
	assert.equal(states.length, 2);
	assert.notEqual(states[0], states[1]);
	assert.deepStrictEqual(
		toml.unmapped.map((entry) => entry.detail),
		['dead_?', 'dead_!']
	);
}

module.exports = async () => {
	klcCommentLineSeparator();
	kalamineDeadKeyCollision();
	kalamineNumberedState();
	kalamineTomlDeadKeyCollision();
};
