// tools/test/lib/mutation-shared-data-pac.cjs

/**
 * ==============================================================================
 * MODULE: PAC Helpers Sandbox
 * DESCRIPTION:
 * Evaluates the shared PAC helpers in their own context, with a clock the check
 * sets and native bridges it controls.
 *
 * FEATURES & RATIONALE:
 * 1. The time zone is fixed 5 h 45 min east of UTC, so local and GMT readings
 *    differ in hour, minute and, late in the day, date.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const vm = require('node:vm');

const { shared } = require('../../lib/paths.cjs');
const { HANG_BOUND_MS } = require('./hang-bound.cjs');

process.env.TZ = 'Asia/Kathmandu';

const FILE = shared('core', 'network', 'data', 'pac_helpers.js');

/**
 * A fresh PAC context.
 * @param {Object<string, string>} [hosts] Name to address the DNS bridge knows.
 * @returns {{ pac: object, at: Function, calls: Array }} The helpers, the clock
 *   setter (an ISO instant) and the calls the bridges received.
 */
function loadPac(hosts = {}) {
	let now = Date.parse('2026-01-02T12:00:00Z');
	const calls = [];
	class ClockDate extends Date {
		constructor(...args) {
			super(...(args.length ? args : [now]));
		}
	}
	const pac = vm.createContext({
		Date: ClockDate,
		__ergoptiDns(host, extended) {
			calls.push(['dns', host, extended]);
			return Object.hasOwn(hosts, host) ? hosts[host] : null;
		},
		__ergoptiLocalAddresses(extended) {
			calls.push(['local', extended]);
			return extended ? 'fe80::1' : '192.0.2.8';
		},
		__ergoptiSortAddresses(addresses) {
			calls.push(['sort', addresses]);
			return `sorted ${addresses}`;
		}
	});
	vm.runInContext(fs.readFileSync(FILE, 'utf8'), pac, { filename: FILE, timeout: HANG_BOUND_MS });
	return {
		pac,
		calls,
		at(instant) {
			now = Date.parse(instant);
			if (Number.isNaN(now)) throw new Error(`not an instant: ${instant}`);
		}
	};
}

module.exports = { loadPac };
