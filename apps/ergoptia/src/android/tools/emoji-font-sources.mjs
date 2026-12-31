// apps/ergoptia/src/android/tools/emoji-font-sources.mjs

/**
 * ==============================================================================
 * MODULE: Free Sets Of Emojis
 *
 * DESCRIPTION:
 * Where each set of emojis comes from, at one version and with the digest of its
 * file, and under which license: each was read at its source on 27 December 2026.
 *
 * FEATURES & RATIONALE:
 * 1. Only sets whose license lets anyone publish them again. The drawings of Apple
 *    and those of JoyPixels are not, whatever a repository says of its copy.
 * 2. EmojiTwo is free too, and draws 1,352 emojis of 1,922: it is left out.
 * 3. A set already published as a font of bitmaps keeps the size of its drawings.
 * ==============================================================================
 */

const NPM = 'https://registry.npmjs.org';
const RAW = 'https://raw.githubusercontent.com';
const ANDROID =
	'https://android.googlesource.com/platform/external/noto-fonts/+/0959feed720b7cbfb1de2b89eb8a6946e8ec9c1c/emoji-compat/font/2.052';
const OFL = 'SIL Open Font License 1.1';
const MICROSOFT = 'Microsoft, licence MIT';

/** The package of the Fluent drawings names the second skin tone as the third, and the third as the second. */
const SWAPPED_TONES = true;

/**
 * fonts: the color fonts that hold the drawings.
 * folder: the pictures of an archive, named by their code points.
 * side: its size, by its name in styles.json (« drawing »), when it is not the usual one.
 * quality: that of its colors, named there too.
 */
export const SETS = [
	{
		...{ id: 'noto3d', name: 'Noto 3D', credit: 'Google, licence OFL', license: OFL },
		fonts: [
			{
				url: `${ANDROID}/Noto-3D-192-noflags.ttf?format=TEXT`,
				base64: true,
				hash: 'sha512-vqqDqhYZsDsF+yKbZgbgCyFusFWyYu7xK5K0Aap7BCJY2+vOy8qgXBzGTAmlRcQz6XZfU0VzqNTMuXfgC5Q2bg=='
			},
			{
				url: `${ANDROID}/Noto-3D-192-flagsonly.ttf?format=TEXT`,
				base64: true,
				hash: 'sha512-iNXYki7fFWgytZAB9OVqFFrDrocKqJ0s+CSPYmUZxEzBsPZq/OSGfzBnXliia9NT0ATEw4X2cf/QSywzVTuHKg=='
			}
		]
	},
	{
		...{ id: 'noto', name: 'Noto Color', credit: 'Google, licence OFL', license: OFL },
		fonts: [
			{
				url: `${RAW}/googlefonts/noto-emoji/v2.051/fonts/NotoColorEmoji.ttf`,
				hash: 'sha512-iV7csua0Bpn7tKPBTCTZXFPhcPwTybK85WTElg72ZXlzyBHcBYANwfB5H+xMup1dX+SFuPi/u03Aol8HUCJrAg=='
			}
		],
		side: 'google'
	},
	{
		...{ id: 'fluent3d', name: 'Fluent 3D', credit: MICROSOFT, license: 'MIT License' },
		archive: {
			url: `${NPM}/@lobehub/fluent-emoji-3d/-/fluent-emoji-3d-1.1.0.tgz`,
			hash: 'sha512-Wlq2lVStTnr8BDpIJ0pEnTKO4LuDxxqTEhTvRtD1DLRF0me7ogeRQjKoehDHXuVJ2Qaecgl5wRBv60lUAG3h7g=='
		},
		...{ folder: 'package/assets', swapped: SWAPPED_TONES }
	},
	{
		...{ id: 'fluent', name: 'Fluent Color', credit: MICROSOFT, license: 'MIT License' },
		archive: {
			url: `${NPM}/@lobehub/fluent-emoji-modern/-/fluent-emoji-modern-1.0.0.tgz`,
			hash: 'sha512-YdZEgLC/vh29uDEl440q3W2vN50FdUFarQoKUHH9Clzx61/wW6mImLJywVBMKQPa3+GL59j3NvOlTLhH4rxleA=='
		},
		...{ folder: 'package/assets', swapped: SWAPPED_TONES, quality: 'shaded' }
	},
	{
		...{ id: 'fluentflat', name: 'Fluent plat', credit: MICROSOFT, license: 'MIT License' },
		archive: {
			url: `${NPM}/@lobehub/fluent-emoji-flat/-/fluent-emoji-flat-1.1.0.tgz`,
			hash: 'sha512-lPYCg8+N56MIj+iOgeBeH6AF0tneXxJCvgi41rOTjAWpA5rU2WUcmU1fiIXouEe8GrSTarWCYLY2ML+rdLRHsg=='
		},
		...{ folder: 'package/assets', swapped: SWAPPED_TONES }
	},
	{
		...{ id: 'twemoji', name: 'Twemoji', license: 'Creative Commons Attribution 4.0' },
		credit: 'Twitter et jdecked, licence CC BY 4.0, dessins réduits',
		archive: {
			url: 'https://codeload.github.com/jdecked/twemoji/tar.gz/refs/tags/v17.0.2',
			hash: 'sha512-oSToVUzg2tzR07kpgR0xryfuKZIhiYk29z7pHcWlFDUPctDEbkcC2v2zZa5OGGTT041L5ZN+caUJFFNH+BgctA=='
		},
		...{ folder: 'twemoji-17.0.2/assets/svg', quality: 'shaded' }
	},
	{
		...{ id: 'openmoji', name: 'OpenMoji', license: 'Creative Commons Attribution-ShareAlike 4.0' },
		credit: 'OpenMoji, licence CC BY-SA 4.0, dessins réduits',
		archive: {
			url: `${NPM}/openmoji/-/openmoji-17.0.0.tgz`,
			hash: 'sha512-EBnYrNGdcdw+OSXmENeNE1yBNRu6tOraTmoOyUbJkTmvT/+XETp8RZLSJFzD3lrPc5N9CzsyPnRTk0Vp4UaI9w=='
		},
		// Its drawings leave a wide margin, that the others do not have.
		...{ folder: 'package/color/svg', trimmed: true }
	},
	{
		...{ id: 'blob', name: 'Blobmoji', license: OFL },
		credit: 'Google et C1710, licence OFL',
		fonts: [
			{
				url: `${RAW}/C1710/blobmoji/v15.0/fonts/Blobmoji.ttf`,
				hash: 'sha512-QxnR2hr/HOBptZWU42LHgZOtF8uLubCaU+FkMlCLNMS1nUJfsT11frp2K18bqa7c1PYRKwscZjtdKSaLvwEYHA=='
			}
		],
		side: 'google'
	}
];
