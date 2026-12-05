#!/usr/bin/env node
// An extension that misbehaves as the command it is started with says:
//   stale     sends an older render after a newer one, then a request
//   late      copies the reason of `stop` after it, and exits on the reply
//   stubborn  ignores `stop`
//   echo      copies each event it receives, as JSON
//   farewell  renders once more after `stop`, then exits
// Any other command renders once and exits on `stop`.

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

function receive() {
    const header = readExactly(4);
    const body = header && readExactly(header.readUInt32LE());
    return body && JSON.parse(body.toString("utf8"));
}

function send(message) {
    const body = Buffer.from(JSON.stringify(message));
    const header = Buffer.alloc(4);
    header.writeUInt32LE(body.length);
    const frame = Buffer.concat([header, body]);
    let offset = 0;
    while (offset < frame.length) {
        try {
            offset += fs.writeSync(1, frame, offset, frame.length - offset);
        } catch (error) {
            if (error.code === "EAGAIN") { sleep(5); continue; }
            throw error;
        }
    }
}

const render = (revision, markdown, screenToken) =>
    send({ type: "render", revision, screenToken, ui: { type: "detail", markdown, isLoading: false, actions: [] } });
const request = (id, call) => send({ type: "request", id, call });
const confirmation = {
    type: "confirm", title: "Reset?", message: "Reset the counter.", destructiveLabel: "Reset"
};

let mode;
let revision = 1;
for (let message = receive(); message; message = receive()) {
    switch (message.type) {
    case "start":
        mode = message.command;
        if (mode === "stale") {
            render(2, "two");
            render(1, "one");
            request(1, { type: "read-clipboard" });
        } else {
            render(1, "one");
        }
        if (mode === "confirm") {
            request(1, confirmation);
            request(2, { type: "copy", text: "while pending" });
        }
        break;
    case "event":
        if (mode === "echo") {
            const { revision, input } = message;
            request(1, { type: "copy", text: JSON.stringify({ revision, input }) });
        }
        if (mode === "confirm" && message.input.action === "exit") process.exit(0);
        if (mode === "navigation") {
            if (message.input.action === "exit") process.exit(1);
            if (message.input.action === "push") {
                request(revision, {
                    type: "navigate", screen: String(revision), replacing: false, origin: message.screenToken
                });
            }
        }
        break;
    case "screen":
        if (mode === "navigation") {
            render(++revision, message.id, message.token);
            render(revision + 1, "stale screen");
        }
        break;
    case "stop":
        if (mode === "farewell") render(2, "after stop");
        if (mode === "invalidated") {
            render(2, "late private title");
            request(7, { type: "invalidate-menu-bar", command: "meetings" });
            break;
        }
        if (mode === "confirm") {
            request(3, { type: "copy", text: message.reason });
            request(4, confirmation);
            break;
        }
        if (mode === "late") request(7, { type: "copy", text: message.reason });
        else if (mode !== "stubborn") process.exit(0);
        break;
    case "reply":
        if (mode === "confirm") {
            render(++revision, `${message.id}:${message.confirmed ?? message.error?.type ?? "empty"}`);
            if (message.id === 4) process.exit(0);
        }
        if ((mode === "late" || mode === "invalidated") && message.id === 7) process.exit(0);
        break;
    }
}
