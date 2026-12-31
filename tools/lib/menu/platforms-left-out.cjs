// tools/lib/menu/platforms-left-out.cjs

/**
 * Whether what a menu row declares in `platforms` leaves some system out. The
 * menu of the computers and the settings of the phones declare it the same way.
 */
'use strict';

/**
 * Whether each system is known, named once, and some is missing.
 * @param {*} platforms What the row declares.
 * @param {string[]} every The systems of this menu.
 * @returns {boolean}
 */
const leavesSomeOut = (platforms, every) =>
	Array.isArray(platforms) &&
	platforms.length < every.length &&
	new Set(platforms).size === platforms.length &&
	Array.from(platforms).every((platform) => every.includes(platform));

module.exports = Object.freeze({ leavesSomeOut });
