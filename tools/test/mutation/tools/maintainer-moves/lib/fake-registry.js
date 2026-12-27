// tools/test/mutation/tools/maintainer-moves/lib/fake-registry.js

/**
 * ==============================================================================
 * MODULE: Fake npm Registry
 * DESCRIPTION:
 * A registry on this machine that records what npm asks it, run as its own
 * process: the test that starts it blocks while the command under test runs.
 * ==============================================================================
 */

import { appendFileSync } from 'node:fs';
import { createServer } from 'node:http';

const log = process.argv[2];
const server = createServer((request, response) => {
	appendFileSync(log, `${request.method} ${request.url}\n`);
	request.resume();
	response.writeHead(200, { 'content-type': 'application/json' });
	response.end('{}');
});
server.listen(0, '127.0.0.1', () => process.stdout.write(`${server.address().port}\n`));
