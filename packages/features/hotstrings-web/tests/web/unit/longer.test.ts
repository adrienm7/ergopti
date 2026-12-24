// packages/features/hotstrings-web/tests/web/unit/longer.test.ts

/**
 * A longer hotstring that takes back what a shorter one wrote, beyond the shared
 * collision_priority_vectors.json (vectors.test.ts): the edits a caller applies,
 * and when the matcher keeps the letters.
 */

import { describe, expect, it } from 'vitest';
import { HotstringMatcher, type Hotstring } from '../../../src/web/index.js';

function hs(trigger: string, output: string, extra: Partial<Hotstring> = {}): Hotstring {
	return {
		trigger,
		output,
		expand: 'terminator',
		terminator: 'echo',
		caseSensitive: false,
		wordStart: false,
		...extra
	};
}

/** Types a text key by key, an expansion being applied as an editor would. */
function typeAll(matcher: HotstringMatcher, keys: string[], line = '') {
	const edits = [];
	for (const key of keys) {
		const edit = matcher.match(line, key);
		edits.push(edit);
		if (edit) line = line.slice(0, line.length - edit.deleteCount) + edit.insert;
		else line += key;
	}
	return { line, last: edits.at(-1)! };
}

describe('a longer hotstring over a shorter one', () => {
	const now = { expand: 'immediate' } as const;

	it('erases what the shorter one shows and restores the letters typed', () => {
		const matcher = new HotstringMatcher([hs('ab', 'a long text', now), hs('abc', 'L', now)]);
		const { line, last } = typeAll(matcher, ['x', 'a', 'b', 'c']);
		expect(line).toBe('xL');
		expect(last).toMatchObject({ deleteCount: 11, insert: 'L', consumedKey: true, restore: 'abc' });
	});

	it('writes back the letters a chain had reached before it', () => {
		const reached = new HotstringMatcher([
			hs('ab', 'S', now),
			hs('xSd', 'T', { ...now, caseSensitive: true }),
			hs('abde', 'L', now)
		]);
		const chained = typeAll(reached, ['w', 'x', 'a', 'b', 'd', 'e']);
		expect(chained.line).toBe('wxL');
		expect(chained.last).toMatchObject({ deleteCount: 1, insert: 'xL', restore: 'xabde' });
	});

	it('gives the letters back to a word to protect, whose undo is one Backspace', () => {
		const matcher = new HotstringMatcher([hs('ab', 'S', now), hs('abc', 'abc', now)]);
		const { line, last } = typeAll(matcher, ['a', 'b', 'c']);
		expect(line).toBe('abc');
		expect(last).toMatchObject({ insert: 'abc', consumedKey: true, restore: 'ab' });
		const later = typeAll(matcher, ['x', 'a', 'b', 'c']);
		expect(later.line).toBe('xabc');
		expect(later.last).toMatchObject({ insert: 'abc', restore: 'ab' });
	});

	it('leaves a key without a character to its usual work', () => {
		const own = { expand: 'key', key: 'F2' } as const;
		const mask = new HotstringMatcher([hs('ab', 'S', now), hs('abc', 'abc', own)]);
		expect(typeAll(mask, ['a', 'b', 'c', 'F2']).last).toMatchObject({
			deleteCount: 2,
			insert: 'abc',
			consumedKey: false,
			restore: 'abc'
		});
		const rule = new HotstringMatcher([hs('ab', 'S', now), hs('abc', 'L', own)]);
		expect(typeAll(rule, ['a', 'b', 'c', 'F2']).last).toMatchObject({
			deleteCount: 2,
			insert: 'L',
			consumedKey: false
		});
	});
});

describe('the letters under a shorter hotstring', () => {
	const now = { expand: 'immediate' } as const;

	it('asks nothing of a text that changed since the shorter one fired', () => {
		const matcher = new HotstringMatcher([hs('ab', 'S', now), hs('abc', 'L', now)]);
		expect(matcher.match('a', 'b')?.insert).toBe('S');
		expect(matcher.match('elsewhere S', 'c')).toBeNull();
		expect(matcher.match('a', 'b')?.insert).toBe('S');
		expect(matcher.match('S', 'c')?.insert).toBe('L');
	});

	it('takes back the text the caller really wrote', () => {
		const matcher = new HotstringMatcher([hs('ab', '{date}', now), hs('abc', 'L', now)]);
		matcher.applied('');
		expect(matcher.match('', 'a')).toBeNull();
		expect(matcher.match('xa', 'b')?.insert).toBe('{date}');
		matcher.applied('x2026-12-24');
		expect(matcher.match('x2026-12-24', 'c')).toMatchObject({ deleteCount: 10, insert: 'L' });
	});

	it('keeps the letters only while a longer one can complete on them', () => {
		// The second rule's own longer one needs the first record to be gone.
		const after = (longer: Hotstring, keys: string) => {
			const list = [hs('ab', 'S', now), longer, hs('de', 'D', now), hs('def', 'F', now)];
			return typeAll(new HotstringMatcher(list), Array.from(keys)).line;
		};
		expect(after(hs('abxyzw', 'L', now), 'abdef')).toBe('SF');
		expect(after(hs('Abdexx', 'L', { ...now, caseSensitive: true }), 'abdef')).toBe('SF');
		expect(after(hs('abdexx', 'L', { ...now, wordStart: true }), 'qabdef')).toBe('qSF');
		expect(after(hs('qabdexx', 'L', now), 'abdef')).toBe('SF');
		expect(after(hs('qabdexx', 'L', now), 'qabdef')).toBe('qSDf');
		expect(after(hs('abdexx', 'L', { ...now, wordStart: true }), 'abdef')).toBe('SDf');
		expect(after(hs('abdexx', 'L', { ...now, wordStart: true }), ' abdef')).toBe(' SDf');
		expect(after(hs('Abdexx', 'L', { ...now, caseSensitive: true }), 'q Abdef')).toBe('q SDf');
		// Typed whole in a casing it refuses, an immediate one had its only key.
		const refused = new HotstringMatcher([
			hs('ab', 'S', now),
			hs('abc', 'L', now),
			hs('C', 'Z', { ...now, caseSensitive: true }),
			hs('Cx', 'Y', { ...now, caseSensitive: true })
		]);
		expect(typeAll(refused, Array.from('abCx')).line).toBe('SY');
	});

	it('asks for the letters before the shorter trigger', () => {
		// « babzz » lacks its first « b »: « bbf » then takes « bb » back.
		const matcher = new HotstringMatcher([
			hs('ab', 'S', now),
			hs('babzz', 'L', now),
			hs('bb', 'D', now),
			hs('bbf', 'F', now)
		]);
		expect(typeAll(matcher, Array.from('abbbf')).line).toBe('SF');
	});

	it('keeps no letters for a trigger of the same length', () => {
		const twins = new HotstringMatcher([hs('ab', 'now', now), hs('ab', 'end', { priority: 9 })]);
		expect(typeAll(twins, ['a', 'b', ' ']).line).toBe('now ');
	});

	it('reads the letters folded, a final sigma included', () => {
		const matcher = new HotstringMatcher([hs('ας', 'S', now), hs('αςβ', 'L', now)]);
		expect(typeAll(matcher, Array.from('αςβ')).line).toBe('L');
	});

	it('finds the shorter trigger anywhere in the longer one', () => {
		const matcher = new HotstringMatcher([hs('ab', 'S', now), hs('abyabc', 'L', now)]);
		expect(typeAll(matcher, Array.from('abyabc')).line).toBe('L');
		const second = new HotstringMatcher([
			hs('ab', 'S', { ...now, wordStart: true }),
			hs('abab ab', 'L', now)
		]);
		expect(typeAll(second, Array.from('ab ')).line).toBe('S ');
		expect(typeAll(second, Array.from('abab ab')).line).toBe('L');
	});
});
