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
let latePage;
let pendingAction;
let childToken;
let lateReset;
let retried = false;
let requestID = 20;
let previewItems = ["a", "b", "c"];
let oldPreview;
let pendingSubmit;
const imageLoads = new Map();
const isPaged = () => mode.includes("paged-");
const isPreview = () => mode.startsWith("preview-");
const isFiltered = () => mode.startsWith("filtered-");
const filterOptions = [
    { id: "personal", title: "Local" }, { id: "work", title: "Local" },
    { id: "empty", title: "Empty" }, { id: "denied", title: "Restricted" }
];
const filter = { title: "Profile", groups: [{ options: filterOptions }] };
const groupedFilter = { title: filter.title, groups: [
    { title: "Personal", options: [filterOptions[0]] },
    { title: "Work", options: [
        { ...filterOptions[1], subtitle: "Assigned bookmarks", image: { type: "symbol", name: "briefcase" } },
        ...filterOptions.slice(2)
    ] }
] };
const toastIDs = ["33333333-2222-3333-4444-555555555555", "44444444-2222-3333-4444-555555555555"];
const toast = (message, style, action) => ({ message, style, action });
const collection = (items = [], grid = mode.endsWith("grid")) => grid
    ? {
        type: "grid", columns: 4, isLoading: false, handlesSearch: false,
        sections: [{ subtitle: items[0], items: items.map(id => ({
            id, title: id, image: { type: "symbol", name: "photo" }, actions: []
        })) }]
    }
    : {
        type: "list", isLoading: false, handlesSearch: false,
        sections: [{ subtitle: items[0], items: items.map(id => ({ id, title: id, actions: [] })) }]
    };
const renderCollection = (screenToken) =>
    send({
        type: "render", revision, screenToken,
        ui: {
            ...collection(), usesPagination: true,
            searchPlaceholder: revision > 1 ? "Search · 1 marked" : undefined,
            layout: mode.endsWith("grid") ? { aspectRatio: 1.5, contentMode: "fill", inset: 6 } : undefined,
            controls: mode === "filtered-saved-paged-grid" ? { initialFilterID: "work" } : undefined,
            filter: isFiltered() ? (mode.endsWith("grid") ? groupedFilter : filter) : undefined
        }
    });
const report = (text) => request(requestID++, { type: "copy", text });

function renderLayout(grid) {
    const ui = collection(grid ? ["b", "a"] : ["a", "b"], grid);
    const action = grid ? { id: "list", title: "Switch to List" } : { id: "grid", title: "Switch to Grid" };
    for (const item of ui.sections[0].items) item.actions = [action];
    send({ type: "render", revision, ui: { ...ui, handlesSearch: true } });
}

function renderForm(title = "") {
    send({
        type: "render", revision, ui: {
            type: "form",
            fields: [
                { id: "title", title: "Title", type: "text", value: title },
                { id: "team", title: "Team", type: "dropdown", value: "first", options: [
                    { value: "first", title: "Product" }, { value: "second", title: "Product" }
                ] },
                { id: "day", title: "Day", type: "date", value: "2026-03-08" },
                { id: "time", title: "Time", type: "time", value: "01:30" }
            ],
            actions: [{ id: "save", title: "Save" }]
        }
    });
}

function handleForm(event) {
    const { type, action } = event.input;
    if (type === "submit") {
        pendingSubmit = event.actionToken;
        ++revision;
        renderForm("Suggested title");
        send({ type: "form-submission", id: pendingSubmit, screenToken: "11111111-2222-3333-4444-555555555555" });
        report(JSON.stringify(event.input.values));
    } else if (pendingSubmit) {
        let rejection;
        if (action === "invalid") rejection = { fieldErrors: { title: "Enter a title." } };
        if (action === "offline") rejection = { fieldErrors: {} };
        if (action === "saved") {
            ++revision;
            renderForm();
        }
        send({ type: "form-submission", id: pendingSubmit, rejection });
        pendingSubmit = undefined;
        report(action);
    }
}

function renderPreviewList() {
    const ui = collection(isPaged() ? [] : previewItems);
    send({ type: "render", revision, ui: { ...ui, usesPagination: isPaged(), showsPreview: true } });
}

function preview(event, markdown) {
    const { id, itemID, query, filterID } = event.input;
    send({
        type: "preview", screenToken: event.screenToken, request: { id, itemID, query, filterID },
        detail: {
            markdown, isLoading: false, actions: [{ id: "inspect", title: "Inspect" }],
            metadata: [{ label: "Item", value: itemID }],
            quickLook: mode === "preview-quick-look" ? { selection: itemID } : undefined
        }
    });
}

function handlePreview(event) {
    const { type, action, itemID, query } = event.input;
    if (type === "load-preview" && itemID) {
        if (mode === "preview-retry") {
            const { id, itemID, query, filterID } = event.input;
            const request = { id, itemID, query, filterID };
            const reply = { type: "preview", screenToken: event.screenToken, request };
            if (itemID === "a" && oldPreview === undefined) {
                send({ ...reply, failed: true });
                oldPreview = null;
            } else if (itemID === "a" && oldPreview === null) {
                oldPreview = event;
            } else {
                if (oldPreview) preview(oldPreview, "obsolete");
                oldPreview = false;
                if (itemID === "b") send(reply);
                else preview(event, `${itemID}:${query}`);
            }
            report(JSON.stringify(request));
            return;
        }
        if (itemID === "a") {
            oldPreview = event;
        } else {
            preview(event, `${itemID}:${query}`);
            if (oldPreview) preview(oldPreview, "obsolete");
            oldPreview = event;
        }
        report(`preview:${itemID}:${query}`);
    } else if (type === "preview-action") {
        report(`action:${itemID}:${query}`);
    } else if (type === "load-page") {
        page(event, previewItems.filter(id => id.includes(query)));
    } else if (action === "reorder" || action === "remove") {
        previewItems = action === "reorder" ? ["b", "c", "a"] : ["c", "a"];
        ++revision;
        renderPreviewList();
        report(action);
    }
}

function page(event, items, nextCursor, emptyState) {
    const { query, filterID, generation, cursor, retryID } = event.input;
    const ui = items && collection(items);
    if (ui && (mode === "paged-list" || mode === "paged-grid")) {
        for (const item of ui.sections[0].items) {
            item.actions = [{ id: "mark-" + item.id, title: "Mark" }];
        }
    }
    send({
        type: "page", screenToken: event.screenToken, request: { query, filterID, generation, cursor, retryID },
        page: ui ? { ui: { ...ui, emptyState }, nextCursor } : undefined
    });
}

function handleRecovery(event) {
    const { type, query, cursor, retryID } = event.input;
    if (type !== "load-page") return;
    if (!cursor && query !== "offline") {
        page(event, ["first", "second"], "tail");
    } else if (!retryID) {
        latePage = event;
        page(event);
    } else {
        page(latePage, ["obsolete"]);
        page(event, [cursor ? "third" : "recovered"]);
    }
    report(`${query}:${cursor ?? "first"}:${retryID ? "retry" : "load"}`);
}

function handleToast(event) {
    const [first, second] = toastIDs;
    const { action } = event.input;
    if (action === "keep") {
        request(3, { type: "update-toast", id: first, toast: toast("Importing 50%…", "progress", "Cancel") });
    } else if (action === "change") {
        request(4, { type: "update-toast", id: first, toast: toast("Import failed", "failure", "Retry") });
        request(5, { type: "wait-for-toast-action", id: first });
    } else if (action === "late") {
        request(6, { type: "wait-for-toast-action", id: first });
        request(7, { type: "update-toast", id: first, toast: toast("Imported", "success") });
    } else if (action === "again" || action === "early") {
        request(8, { type: "show-toast", id: second, toast: toast("Retrying…", "progress", "Cancel") });
        if (action === "again") request(9, { type: "wait-for-toast-action", id: second });
    } else if (action === "collect") {
        request(9, { type: "wait-for-toast-action", id: second });
        request(10, { type: "wait-for-toast-action", id: second });
    }
}

function renderControlled(items, controls) {
    send({ type: "render", revision, ui: { ...collection(items), handlesSearch: true, controls } });
}

function renderSavedFilter(options) {
    send({
        type: "render", revision, ui: {
            ...collection(), handlesSearch: true, filter: { ...filter, groups: [{ options }] },
            controls: { initialFilterID: "work" }
        }
    });
}

function handleFiltered(event) {
    const { type, action, query, filterID, cursor } = event.input;
    if (action === "retry") {
        report("retry");
        retried = true;
        ++revision;
        renderCollection(event.screenToken);
    } else if (action === "push") {
        request(requestID++, { type: "navigate", screen: "preview", replacing: false, origin: event.screenToken });
    } else if (action === "reset-late") {
        lateReset = event.actionToken;
    }
    if (type !== "load-page") return;

    if (query === "endless") {
        const index = Number(cursor ?? 0);
        page(event, [String(index)], String(index + 1));
    } else if (filterID === "personal" && cursor) {
        latePage = event;
    } else if (filterID === "personal") {
        page(event, ["personal"], "tail");
    } else if (filterID === "empty") {
        page(event, [], undefined, { kind: "no-data", title: "No Bookmarks" });
    } else if (filterID === "denied") {
        page(event, [], undefined, { kind: "permission-denied", title: "Profile Access Required" });
    } else if (query === "missing") {
        page(event, [], undefined, { kind: "no-matches", title: "No Matching Bookmarks" });
    } else if (!retried) {
        page(event, [], undefined, {
            kind: "failure", title: "Profile Could Not Load", action: { id: "retry", title: "Try Again" }
        });
        if (latePage) page(latePage, ["obsolete"], "obsolete-cursor");
        latePage = undefined;
        if (lateReset) request(requestID++, { type: "clear-query", action: lateReset });
        lateReset = undefined;
    } else {
        page(event, cursor ? ["work-next"] : ["work"], cursor ? undefined : "tail");
    }
    report(`load:${filterID}:${query}:${cursor ?? "first"}`);
}

for (let message = receive(); message; message = receive()) {
    switch (message.type) {
    case "start":
        mode = message.command;
        if (mode === "stale") {
            render(2, "two");
            render(1, "one");
            request(1, { type: "read-clipboard" });
        } else if (mode === "oversized-widget" || mode === "duplicate-widget") {
            const row = {id: "one", title: "First"};
            const rows = mode === "oversized-widget" ? Array(13).fill(row) : [row, row];
            send({type: "finish", widget: {rows}});
            process.exit(0);
        } else if (mode === "finish") {
            send({ type: "finish", hud: "Finished" });
        } else if (mode === "background-return") {
            request(1, { type: "return-to-launcher", action: crypto.randomUUID(), clearQuery: true });
        } else if (mode.startsWith("replacement-paged-")) {
            render(1, "detail");
        } else if (isPreview()) {
            renderPreviewList();
        } else if (mode === "plain-list") {
            send({ type: "render", revision, ui: collection(previewItems) });
        } else if (mode === "controlled-list") {
            renderControlled(["a", "b"], { searchText: "seed", selectedItemID: "b" });
        } else if (mode === "saved-filter" || mode === "missing-filter") {
            renderSavedFilter(mode === "saved-filter" ? filterOptions : filterOptions.slice(0, 1));
        } else if (mode === "layout-switch") {
            renderLayout(false);
        } else if (mode === "recoverable-form" || mode === "return-form") {
            renderForm();
        } else if (mode === "toast") {
            render(1, "one");
            request(1, { type: "show-toast", id: toastIDs[0], toast: toast("Importing…", "progress", "Cancel") });
            request(2, { type: "wait-for-toast-action", id: toastIDs[0] });
        } else if (isPaged()) {
            renderCollection();
        } else {
            render(1, "one");
        }
        if (mode === "confirm") {
            request(1, confirmation);
            request(2, { type: "copy", text: "while pending" });
        }
        break;
    case "event":
        if (mode === "action-failure") {
            send({ type: "action-failure", screenToken: message.screenToken });
            render(++revision, "late action", message.screenToken);
        }
        if (mode === "echo") {
            const { revision, input } = message;
            report(JSON.stringify({ revision, input }));
        }
        if (mode === "confirm" && message.input.action === "exit") process.exit(0);
        if (mode === "navigation" || mode === "return-form") {
            if (message.input.action === "exit") process.exit(1);
            if (message.input.action === "return" || message.input.action === "save") {
                request(requestID++, {
                    type: "return-to-launcher", action: message.actionToken, clearQuery: message.input.type === "submit"
                });
            }
            if (message.input.action === "push") {
                request(revision, {
                    type: "navigate", screen: String(revision), replacing: false, origin: message.screenToken
                });
            }
        }
        if (mode.startsWith("replacement-paged-")) {
            if (message.input.type === "action") {
                pendingAction = message.actionToken;
                ++revision;
                renderCollection();
            } else if (message.input.type === "load-page") {
                page(message, ["replacement"]);
                request(requestID++, { type: "return-to-launcher", action: pendingAction, clearQuery: false });
            }
        } else if (mode === "menu-open-with") {
            request(1, { type: "file-operation", operation: "open-with", file: { selection: "input" } });
        } else if (isPreview()) {
            handlePreview(message);
        } else if (mode === "recoverable-form") {
            handleForm(message);
        } else if (mode === "toast") {
            handleToast(message);
        } else if (mode === "menu-toast" && message.input.action === "save") {
            request(1, { type: "show-toast", id: toastIDs[0], toast: toast("Saved", "success") });
        } else if (mode === "plain-list" && (message.input.type === "load-preview" || message.input.action)) {
            report(message.input.type);
        } else if (mode === "controlled-list") {
            const { type, text, action } = message.input;
            if (type === "search") report(text);
            if (action === "refresh") {
                ++revision;
                renderControlled(["c", "d"], { searchText: "seed", selectedItemID: "b" });
            } else if (action === "request") {
                ++revision;
                renderControlled(["c", "d"], { searchText: "preset", selectedItemID: "c" });
            }
        } else if (mode === "saved-filter" || mode === "missing-filter") {
            const { type, filterID, action } = message.input;
            if (type === "search") report(filterID);
            if (action === "remove" || action === "restore") {
                ++revision;
                renderSavedFilter(action === "remove" ? filterOptions.slice(0, 2) : filterOptions);
            }
            if (action === "barrier") report(action);
        } else if (mode === "layout-switch") {
            const { action } = message.input;
            if (action === "list" || action === "grid") {
                ++revision;
                renderLayout(action === "grid");
            }
        } else if (mode === "grid-images") {
            const { type, id, key, action } = message.input;
            if (type === "load-image" && key) {
                imageLoads.set(key, id);
                report(`load:${key}`);
            } else if (type === "load-image") {
                for (const [key, pending] of imageLoads) {
                    if (pending === id) report(`cancel:${key}`);
                }
            } else if (action === "barrier") {
                report(action);
            } else if (imageLoads.has(action)) {
                send({ type: "image", id: imageLoads.get(action), path: "retired.png" });
                imageLoads.delete(action);
            }
        } else if (isFiltered()) {
            handleFiltered(message);
        } else if (mode.startsWith("recovery-")) {
            handleRecovery(message);
        } else if (isPaged()) {
            const { type, action, query, cursor } = message.input;
            if (action === "reset") {
                request(requestID++, { type: "clear-query", action: message.actionToken });
            } else if (action?.startsWith("mark-")) {
                report(action);
                ++revision;
                renderCollection(message.screenToken);
            } else if (action === "push") {
                request(requestID++, { type: "navigate", screen: "preview", replacing: false, origin: message.screenToken });
            } else if (type === "load-page") {
                if (query === "old" && !cursor) page(message, ["old-1", "old-2"], "tail");
                else if (query === "old" || query === "closing") latePage = message;
                else if (!cursor) {
                    page(message, ["new-1", "new-2"], "tail");
                    if (latePage) {
                        report(`retained:${message.retainedPageGeneration?.toLowerCase() ?? "none"}`);
                        page(latePage, ["obsolete"], "obsolete-cursor");
                        latePage = undefined;
                    }
                } else if (cursor === "tail") page(message, ["new-2", "new-3"], "end");
                else if (cursor === "end") page(message, []);
                report(`load:${query}:${cursor ?? "first"}`);
            }
        }
        break;
    case "screen":
        if (mode === "screen-launch") {
            if (message.id) childToken = message.token;
            else {
                const launch = { type: "launch", command: "search", background: false };
                request(1, { ...launch, origin: childToken });
                request(2, { ...launch, origin: message.token });
            }
            render(++revision, message.id ?? "root", message.token);
        }
        if (mode === "action-failure") {
            send({ type: "action-failure" });
            send({ type: "action-failure", screenToken: message.token });
            render(++revision, message.id, message.token);
        }
        if (mode === "navigation") {
            render(++revision, message.id ?? "root", message.token);
            render(revision + 1, "stale screen");
        }
        if (isPaged()) {
            ++revision;
            if (message.id) render(revision, message.id, message.token);
            else {
                if (mode === "filtered-saved-paged-grid") {
                    const ui = { ...collection(), isLoading: true };
                    send({ type: "render", revision, screenToken: message.token, ui });
                    ++revision;
                }
                renderCollection(message.token);
            }
        }
        break;
    case "stop":
        if (mode === "menu-toast" || mode === "menu-open-with") break;
        if (mode === "late-launch") {
            request(7, { type: "launch", command: "search", arguments: { query: "late" }, background: false });
            break;
        }
        if (isPaged() && latePage) page(latePage, ["stopped"]);
        if (mode === "late-widget") send({type: "finish", widget: {rows: [{id: "late", title: "Late"}]}});
        if (mode === "farewell") render(2, "after stop");
        if (mode === "invalidated") {
            render(2, "late private title");
            request(7, { type: "invalidate-menu-bar", command: "meetings" });
            break;
        }
        if (mode === "revoke") {
            request(7, { type: "hud", text: message.reason });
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
        if (mode === "background-return") render(1, message.error?.type ?? "accepted");
        if (mode === "late-launch" && message.id === 7) {
            render(2, message.error?.type ?? "accepted");
            process.exit(0);
        }
        if ((mode === "menu-toast" || mode === "menu-open-with") && message.id === 1) {
            render(++revision, String(message.confirmed));
            process.exit(0);
        }
        if (mode === "toast" && message.id < 20) {
            report(`${message.id}:${message.confirmed ?? message.error?.type ?? "empty"}`);
        }
        if (mode === "confirm") {
            render(++revision, `${message.id}:${message.confirmed ?? message.error?.type ?? "empty"}`);
            if (message.id === 4) process.exit(0);
        }
        if ((mode === "late" || mode === "invalidated" || mode === "revoke") && message.id === 7) process.exit(0);
        break;
    }
}
