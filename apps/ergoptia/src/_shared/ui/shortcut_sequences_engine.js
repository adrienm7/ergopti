// _shared/ui/shortcut_sequences_engine.js

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Engine (pages)
 * DESCRIPTION:
 * The page twin of the double-tap and chord-sequence engine and of the shared
 * multi-tap counter (ADR 013). The shortcut sequences corpus gate replays the
 * shared corpus through it, the third engine beside the Lua one and the
 * AutoHotkey port.
 *
 * FEATURES & RATIONALE:
 * 1. Pure: no DOM, no clock; times come in with each press. Loads after
 *    shortcut_sequences.js, whose grammar and check it uses.
 * ==============================================================================
 */

'use strict';
{
	const Core = window.ShortcutSequences;
	if (!Core) throw new Error('shortcut sequence engine: load the shortcut sequence core first');
	const { DATA, check, inScope } = Core;

	/** The shared multi-tap counter (the twin of the Lua multi_tap engine). */
	class MultiTap {
		constructor({ window_ms, max_count }) {
			for (const [name, value] of [
				['window_ms', window_ms],
				['max_count', max_count]
			]) {
				if (!Number.isInteger(value) || value < 1)
					throw new Error('multi_tap: ' + name + ' must be a positive whole number, got ' + value);
			}
			this.windowMs = window_ms;
			this.maxCount = max_count;
			this.reset();
		}
		tap(tapId, nowMs) {
			if (typeof tapId !== 'string' || tapId === '') throw new Error('multi_tap: tap id required');
			const continues =
				this.id === tapId &&
				this.lastMs !== null &&
				nowMs - this.lastMs <= this.windowMs &&
				this.count < this.maxCount;
			this.count = continues ? this.count + 1 : 1;
			this.id = tapId;
			this.lastMs = nowMs;
			return this.count;
		}
		released(nowMs) {
			if (this.id !== null) this.lastMs = nowMs;
		}
		interrupt() {
			this.id = null;
			this.count = 0;
			this.lastMs = null;
		}
		repeatSeen(tapId) {
			if (this.id === tapId) this.interrupt();
		}
		pending(nowMs) {
			if (this.id === null || this.count >= this.maxCount)
				return { id: null, count: this.count, deadline: null };
			const deadline = this.lastMs + this.windowMs;
			if (nowMs > deadline) return { id: null, count: this.count, deadline: null };
			return { id: this.id, count: this.count, deadline };
		}
		reset() {
			this.interrupt();
		}
	}

	const pick = (list, app) => (list || []).find((binding) => inScope(binding.scope, app)) || null;
	const live = (node, app) => node !== undefined && pick(node.leaves, app) !== null;
	const longer = (node, app) => [...node.children.values()].some((child) => live(child, app));

	/** The engine (engine.lua): decisions for a timed stream of steps. */
	class Engine {
		constructor(opts) {
			for (const name of ['double_window_ms', 'step_wait_ms']) {
				if (!Number.isInteger(opts[name]) || opts[name] < 1)
					throw new Error(
						'sequences: ' + name + ' must be a positive whole number of milliseconds'
					);
			}
			if (!DATA.unknown_continuation.includes(opts.unknown))
				throw new Error(
					'sequences: unknown continuation must be pass or report, got ' + opts.unknown
				);
			const { accepted, problems } = check(opts.bindings || [], opts);
			this.stepTimeoutMs = opts.step_wait_ms;
			this.unknown = opts.unknown;
			this.problemList = problems;
			this.taps = new Map();
			this.root = { children: new Map(), display: [], leaves: [], bindings: [] };
			this.first = new Map();
			this.counter = new MultiTap({ window_ms: opts.double_window_ms, max_count: DATA.max_taps });
			this.deferred = null;
			this.due = null;
			this.node = null;
			this.deadline = null;
			for (const binding of accepted) {
				if (binding.kind === 'taps') this.addTaps(binding);
				else if (binding.kind === 'sequence') this.addSequence(binding);
			}
		}
		/** Hooks the step of a repeated tap. */
		addTaps(binding) {
			const [step] = binding.steps;
			if (!this.taps.has(step)) this.taps.set(step, []);
			this.taps.get(step).push(binding);
			if (!this.first.has(step))
				this.first.set(step, { step, taps: true, sequence: false, swallow: false });
			if (binding.swallow) this.first.get(step).swallow = true;
		}
		/** Adds a sequence to the trie of steps. */
		addSequence(binding) {
			let node = this.root;
			binding.steps.forEach((step, index) => {
				if (!node.children.has(step))
					node.children.set(step, {
						children: new Map(),
						display: binding.display.slice(0, index + 1),
						leaves: [],
						bindings: []
					});
				node = node.children.get(step);
				node.leaves.push(binding);
			});
			node.bindings.push(binding);
			const [step] = binding.steps;
			if (!this.first.has(step))
				this.first.set(step, { step, taps: false, sequence: true, swallow: true });
		}
		problems() {
			return this.problemList;
		}
		firstSteps() {
			return [...this.first.values()]
				.map((entry) => ({ ...entry }))
				.sort((a, b) => (a.step < b.step ? -1 : 1));
		}
		isHooked(step) {
			return (
				this.node !== null || this.deferred !== null || this.due !== null || this.first.has(step)
			);
		}
		waiting() {
			return this.node !== null;
		}
		nextDeadline() {
			const waiting = [this.deadline, this.deferred?.deadline, this.due?.deadline].filter(
				(at) => at !== null && at !== undefined
			);
			return waiting.length ? Math.min(...waiting) : null;
		}
		hints(app) {
			if (this.node === null) return [];
			const list = [];
			for (const [step, child] of this.node.children) {
				if (!live(child, app)) continue;
				const done = pick(child.bindings, app);
				if (done && !longer(child, app))
					list.push({ step, action: done.action, trigger: done.trigger });
				else
					list.push({ step, prefix: [DATA.sequence_kind, ...child.display].join(DATA.separator) });
			}
			return list.sort((a, b) => (a.step < b.step ? -1 : 1));
		}
		pathDisplay() {
			return this.node ? this.node.display : [];
		}
		resetSequence() {
			this.node = null;
			this.deadline = null;
		}
		/** Ends a run of taps with what it reached (engine.lua end_run). */
		endRun(decision) {
			const { deferred, due } = this;
			this.deferred = null;
			this.due = null;
			if (deferred) {
				decision.replay = deferred.step;
				if (deferred.times > 1) decision.replay_times = deferred.times;
			}
			if (due) {
				this.counter.reset();
				decision.fire = due.binding;
			}
			return decision;
		}
		interrupt() {
			this.counter.interrupt();
			return this.endRun({});
		}
		cancel() {
			this.counter.reset();
			this.deferred = null;
			this.due = null;
			const wasWaiting = this.node !== null;
			this.resetSequence();
			return wasWaiting ? { cancelled: 'escape', consume: true } : { cancelled: 'escape' };
		}
		tick(nowMs) {
			const decision = {};
			if (this.deadline !== null && nowMs > this.deadline) {
				this.resetSequence();
				decision.cancelled = 'timeout';
			}
			const run = this.deferred || this.due;
			return run && nowMs > run.deadline ? this.endRun(decision) : decision;
		}
		/** The bindings of a step's repeated taps that apply in an application. */
		liveTaps(step, app) {
			const run = { byCount: new Map(), last: 0, swallow: false };
			for (const binding of this.taps.get(step) || []) {
				if (run.byCount.has(binding.count) || !inScope(binding.scope, app)) continue;
				run.byCount.set(binding.count, binding);
				run.last = Math.max(run.last, binding.count);
				run.swallow = run.swallow || binding.swallow;
			}
			return run.last > 0 ? run : null;
		}
		/** One tap of a step bound to repeated taps (engine.lua tap). */
		tap(run, step, nowMs, decision) {
			const held = this.deferred || this.due;
			if (held && held.step !== step) {
				this.endRun(decision);
				this.counter.interrupt();
			}
			const count = this.counter.tap(step, nowMs);
			const binding = run.byCount.get(count);
			const deadline = nowMs + this.counter.windowMs;
			this.due = null;
			if (binding) {
				this.deferred = null;
				decision.consume = true;
				if (count < run.last) this.due = { step, binding, deadline };
				else {
					this.counter.reset();
					decision.fire = binding;
				}
			} else if (run.swallow) {
				this.deferred = { step, deadline, times: count };
				decision.consume = true;
			}
			return decision;
		}
		/** Waits at a node of the trie for the next step. */
		waitAt(node, nowMs, decision) {
			this.node = node;
			this.deadline = nowMs + this.stepTimeoutMs;
			return Object.assign(decision, { consume: true, waiting: true });
		}
		/** One press while a sequence waits (engine.lua continue_sequence). */
		continueSequence(step, nowMs, { app, repeat }, decision) {
			if (repeat) return Object.assign(decision, { consume: true });
			if (step === DATA.cancel_key) {
				this.resetSequence();
				return Object.assign(decision, { consume: true, cancelled: 'escape' });
			}
			const child = this.node.children.get(step);
			if (live(child, app)) {
				const done = pick(child.bindings, app);
				if (!done || longer(child, app)) return this.waitAt(child, nowMs, decision);
				this.resetSequence();
				return Object.assign(decision, { consume: true, fire: done });
			}
			const unknown = [...this.node.display, step];
			this.resetSequence();
			Object.assign(decision, { cancelled: 'unknown', unknown });
			if (this.unknown === 'report') decision.consume = true;
			return decision;
		}
		/** The autorepeat of a hooked step with no sequence waiting (engine.lua held_down). */
		heldDown(step, decision) {
			this.counter.repeatSeen(step);
			const held = this.deferred || this.due;
			if (held && held.step === step) this.endRun(decision);
			if (this.first.has(step) && this.first.get(step).sequence) decision.consume = true;
			return decision;
		}
		press(step, nowMs, ctx = {}) {
			const app = typeof ctx.app === 'string' ? ctx.app.toLowerCase() : null;
			const repeat = ctx.repeat === true;
			const expired = this.tick(nowMs);
			const decision = {};
			for (const name of ['replay', 'replay_times', 'fire'])
				if (expired[name]) decision[name] = expired[name];
			if (this.node !== null) return this.continueSequence(step, nowMs, { app, repeat }, decision);
			if (repeat) return this.heldDown(step, decision);
			const run = this.liveTaps(step, app);
			if (run) return this.tap(run, step, nowMs, decision);
			this.endRun(decision);
			this.counter.interrupt();
			const child = this.root.children.get(step);
			return live(child, app) ? this.waitAt(child, nowMs, decision) : decision;
		}
	}

	window.ShortcutSequenceEngine = { MultiTap, Engine };
}
