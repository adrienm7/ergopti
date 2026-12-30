// tools/test/mutation/tools/mutation-ahk/lib/wine-here.js

/**
 * ==============================================================================
 * MODULE: The Wine Of This Host
 * DESCRIPTION:
 * Whether AutoHotkey can run here. A mutation run gives each check a home of its own,
 * where no Wine is kept: the account's real home tells where it is.
 * ==============================================================================
 */

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

import wine from '../../../../lib/wine-host.cjs';

const kept = path.join(os.userInfo().homedir, '.cache', 'ergopti-wine');
if (!process.env.ERGOPTI_WINE_CACHE && fs.existsSync(kept)) process.env.ERGOPTI_WINE_CACHE = kept;

/** The folder of its prefix and its interpreter. */
export const CACHE = process.env.ERGOPTI_WINE_CACHE;
/** Why this host cannot run AutoHotkey, or false: a test then says it was not run. */
export const skip = wine.unavailable() ?? false;
