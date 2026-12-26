// tools/test/test-mutation-template-engine-values.cjs

/**
 * ==============================================================================
 * MODULE: Template Engine, the Values a Render Asks For
 * DESCRIPTION:
 * What each variable asks of the render environment and types from the answer:
 * provider values and their refusals, the web domain, dates and clock parts,
 * counters and draws, with the exact calls made and the text they give.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const {
	page,
	engine,
	engineWith,
	render,
	types,
	refusesRender
} = require('./lib/mutation-template-engine-harness.cjs');

/** Every call of the provider, as `[name, argument]`, answering `answer`. */
function asked(template, answer = 'v') {
	const calls = [];
	const provider = (...call) => {
		calls.push(call);
		return answer;
	};
	render(template, { provider });
	return calls;
}

function providers() {
	for (const name of [
		'clipboard',
		'selection',
		'url',
		'title',
		'app',
		'user',
		'host',
		'locale',
		'lang',
		'battery'
	]) {
		types(`{${name}}`, `<${name}>`, { values: { [`${name}:`]: `<${name}>` } });
		assert.deepStrictEqual(asked(`{${name}}`), [[name, undefined]]);
	}
	assert.deepStrictEqual(asked('{clipboard_history:3}'), [['clipboard_history', '3']]);
	assert.deepStrictEqual(asked('{pi:iban}'), [['pi', 'iban']]);
	assert.deepStrictEqual(asked('{file:a.txt}'), [['file', 'a.txt']]);
	assert.deepStrictEqual(asked('{domain}'), [['url', undefined]]);
	types('{os}', 'macos', { os: 'macos' });
}

function providerRefusals() {
	const answers = (answer) => ({ provider: () => answer });
	for (const reason of ['permission_missing', 'no_browser_url', 'secure_field', 'cancelled'])
		refusesRender('{user}', reason, 'user', answers({ reason }));
	for (const answer of [null, undefined, {}, { reason: 'unavailable' }, { reason: 'not_found' }])
		refusesRender('{user}', 'provider_unavailable', 'user', answers(answer));
	refusesRender('{pi:iban}', 'provider_unavailable', 'pi', answers(null));
	refusesRender('{domain}', 'provider_unavailable', 'url', answers(null));
	assert.throws(() => render('{user}', answers(3)), /template provider user returned a number/);
	assert.throws(
		() => render('{user}', answers(false)),
		/template provider user returned a boolean/
	);
	const short = engineWith({ limits: { value_max_chars: 3 } });
	types('{user}', '😀😀😀', answers('😀😀😀'), short);
	refusesRender('{user}', 'value_too_long', 'user', answers('abcd'), short);
	assert.strictEqual(page.registry.limits.value_max_chars, 100000);
}

function domains() {
	const domain = (url, expected) => types('{domain}', expected, { values: { 'url:': url } });
	domain('https://www.example.com:8080/path?q=1#top', 'www.example.com');
	domain('http://user:pw@a@host.io/x', 'host.io');
	domain('a+b.c-d://h.io', 'h.io');
	domain('h.io/http://other', 'h.io');
	domain('h.io?x', 'h.io');
	domain('h.io#x', 'h.io');
	domain('h.io:80', 'h.io');
	domain('h.io:8a', 'h.io:8a');
	domain('mailto:x@y.org', 'y.org');
	domain('1ab://h', '1ab:');
	refusesRender('{domain}', 'empty_value', 'domain', { values: { 'url:': 'https:///x' } });
}

function clockParts() {
	const parts = {
		weekday: 'Thursday',
		day: '05',
		month: '03',
		year: '2026',
		hour: '07',
		minute: '08',
		second: '09',
		week: '10',
		quarter: '1',
		day_of_year: '64',
		date: '2026-03-05',
		time: '07:08',
		datetime: '2026-03-05 07:08',
		timestamp: '1772694489'
	};
	for (const [name, expected] of Object.entries(parts)) types(`{${name}}`, expected);
	types('{weekday}', 'jeudi', { lang: 'fr' });
	types('{weekday}', 'Thursday', { lang: undefined });
}

function dates() {
	const english = page.registry.locales.en;
	types('{date:D/M/YYYY}', '5/3/2026');
	types('{date:+1d}', '2026-03-06');
	types('{date:-1w,DD}', '26');
	types('{date:+fri,DD}', '06');
	types('{time:+2h}', '09:08');
	types('{datetime:+1m,MM}', '04');
	const styled = (template, parts) =>
		types(template, parts.map((part) => dateText(part)).join(' '));
	const dateText = (format) => render(`{date:${format.replace(/,/g, '\\,')}}`).ops[0].text;
	styled('{date:long}', [english.date.long]);
	styled('{time:medium}', [english.time.medium]);
	styled('{datetime:long}', [english.date.long, english.time.short]);
	styled('{datetime:short}', [english.date.short, english.time.short]);
	assert.notStrictEqual(dateText(english.date.long), dateText(english.date.short));
	assert.throws(
		() => render('{date}', { now: undefined }),
		/template env\.now is required for date and time variables/
	);
	assert.throws(
		() => render('{date}', { lang: 'xx' }),
		/template env\.lang names no driver language: xx/
	);
}

function counters() {
	const reads = [];
	const counter = (name) => {
		reads.push(name);
		return name === 'zero' ? 0 : 7;
	};
	assert.deepStrictEqual(render('{counter:a}-{counter:a}-{counter:zero}', { counter }), {
		ok: true,
		ops: [{ text: '7-7-0' }],
		commits: [
			{ counter: 'a', value: 7 },
			{ counter: 'zero', value: 0 }
		]
	});
	assert.deepStrictEqual(reads, ['a', 'zero']);
	for (const missing of [null, undefined])
		refusesRender('{counter:c}', 'counter_unavailable', 'c', { counter: () => missing });
}

function chosen() {
	const calls = [];
	const random = (low, high) => {
		calls.push([low, high]);
		return high;
	};
	types('{uuid} {random:3-9}', 'uuid-1 9', { random });
	types('{choose:a|b|c}{random_choice:x,y}', 'cy', { random });
	assert.deepStrictEqual(calls, [
		[3, 9],
		[1, 3],
		[1, 2]
	]);
	types('{choose:a|b}', 'a');
}

/** The text a draw types and every bound it asked a number within. */
function drawn(template, answer) {
	const calls = [];
	const secureRandom = (low, high) => {
		calls.push([low, high]);
		return answer(low, high);
	};
	const [operation] = render(template, { secureRandom }).ops;
	return { text: operation.text, calls };
}

function secureDraws() {
	const ones = (count, high) => Array.from({ length: count }, () => [1, high]);
	const down = (from) => Array.from({ length: from - 1 }, (_, at) => [1, from - at]);
	// A password takes one character of each class first, then shuffles.
	assert.deepStrictEqual(
		drawn('{password:8}', (low) => low),
		{
			text: 'A2!aaaaa',
			calls: [[1, 25], [1, 24], [1, 8], [1, 12], ...ones(4, 69), ...down(8)]
		}
	);
	assert.strictEqual(drawn('{password:8}', (low, high) => high).text, 'zZ9_____');
	assert.deepStrictEqual(
		drawn('{short_id:4}', (low, high) => high),
		{ text: 'zzzz', calls: ones(4, 32) }
	);
	assert.deepStrictEqual(
		drawn('{hex_id:3}', (low) => low + 1),
		{ text: '111', calls: ones(3, 16) }
	);
	for (const missing of [null, undefined])
		refusesRender('{hex_id}', 'provider_unavailable', 'hex_id', {
			secureRandom: () => missing
		});
}

function loremAndCalc() {
	types('{lorem:1}', 'Lorem.');
	types('{lorem:3}', 'Lorem ipsum dolor.');
	const words = page.registry.lorem_words;
	const text = render(`{lorem:${words.length + 2}}`).ops[0].text;
	assert.strictEqual(text, `L${[...words, 'lorem', 'ipsum'].join(' ').slice(1)}.`);
	types('{calc:2*3}', '6');
}

function draws() {
	const compiled = engine.compile('{palette:#c}');
	assert.throws(
		() => engine.render(compiled, { os: 'linux', provider: () => '' }),
		/a draw is resolved by the driver/
	);
}

providers();
providerRefusals();
domains();
clockParts();
dates();
counters();
chosen();
secureDraws();
loremAndCalc();
draws();
console.log('template engine rendered values: ok');
