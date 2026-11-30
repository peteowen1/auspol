// Make a square MP4 (and a PNG of its last frame) of the Vic 2026 map going from one set of seat
// winners to another, one seat at a time (Pete, 28 Nov 2026). No ffmpeg: Chrome records the canvas
// in scripts/election-video/video.html. No dependencies (Node 22).
//
//   node scripts/election-video/make-video.mjs --doc <forecast or night json[.gz], path or URL> --out <file.mp4>
//        [--from <json>]   start from another document's favourites instead of the 2022 result
//        [--title ..] [--kicker ..] [--start ..] [--end ..] [--startline ..] [--endnote ..] [--chance 0] [--url ..]
//        [--still <k>]     no video: only the PNG at step k
//
// 2022 -> forecast:  --doc <saved forecast-vic2026.json>
// 2022 -> result:    --doc <last night file> --title "From 2022 to the 2026 result" --end "2026 result" --chance 0
// forecast -> result: add --from <saved forecast> --start "Our forecast" --startline "Our forecast's favourites"
import http from "node:http"
import { spawn } from "node:child_process"
import { readFileSync, writeFileSync, mkdtempSync, rmSync } from "node:fs"
import { gunzipSync } from "node:zlib"
import { tmpdir } from "node:os"
import { join, dirname, resolve } from "node:path"
import { fileURLToPath } from "node:url"

const HERE = dirname(fileURLToPath(import.meta.url)), REPO = "C:/dev/inthegame-blog"
const args = {}
for (let i = 2; i < process.argv.length; i += 2) args[process.argv[i].replace(/^--/, "")] = process.argv[i + 1]
if (!args.doc || !args.out) { console.error("usage: make-video.mjs --doc <json> --out <file.mp4> [--from <json>] [--title ...]"); process.exit(2) }

const load = async src => {
  if (/^https?:/.test(src)) { const r = await fetch(src, { headers: { "User-Agent": "inthegame.blog" } }); if (!r.ok) throw new Error(`${src}: HTTP ${r.status}`); return Buffer.from(await r.arrayBuffer()) }
  const b = readFileSync(src); return src.endsWith(".gz") ? gunzipSync(b) : b
}
const doc = await load(args.doc), from = args.from ? await load(args.from) : null
const topo = await load("https://data.inthegame.blog/auspol/vic2026-districts.topojson")
for (const [n, b] of [["doc", doc], ["from", from]]) if (b) { const d = JSON.parse(b); console.log(`${n}: built ${d.built_at}, ${d.seats.length} seats${d.night ? `, ${d.night.mean_counted_pct}% counted` : ""}`) }

const routes = {
  "/": () => [readFileSync(join(HERE, "video.html")), "text/html"],
  "/core.js": () => [readFileSync(join(REPO, "politics/my-map-core.js")), "text/javascript"],
  "/doc": () => [doc, "application/json"], "/from": () => [from || "null", "application/json"], "/topo": () => [topo, "application/json"],
}
const server = http.createServer((q, r) => {
  const p = q.url.split("?")[0]
  try {
    const hit = routes[p] ? routes[p]() : /^\/fonts\/[\w.-]+\.woff2$/.test(p) ? [readFileSync(join(REPO, p)), "font/woff2"] : null
    if (!hit) { r.writeHead(404); return r.end() }
    r.writeHead(200, { "Content-Type": hit[1] }); r.end(hit[0])
  } catch (e) { r.writeHead(500); r.end(String(e)) }
})
await new Promise(r => server.listen(0, "127.0.0.1", r))
const qs = new URLSearchParams()
for (const k of ["title", "kicker", "start", "end", "startline", "endnote", "chance", "url", "still", "hot", "order"]) if (args[k] != null) qs.set(k, args[k])
if (from) qs.set("from", "doc")
const url = `http://127.0.0.1:${server.address().port}/?${qs}`

const CHROME = process.env.CHROME || "C:/Program Files/Google/Chrome/Application/chrome.exe"
const PORT = 9400 + Math.floor(Math.random() * 90)
const profileDir = mkdtempSync(join(tmpdir(), "itg-video-"))
const chrome = spawn(CHROME, ["--headless=new", `--remote-debugging-port=${PORT}`, `--user-data-dir=${profileDir}`, "--window-size=1100,1200", "--no-first-run", "--no-default-browser-check", "about:blank"], { stdio: "ignore" })
const sleep = ms => new Promise(r => setTimeout(r, ms))
const finish = async code => {
  const exited = chrome.exitCode !== null ? Promise.resolve() : new Promise(r => chrome.once("exit", r))
  chrome.kill(); await Promise.race([exited, sleep(5000)])
  try { rmSync(profileDir, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 }) } catch (e) { console.error(`could not delete ${profileDir}: ${e.message}`) }
  server.close(); process.exit(code)
}
let target
for (let i = 0; i < 50 && !target; i++) { try { target = (await (await fetch(`http://127.0.0.1:${PORT}/json/list`)).json()).find(t => t.type === "page") } catch { } if (!target) await sleep(200) }
if (!target) { console.error("no Chrome page target"); await finish(1) }
const ws = new WebSocket(target.webSocketDebuggerUrl)
await new Promise(r => ws.addEventListener("open", r))
let id = 0; const pending = new Map()
ws.addEventListener("message", e => { const m = JSON.parse(e.data); if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id) } })
const send = (method, params = {}) => new Promise(r => { const i = ++id; pending.set(i, r); ws.send(JSON.stringify({ id: i, method, params })) })
const ev = async js => { const r = await send("Runtime.evaluate", { expression: js, awaitPromise: true, returnByValue: true }); if (r.result?.exceptionDetails) throw new Error(r.result.exceptionDetails.exception?.description || "page exception"); return r.result?.result?.value }
let code = 0
try {
  await send("Page.enable"); await send("Page.navigate", { url })
  const t0 = Date.now()
  for (;;) {
    await sleep(500)
    const s = await ev("JSON.stringify({done:!!window.__videoDone, err:window.__videoError||null})").catch(() => null)
    const st = s ? JSON.parse(s) : {}
    if (st.err) throw new Error("page: " + st.err)
    if (st.done) break
    if (Date.now() - t0 > 180000) throw new Error("timed out after 180 s")
  }
  console.log("steps:", await ev("JSON.stringify(window.__info)"))
  const png = args.out.replace(/\.mp4$/i, "") + ".png"
  writeFileSync(png, Buffer.from((await ev("window.__poster")).split(",")[1], "base64")); console.log("wrote", png)
  if (args.still == null) {
    const n = await ev("window.__video.length"); let b64 = ""
    for (let i = 0; i < n; i += 1 << 20) b64 += await ev(`window.__video.slice(${i}, ${i + (1 << 20)})`)
    writeFileSync(args.out, Buffer.from(b64, "base64"))
    console.log("wrote", args.out, await ev("JSON.stringify(window.__videoMeta)"))
  }
} catch (e) { console.error(String(e.message || e)); code = 1 }
ws.close(); await finish(code)
