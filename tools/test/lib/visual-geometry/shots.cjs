// tools/test/lib/visual-geometry/shots.cjs

/**
 * ==============================================================================
 * MODULE: Visual Geometry Pictures
 * DESCRIPTION:
 * Takes one annotated picture of each defect the first time it is seen, for a
 * person to judge: the element framed in red, what it is compared with in
 * blue, and some of the screen around them. Only taken when asked for
 * (--shots); the gate never compares them.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { nameOf } = require('./findings.cjs');

// Room shown around what is framed, and the most and the least a picture shows, in pixels.
const MARGIN = 60;
const MOST = Object.freeze({ width: 1100, height: 800 });
const LEAST = Object.freeze({ width: 640, height: 320 });
// Pictures of one rule on one screen: past them, they repeat each other.
const PER_KIND = 3;

/**
 * Brings the element of a finding into view and frames its boxes, moved as it
 * moved; answers the boxes as they stand in the window now.
 */
function drawFrames({ index, boxes }) {
	const { element, box } = window.__visualGeometry.last[index];
	element.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'instant' });
	const now = element.getBoundingClientRect();
	const moved = { x: now.left - box.left, y: now.top - box.top };
	return boxes.map((each, order) => {
		const shown = {
			left: each.left + moved.x,
			top: each.top + moved.y,
			width: each.right - each.left,
			height: each.bottom - each.top
		};
		const frame = document.createElement('div');
		frame.dataset.geometryFrame = '';
		Object.assign(frame.style, {
			position: 'fixed',
			pointerEvents: 'none',
			zIndex: '2147483647',
			left: `${shown.left - 2}px`,
			top: `${shown.top - 2}px`,
			width: `${shown.width + 4}px`,
			height: `${shown.height + 4}px`,
			outline: `2px solid ${order ? '#1769ff' : '#e00020'}`
		});
		// Inside an open modal, or the frame would be drawn under it.
		(element.closest('dialog[open]') || document.body).append(frame);
		return shown;
	});
}

/** The part of the window a picture keeps, around its boxes. */
function clipOf(boxes, frame, viewport) {
	const left = Math.min(...boxes.map((box) => box.left)) + frame.x - MARGIN;
	const top = Math.min(...boxes.map((box) => box.top)) + frame.y - MARGIN;
	const x = Math.max(0, Math.min(left, viewport.width - LEAST.width));
	const y = Math.max(0, Math.min(top, viewport.height - LEAST.height));
	return {
		x,
		y,
		width: Math.min(MOST.width, viewport.width - x),
		height: Math.min(MOST.height, viewport.height - y)
	};
}

const taken = new Map();

/**
 * Pictures the defects a rendering showed first; the row gets its file name.
 * @param {{page: object, frame: object}} rendering
 * @param {object[]} rows - The defects seen here for the first time.
 * @param {string} folder - Where the pictures go.
 */
async function shoot({ page, frame }, rows, folder) {
	fs.mkdirSync(folder, { recursive: true });
	for (const row of rows) {
		const kind = `${row.screen}|${row.rule}`;
		taken.set(kind, (taken.get(kind) || 0) + 1);
		if (!row.boxes.length || taken.get(kind) > PER_KIND) continue;
		const holder = frame === page.mainFrame() ? null : await frame.frameElement();
		const shown = await frame.evaluate(drawFrames, row);
		const place = (holder && (await holder.boundingBox())) || { x: 0, y: 0 };
		const file = crypto.createHash('sha256').update(nameOf(row)).digest('hex').slice(0, 12);
		const clip = clipOf(shown, place, page.viewportSize());
		await page.screenshot({ path: path.join(folder, file + '.png'), clip });
		row.shot = file + '.png';
		await frame.evaluate(() => {
			for (const each of document.querySelectorAll('[data-geometry-frame]')) each.remove();
			scrollTo({ top: 0, behavior: 'instant' });
		});
	}
}

module.exports = { shoot };
