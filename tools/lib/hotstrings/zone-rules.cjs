// tools/lib/hotstrings/zone-rules.cjs

/**
 * ==============================================================================
 * MODULE: Zone Rules
 * DESCRIPTION:
 * Reads the compiled files of the IANA time zone data: the offset of a zone, the
 * rule of its summer time, and the changes to come that the rule does not say.
 *
 * FEATURES & RATIONALE:
 * 1. Everything counts in minutes: no zone of today keeps seconds.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');

const MINUTE = 60000;
const WEEK = 7 * 24 * 60;
// The last year whose changes are listed, where no rule gives them.
const LAST_YEAR = 2037;

/** The minutes of « 5:30 », « -1 », « 24 » in a rule. */
function minutesOf(text) {
	const [hours, minutes = 0] = text.replace(/^[+-]/, '').split(':').map(Number);
	return (text.startsWith('-') ? -1 : 1) * (hours * 60 + minutes);
}

/** « M3.5.0/1 »: the last Sunday of March at one. */
function changeOf(text) {
	const [, month, week, weekday, at = '2'] = text.match(/^M(\d+)\.(\d)\.(\d)(?:\/(.+))?$/);
	return [Number(month), Number(week), Number(weekday), minutesOf(at)];
}

/**
 * The rule that ends a file of the time zone data, « CET-1CEST,M3.5.0,M10.5.0/3 ».
 * @returns {{offset: number, summer?: number, from?: number[], to?: number[]}} In minutes
 *   east of UTC; from and to: month, week (5: the last), weekday (0: Sunday), minute.
 */
function ruleOf(text) {
	const name = '(?:<[^>]+>|[A-Za-z]+)',
		hour = '[+-]?\\d+(?::\\d+)?';
	const [, west, summer, summerWest, from, to] = text.match(
		new RegExp(`^${name}(${hour})(?:(${name})(${hour})?,([^,]+),([^,]+))?$`)
	);
	// The rule counts west of Greenwich.
	const offset = 0 - minutesOf(west);
	if (!summer) return { offset };
	return {
		offset,
		summer: summerWest ? 0 - minutesOf(summerWest) : offset + 60,
		from: changeOf(from),
		to: changeOf(to)
	};
}

/** The minute a rule changes the clocks at in a year, on the wall. */
function changeIn(year, [month, week, weekday, minute]) {
	const first = new Date(Date.UTC(year, month - 1, 1));
	const day = 1 + ((weekday - first.getUTCDay() + 7) % 7) + (week - 1) * 7;
	const at = new Date(Date.UTC(year, month - 1, day));
	const isPast = at.getUTCMonth() !== month - 1;
	return at / MINUTE - (isPast ? WEEK : 0) + minute;
}

/** The offset a rule gives an instant. */
function offsetOf(rule, instant) {
	if (rule.summer === undefined) return rule.offset;
	const year = new Date((instant + rule.offset) * MINUTE).getUTCFullYear();
	const starts = changeIn(year, rule.from) - rule.offset;
	const ends = changeIn(year, rule.to) - rule.summer;
	const isBetween = instant >= Math.min(starts, ends) && instant < Math.max(starts, ends);
	return isBetween === starts < ends ? rule.summer : rule.offset;
}

/** Reads one compiled zone: its last rule, and the changes to come that it does not say. */
function zoneOf(folder, zone, since) {
	const bytes = fs.readFileSync(path.join(folder, zone));
	const counts = (at) => [0, 1, 2, 3, 4, 5].map((index) => bytes.readUInt32BE(at + 20 + index * 4));
	const [utc, standard, leaps, times, types, letters] = counts(0);
	// The second block, whose instants hold 64 bits, follows the first.
	const second = 44 + times * 5 + types * 6 + letters + leaps * 8 + standard + utc;
	const [, , , count, kinds] = counts(second);
	const start = second + 44;
	const rule = ruleOf(bytes.subarray(bytes.lastIndexOf('\n', bytes.length - 2) + 1, -1).toString());
	const changes = [];
	for (let index = 0; index < count; index += 1) {
		const instant = Number(bytes.readBigInt64BE(start + index * 8));
		const kind = bytes[start + count * 8 + index];
		const offset = bytes.readInt32BE(start + count * 9 + kind * 6) / 60;
		changes.push([instant / 60, offset]);
	}
	const last = Date.UTC(LAST_YEAR + 1, 0, 1) / MINUTE;
	const next = changes.filter(([minute]) => minute > since && minute < last);
	const known = [changes.filter(([minute]) => minute <= since).at(-1), ...next].filter(Boolean);
	// The rule says every change after the last one it does not: Cuba skips one winter.
	const unruled = known.findLastIndex(([minute, offset], index) => {
		const end = known[index + 1]?.[0] ?? minute + 1;
		for (let at = Math.max(minute, since); at < end; at += WEEK)
			if (offsetOf(rule, at) !== offset) return true;
		return false;
	});
	if (unruled < 0) return rule;
	return { ...rule, changes: known.slice(0, unruled + 2) };
}

module.exports = { zoneOf };
