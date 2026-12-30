// _shared/ui/clipboard_history/rules/links.js

/**
 * ==============================================================================
 * MODULE: Clipboard History — Links
 * DESCRIPTION:
 * The links of a copy without what only tells who follows whom, nor the pages
 * that merely lead to them. Nothing is asked to any site.
 * ==============================================================================
 */

/* global ClipboardKinds */
// A classic script's top-level var is a global of the page.
var ClipboardLinks = {};
(function (rules) {
	'use strict';

	var ADDRESS = /^((?:https?:\/\/)?([^/?#]+))([^?#]*)(?:\?([^#]*))?(?:#([^\n]*))?$/i;
	var WEB = /^https?:\/\/[^ \t\n\v\f\r]+$/i;
	var COUNTRY = /^[a-z]{2,3}(?:\.[a-z]{2})?$/;
	// A page that leads to a page that leads to another one: further, it is a trap.
	var DEEPEST = 3;

	/** Whether an address is of this site or of a part of it; « amazon.* » is that
	 * site in every country. */
	function isOf(host, site) {
		var full = '.' + host;
		var wanted = '.' + site;
		if (wanted.slice(-2) !== '.*') return full.slice(-wanted.length) === wanted;
		var stem = wanted.slice(0, -1);
		var at = full.lastIndexOf(stem);
		return at >= 0 && COUNTRY.test(full.slice(at + stem.length));
	}

	/** The rules of a list that are for this address. */
	function onSite(list, host) {
		return list.filter(function (one) {
			return isOf(host, one.site);
		});
	}

	/** Whether a name is in a list, where « utm_* » stands for all that begin so. */
	function among(name, list) {
		return list.some(function (one) {
			return one.slice(-1) === '*' ? name.indexOf(one.slice(0, -1)) === 0 : name === one;
		});
	}

	/** The name and the value of one parameter; the value is null without « = ». */
	function pairOf(parameter) {
		var at = parameter.indexOf('=');
		return at < 0
			? { name: parameter, value: null }
			: { name: parameter.slice(0, at), value: parameter.slice(at + 1) };
	}

	/** A value read as a form writes it, null when it is not one. */
	function decoded(value) {
		try {
			return decodeURIComponent(value.replace(/\+/g, ' '));
		} catch (error) {
			if (error instanceof URIError) return null;
			throw error;
		}
	}

	/**
	 * The cleaning of one rules file.
	 * @param {object} data clipboard.json.
	 * @returns {function(string): string} The text with every link in it cleaned.
	 */
	function open(data) {
		var trackers = data.trackers;
		var links = ClipboardKinds.open(data).link;

		/** The parameters that do something. */
		function kept(site, asked) {
			var own = onSite(trackers.sites, site);
			return asked
				.split('&')
				.filter(function (parameter) {
					var name = pairOf(parameter).name.toLowerCase();
					return !(
						among(name, trackers.everywhere) ||
						own.some(function (one) {
							return among(name, one.names);
						})
					);
				})
				.join('&');
		}

		/** The address that a page which only leads there carries, or null. */
		function behind(site, path, asked) {
			var names = [];
			onSite(trackers.redirects, site).forEach(function (one) {
				if (one.path === path) names = names.concat(one.names);
			});
			for (var index = 0; index < names.length; index += 1) {
				var parameters = asked.split('&').map(pairOf);
				for (var at = 0; at < parameters.length; at += 1) {
					if (parameters[at].name !== names[index] || parameters[at].value === null) continue;
					var address = decoded(parameters[at].value);
					if (address !== null && WEB.test(address)) return address;
				}
			}
			return null;
		}

		function cleanLink(address, deep) {
			var match = ADDRESS.exec(address);
			if (!match) return address;
			var site = match[2].toLowerCase();
			var path = match[3];
			var asked = match[4];
			var place = match[5];
			var next = deep === 0 || asked === undefined ? null : behind(site, path, asked);
			if (next !== null) return cleanLink(next, deep - 1);
			onSite(trackers.paths, site).forEach(function (one) {
				path = path.replace(new RegExp(one.pattern, 'g'), '');
			});
			var query = '';
			if (asked !== undefined) {
				var left = kept(site, asked);
				if (left !== '' || asked === '') query = '?' + left;
			}
			// A place in the page is a name; some sites write their trackers there too.
			var end = '';
			if (place !== undefined) {
				var name = place.indexOf('=') < 0 ? place : kept(site, place);
				if (name !== '' || place === '') end = '#' + name;
			}
			return match[1] + path + query + end;
		}

		return function clean(text) {
			// Nearly every copy has no link at all, and stops here.
			if (text.indexOf('://') < 0 && text.indexOf('www.') < 0) return text;
			if (ClipboardKinds.lengthOf(text) > data.partsUpTo) return text;
			var out = '';
			var from = 0;
			links.find(text).forEach(function (link) {
				out += text.slice(from, link.from) + cleanLink(link.text, DEEPEST);
				from = link.to;
			});
			return out + text.slice(from);
		};
	}

	rules.open = open;
})(ClipboardLinks);
