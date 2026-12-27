// _shared/ui/shortcut_sequences.js

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Core (pages)
 * DESCRIPTION:
 * The page twin of the double-tap and chord-sequence model (ADR 013): the
 * trigger grammar and the conflicts found at binding time, as the shared Lua
 * engine and its AutoHotkey port decide them. The editor checks a binding while
 * it is recorded; the shortcut sequences corpus gate replays the shared corpus
 * through it and through the engine beside it (shortcut_sequences_engine).
 *
 * FEATURES & RATIONALE:
 * 1. Pure: no DOM, no clock; loads in a page after
 *    _generated/shortcut_sequences_data.js, and in a test's sandbox the same way.
 * 2. Closed vocabulary from the generated data; a refusal names its reason.
 * ==============================================================================
 */

'use strict';
{
	const DATA = window.SHORTCUT_SEQUENCES_DATA;
	if (!DATA) throw new Error('shortcut sequences: load the generated sequence data first');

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
		// Undefined before the first role: no rank is then out of order.
		let last;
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

	/** Why a step cannot stand where it does in a trigger, or null. */
	function misplaced(part, kind, first) {
		if (part.refusal) return part.refusal;
		if (part.kind === 'leader' && (kind === 'taps' || !first))
			return 'the leader only starts a sequence';
		if (part.kind === 'key' && first)
			return 'a bare key cannot start a trigger: it would fire while typing';
		if (part.kind === 'modifier' && !first) return 'a lone modifier only starts a trigger';
		return null;
	}

	/** Why a trigger cannot have this many steps, or null. */
	function wrongLength(kind, stepCount) {
		if (kind === 'taps') return stepCount === 1 ? null : 'a repeated tap has exactly one step';
		return stepCount >= 2 && stepCount <= DATA.max_steps
			? null
			: 'a sequence has 2 to ' + DATA.max_steps + ' steps';
	}

	/** Parses the two keys of a release (grammar.lua parse_release). */
	function parseRelease(steps) {
		if (steps.length !== 2) return { refusal: 'two keys are released together' };
		const ranks = steps.map((key) => DATA.release_keys.indexOf(key));
		const unknown = ranks.indexOf(-1);
		if (unknown >= 0) return { refusal: 'unknown released key ' + steps[unknown] };
		if (ranks[0] >= ranks[1]) return { refusal: 'released keys out of order or repeated' };
		return { kind: 'release', steps };
	}

	/**
	 * Parses a trigger id.
	 * @param {string} trigger
	 * @returns {{kind: 'taps', count: number, steps: string[]}|{kind: 'sequence'|'release', steps: string[]}|{refusal: string}}
	 */
	function parse(trigger) {
		if (typeof trigger !== 'string' || trigger === '') return { refusal: 'not a string' };
		const [head, ...steps] = trigger.split(DATA.separator);
		if (tooManyTaps(trigger)) return { refusal: 'a key counts up to ' + DATA.max_taps + ' taps' };
		if (head === DATA.release_kind) return parseRelease(steps);
		const taps = DATA.tap_kinds.includes(head);
		if (!taps && head !== DATA.sequence_kind) return { refusal: 'unknown kind ' + head };
		const kind = taps ? 'taps' : 'sequence';
		const refusal =
			wrongLength(kind, steps.length) ||
			steps.map((step, index) => misplaced(parseStep(step), kind, index === 0)).find(Boolean);
		if (refusal) return { refusal };
		return taps ? { kind, count: DATA.tap_kinds.indexOf(head) + 2, steps } : { kind, steps };
	}

	/**
	 * Builds a trigger id, or null when it is refused.
	 * @param {'taps'|'sequence'|'release'} kind
	 * @param {string[]} steps
	 * @param {number} [count] How many taps, for 'taps'.
	 * @returns {string|null}
	 */
	function id(kind, steps, count) {
		const heads = {
			taps: DATA.tap_kinds[count - 2],
			sequence: DATA.sequence_kind,
			release: DATA.release_kind
		};
		const head = heads[kind];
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
		const asked = scope ?? { mode: 'all' };
		if (typeof asked !== 'object' || !DATA.scope_modes.includes(asked.mode)) return null;
		const apps = new Set();
		for (const app of asked.apps || []) {
			if (typeof app !== 'string' || app === '') return null;
			apps.add(app.toLowerCase());
		}
		if (asked.mode === 'all') return { mode: asked.mode, apps: new Set() };
		return apps.size === 0 ? null : { mode: asked.mode, apps };
	}

	function inScope(scope, app) {
		if (scope.mode === 'all') return true;
		const listed = typeof app === 'string' && scope.apps.has(app);
		return scope.mode === 'only' ? listed : !listed;
	}

	function scopesMeet(a, b) {
		// Only a list of applications keeps two scopes apart: « all » and « except »
		// always leave one in common.
		if (a.mode !== 'only' && b.mode !== 'only') return true;
		if (a.mode === 'only' && b.mode === 'only') return [...a.apps].some((app) => b.apps.has(app));
		const [only, other] = a.mode === 'only' ? [a, b] : [b, a];
		// « all » holds no list, so every application of the other is left over.
		return [...only.apps].some((app) => !other.apps.has(app));
	}

	const joined = (steps, last) => steps.slice(0, last ?? steps.length).join(DATA.separator);

	/** The kind of clash between two bindings that can meet in an application, or null. */
	function clashKind(one, other) {
		const [a, b] = [one.steps, other.steps];
		if (one.kind !== other.kind) return a[0] === b[0] ? 'double_vs_sequence' : null;
		if (one.count === other.count && joined(a) === joined(b)) return 'duplicate';
		// Only sequences differ in length: taps have one step, a release two.
		if (a.length === b.length) return null;
		const shorter = Math.min(a.length, b.length);
		return joined(a, shorter) === joined(b, shorter) ? 'prefix' : null;
	}

	/** The first accepted binding a candidate clashes with, or null. */
	function findClash(candidate, accepted) {
		for (const other of accepted) {
			const kind = scopesMeet(candidate.scope, other.scope) ? clashKind(candidate, other) : null;
			if (kind) return { kind, other: other.trigger };
		}
		return null;
	}

	/** Why a binding is wrong by itself, whatever the others are, or null. */
	function ownRefusal({ trigger, action }, { parsed, scope, steps }, slots) {
		if (tooManyTaps(trigger)) return { kind: 'too_many_taps', other: String(DATA.max_taps) };
		if (parsed.refusal || typeof action !== 'string' || action === '') return { kind: 'invalid' };
		if (scope === null) return { kind: 'invalid_scope' };
		if (steps.includes(null)) return { kind: 'no_leader' };
		if (slots.has(steps[0])) return { kind: 'slot_taken', other: steps[0] };
		return null;
	}

	/** Whether a driver's system keeps a chord for itself. */
	function osReserved(driver, step) {
		const reserved = DATA.os_reserved[driver];
		if (!reserved) throw new Error('sequences: unknown driver ' + driver);
		return reserved.includes(step);
	}

	/**
	 * Checks a binding list (check.lua check).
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
		for (const { trigger, action, swallow, scope: asked } of bindings) {
			const parsed = parse(trigger);
			const scope = normalizeScope(asked);
			const steps = (parsed.steps || []).map((step) =>
				step === DATA.leader_token ? checked.leader : step
			);
			const candidate = { trigger, action, kind: parsed.kind, count: parsed.count, steps };
			Object.assign(candidate, { display: parsed.steps, swallow: swallow === true, scope });
			const problem =
				ownRefusal({ trigger, action }, { parsed, scope, steps }, slots) ||
				findClash(candidate, accepted);
			if (problem) {
				problems.push({ trigger, ...problem });
				continue;
			}
			if (opts.driver !== undefined && osReserved(opts.driver, steps[0]))
				problems.push({ trigger, kind: 'os_reserved', other: steps[0] });
			accepted.push(candidate);
		}
		return { accepted, problems };
	}

	window.ShortcutSequences = {
		DATA,
		parseSlot,
		parseStep,
		parse,
		tooManyTaps,
		id,
		leader,
		check,
		inScope
	};
}
