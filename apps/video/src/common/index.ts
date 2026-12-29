// apps/video/src/common/index.ts
//
// Remotion entry point.

import { registerRoot } from 'remotion';
import { Root } from './Root';

// The film plays on the site's dark theme, whatever the rendering browser prefers.
document.documentElement.dataset.theme = 'dark';

registerRoot(Root);
