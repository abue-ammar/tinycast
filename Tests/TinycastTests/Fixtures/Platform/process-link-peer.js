#!/usr/bin/env node
// The child half of a ProcessLink: it echoes each frame back and exits on `{"text":"quit"}` or
// when its input ends.

import fs from "node:fs";

const sleep = (ms) => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);

// `null` once the input ends before `count` bytes arrive.
function readExactly(count) {
    const buffer = Buffer.alloc(count);
    let offset = 0;
    while (offset < count) {
        let read = 0;
        try {
            read = fs.readSync(0, buffer, offset, count - offset, null);
        } catch (error) {
            if (error.code === "EAGAIN") { sleep(5); continue; }
            if (error.code === "EOF") return null;
            throw error;
        }
        if (read === 0) return null;
        offset += read;
    }
    return buffer;
}

function writeAll(buffer) {
    let offset = 0;
    while (offset < buffer.length) {
        try {
            offset += fs.writeSync(1, buffer, offset, buffer.length - offset);
        } catch (error) {
            if (error.code === "EAGAIN") { sleep(5); continue; }
            throw error;
        }
    }
}

for (;;) {
    const header = readExactly(4);
    if (!header) break;
    const body = readExactly(header.readUInt32LE());
    if (!body) break;
    if (JSON.parse(body.toString("utf8")).text === "quit") break;
    writeAll(Buffer.concat([header, body]));
}
