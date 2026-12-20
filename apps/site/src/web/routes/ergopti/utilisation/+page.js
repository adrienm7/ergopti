// apps/site/src/web/routes/ergopti/utilisation/+page.js

// Written as <address>/index.html so that the address with or without its
// trailing slash reaches the redirect on a static host (see informations/+page.js).
export const trailingSlash = 'always';

// The page only forwards: with no client app, nothing boots while the inline script's
// location.replace is pending (SvelteKit's first history.replaceState cancelled it on WebKit,
// and the module loads it left behind failed as internal errors).
export const csr = false;
