#!/usr/bin/env node
// Stands in for `opencode serve --stdio`, whose plugins load after it starts answering.
const fs = require('fs');
const http = require('http');

if (process.argv[2] === '--version') {
  console.log('2.4.3');
  process.exit(0);
}
if (process.argv.slice(2).join(' ') !== 'serve --stdio --port 0') process.exit(2);

const mode = process.env.TC_OPENCODE_STUB_MODE;
if (mode === 'exits') process.exit(1);

const models = mode === 'signedOut'
  ? []
  : [{ id: 'glm-4.6', providerID: 'zai', capabilities: { tools: true, input: ['text'] } }];
const authorization = 'Basic ' + Buffer.from('opencode:' + process.env.OPENCODE_PASSWORD).toString('base64');
let pluginReads = 0;

function report(state) {
  const file = process.env.TC_OPENCODE_STUB_REPORT;
  fs.writeFileSync(file + '.tmp', state);
  fs.renameSync(file + '.tmp', file);
}

const server = http.createServer((request, response) => {
  if (request.headers.authorization !== authorization) {
    response.writeHead(401).end();
    return;
  }
  const loaded = mode !== 'stuck' && pluginReads >= 3;
  if (request.url === '/api/plugin') {
    pluginReads += 1;
    if (pluginReads === 1) report('polled');
    response.end(JSON.stringify({ data: loaded ? [{ id: 'opencode.models.dev' }] : [] }));
  } else if (request.url === '/api/model') {
    response.end(JSON.stringify({ data: loaded ? models : [] }));
  } else {
    response.writeHead(404).end();
  }
});

process.stdin.resume();
process.stdin.on('end', () => {
  report('stopped');
  process.exit(0);
});
// Tinycast closes stdin and then terminates, so either can arrive first.
process.on('SIGTERM', () => {});
server.listen(0, '127.0.0.1', () => {
  console.log(JSON.stringify({ url: `http://127.0.0.1:${server.address().port}` }));
});
