// tools/test/test-mutation-kbd-dll-image-writer.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout DLL Writer Image Tests
 * DESCRIPTION:
 * The bytes pe-writer.cjs gives for three models and four architectures, pinned
 * by digest (the writer is deterministic, so any changed byte is a changed
 * image), with the headers, sections, checksum and version resource read back
 * from the file by an independent parse, and the writer's refusals.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { kbdDll } = require('../lib/layouts/generator.cjs');
const Models = require('./lib/mutation-kbd-dll-image-models.cjs');
const Pe = require('./lib/mutation-kbd-dll-image-pe.cjs');

const Writer = kbdDll('pe-writer.cjs');
const ARCHES = ['x86', 'wow64', 'x64', 'arm64'];

// A digest changes with any byte: when the format itself changes on purpose,
// the maintainer of that change checks the new image with test-kbd-dll.cjs
// (read back and compared with clang) before recording it here.
const DIGESTS = {
	rich: {
		x86: '4bcafa117edf083022aea8849efb7d472cc2fba992d6e9de6cebe8bf692dabe5',
		wow64: 'f02c610fa4278a0880897993efffd1ac89b6e4c33cf0cac51d2079f15d729142',
		x64: '193de106dd85b6f6e2e34df7d067d8f510c06b99a065bb6f60995ffb09525902',
		arm64: '61e86a41516e7b6046d6a40b8e26ca67f67d03cadd213b6c0d17a8af6fe241de'
	},
	plain: {
		x86: '463547c735a5d28acb62d9d24d84941431c0240a5581f652f64a3d214bf671d5',
		wow64: '66f4cf297e6e14e85a51327bba51b93cb95e7409bb7dd589b4f37ad879333d9c',
		x64: '9bac5b2d58f9d169afe9a592096aac5a9b2b018f758f9848fe8e351992935fa0',
		arm64: 'a44678e40b4d7a134eae3d56b83feeef1de3649c8224d0d8bb353cf54a3c1518'
	},
	large: {
		x86: '00a35d4e01eabe592ba01eb2a3da665e4471f626e1700b94dcacdca92a3aa403',
		wow64: 'a4684ab3de514a87e84fcc02fc8244bc27dbe1c726a2b2854ab9af02647a1c7e',
		x64: '02bd4f70ed8c8bf471f7e5b7f90a3e3ae809eb34739cce4129eea1ecee04c442',
		arm64: 'e21e3dc83f8c014668ef9061d677c63c92d4242177c36f57e97a518cd5e61caa'
	}
};
const MODELS = {
	rich: Models.richModel(),
	plain: Models.plainModel(),
	large: Models.largeModel(2100)
};
const images = {};

for (const [name, model] of Object.entries(MODELS)) {
	images[name] = Writer.writeDlls(model);
	assert.deepEqual(Object.keys(images[name]), ARCHES);
	for (const arch of ARCHES) {
		const bytes = images[name][arch];
		assert.equal(
			crypto.createHash('sha256').update(bytes).digest('hex'),
			DIGESTS[name][arch],
			`${name} ${arch} image`
		);
		assert.deepEqual(Writer.writeImage(model, arch), bytes, `${name} ${arch} alone`);
	}
}

// The headers of each image, by the parse of the helper.
const EXPECTED = {
	x86: { machine: 0x14c, magic: 0x10b, chars: 0x2102, dllChars: 0x540, base: 0x10000000n },
	wow64: { machine: 0x14c, magic: 0x10b, chars: 0x2102, dllChars: 0x540, base: 0x10000000n },
	x64: { machine: 0x8664, magic: 0x20b, chars: 0x2022, dllChars: 0x160, base: 0x180000000n },
	arm64: { machine: 0xaa64, magic: 0x20b, chars: 0x2022, dllChars: 0x160, base: 0x180000000n }
};
for (const arch of ARCHES) {
	const image = Pe.open(images.rich[arch]);
	const want = EXPECTED[arch];
	const got = {
		machine: image.machine,
		magic: image.u16(image.opt),
		chars: image.u16(image.pe + 22),
		dllChars: image.u16(image.opt + 70),
		base: image.imageBase
	};
	assert.deepEqual(got, want, `${arch} headers`);
	assert.equal(image.u32(image.opt + 16), 0, `${arch} has no entry point`);
	assert.equal(image.u16(image.opt + 68), 1, `${arch} is subsystem native`);
	assert.deepEqual(
		image.sections.map((s) => [s.name, s.rva, s.flags]),
		[
			['.text', 0x1000, 0x60000020],
			['.rdata', 0x2000, 0x40000040],
			['.rsrc', 0x3000, 0x40000040],
			['.reloc', 0x4000, 0x42000040]
		],
		`${arch} sections`
	);
	const at = image.opt + 64;
	assert.equal(Writer.peChecksum(images.rich[arch], at), image.u32(at), `${arch} checksum`);
	for (const s of image.sections) assert.equal(s.raw % 0x200, 0, `${arch} ${s.name} aligned`);
	assert.equal(image.u32(image.opt + 56), 0x5000, `${arch} size of image`);
	const version = Pe.versionStrings(images.rich[arch]);
	assert.deepEqual(version, {
		CompanyName: 'Example Layouts',
		FileDescription: 'Mutation rich keyboard layout',
		FileVersion: '2.3.4.5',
		InternalName: 'kbdmutr',
		LegalCopyright: '(c) Example',
		OriginalFilename: 'kbdmutr.dll',
		ProductName: 'Mutation rich',
		ProductVersion: '2.3.4.5'
	});
	assert.deepEqual(Pe.versionStrings(images.plain[arch]), {
		CompanyName: 'Plain',
		FileDescription: 'Plain keyboard layout',
		FileVersion: '1.0',
		InternalName: 'kbdmutp',
		LegalCopyright: '',
		OriginalFilename: 'kbdmutp.dll',
		ProductName: 'Plain',
		ProductVersion: '1.0'
	});
}

// peChecksum: a 16-bit one's-complement sum that skips its own field, plus the length.
const sum = (values, at) => Writer.peChecksum(Uint8Array.from(values), at);
assert.equal(sum([1, 0, 2, 0], 8), 3 + 4);
assert.equal(sum([1, 0, 2, 0], 0), 4, 'the two words of the checksum field are skipped');
assert.equal(sum([1, 0, 2, 0, 3, 0], 0), 3 + 6);
assert.equal(sum([0, 0, 5], 8), 5 + 3, 'an odd last byte counts alone');
assert.equal(sum([0xff, 0xff, 2, 0], 8), 2 + 4, 'the carry folds back');
assert.equal(sum([0xff, 0xff, 1, 0], 8), 1 + 4, 'a sum of exactly 0x10000 folds too');
assert.equal(sum([0x34, 0x12], 8), 0x1234 + 2);
assert.equal(sum([], 8), 0);

// Refusals: an unknown architecture, then an invalid model before any image.
for (const arch of ['ia64', 'toString', ''])
	assert.throws(
		() => Writer.writeImage(MODELS.plain, arch),
		(error) => error.code === 'kbd_arch_unknown' && error.path === arch,
		arch
	);
assert.throws(
	() => Writer.writeDlls({ ...MODELS.plain, format: 'other' }),
	(error) => error.code === 'kbd_format'
);
assert.deepEqual(Object.keys(Writer.IMAGES), ARCHES);
assert.ok(Object.isFrozen(Writer.IMAGES));

console.log('[OK] kbd dll writer images: digests, headers, version resource, checksum, refusals');
