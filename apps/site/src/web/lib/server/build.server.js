// apps/site/src/web/lib/server/build.server.js

/** Which build of the site this is: the site itself, or a copy under a base path. */

/** The base path of this build, as vite.config.js reads it. */
export const BASE = process.env.BASE_PATH ?? '';

/** A copy, such as the development site: it is not indexed, counts no visit and says what it is. */
export const IS_COPY = BASE !== '';
