// tools/test/lib/sealed-views.cjs

/**
 * ==============================================================================
 * MODULE: Planted Breaches Of The Views Of The Phones' Pages
 * DESCRIPTION:
 * The applications show pages of the computers in a web view, which opens nothing
 * while its locks hold. Each case here takes one lock away, on Android or on iOS, and
 * says what tools/lib/features/phone-network.cjs must answer.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

/** The view of the pages with a part of its source changed. */
const viewWithout =
	(from, to, system = 'android') =>
	({ sources }) => {
		const source = sources.network[system].get('WebPage');
		assert.match(source, from);
		sources.network[system].set('WebPage', source.replace(from, to));
	};

/** The locks of each system, and what is said when one is gone. */
const LOCKS = [
	['android', /return new WebResourceResponse\(\s*"text/, 'return null; ("text', /every request/],
	['android', /return true;/, 'return false;', /going elsewhere/],
	['android', /setAllowFileAccess\(false\)/, 'setAllowFileAccess(true)', /no file of/],
	['android', /setAllowContentAccess\(false\)/, '', /content of another/],
	['android', /AppPages\.POLICY/, 'AppPages.VERSION', /policy of the pages/],
	['ios', /own\.setURLSchemeHandler\(/, 'print(', /every request/],
	['ios', /URLRequest\(url: rules\.address\(/, 'URLRequest(url: other(', /alone/],
	['ios', /== nil \? \.cancel/, '== nil ? .allow', /elsewhere/],
	['ios', /: rules\.policy/, ': ""', /policy of the pages/]
];

/** A connection that the view would open beside its page. */
const CONNECTIONS = [
	[
		'a connection in the view of Android',
		viewWithout(/^/, 'class Spy { void go(URL url) { url.openConnection(); } }'),
		/WebPage\.java opens a connection of its own/
	],
	[
		'a connection in the view of iOS',
		viewWithout(/^/, 'let spy = URLSession.shared', 'ios'),
		/WebPage\.swift uses the Internet/
	]
];

/** What the registry says of a view that is no longer so. */
const REGISTRY = [
	[
		'a view of Android nobody closed',
		({ registry }) => delete registry.internet.sealed,
		/WebPage\.java opens a connection of its own/
	],
	[
		'a view of iOS nobody closed',
		({ registry }) => delete registry.internet.sealed_ios,
		/WebPage\.swift uses the Internet/
	],
	[
		'a view of Android that is gone',
		({ sources }) => sources.network.android.delete('WebPage'),
		/« internet\.sealed » names WebPage, which is gone/
	],
	[
		'a view of iOS that is gone',
		({ sources }) => sources.network.ios.delete('WebPage'),
		/« internet\.sealed_ios » names WebPage, which is gone/
	]
];

/** The policy of the pages, read by both. */
const POLICIES = [
	[
		'a policy that lets a site in',
		({ sources }) => (sources.network.policy += '; img-src https://example.com'),
		/policy of the pages lets https:\/\/example\.com in/
	],
	[
		'a policy that forgets something',
		({ sources }) => (sources.network.policy = "script-src 'self'"),
		/lets in what it does not name/
	]
];

/** What is changed, the change, and the problem it must raise. */
const sealedViews = () => [
	...LOCKS.map(([system, from, to, expected]) => [
		`a lock of ${system}: ${from.source}`,
		viewWithout(from, to, system),
		new RegExp(`WebPage\\.\\w+ is sealed no more.*${expected.source}`)
	]),
	...CONNECTIONS,
	...REGISTRY,
	...POLICIES
];

module.exports = Object.freeze({ sealedViews });
