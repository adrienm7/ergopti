// tools/test/tools-codegen/m-s/phone-constants-swift.test.cjs

/**
 * ==============================================================================
 * MODULE: Phone Constants Codegen Behavior
 * DESCRIPTION:
 * Calls the renderers of codegen-phone-constants-swift.cjs on fixtures, and holds
 * what Android compiles to what iOS compiles: the same numbers, lists and texts.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../../../lib/repo-paths.cjs');
const {
	FILES,
	render,
	renderJava
} = require('../../../codegen/touch-keyboard/codegen-phone-constants-swift.cjs');
const makeData = require(repoPaths.abs('ergoptia.android', 'tools', 'make-data.cjs'));

const [TUNING] = FILES;

test('a value is written with the type Swift reads', () => {
	const swift = render(TUNING, {
		_comment: 'not a part',
		walk: { reach: 45, shake: 1.2, name: 'a "b" \\ c', sides: ['n', 'ne'] }
	});
	assert.match(swift, /\tpublic enum Walk \{\n/);
	assert.ok(swift.includes('\t\tpublic static let reach: Int = 45\n'));
	assert.ok(swift.includes('\t\tpublic static let shake: Double = 1.2\n'));
	assert.ok(swift.includes('\t\tpublic static let name: String = "a \\"b\\" \\\\ c"\n'));
	assert.ok(swift.includes('\t\tpublic static let sides: [String] = ["n", "ne"]\n'));
	assert.ok(!swift.includes('not a part'));
});

test('a value or a name of another kind stops the build', () => {
	for (const value of [null, true, [], [1], {}, Number.NaN, 'a\nb'])
		assert.throws(() => render(TUNING, { walk: { reach: value } }), /walk\.reach is neither/);
	assert.throws(() => render(TUNING, { walk: { REACH: 1 } }), /walk\.REACH is not written/);
	assert.throws(() => render(TUNING, { 'big-keys': { reach: 1 } }), /is not written/);
});

test('the numbers of the dictionary are whole in Java', () => {
	const output = repoPaths.abs('dictionary.package', '_generated', 'Limits.java');
	assert.match(
		renderJava(output, { word: { mostRead: 4 } }),
		/^\tstatic final int WORD_MOST_READ = 4;$/m
	);
	assert.throws(() => renderJava(output, { word: { mostRead: 0.5 } }), /no whole number/);
});

test('both phones hold every value of the shared files', () => {
	const java = makeData.sharedClass();
	const joined = { Tuning: makeData.tuning(), Texts: makeData.texts() };
	for (const { type, output, without = [] } of FILES.slice(0, 2)) {
		const data = joined[type];
		const swift = fs.readFileSync(output, 'utf8');
		const block = new RegExp(`static final class ${type} \\{\\n([\\s\\S]*?)\\n\\t\\}`).exec(
			java
		)[1];
		const count = Object.entries(data)
			.filter(([name]) => !name.startsWith('_'))
			.reduce((sum, [, values]) => sum + Object.keys(values).length, 0);
		assert.ok(count > 0);
		assert.equal(block.match(/static final /g).length, count, `${type} of Android`);
		// What iOS lets no keyboard do is left out by name, and the name must still be there.
		const left = without.reduce((sum, part) => sum + Object.keys(data[part]).length, 0);
		assert.equal(swift.match(/static let /g).length, count - left, `${type} of iOS`);
	}
});
