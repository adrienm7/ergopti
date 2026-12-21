// apps/video/src/common/scenes/NavLayer.tsx
//
// The navigation layer on a keyboard with no legends (the layer works on
// physical positions, whatever the layout), drawn by keyviz: the recommended bindings from
// _shared/layouts/data/layers.recommended.toml light up group by group while Space
// is held, as one example of where the layer can live.

import React from 'react';
import { AbsoluteFill, useCurrentFrame, useVideoConfig } from 'remotion';
import { Caption } from '../components/Caption';
import { KeyvizBoard, type BoardKey } from '../components/KeyvizBoard';
import { Sfx } from '../components/Sound';
import { NAV_LAYER } from '../lib/data';
import { pop, progress } from '../lib/motion';
import { getGeometry } from '@ergopti/keyviz';

/**
 * The keys drawn: the ISO board's three letter rows and the space bar, the
 * rows' Tab, Enter and Shift keys left out (keyviz's ISO geometry).
 */
const DRAWN =
	/^(?:Key[A-Z]|Bracket(?:Left|Right)|Semicolon|Quote|Backslash|IntlBackslash|Comma|Period|Slash|CapsLock|Space)$/;
const BOARD_WIDTH = 1500;
/** Groups lit in turn, by the actions they hold. */
const GROUPS: Array<{ name: string; actions: string[]; at: number }> = [
	{ name: 'Arrows', actions: ['arrow_up', 'arrow_down', 'arrow_left', 'arrow_right'], at: 40 },
	{
		name: 'Words and lines',
		actions: ['word_prev', 'word_next', 'line_start', 'line_end'],
		at: 85
	},
	{
		name: 'Selection',
		actions: [
			'sel_line_start',
			'sel_word_prev',
			'sel_left',
			'sel_right',
			'sel_word_next',
			'sel_line_end'
		],
		at: 130
	},
	{
		name: 'Line editing',
		actions: ['move_line_up', 'move_line_down', 'duplicate_line_down', 'new_line_below'],
		at: 175
	}
];

/**
 * The symbols a label starts with, to fit on a keycap: the leading tokens
 * that are not words ("W ← Previous word" → "W←"), three characters at most.
 */
const glyph = (label: string): string => {
	const tokens: string[] = [];
	for (const token of label.split(/\s+/)) {
		if (/\p{L}{3,}/u.test(token)) break;
		tokens.push(token);
	}
	return [...(tokens.join('') || label)].slice(0, 3).join('');
};

export const NavLayer: React.FC = () => {
	const frame = useCurrentFrame();
	const { fps } = useVideoConfig();
	const byCode = new Map(NAV_LAYER.map((b) => [b.code, b]));
	const active = GROUPS.reduce((g, group, i) => (frame >= group.at ? i : g), -1);
	const boardIn = Math.min(1, pop(frame, fps, 6));
	const keys: Record<string, BoardKey> = {};
	for (const key of getGeometry('iso').keys) {
		if (!key.code || !DRAWN.test(key.code)) continue;
		if (key.code === 'Space') {
			keys[key.id] = { caption: 'Space · held', lit: 0.9, pressed: true };
			continue;
		}
		const binding = byCode.get(key.code);
		const group = binding ? GROUPS.findIndex((g) => g.actions.includes(binding.action)) : -1;
		const lit = group >= 0 && group === active ? progress(frame, GROUPS[group].at, 10) : 0;
		keys[key.id] = { text: binding ? glyph(binding.label) : undefined, lit };
	}
	return (
		<AbsoluteFill>
			<div style={{ position: 'absolute', left: 120, top: 80, width: 1600 }}>
				<Caption
					chapter="Navigation layer"
					icon="☷"
					title="Move, select and edit without leaving the home row."
					sub="Example: hold Space. The layer, its key and every binding are yours to change."
					size={58}
				/>
			</div>
			<KeyvizBoard
				name="Navigation layer"
				geometry="iso"
				keys={keys}
				width={BOARD_WIDTH}
				style={{
					position: 'absolute',
					left: (1920 - BOARD_WIDTH) / 2,
					top: 360,
					opacity: boardIn,
					transform: `translateY(${(1 - boardIn) * 40}px)`
				}}
			/>
			<div
				style={{
					position: 'absolute',
					left: 0,
					right: 0,
					top: 930,
					display: 'flex',
					justifyContent: 'center',
					gap: 40
				}}
			>
				{GROUPS.map((group, i) => (
					<div
						key={group.name}
						style={{
							fontSize: 28,
							fontWeight: i === active ? 800 : 500,
							color: i === active ? '#fff' : 'var(--ink-faint)'
						}}
					>
						{group.name}
					</div>
				))}
			</div>
			{GROUPS.map((group) => (
				<Sfx key={group.name} name="pop" at={group.at} volume={0.25} />
			))}
		</AbsoluteFill>
	);
};
