// apps/video/src/common/components/KeyvizBoard.tsx
//
// A keyboard of the film, drawn by @ergopti/keyviz as the site and the Lab
// draw theirs: the page gives each key's text and how lit it is, keyviz draws
// the board (buildViewModel, renderSvg) on one of its geometries. A lit key
// takes the accent colour in proportion; a pressed key shows keyviz's
// pressed face.

import '@ergopti/keyviz/keyviz.css';
import React from 'react';
import { buildViewModel, getGeometry, renderSvg } from '@ergopti/keyviz';

export type BoardKey = {
	/** The text the key shows; none leaves it blank. */
	text?: string;
	/** A caption printed on a wide key (the space bar). */
	caption?: string;
	/** 0..1 glow in the accent colour. */
	lit?: number;
	/** Held down. */
	pressed?: boolean;
};

type KeyvizBoardProps = {
	/** The board's name, which its SVG says. */
	name: string;
	/** A keyviz geometry id. */
	geometry: string;
	/** The keys drawn, by geometry key id; the others are left out. */
	keys: Record<string, BoardKey>;
	width: number;
	accent?: string;
	style?: React.CSSProperties;
};

/** A one-layer keyviz model of the keys' texts. */
function textModel(name: string, keys: Record<string, BoardKey>) {
	const cells: Record<string, { base: { kind: 'text'; text: string } }> = {};
	for (const [id, key] of Object.entries(keys))
		if (key.text) cells[id] = { base: { kind: 'text', text: key.text } };
	return {
		name,
		convention: 'iso',
		layers: [{ id: 'base', index: 0, modifiers: [] }],
		combinations: { base: 'base' },
		keys: cells,
		deadKeys: {},
		unmappedCodes: []
	};
}

export const KeyvizBoard: React.FC<KeyvizBoardProps> = ({
	name,
	geometry,
	keys,
	width,
	accent = 'var(--accent-blue)',
	style
}) => {
	const marks: Record<string, object> = {};
	for (const [id, key] of Object.entries(keys)) {
		const lit = Math.round((key.lit ?? 0) * 100);
		marks[id] = {
			...(key.caption ? { caption: key.caption } : {}),
			...(key.pressed ? { pressed: true } : {}),
			style: {
				'--keyviz-key-bg': `color-mix(in srgb, ${accent} ${lit}%, var(--raised))`,
				'--keyviz-key-border': `color-mix(in srgb, ${accent} ${lit}%, var(--edge))`,
				// A key lit in a light color takes the dark ink; a pressed one keeps keyviz's face.
				...(lit > 50 && !key.pressed ? { '--keyviz-text': 'var(--on-action)' } : {})
			}
		};
	}
	const view = buildViewModel(textModel(name, keys), getGeometry(geometry), {
		single: 'base',
		only: Object.keys(keys),
		keys: marks,
		name
	});
	return (
		<div
			className="keyviz-root"
			data-theme="dark"
			style={{ width, ...style }}
			dangerouslySetInnerHTML={{ __html: renderSvg(view, { id: `video_${geometry}` }) }}
		/>
	);
};
