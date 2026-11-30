#!/usr/bin/env node
// Stands in for `opencode run`. Records its arguments, permission rules and prompt to
// $TC_OPENCODE_STUB_REPORT; when its configuration names an MCP server, it lists that server's
// tools, calls the first with {text: "through CLI"} and records both. Then it answers one line.
const fs = require('fs');
const http = require('http');

function rpc(server, method, params) {
  const body = JSON.stringify({ jsonrpc: '2.0', id: 1, method, params });
  return new Promise((resolve, reject) => {
    const request = http.request(server.url, {
      method: 'POST',
      headers: { ...server.headers, 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(body) },
      timeout: 5000,
    }, (response) => {
      let text = '';
      response.setEncoding('utf8');
      response.on('data', (chunk) => { text += chunk; });
      response.on('end', () => {
        try { resolve(JSON.parse(text).result); } catch (error) { reject(error); }
      });
    });
    request.on('error', reject);
    request.end(body);
  });
}

(async () => {
  const config = JSON.parse(process.env.OPENCODE_CONFIG_CONTENT);
  const report = {
    arguments: process.argv.slice(2),
    rules: config.agents.tinycast.permissions,
    prompt: fs.readFileSync(0, 'utf8'),
  };
  if (config.mcp) {
    const server = Object.values(config.mcp.servers)[0];
    report.tools = (await rpc(server, 'tools/list', {})).tools.map((tool) => tool.name);
    report.result = await rpc(server, 'tools/call', { name: report.tools[0], arguments: { text: 'through CLI' } });
  }
  fs.writeFileSync(process.env.TC_OPENCODE_STUB_REPORT, JSON.stringify(report));
  console.log(JSON.stringify({ type: 'text', part: { text: 'Complete' } }));
})().catch((error) => {
  console.error(String(error));
  process.exit(1);
});
