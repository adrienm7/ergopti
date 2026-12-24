// apps/video/src/common/scenes/ScreenTime.tsx
//
// The real screen-time dashboard with the site's demo data, one view after the
// other: the days, the time spent in each application, then the hours.

import React, { useCallback } from 'react';
import { AbsoluteFill, useCurrentFrame } from 'remotion';
import { Caption } from '../components/Caption';
import { DriverWindow } from '../components/DriverWindow';
import { progress } from '../lib/motion';

/** Stops of the tour: the view of the dashboard on screen from each frame on. */
const STOPS: Array<{ at: number; view: string; label: string }> = [
	{ at: 0, view: 'days', label: '⏱ Screen time, day by day' },
	{ at: 50, view: 'apps', label: '📊 Time per application' },
	{ at: 160, view: 'hours', label: '🕘 How the day went' }
];

const stopAt = (frame: number) => STOPS.reduce((found, s, i) => (frame >= s.at ? i : found), 0);

export const ScreenTime: React.FC = () => {
	const frame = useCurrentFrame();
	const enter = progress(frame, 0, 24);
	const script = useCallback((win: Window, f: number) => {
		const { view } = STOPS[stopAt(f)];
		if (win.document.querySelector(`#view_${view}:not([hidden])`)) return;
		const button = win.document.querySelector<HTMLElement>(`[data-view="${view}"]`);
		if (!button) throw new Error(`The screen-time dashboard has no view ${view}`);
		button.click();
	}, []);
	const current = stopAt(frame);
	return (
		<AbsoluteFill>
			<div style={{ position: 'absolute', left: 100, top: 110, width: 520 }}>
				<Caption chapter="Metrics" icon="⏱" title="Where your time goes, app by app." size={54} />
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
			</div>
			<div
				style={{
					position: 'absolute',
					left: 640,
					top: 80,
					opacity: enter,
					transform: `scale(${0.96 + enter * 0.04})`,
					transformOrigin: 'top left'
				}}
			>
				<DriverWindow id="metrics_apps" title="Screen time" scale={1.25} script={script} />
			</div>
		</AbsoluteFill>
	);
};
