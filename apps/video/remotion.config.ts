// apps/video/remotion.config.ts
//
// Remotion CLI settings shared by the studio and every render. The public
// folder is the app's public/, a set of links into the repository's static/
// created by src/node/scripts/prepare.mjs, so the driver windows render from their
// own files instead of copies.

import { Config } from '@remotion/cli/config';
import { keyvizWebpack } from './src/node/scripts/keyviz-webpack.mjs';

Config.setVideoImageFormat('jpeg');
Config.setJpegQuality(92);
Config.setOverwriteOutput(true);
// Dashboards draw with Chart.js on a canvas; ANGLE keeps them GPU-accurate.
Config.setChromiumOpenGlRenderer('angle');
Config.setChromiumDarkMode(true);
// The real driver windows load their scripts and fonts; leave them time on a
// cold cache before a frame is declared stuck.
Config.setDelayRenderTimeoutInMilliseconds(60000);
// The film draws its keyboards with @ergopti/keyviz, resolved from the repository.
Config.overrideWebpackConfig(keyvizWebpack);
