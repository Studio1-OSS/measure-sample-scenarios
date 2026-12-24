/**
 * Reproduces the rebuffering without a phone.
 *
 * Runs two simulated viewers against the demo server at the same time, each
 * with its own bandwidth budget, as on two phones:
 *
 * - "1.0.0": fetches the whole match every second, like useLiveMatch in 1.0.0.
 * - "fix": uses the app's ScorePoller and the delta endpoint.
 *
 * Each viewer also runs a simple HLS player: it downloads segments one at a
 * time, starts playing with 4 seconds buffered, stalls when the buffer runs
 * out and resumes with one segment buffered.
 *
 *   SPIKE=always node server/boundary_server.mjs
 *   npx tsx tools/network-sim.ts [seconds] [server]
 */
import { ScorePoller } from '../src/live/scorePoller';
import type { LiveMatch, ScoreDelta } from '../src/api/types';

const seconds = Number(process.argv[2] ?? 90);
const server = process.argv[3] ?? 'http://localhost:8790';
const SEGMENT = 2;

type Result = { rebuffers: number; rebufferSeconds: number; startupSeconds: number | null; segments: number };

async function player(client: string, until: number): Promise<Result> {
  let buffer = 0;
  let playing = false;
  let stalled = false;
  let stallStart = 0;
  const result: Result = { rebuffers: 0, rebufferSeconds: 0, startupSeconds: null, segments: 0 };
  const started = Date.now();
  let last = Date.now();
  const clock = setInterval(() => {
    const now = Date.now();
    const dt = (now - last) / 1000;
    last = now;
    if (playing && !stalled) {
      buffer -= dt;
      if (buffer <= 0) {
        buffer = 0;
        stalled = true;
        stallStart = now;
        result.rebuffers++;
      }
    }
    if (!playing && buffer >= 4) {
      playing = true;
      result.startupSeconds = (now - started) / 1000;
    }
    if (stalled && buffer >= SEGMENT) {
      stalled = false;
      result.rebufferSeconds += (now - stallStart) / 1000;
    }
  }, 50);

  let next = -1;
  while (Date.now() < until) {
    const playlist = await (await fetch(`${server}/hls/final-2026/index.m3u8?client=${client}`)).text();
    const segs = [...playlist.matchAll(/seg-(\d+)\.ts/g)].map((m) => Number(m[1]));
    if (next < 0) next = segs[segs.length - 3]; // start three segments behind live
    if (next < segs[0]) next = segs[0]; // fell out of the window: skip ahead
    const todo = segs.filter((s) => s >= next);
    if (todo.length === 0) {
      await new Promise((r) => setTimeout(r, 1000));
      continue;
    }
    for (const s of todo) {
      if (Date.now() >= until) break;
      await (await fetch(`${server}/hls/final-2026/seg-${s}.ts?client=${client}`)).arrayBuffer();
      buffer += SEGMENT;
      result.segments++;
      next = s + 1;
    }
  }
  clearInterval(clock);
  if (stalled) result.rebufferSeconds += (Date.now() - stallStart) / 1000;
  return result;
}

function oldPolling(client: string, until: number) {
  const timer = setInterval(() => {
    if (Date.now() >= until) return clearInterval(timer);
    fetch(`${server}/matches/final-2026/live`, { headers: { 'x-client-id': client } })
      .then((r) => r.json() as Promise<LiveMatch>)
      .catch(() => {});
  }, 1000);
}

async function newPolling(client: string, until: number) {
  const full = (await (await fetch(`${server}/matches/final-2026/live`, { headers: { 'x-client-id': client } })).json()) as LiveMatch;
  const poller = new ScorePoller(
    async (since) => (await (await fetch(`${server}/matches/final-2026/score?since=${since}`, { headers: { 'x-client-id': client } })).json()) as ScoreDelta,
    () => {},
    () => {},
  );
  poller.start(full.score.seq);
  setTimeout(() => poller.stop(), until - Date.now());
}

async function main() {
  const state = await (await fetch(`${server}/state`)).json();
  console.log(`server: over ${state.overs}, spike ${state.spike}, ${state.kbps} kbps per client. Running ${seconds}s…`);
  const run = Date.now().toString(36);
  const until = Date.now() + seconds * 1000;
  const clients = { '1.0.0': `sim-old-${run}`, fix: `sim-fix-${run}` };
  oldPolling(clients['1.0.0'], until);
  await newPolling(clients.fix, until);
  const [oldResult, fixResult] = await Promise.all([player(clients['1.0.0'], until), player(clients.fix, until)]);
  await new Promise((r) => setTimeout(r, 4000)); // let the last score requests finish
  for (const [name, result] of [['1.0.0', oldResult], ['fix', fixResult]] as const) {
    const stats = await (await fetch(`${server}/stats/${clients[name]}`)).json();
    const scoreKb = Math.round(((stats.bytes.score_full ?? 0) + (stats.bytes.score_delta ?? 0)) / 1024);
    const scoreRequests = (stats.requests.score_full ?? 0) + (stats.requests.score_delta ?? 0);
    console.log(
      `${name.padEnd(6)} rebuffers ${String(result.rebuffers).padStart(2)}, stalled ${result.rebufferSeconds.toFixed(1).padStart(5)}s of ${seconds}s, ` +
        `startup ${result.startupSeconds?.toFixed(1) ?? '-'}s, segments ${result.segments}, ` +
        `score requests ${scoreRequests}, score data ${scoreKb} KB, most score requests at once ${stats.maxInFlightScore}`,
    );
  }
  process.exit(0);
}

main();
