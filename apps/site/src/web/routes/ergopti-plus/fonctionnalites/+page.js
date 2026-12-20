// apps/site/src/web/routes/ergopti-plus/fonctionnalites/+page.js

// Written as <address>/index.html so that the address with or without its
// trailing slash reaches the redirect on a static host (see informations/+page.js).
export const trailingSlash = 'always';

// The page only forwards: with no client app, nothing boots while the inline script's
// location.replace is pending (see apps/site/src/web/routes/editeur/+page.js).
export const csr = false;
