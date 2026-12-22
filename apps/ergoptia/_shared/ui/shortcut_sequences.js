// _shared/ui/shortcut_sequences.js

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Core (pages)
 * DESCRIPTION:
 * The page twin of the double-tap and chord-sequence model (ADR 013): the
 * trigger grammar, the conflicts found at binding time, the engine and the
 * multi-tap counter, as the shared Lua engine and its AutoHotkey port decide
 * them. The editor checks a binding while it is recorded; the shortcut
 * sequences corpus gate replays the shared corpus through it.
 *
 * FEATURES & RATIONALE:
 * 1. Pure: no DOM, no clock; loads in a page after
 *    _generated/shortcut_sequences_data.js, and in a test's sandbox the same way.
 * 2. Closed vocabulary from the generated data; a refusal names its reason.
 * ==============================================================================
 */

(function (root, factory) {
	if (!root.SHORTCUT_SEQUENCES_DATA)
		throw new Error('shortcut sequences: load the generated sequence data first');
	root.ShortcutSequences = factory(root.SHORTCUT_SEQUENCES_DATA);
})(window, function (DATA) {
	'use strict';

	// The neutral slot grammar's role order (slot_roles.json modifier_order).
	const ROLES = ['primary', 'secondary', 'alt', 'meta', 'shift'];
	const KEYS = new Set(DATA.keys);

	/**
	 * Parses a neutral slot id (slot_roles.lua parse).
	 * @param {string} slot
	 * @returns {{roles: string[], key: string}|{refusal: string}}
	 */
	function parseSlot(slot) {
		if (typeof slot !== 'string' || slot === '') return { refusal: 'not a string' };
		if (slot.includes('__') || slot.startsWith('_') || slot.endsWith('_'))
			return { refusal: 'empty token' };
		const tokens = slot.split('_');
		const key = tokens.pop();
		let last = -1;
		for (const token of tokens) {
			const rank = ROLES.indexOf(token);
			if (rank < 0) return { refusal: 'unknown role ' + token };
			if (rank <= last) return { refusal: 'role out of order or repeated: ' + token };
			last = rank;
		}
		if (ROLES.includes(key)) return { refusal: 'no key after the roles' };
		if (tokens.length === 0) return { refusal: 'no modifier: a bare key is never a shortcut slot' };
		return { roles: tokens, key };
	}

	/**
	 * Classifies one step.
	 * @param {string} step
	 * @returns {{kind: string, step: string, key?: string, roles?: string[]}|{refusal: string}}
	 */
	function parseStep(step) {
		if (typeof step !== 'string' || step === '') return { refusal: 'empty step' };
		if (step === DATA.leader_token) return { kind: 'leader', step };
		if (ROLES.includes(step)) return { kind: 'modifier', step, roles: [step] };
		if (KEYS.has(step)) return { kind: 'key', step, key: step };
		if (step === DATA.cancel_key) return { refusal: 'the cancel key is never a step' };
		const slot = parseSlot(step);
		if (slot.refusal) return { refusal: 'unknown step ' + step + ': ' + slot.refusal };
		if (!KEYS.has(slot.key)) return { refusal: 'unknown key ' + slot.key };
		return { kind: 'slot', step, roles: slot.roles, key: slot.key };
	}

	/**
	 * Whether a trigger asks for more taps than any key counts.
	 * @param {string} trigger
	 * @returns {boolean}
	 */
	function tooManyTaps(trigger) {
		const head = String(trigger).split(DATA.separator)[0];
		if (!head.startsWith(DATA.tap_kind_prefix)) return false;
		const digits = head.slice(DATA.tap_kind_prefix.length);
		return /^[1-9]\d*$/.test(digits) && Number(digits) > DATA.max_taps;
	}

	/**
	 * Parses a trigger id.
	 * @param {string} trigger
	 * @returns {{kind: 'taps', count: number, steps: string[]}|{kind: 'sequence', steps: string[]}|{refusal: string}}
	 */
	function parse(trigger) {
		if (typeof trigger !== 'string' || trigger === '') return { refusal: 'not a string' };
		const tokens = trigger.split(DATA.separator);
		const head = tokens.shift();
		if (tooManyTaps(trigger)) return { refusal: 'a key counts up to ' + DATA.max_taps + ' taps' };
		const count = DATA.tap_kinds.indexOf(head) + 2;
		let kind;
		if (count > 1) kind = 'taps';
		else if (head === DATA.sequence_kind) kind = 'sequence';
		else return { refusal: 'unknown kind ' + head };
		if (kind === 'taps' && tokens.length !== 1)
			return { refusal: 'a repeated tap has exactly one step' };
		if (kind === 'sequence' && (tokens.length < 2 || tokens.length > DATA.max_steps))
			return { refusal: 'a sequence has 2 to ' + DATA.max_steps + ' steps' };
		for (let index = 0; index < tokens.length; index++) {
			const part = parseStep(tokens[index]);
			if (part.refusal) return part;
			const first = index === 0;
			if (part.kind === 'leader' && (kind === 'taps' || !first))
				return { refusal: 'the leader only starts a sequence' };
			if (part.kind === 'key' && first)
				return { refusal: 'a bare key cannot start a trigger: it would fire while typing' };
			if (part.kind === 'modifier' && !first)
				return { refusal: 'a lone modifier only starts a trigger' };
		}
		return kind === 'taps' ? { kind, count, steps: tokens } : { kind, steps: tokens };
	}

	/**
	 * Builds a trigger id, or null when it is refused.
	 * @param {'taps'|'sequence'} kind
	 * @param {string[]} steps
	 * @param {number} [count] How many taps, for 'taps'.
	 * @returns {string|null}
	 */
	function id(kind, steps, count) {
		const head =
			kind === 'taps'
				? DATA.tap_kinds[count - 2]
				: kind === 'sequence'
					? DATA.sequence_kind
					: undefined;
		if (head === undefined || !Array.isArray(steps)) return null;
		const trigger = [head, ...steps].join(DATA.separator);
		return parse(trigger).refusal ? null : trigger;
	}

	/**
	 * Validates the leader setting.
	 * @param {string} leader
	 * @returns {{leader: string|null}|{refusal: string}}
	 */
	function leader(value) {
		if (value === undefined || value === null || value === '') return { leader: null };
		const part = parseStep(value);
		if (part.refusal) return part;
		if (part.kind !== 'slot' && part.kind !== 'modifier')
			return { refusal: 'the leader is a shortcut or a lone modifier, not ' + part.kind };
		return { leader: value };
	}

	/** @returns {{mode: string, apps: Set<string>}|null} */
	function normalizeScope(scope) {
		if (scope === undefined || scope === null) return { mode: 'all', apps: new Set() };
		if (typeof scope !== 'object' || !DATA.scope_modes.includes(scope.mode)) return null;
		const apps = new Set();
		for (const app of scope.apps || []) {
			if (typeof app !== 'string' || app === '') return null;
			apps.add(app.toLowerCase());
		}
		if (scope.mode === 'all') return { mode: 'all', apps: new Set() };
		return apps.size === 0 ? null : { mode: scope.mode, apps };
	}

	function inScope(scope, app) {
		if (scope.mode === 'all') return true;
		const listed = typeof app === 'string' && scope.apps.has(app);
		return scope.mode === 'only' ? listed : !listed;
	}

	function scopesMeet(a, b) {
		if (a.mode === 'all' || b.mode === 'all') return true;
		if (a.mode === 'except' && b.mode === 'except') return true;
		if (a.mode === 'only' && b.mode === 'only') return [...a.apps].some((app) => b.apps.has(app));
		const only = a.mode === 'only' ? a : b;
		const except = a.mode === 'only' ? b : a;
		return [...only.apps].some((app) => !except.apps.has(app));
	}

	const joined = (steps, last) => steps.slice(0, last ?? steps.length).join(DATA.separator);

	/**
	 * Checks a binding list (engine.lua check).
	 * @param {Array<{trigger: string, action: string, swallow?: boolean, scope?: object}>} bindings
	 * @param {{leader?: string, slots?: string[], driver?: string}} [opts]
	 * @returns {{accepted: object[], problems: Array<{trigger: string, kind: string, other?: string}>}}
	 */
	function check(bindings, opts = {}) {
		const checked = leader(opts.leader);
		if (checked.refusal)
			throw new Error('sequences: invalid leader ' + opts.leader + ': ' + checked.refusal);
		const slots = new Set(opts.slots || []);
		const accepted = [];
		const problems = [];
		const report = (trigger, kind, other) =>
			problems.push(other === undefined ? { trigger, kind } : { trigger, kind, other });
		for (const binding of bindings) {
			const trigger = binding.trigger;
			const parsed = parse(trigger);
			const scope = normalizeScope(binding.scope);
			if (tooManyTaps(trigger)) {
				report(trigger, 'too_many_taps', String(DATA.max_taps));
				continue;
			}
			if (parsed.refusal || typeof binding.action !== 'string' || binding.action === '') {
				report(trigger, 'invalid');
				continue;
			}
			if (scope === null) {
				report(trigger, 'invalid_scope');
				continue;
			}
			if (parsed.steps.includes(DATA.leader_token) && checked.leader === null) {
				report(trigger, 'no_leader');
				continue;
			}
			const steps = parsed.steps.map((step) =>
				step === DATA.leader_token ? checked.leader : step
			);
			if (slots.has(steps[0])) {
				report(trigger, 'slot_taken', steps[0]);
				continue;
			}
			let clash = null;
			for (const other of accepted) {
				if (!scopesMeet(scope, other.scope)) continue;
				const b = other.steps;
				if (
					parsed.kind === other.kind &&
					parsed.count === other.count &&
					joined(steps) === joined(b)
				)
					clash = ['duplicate', other.trigger];
				else if (parsed.kind !== other.kind && steps[0] === b[0])
					clash = ['double_vs_sequence', other.trigger];
				else if (parsed.kind === 'sequence' && other.kind === 'sequence') {
					const shorter = Math.min(steps.length, b.length);
					if (steps.length !== b.length && joined(steps, shorter) === joined(b, shorter))
						clash = ['prefix', other.trigger];
				}
				if (clash) break;
			}
			if (clash) {
				report(trigger, clash[0], clash[1]);
				continue;
			}
			if (opts.driver !== undefined) {
				const reserved = DATA.os_reserved[opts.driver];
				if (!reserved) throw new Error('sequences: unknown driver ' + opts.driver);
				if (reserved.includes(steps[0])) report(trigger, 'os_reserved', steps[0]);
			}
			accepted.push({
				trigger,
				action: binding.action,
				kind: parsed.kind,
				count: parsed.count,
				steps,
				display: parsed.steps,
				swallow: binding.swallow === true,
				scope
			});
		}
		return { accepted, problems };
	}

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
				const first = binding.steps[0];
				if (binding.kind === 'taps') {
					if (!this.taps.has(first)) this.taps.set(first, []);
					this.taps.get(first).push(binding);
					if (!this.first.has(first))
						this.first.set(first, { step: first, taps: true, sequence: false, swallow: false });
					if (binding.swallow) this.first.get(first).swallow = true;
				} else {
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
					if (!this.first.has(first))
						this.first.set(first, { step: first, taps: false, sequence: true, swallow: true });
				}
			}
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
				if (done && child.children.size === 0)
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
		press(step, nowMs, ctx = {}) {
			const app = typeof ctx.app === 'string' ? ctx.app.toLowerCase() : null;
			const expired = this.tick(nowMs);
			const decision = {};
			for (const name of ['replay', 'replay_times', 'fire'])
				if (expired[name]) decision[name] = expired[name];
			if (this.node !== null) {
				if (ctx.repeat === true) return { ...decision, consume: true };
				if (step === DATA.cancel_key) {
					this.resetSequence();
					return { ...decision, consume: true, cancelled: 'escape' };
				}
				const child = this.node.children.get(step);
				if (live(child, app)) {
					const done = pick(child.bindings, app);
					if (done && child.children.size === 0) {
						this.resetSequence();
						return { ...decision, consume: true, fire: done };
					}
					this.node = child;
					this.deadline = nowMs + this.stepTimeoutMs;
					return { ...decision, consume: true, waiting: true };
				}
				const unknown = [...this.node.display, step];
				this.resetSequence();
				return {
					...decision,
					cancelled: 'unknown',
					unknown,
					...(this.unknown === 'report' ? { consume: true } : {})
				};
			}
			if (ctx.repeat === true) {
				this.counter.repeatSeen(step);
				const held = this.deferred || this.due;
				if (held && held.step === step) this.endRun(decision);
				if (this.first.has(step) && this.first.get(step).sequence) decision.consume = true;
				return decision;
			}
			const run = this.liveTaps(step, app);
			if (run) return this.tap(run, step, nowMs, decision);
			this.endRun(decision);
			this.counter.interrupt();
			const child = this.root.children.get(step);
			if (live(child, app)) {
				this.node = child;
				this.deadline = nowMs + this.stepTimeoutMs;
				return { ...decision, consume: true, waiting: true };
			}
			return decision;
		}
	}

	return { DATA, parseSlot, parseStep, parse, tooManyTaps, id, leader, check, MultiTap, Engine };
});
