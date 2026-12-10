// Opens a URL in a separate Chrome instance (its own profile) as an app window
// at the top left of the main display, prints the page's console, and exits
// after a WEB_BENCHMARK_RESULT line, a failure or the timeout. Uses the DevTools protocol over
// Node's own WebSocket.
//
//   node tool/web/chrome_run.mjs <url> [--timeout=<s>] [--screenshot=<path> --after=<s>]
import { spawn } from "node:child_process";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const url = process.argv[2];
const option = (name, fallback) =>
  process.argv.find((a) => a.startsWith(`--${name}=`))?.split("=").slice(1).join("=") ?? fallback;
const timeout = Number(option("timeout", "180")) * 1000;
const screenshot = option("screenshot", undefined);
const after = Number(option("after", "20")) * 1000;
const profile = mkdtempSync(join(process.env.TMPDIR ?? tmpdir(), "web-benchmark-chrome-"));
const port = 9300 + Math.floor(Math.random() * 500);

const chrome = spawn(
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
  [
    `--user-data-dir=${profile}`,
    `--remote-debugging-port=${port}`,
    "--no-first-run",
    "--no-default-browser-check",
    "--window-position=0,0",
    "--window-size=1512,950",
    `--app=${url}`,
  ],
  { stdio: "ignore" },
);

async function target() {
  for (let i = 0; i < 100; ++i) {
    try {
      const list = await (await fetch(`http://127.0.0.1:${port}/json/list`)).json();
      const page = list.find((t) => t.type === "page");
      if (page) return page.webSocketDebuggerUrl;
    } catch {}
    await new Promise((r) => setTimeout(r, 200));
  }
  throw new Error("no DevTools target");
}

const socket = new WebSocket(await target());
await new Promise((r) => socket.addEventListener("open", r, { once: true }));
let id = 0;
const pending = new Map();
const send = (method, params = {}) =>
  new Promise((resolve) => {
    pending.set(++id, resolve);
    socket.send(JSON.stringify({ id, method, params }));
  });

let finish;
const finished = new Promise((r) => (finish = r));
socket.addEventListener("message", ({ data }) => {
  const message = JSON.parse(data);
  if (message.id !== undefined) {
    pending.get(message.id)?.(message.result);
    pending.delete(message.id);
  } else if (message.method === "Runtime.consoleAPICalled") {
    const text = message.params.args.map((a) => a.value ?? a.description ?? "").join(" ");
    console.log(text);
    if (text.startsWith("WEB_BENCHMARK_RESULT") || text.startsWith("web benchmark: failed")) finish();
  } else if (message.method === "Runtime.exceptionThrown") {
    console.log("EXCEPTION", JSON.stringify(message.params.exceptionDetails).slice(0, 2000));
  } else if (message.method === "Log.entryAdded") {
    console.log(`LOG ${message.params.entry.level}: ${message.params.entry.text}`);
  }
});
await send("Runtime.enable");
await send("Log.enable");
await send("Page.enable");
await send("Page.reload");

if (screenshot !== undefined) {
  setTimeout(async () => {
    const shot = await send("Page.captureScreenshot", { format: "png" });
    writeFileSync(screenshot, Buffer.from(shot.data, "base64"));
    console.log(`screenshot ${screenshot}`);
    finish();
  }, after);
}
setTimeout(() => {
  console.log("TIMEOUT");
  finish();
}, timeout);
await finished;
socket.close();
chrome.kill();
process.exit(0);
