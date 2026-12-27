// tools/test/test-mutation-shared-data-pac-network.cjs

/**
 * ==============================================================================
 * MODULE: PAC Host and Address Helpers
 * DESCRIPTION:
 * The host name, shell pattern, DNS bridge and IPv4/IPv6 prefix functions a
 * proxy script calls, at their limits.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

const { loadPac } = require('./lib/mutation-shared-data-pac.cjs');

const { pac, calls } = loadPac({ 'six.invalid': '2001:db8::1', 'four.invalid': '10.1.2.3' });

// ===============================
// ===== 1) Names ================
// ===============================

assert.equal(pac.dnsDomainIs('a.example.test', 'a.example.test'), true);
assert.equal(pac.dnsDomainIs('example.test', 'www.example.test'), false);
assert.equal(pac.dnsDomainIs(7, '7'), false);
assert.equal(pac.dnsDomainIs('7', 7), false);
assert.equal(pac.dnsDomainIs(['a'], 'a'), false);
assert.equal(pac.dnsDomainIs('a', ['a']), false);
assert.equal(pac.dnsDomainLevels('a.b'), 1);
assert.equal(pac.isPlainHostName('.a'), false);
assert.equal(pac.localHostOrDomainIs('www', 'www.example.test'), true);
assert.equal(pac.localHostOrDomainIs('www.example', 'www.example.test'), false);
assert.equal(pac.localHostOrDomainIs('www', 'www2.example.test'), false);

// A shell pattern covers the whole value; only * and ? are special.
assert.equal(pac.shExpMatch('xabc', 'abc'), false);
assert.equal(pac.shExpMatch('abcx', 'abc'), false);
assert.equal(pac.shExpMatch('ac', 'a?c'), false);
assert.equal(pac.shExpMatch('abc', 'a?c'), true);
assert.equal(pac.shExpMatch('abbc', 'a?c'), false);
assert.equal(pac.shExpMatch('ac', 'a*c'), true);
assert.equal(pac.shExpMatch('abbc', 'a*c'), true);
for (const special of ['\\', '^', '$', '+', '.', '(', ')', '|', '[', ']', '{', '}']) {
	assert.equal(pac.shExpMatch(`a${special}b`, `a${special}b`), true, `literal ${special}`);
}
assert.equal(pac.shExpMatch('axb', 'a.b'), false);
assert.equal(pac.shExpMatch('a', 'a|b'), false);

// ===============================
// ===== 2) Bridges ==============
// ===============================

assert.equal(pac.dnsResolve('four.invalid'), '10.1.2.3');
assert.equal(pac.dnsResolveEx('four.invalid'), '10.1.2.3');
assert.equal(pac.isResolvableEx('nowhere.invalid'), false);
assert.equal(pac.isResolvable('four.invalid'), true);
assert.equal(pac.isResolvable('nowhere.invalid'), false);
assert.equal(pac.myIpAddress(), '192.0.2.8');
assert.equal(pac.myIpAddressEx(), 'fe80::1');
assert.equal(pac.sortIpAddressList('b;a'), 'sorted b;a');
assert.deepEqual(calls, [
	['dns', 'four.invalid', false],
	['dns', 'four.invalid', true],
	['dns', 'nowhere.invalid', true],
	['dns', 'four.invalid', false],
	['dns', 'nowhere.invalid', false],
	['local', false],
	['local', true],
	['sort', 'b;a']
]);
assert.equal(pac.alert('secret'), undefined);

// ===============================
// ===== 3) IPv4 =================
// ===============================

const inNet = (host, pattern = '10.1.2.3', mask = '255.255.255.255') =>
	pac.isInNet(host, pattern, mask);
assert.equal(inNet('10.1.2.3'), true);
assert.equal(inNet('four.invalid'), true);
assert.equal(inNet('six.invalid'), false);
assert.equal(inNet('10.1.2.4'), false);
assert.equal(inNet('11.1.2.3'), false);
assert.equal(inNet('255.255.255.255', '255.255.255.255'), true);
assert.equal(inNet('10.1.2.3', 'not.an.address'), false);
assert.equal(inNet('10.1.2.3', '10.1.2.3', 'mask'), false);
for (const bad of [
	'010.1.2.3',
	'10.01.2.3',
	'10.1.2.256',
	'256.1.2.3',
	'10.1.2',
	'10.1.2.3.4',
	'1000.1.2.3',
	' 10.1.2.3',
	'10.1.2.3 ',
	'10.1.2.-3'
]) {
	assert.equal(pac.isInNet(bad, '0.0.0.0', '0.0.0.0'), false, bad);
}
assert.equal(pac.isInNet('10.1.2.3', ['10.1.2.3'], '255.255.255.255'), false);
assert.equal(pac.isInNet('1.0.100.200', '0.0.0.0', '0.0.0.0'), true);

// ===============================
// ===== 4) IPv6 and prefixes ====
// ===============================

const same = (address, other) => pac.isInNetEx(address, `${other}/128`);
assert.equal(same('1:2:3:4:5:6:7:8', '1:2:3:4:5:6:7:8'), true);
assert.equal(same('1:2:3:4:5:6:7:8', '1:2:3:4:5:6:7:9'), false);
assert.equal(same('1:2:3:4:5:6:7:8', '101:2:3:4:5:6:7:8'), false);
assert.equal(same('2001:DB8::F', '2001:db8:0:0:0:0:0:f'), true);
assert.equal(same('1::', '1:0:0:0:0:0:0:0'), true);
assert.equal(same('::1', '0:0:0:0:0:0:0:1'), true);
assert.equal(same('1::8', '1:0:0:0:0:0:0:8'), true);
assert.equal(same('::', '0:0:0:0:0:0:0:0'), true);
assert.equal(same('1:2:3:4:5:6:7::', '1:2:3:4:5:6:7:0'), true);
assert.equal(same('::ffff:192.0.2.9', '::ffff:c000:209'), true);
assert.equal(same('::ffff:255.254.253.252', '::ffff:fffe:fdfc'), true);
assert.equal(same('::192.0.2.9', '::c000:209'), true);
assert.equal(same('1:2:3:4:5:6:10.0.0.1', '1:2:3:4:5:6:a00:1'), true);
for (const bad of [
	'1:2:3:4:5:6:7',
	'1:2:3:4:5:6:7:8:9',
	'1:2:3:4:5:6:7::8',
	'1::2::3',
	'12345::',
	'g::1',
	'::1%eth0',
	' ::1',
	'::1 ',
	'::ffff:192.0.2',
	'::ffff:192.0.2.256',
	'1234',
	'',
	':'
]) {
	assert.equal(pac.isInNetEx(bad, '::/0'), false, bad);
	assert.equal(pac.isInNetEx('::1', `${bad}/0`), false, `prefix ${bad}`);
}
assert.equal(pac.isInNetEx('a:b', '0.0.0.0/0'), false);
// Two compressions are no address, even against each other.
assert.equal(pac.isInNetEx('1::2::3', '1::4::5/16'), false);
// Words are base sixteen.
assert.equal(pac.isInNetEx('ff::', '100::/8'), false);
// A prefix longer than its family is refused.
assert.equal(pac.isInNetEx('::1', '::1/129'), false);
assert.equal(pac.isInNetEx('10.0.0.1', '10.0.0.1/33'), false);

assert.equal(pac.isInNetEx('10.1.2.3', '10.1.2.3/32'), true);
assert.equal(pac.isInNetEx('10.1.2.3', '10.1.2.2/32'), false);
assert.equal(pac.isInNetEx('10.1.2.3', '10.1.2.2/31'), true);
assert.equal(pac.isInNetEx('10.1.2.128', '10.1.2.0/25'), false);
assert.equal(pac.isInNetEx('10.1.2.127', '10.1.2.0/25'), true);
assert.equal(pac.isInNetEx('10.1.3.0', '10.1.2.0/23'), true);
assert.equal(pac.isInNetEx('11.0.0.0', '10.0.0.0/8'), false);
assert.equal(pac.isInNetEx('200.0.0.1', '10.0.0.0/0'), true);
for (const bad of ['10.0.0.0', '10.0.0.0/8/8', '10.0.0.0/', '10.0.0.0/8x', '10.0.0.0/x8']) {
	assert.equal(pac.isInNetEx('10.0.0.1', bad), false, bad);
}
assert.equal(pac.isInNetEx('10.0.0.1', '10.0.0.0/08'), false);
assert.equal(pac.isInNetEx('10.0.0.1', 8), false);
assert.equal(pac.isInNetEx(['10.0.0.1'], '10.0.0.0/8'), false);
assert.equal(pac.isInNetEx('junk;::1;10.0.0.1', '10.0.0.0/8'), true);
assert.equal(pac.isInNetEx('junk;11.0.0.1', '10.0.0.0/8'), false);

console.log('PASS PAC host and address helpers');
