// tools/test/test-lib-colour-vision.cjs

/**
 * ==============================================================================
 * MODULE: Colour Vision Distance Test
 * DESCRIPTION:
 * Checks the colour distance against properties of the published models and
 * reference values: zero for one colour, one hundred from black to white, and
 * the reader who confuses each pair.
 *
 * ROOT CAUSE ENCODED:
 * The caller only compares the distance with a threshold, so a wrong constant
 * of a matrix moved every distance and no check saw it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { smallestDistance } = require('../lib/colors/colour-vision.cjs');

/** Requires a distance and the vision it is measured for. */
function near(a, b, vision, distance) {
	const found = smallestDistance(a, b);
	assert.equal(found.vision, vision, `${a} ${b}`);
	assert.ok(Math.abs(found.distance - distance) < 1e-6, `${a} ${b}: ${found.distance}`);
	assert.ok(Math.abs(smallestDistance(b, a).distance - distance) < 1e-6, 'the order is free');
}

assert.equal(smallestDistance('#336699', '#336699').distance, 0);
assert.equal(smallestDistance('#336699', '#336699').vision, 'typical', 'a tie keeps the first');
// OKLab gives white a lightness of one and black zero, whatever the vision.
assert.ok(Math.abs(smallestDistance('#000000', '#ffffff').distance - 100) < 1e-3);
// Reference pairs, each measured once from the published constants.
near('#ff0000', '#00ff00', 'deutan', 22.20453006561484);
near('#0000ff', '#ff00ff', 'protan', 27.160685773599596);
near('#00ffff', '#ffffff', 'protan', 4.358827747704639);
near('#ff0000', '#0a0a00', 'protan', 35.21811425959236);
near('#112233', '#332211', 'protan', 6.742129054209338);
near('#c04040', '#408040', 'deutan', 2.9496906897262147);
near('#2060e0', '#20a080', 'tritan', 13.167616420041664);
near('#ffff00', '#ffffff', 'tritan', 5.540344090706124);
near('#808080', '#8a8080', 'protan', 0.4415860947997067);
near('#0b0b0b', '#0a0a0a', 'deutan', 0.47891602191917393);
near('#7a30c0', '#3050c0', 'deutan', 2.7822618558172567);
near('#e07020', '#90a020', 'deutan', 0.9140297847280053);
near('#00ff80', '#00c0ff', 'tritan', 13.261885316304294);
near('#e060a0', '#80a0c0', 'deutan', 4.942410654923198);
near('#800000', '#402000', 'protan', 3.339376380633792);
console.log('[OK] colour vision: the smallest distance and its reader match the references.');
