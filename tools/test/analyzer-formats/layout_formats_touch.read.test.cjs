// tools/test/analyzer-formats/layout_formats_touch.read.test.cjs

/**
 * ==============================================================================
 * MODULE: Layouts Of Other Touch Keyboards
 * DESCRIPTION:
 * Reads a sample of each touch keyboard, its rows and its long presses, and
 * what a computer says it has no place for.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { keys, losses, readers } = require('./own_samples.cjs');

const { F, read } = readers('readers/layout_formats_touch.js');

module.exports = async () => {
	const board = read('sample.heliboard.json', { held: true });
	assert.equal(board.format, 'heliboard');
	assert.deepStrictEqual(keys(board, 'KeyQ KeyW KeyE KeyR KeyT KeyY'), [
		'bB',
		'éÉ',
		';:',
		"'«",
		'chCH',
		''
	]);
	assert.deepStrictEqual(keys(board, 'KeyA KeyS KeyD KeyZ KeyX'), ['aA', 'uU', '', 'yY', 'xX']);
	assert.deepStrictEqual(board.held, { KeyQ: 'ß |', KeyA: 'à â' });
	assert.deepStrictEqual(losses(board), ['special clipboard', 'key ,', 'key .']);
	// Where no key is held down, the signs are said lost rather than forgotten.
	const computer = read('sample.heliboard.json');
	assert.equal(computer.held, undefined);
	assert.ok(losses(computer).includes('held 2'));

	const simple = read('sample.heliboard.txt', { held: true });
	assert.equal(simple.format, 'heliboard_simple');
	assert.deepStrictEqual(keys(simple, 'KeyQ KeyW KeyE KeyA KeyS KeyZ KeyX'), [
		'bB',
		'éÉ',
		'1',
		'aA',
		'uU',
		'yY',
		'xX'
	]);
	assert.deepStrictEqual(simple.held, { KeyQ: '|', KeyW: 'è', KeyA: 'à â' });

	const unexpected = read('sample.unexpected.xml', { held: true });
	assert.equal(unexpected.format, 'unexpected_keyboard');
	assert.equal(unexpected.layout.name, 'Sample & more');
	assert.deepStrictEqual(keys(unexpected, 'Digit1 Digit2 KeyQ KeyW KeyA KeyS KeyZ'), [
		'1',
		'2',
		'bB',
		'iİ',
		'aA',
		'',
		'yY'
	]);
	assert.equal(unexpected.layout.rows.KeyE[0], 'my:text');
	assert.deepStrictEqual(unexpected.held, { Digit1: '!', KeyQ: '| \\', KeyW: 'î "', KeyA: 'à â' });
	assert.deepStrictEqual(losses(unexpected), [
		'special accent_aigu',
		'special tab',
		'key ~',
		'special ctrl',
		'key ,'
	]);

	const soft = read('sample.anysoft.xml', { held: true });
	assert.equal(soft.format, 'anysoftkeyboard');
	assert.deepStrictEqual(keys(soft, 'KeyQ KeyW KeyA KeyZ'), ['bB', 'é?', 'aA', "'"]);
	assert.deepStrictEqual(soft.held, { KeyQ: '| ¦ \\', KeyA: '>' });
	assert.deepStrictEqual(losses(soft), ['special layouts']);

	// Two rows are no layout, and a damaged list is not read as another format.
	assert.throws(() => F.read('a.xml', '<keyboard><row><key c="a"/></row></keyboard>', {}), {
		code: 'format_invalid'
	});
	assert.equal(F.detect('[[{"label": "a"}, '), null);
	assert.equal(F.detect('q w e r t\na s d f g\nz x c v b'), 'rows');
};
