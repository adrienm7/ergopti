// tools/mutation/modules/svelte-site/app/environment.js

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, $app/environment
 * DESCRIPTION:
 * The flags of a published build: `browser` follows how the site is opened.
 * Another value is a stub of `$app/environment`.
 * ==============================================================================
 */

import { hostOf } from './host.js';

export const browser = hostOf(import.meta.url).client;
export const building = false;
export const dev = false;
export const version = 'test';
