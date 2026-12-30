// tools/test/mutation/tools/test_runners/lib/window_supervisor.js

/**
 * ==============================================================================
 * MODULE: A Played Window Supervisor
 * DESCRIPTION:
 * Runs the Linux window receipts with a supervisor the test plays, for the files that
 * check what the runner believes and what it signals.
 * ==============================================================================
 */

import { EventEmitter } from 'node:events';
import { fakeProcess, load, tool } from '../../lib/load-source.js';

export const SCRIPT = tool('test', 'run-linux-window-switch-receipts.cjs');
export const LOST =
	'[BLOCKED] Native supervisor authority lost before physical settlement; exact descendant recovery requires an external owner.';
export const turn = () => new Promise((resolve) => setImmediate(resolve));

/**
 * Runs the receipts with supervisors the test plays.
 * @param {function(object): void} plays Given a supervisor: say(frame), end(status), child.
 */
export async function receipts(
	plays,
	{ platform = 'linux', env = {}, debts, fixtures, live = () => {}, spawn, timers } = {}
) {
	const started = [];
	const said = { log: [], error: [] };
	const signals = new EventEmitter();
	const world = load(SCRIPT, {
		process: fakeProcess({ env: { KEPT: '1', ...env } }),
		globals: timers,
		fakes: { child_process: {} }
	}).exports;
	const running = world.run({
		platform,
		signals,
		...(debts && { debts }),
		...(fixtures && { fixtures }),
		log: (line) => said.log.push(line),
		error: (line) => said.error.push(line),
		spawnChild(command, args, options) {
			if (spawn) return spawn();
			const child = new EventEmitter();
			const receipt = new EventEmitter();
			Object.assign(child, {
				pid: 40 + started.length,
				stdio: [null, null, null, receipt],
				kills: [],
				kill: (kind) => (child.kills.push(kind), true)
			});
			const token = args[args.indexOf('--token') + 1];
			const say = (frame) =>
				receipt.emit(
					'data',
					Buffer.from(
						typeof frame === 'string'
							? frame
							: `${JSON.stringify({ version: 1, token, supervisor: child.pid, ...frame })}\n`
					)
				);
			const end = (status, signal = null) => {
				receipt.emit('end');
				child.emit('close', status, signal);
			};
			const supervisor = { child, receipt, token, say, end, at: started.length };
			started.push({ command, args, options, token, child });
			setImmediate(() => plays(supervisor));
			return child;
		}
	});
	await live({ signals, started });
	const status = await running;
	return { status, started, signals, ...said, unresolved: world.unresolvedDebt() };
}
export const READY = { stage: 'ready' };
export const settled = (more) => ({
	stage: 'settled',
	status: 0,
	acquired: 3,
	reaped: 3,
	closed: 3,
	namespace_absent: true,
	...more
});
export const good = ({ say, end }) => {
	say(READY);
	say(settled());
	end(0);
};
