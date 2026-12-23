// _shared/ui/minimum_system.js

/**
 * ==============================================================================
 * MODULE: Minimum System of a Release (page port)
 * DESCRIPTION:
 * Reads the oldest system a release runs on from its notes and compares it with
 * the running one: the Versions page greys « Install this version » for a release
 * this computer cannot run and says which system it needs.
 *
 * FEATURES & RATIONALE:
 * 1. One vector table: this port, _shared/updater/engine/minimum_system.lua and
 *    windows/updater/engine/minimum_system.ahk replay the same
 *    _shared/updater/data/minimum_system_vectors.json.
 * 2. Offered as before when unsure: no line, an unknown name or an unreadable
 *    running version refuses nothing. The host checks again before it installs.
 * 3. Classic script: one top-level var, so the Node tests read it from the same
 *    vm context the page scripts run in (project-shared-ui-logic-is-a-classic-script).
 * ==============================================================================
 */

var ReleaseMinimumSystem = (function () {
	'use strict';

	// The label opens its line, its HTML paragraph or its escaped one: a
	// sentence that quotes it does not count
	var LINE = /(?:^|[\r\n>]|&gt;)Minimum system:([^\r\n<&]*)/;
	var ENTRY = /^\s*([A-Za-z0-9]+) (\d+[.\d]*)\s*$/;
	var VERSION = /^\d+[.\d]*$/;

	/**
	 * Reads the floors a release's notes state.
	 * @param {*} text - Markdown, HTML or escaped HTML.
	 * @returns {Object<string, string>} Version by name, empty when none is stated.
	 */
	function parse(text) {
		var floors = {};
		var line = typeof text === 'string' ? LINE.exec(text) : null;
		if (line === null) return floors;
		// atom_feed.js escapes the dots as Markdown
		line[1]
			.replace(/\\/g, '')
			.split(',')
			.forEach(function (part) {
				var entry = ENTRY.exec(part);
				if (entry !== null) floors[entry[1]] = entry[2];
			});
		return floors;
	}

	/**
	 * Whether a dotted version is below another, missing parts counting as zero.
	 * @param {string} current
	 * @param {string} minimum
	 * @returns {boolean}
	 */
	function isBelow(current, minimum) {
		var left = current.match(/\d+/g);
		var right = minimum.match(/\d+/g);
		for (var index = 0; index < Math.max(left.length, right.length); index += 1) {
			var difference = Number(left[index] || 0) - Number(right[index] || 0);
			if (difference !== 0) return difference < 0;
		}
		return false;
	}

	/**
	 * Why this system cannot run a release, or null when it can or nothing says so.
	 * @param {*} text - The release's notes.
	 * @param {*} system - The running system, { name, version }, as the host seeds it.
	 * @returns {?{name: string, minimum: string, current: string}}
	 */
	function refusal(text, system) {
		if (!system || typeof system.version !== 'string' || !VERSION.test(system.version)) return null;
		var floors = parse(text);
		if (!Object.prototype.hasOwnProperty.call(floors, system.name)) return null;
		var minimum = floors[system.name];
		if (!isBelow(system.version, minimum)) return null;
		return { name: system.name, minimum: minimum, current: system.version };
	}

	/**
	 * The sentence naming the system a release needs, or '' when this one runs it.
	 * @param {string} template - The page's text, with {tag} and {requirement}.
	 * @param {{tag_name: string, body: *}} release
	 * @param {*} system - The running system, as for refusal().
	 * @returns {string}
	 */
	function sentence(template, release, system) {
		var refused = refusal(release.body, system);
		if (refused === null) return '';
		return template
			.split('{tag}')
			.join(release.tag_name)
			.split('{requirement}')
			.join(refused.name + ' ' + refused.minimum);
	}

	return { parse: parse, refusal: refusal, sentence: sentence };
})();
