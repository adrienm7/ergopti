// src/site/routes/ergopti-plus/configuration/+page.js

// The page only forwards: with no client app, nothing boots while the inline script's
// location.replace is pending (see src/site/routes/editeur/+page.js).
export const csr = false;
