// Mock backend for Boundary: a live T20 final with score APIs and a live HLS
// stream. Node 18+, no dependencies.
//
//   ./server/make-stream.sh            # once: generates the video segments (needs ffmpeg)
//   node server/boundary_server.mjs    # http://localhost:8790
//
// The match is replayed in real time from START_OVER of the chase, one ball
// every BALL_SECONDS. From SPIKE_FROM_OVER the "whole country is watching":
// the full score API slows down, and each client's bandwidth drops to
// SPIKE_KBPS, shared between score requests and video segments, like a phone
// on a crowded cell. After the last ball the result stays up for 60 seconds,
// then the replay starts again.
//
// Every request logs its W3C traceparent header. GET /stats/:clientId shows
// what one client downloaded, which the demo uses to compare app versions.

import { createServer } from 'node:http';
import { readFileSync, existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { buildMatch, phaseOf, scorecard, TEAMS } from './match.mjs';

const PORT = Number(process.env.PORT ?? 8790);
const BALL_SECONDS = Number(process.env.BALL_SECONDS ?? 8);
const START_OVER = Number(process.env.START_OVER ?? 16);
const SPIKE_FROM_OVER = Number(process.env.SPIKE_FROM_OVER ?? 17);
const SPIKE = process.env.SPIKE ?? 'auto'; // auto | always | never
const NORMAL_KBPS = Number(process.env.NORMAL_KBPS ?? 8000);
const SPIKE_KBPS = Number(process.env.SPIKE_KBPS ?? 1600);
const LOG_VIDEO = process.env.LOG_VIDEO === '1'; // also log playlist and segment requests
const SEGMENT_SECONDS = 2;
const WINDOW = 6; // segments in the live playlist

const here = dirname(fileURLToPath(import.meta.url));
const streamDir = join(here, 'stream');
const segmentFiles = [];
for (let i = 0; existsSync(join(streamDir, `seg-${String(i).padStart(3, '0')}.ts`)); i++) {
  segmentFiles.push(readFileSync(join(streamDir, `seg-${String(i).padStart(3, '0')}.ts`)));
}

const match = buildMatch();
const chaseBalls = match.balls.filter((b) => b.innings === 2);
const firstInningsCount = match.balls.length - chaseBalls.length;
let startedAt = Date.now();
const bootedAt = startedAt;

// ---------------------------------------------------------------- match clock

function liveState(now = Date.now()) {
  const elapsed = Math.floor((now - startedAt) / 1000 / BALL_SECONDS);
  const startIndex = START_OVER * 6;
  const index = Math.min(startIndex + elapsed, chaseBalls.length - 1);
  const finished = startIndex + elapsed >= chaseBalls.length - 1;
  if (finished) {
    const finishedFor = (now - startedAt) / 1000 - (chaseBalls.length - 1 - startIndex) * BALL_SECONDS;
    if (finishedFor > 60) { startedAt = now; return liveState(now); }
  }
  const current = chaseBalls[index];
  const visible = match.balls.slice(0, firstInningsCount + index + 1);
  const over = current.over;
  const spike = SPIKE === 'always' || (SPIKE === 'auto' && over >= SPIKE_FROM_OVER && !finished);
  return { visible, current, finished, phase: finished ? 'result' : phaseOf(over), spike };
}

function summary(state) {
  const { current, finished } = state;
  const bowled = current.over * 6 + current.ball;
  const need = match.target - current.total.runs;
  return {
    seq: current.seq,
    batting: TEAMS.MUM.code,
    total: current.total,
    overs: `${current.ball === 6 ? current.over + 1 : current.over}.${current.ball === 6 ? 0 : current.ball}`,
    target: match.target,
    need: Math.max(0, need),
    ballsLeft: 120 - bowled,
    requiredRate: need > 0 ? Math.round((need / Math.max(1, 120 - bowled)) * 60) / 10 : 0,
    winProbability: current.winProbability,
    phase: state.phase,
    result: finished ? `${TEAMS.MUM.name} won by ${10 - current.total.wickets} wickets off the last ball` : null,
  };
}

// --------------------------------------------------------- bandwidth shaping

// Every client has one pipe. Responses send 16 KB chunks, and each chunk waits
// for its turn on that client's pipe, so concurrent responses share it.
const pipes = new Map();
const stats = new Map();

// The app sends its id as a header on API calls and as ?client= on the
// stream URL, because the video player fetches segments without app headers.
function clientOf(req) {
  const fromQuery = new URL(req.url, 'http://x').searchParams.get('client');
  return String(req.headers['x-client-id'] ?? fromQuery ?? req.socket.remoteAddress ?? 'unknown');
}

function statsFor(client) {
  if (!stats.has(client)) stats.set(client, { requests: {}, bytes: {}, inFlightScore: 0, maxInFlightScore: 0 });
  return stats.get(client);
}

async function sendThrottled(res, client, kind, status, headers, body) {
  const buf = Buffer.isBuffer(body) ? body : Buffer.from(body);
  const s = statsFor(client);
  s.requests[kind] = (s.requests[kind] ?? 0) + 1;
  s.bytes[kind] = (s.bytes[kind] ?? 0) + buf.length;
  res.writeHead(status, { ...headers, 'content-length': buf.length, 'cache-control': 'no-store', 'access-control-allow-origin': '*' });
  const kbps = liveState().spike ? SPIKE_KBPS : NORMAL_KBPS;
  const bytesPerMs = (kbps * 1000) / 8 / 1000;
  const pipe = pipes.get(client) ?? { freeAt: 0 };
  pipes.set(client, pipe);
  for (let off = 0; off < buf.length; off += 16384) {
    const chunk = buf.subarray(off, off + 16384);
    const now = Date.now();
    const start = Math.max(now, pipe.freeAt);
    pipe.freeAt = start + chunk.length / bytesPerMs;
    const wait = pipe.freeAt - now;
    if (wait > 1) await new Promise((r) => setTimeout(r, wait));
    if (res.destroyed) return;
    res.write(chunk);
  }
  res.end();
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const jitter = (lo, hi) => lo + Math.random() * (hi - lo);

// ------------------------------------------------------------------- routes

const upcoming = [
  { id: 'q1-2027', title: 'Season opener', teams: ['DEL', 'KOL'], startsAt: '2027-03-21T14:00:00Z', status: 'upcoming' },
  { id: 'q2-2027', title: 'Match 2', teams: ['CHE', 'HYD'], startsAt: '2027-03-22T14:00:00Z', status: 'upcoming' },
  { id: 'q3-2027', title: 'Match 3', teams: ['BLR', 'MUM'], startsAt: '2027-03-23T14:00:00Z', status: 'upcoming' },
];

function matchInfo(req) {
  return {
    id: match.id,
    title: match.title,
    venue: match.venue,
    status: 'live',
    teams: [
      { code: TEAMS.BLR.code, name: TEAMS.BLR.name, color: TEAMS.BLR.color },
      { code: TEAMS.MUM.code, name: TEAMS.MUM.name, color: TEAMS.MUM.color },
    ],
    streamUrl: `http://${req.headers.host}/hls/${match.id}/index.m3u8`,
  };
}

const routes = [
  ['GET', /^\/matches$/, async (req, res, client) => {
    const live = { ...matchInfo(req), score: summary(liveState()) };
    return sendThrottled(res, client, 'catalog', 200, { 'content-type': 'application/json' }, JSON.stringify({ live: [live], upcoming }));
  }],

  ['GET', /^\/matches\/([\w-]+)$/, async (req, res, client) => {
    return sendThrottled(res, client, 'catalog', 200, { 'content-type': 'application/json' }, JSON.stringify(matchInfo(req)));
  }],

  // Everything about the match in one response: what Boundary 1.0.0 polls
  // every second. It grows with every ball.
  ['GET', /^\/matches\/([\w-]+)\/live$/, async (req, res, client) => {
    const state = liveState();
    const s = statsFor(client);
    s.inFlightScore++; s.maxInFlightScore = Math.max(s.maxInFlightScore, s.inFlightScore);
    try {
      // Building this is expensive, and in a spike everyone asks at once.
      await sleep(state.spike ? jitter(1500, 3500) : jitter(120, 250));
      const body = {
        ...matchInfo(req),
        score: summary(state),
        scorecards: [scorecard(match, 1, state.visible), scorecard(match, 2, state.visible)],
        commentary: [...state.visible].reverse(),
        winProbabilityHistory: state.visible.filter((b) => b.innings === 2).map((b) => ({ seq: b.seq, value: b.winProbability })),
        squads: [TEAMS.BLR, TEAMS.MUM].map((t) => ({ code: t.code, players: t.players.map((p, i) => ({ name: p, role: i < 6 ? 'batter' : 'bowler', image: `https://images.example.com/players/${t.code}/${i}.jpg` })) })),
      };
      await sendThrottled(res, client, 'score_full', 200, { 'content-type': 'application/json' }, JSON.stringify(body));
    } finally {
      s.inFlightScore--;
    }
  }],

  // Only what changed since `since`, plus a hint for when to ask again.
  ['GET', /^\/matches\/([\w-]+)\/score$/, async (req, res, client) => {
    const state = liveState();
    const since = Number(new URL(req.url, 'http://x').searchParams.get('since') ?? 0);
    const s = statsFor(client);
    s.inFlightScore++; s.maxInFlightScore = Math.max(s.maxInFlightScore, s.inFlightScore);
    try {
      await sleep(state.spike ? jitter(150, 300) : jitter(40, 80));
      const balls = state.visible.filter((b) => b.seq > since).slice(-36);
      const body = { score: summary(state), balls, pollAfterMs: state.spike ? 3000 : 2000 };
      await sendThrottled(res, client, 'score_delta', 200, { 'content-type': 'application/json' }, JSON.stringify(body));
    } finally {
      s.inFlightScore--;
    }
  }],

  // A live HLS playlist: a sliding window over the looping segments.
  ['GET', /^\/hls\/([\w-]+)\/index\.m3u8$/, async (req, res, client) => {
    const id = new URL(req.url, 'http://x').searchParams.get('client');
    const query = id ? `?client=${encodeURIComponent(id)}` : '';
    if (segmentFiles.length === 0) return sendThrottled(res, client, 'playlist', 503, { 'content-type': 'text/plain' }, 'Run server/make-stream.sh first.');
    const now = Date.now();
    const head = Math.floor(now / 1000 / SEGMENT_SECONDS);
    const first = head - WINDOW + 1;
    const lines = ['#EXTM3U', '#EXT-X-VERSION:3', `#EXT-X-TARGETDURATION:${SEGMENT_SECONDS}`, `#EXT-X-MEDIA-SEQUENCE:${first}`, `#EXT-X-DISCONTINUITY-SEQUENCE:${Math.floor(first / segmentFiles.length)}`];
    for (let k = first; k <= head; k++) {
      if (k % segmentFiles.length === 0 && k !== first) lines.push('#EXT-X-DISCONTINUITY');
      lines.push(`#EXT-X-PROGRAM-DATE-TIME:${new Date(k * SEGMENT_SECONDS * 1000).toISOString()}`);
      lines.push(`#EXTINF:${SEGMENT_SECONDS.toFixed(3)},`, `seg-${k}.ts${query}`);
    }
    return sendThrottled(res, client, 'playlist', 200, { 'content-type': 'application/vnd.apple.mpegurl' }, lines.join('\n') + '\n');
  }],

  ['GET', /^\/hls\/([\w-]+)\/seg-(\d+)\.ts$/, async (_req, res, client, [, k]) => {
    const file = segmentFiles[Number(k) % segmentFiles.length];
    if (!file) return sendThrottled(res, client, 'segment', 404, { 'content-type': 'text/plain' }, 'no such segment');
    return sendThrottled(res, client, 'segment', 200, { 'content-type': 'video/mp2t' }, file);
  }],

  ['GET', /^\/stats\/([\w.:-]+)$/, async (_req, res, _client, [id]) => {
    res.writeHead(200, { 'content-type': 'application/json', 'access-control-allow-origin': '*' });
    res.end(JSON.stringify(stats.get(id) ?? null));
  }],

  ['GET', /^\/state$/, async (_req, res) => {
    const state = liveState();
    res.writeHead(200, { 'content-type': 'application/json', 'access-control-allow-origin': '*' });
    res.end(JSON.stringify({ ...summary(state), spike: state.spike, kbps: state.spike ? SPIKE_KBPS : NORMAL_KBPS }));
  }],

  ['POST', /^\/reset$/, async (_req, res) => {
    startedAt = Date.now();
    stats.clear();
    pipes.clear();
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end('{"ok":true}');
  }],
];

createServer(async (req, res) => {
  const started = Date.now();
  const path = new URL(req.url, 'http://x').pathname;
  if (req.method === 'OPTIONS') {
    res.writeHead(204, { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*' });
    return res.end();
  }
  const route = routes.find(([m, re]) => m === req.method && re.test(path));
  const client = clientOf(req);
  try {
    if (!route) {
      res.writeHead(404, { 'content-type': 'application/json' });
      res.end('{"error":"not found"}');
    } else {
      await route[2](req, res, client, path.match(route[1]).slice(1));
    }
  } catch (err) {
    if (!res.headersSent) res.writeHead(500, { 'content-type': 'application/json' });
    res.end(JSON.stringify({ error: String(err) }));
  }
  if (LOG_VIDEO || (!path.endsWith('.ts') && !path.endsWith('.m3u8'))) {
    console.log(`${req.method} ${path} ${res.statusCode} ${Date.now() - started}ms client=${client} traceparent=${req.headers.traceparent ?? '-'} at=${((Date.now() - bootedAt) / 1000).toFixed(1)}s`);
  }
}).listen(PORT, () => {
  console.log(`boundary server on :${PORT}: chase replays from over ${START_OVER}, a ball every ${BALL_SECONDS}s, spike from over ${SPIKE_FROM_OVER}`);
  if (segmentFiles.length === 0) console.log('No video segments. Run server/make-stream.sh first.');
});
