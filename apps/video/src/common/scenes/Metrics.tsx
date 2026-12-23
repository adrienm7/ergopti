// apps/video/src/common/scenes/Metrics.tsx
//
// A guided tour of the real typing dashboard with the site's demo data: the
// scene opens the dashboard's own views and switches its n-gram tabs,
// while the caption on the left names what is on screen.

import React, { useCallback } from 'react';
import { AbsoluteFill, useCurrentFrame, useVideoConfig } from 'remotion';
import { Caption } from '../components/Caption';
import { DriverWindow } from '../components/DriverWindow';
import { Sfx } from '../components/Sound';
import { pop } from '../lib/motion';

/** Stops of the tour: the view on screen from each frame on, and its table's tab. */
const STOPS: Array<{ at: number; view: string; tab?: string; label: string }> = [
	{ at: 0, view: 'gains', label: '⚡ Keystrokes saved by AI and hotstrings' },
	{ at: 72, view: 'speed', label: '📈 Typing speed, day after day' },
	{ at: 148, view: 'tables', tab: 'w', label: '🔤 Your most typed words' },
	{ at: 224, view: 'tables', tab: 'sc', label: '⌨ Your most used shortcuts' },
	{ at: 300, view: 'load', label: '🖐 Distance per finger, ergonomics' }
];
const SCALE = 1.28;

const stopAt = (frame: number) => STOPS.reduce((found, s, i) => (frame >= s.at ? i : found), 0);

type DashboardWindow = Window & {
	switch_tab: (tab: string) => void;
	show_typing_view: (view: string) => void;
};

export const Metrics: React.FC = () => {
	const frame = useCurrentFrame();
	const { fps } = useVideoConfig();
	// View and tab as a pure function of the frame.
	const script = useCallback((raw: Window, f: number) => {
		const win = raw as DashboardWindow;
		const { view, tab } = STOPS[stopAt(f)];
		if (!win.document.querySelector(`#view_${view}:not([hidden])`)) win.show_typing_view(view);
		const active = win.document.querySelector('button[data-tab].active') as HTMLElement | null;
		if (tab && active?.dataset.tab !== tab) win.switch_tab(tab);
	}, []);
	const current = stopAt(frame);
	const enter = Math.min(1, pop(frame, fps, 2));
	return (
		<AbsoluteFill>
			<div style={{ position: 'absolute', left: 100, top: 90, width: 470 }}>
				<Caption chapter="Metrics" icon="📊" title="Know how you type." size={56} />
				<div style={{ display: 'flex', flexDirection: 'column', gap: 14, marginTop: 40 }}>
					{STOPS.map((s, i) => (
						<div
							key={s.label}
							style={{
								fontSize: 26,
								padding: '12px 18px',
								borderRadius: 14,
								background:
									i === current ? 'color-mix(in srgb, #00bfa5 26%, transparent)' : 'transparent',
								border: `1px solid ${i === current ? '#00bfa5' : 'transparent'}`,
								color: i === current ? '#fff' : 'var(--ink-faint)',
								fontWeight: i === current ? 700 : 500
							}}
						>
							{s.label}
						</div>
					))}
				</div>
				<div style={{ fontSize: 22, color: 'var(--ink-faint)', marginTop: 30 }}>
					All stored locally, in a database you own.
				</div>
			</div>
			<div
				style={{
					position: 'absolute',
					left: 560,
					top: 70,
					opacity: enter,
					transform: `translateX(${(1 - enter) * 120}px)`
				}}
			>
				<DriverWindow id="metrics_typing" title="Typing metrics" scale={SCALE} script={script} />
			</div>
			{STOPS.slice(1).map((s) => (
				<Sfx key={s.at} name="whoosh" at={s.at} volume={0.2} />
			))}
		</AbsoluteFill>
	);
};
