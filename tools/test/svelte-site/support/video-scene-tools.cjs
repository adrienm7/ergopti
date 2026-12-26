// tools/test/svelte-site/support/video-scene-tools.cjs

/**
 * ==============================================================================
 * MODULE: Video Scene Test Tools
 * DESCRIPTION:
 * What every scene test of the video app reads off a rendered tree.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const h = require('./video-harness.cjs');

/** The properties of every node of a type. */
const props = (tree, type) => h.all(tree, type).map((n) => n.props);

/** How far a frame is between two others, from 0 to 1. */
const lerp = (f, a, b) => Math.min(1, Math.max(0, (f - a) / (b - a)));

/** Equality of two computed numbers. */
const near = (actual, expected, label) =>
	assert.ok(Math.abs(actual - expected) < 1e-9, `${label}: ${actual} is not ${expected}`);

/** The style of the node styled with a given left and top. */
const placed = (tree, left, top) =>
	h.styled(tree, (s) => s.left === left && s.top === top)[0].props.style;

/** The stand-in spring with an explicit configuration, at 30 fps. */
const sprung = (frame, damping, stiffness, mass = 1) =>
	frame <= 0 ? 0 : frame / (frame + (30 * damping * mass) / stiffness);

/** A node faded in and risen by the share `p` of a distance. */
const rose = (node, p, distance, label) =>
	assert.deepEqual(
		[node.opacity, node.transform],
		[p, `translateY(${(1 - p) * distance}px)`],
		label
	);

module.exports = { props, lerp, near, placed, sprung, rose };
