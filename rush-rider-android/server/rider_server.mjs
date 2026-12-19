// Mock backend for Rush Rider, the delivery-partner app. Node 18+, no
// dependencies.
//
//   node server/rider_server.mjs                    # http://localhost:8795
//   NETWORK=basement node server/rider_server.mjs   # every upload on a weak signal
//
// A rider goes online, gets offered Rush orders, moves them through pickup
// and drop, and uploads a proof-of-delivery photo. The app sends location
// fixes in batches while online.
//
// Weak signal: uploads are read at UPLOAD_KBPS (320 kbps, a weak 3G or 4G
// signal in a basement or a lift), and the connection drops somewhere between
// 15 and 35 seconds in, like a rider walking out of coverage. Turn it on for
// every request with NETWORK=basement, or per request with the
// `x-sim-network: basement` header (the app's debug setting sends it).
//
// Every request logs its W3C traceparent header. GET /stats shows uploads per
// client, which the comparison test uses.

import { createServer } from 'node:http';

const PORT = Number(process.env.PORT ?? 8795);
const NETWORK = process.env.NETWORK ?? 'good';
const UPLOAD_KBPS = Number(process.env.UPLOAD_KBPS ?? 320);
const DROP_MIN_MS = Number(process.env.DROP_MIN_MS ?? 15000);
const DROP_MAX_MS = Number(process.env.DROP_MAX_MS ?? 35000);

const rider = {
  id: 'rdr_4417',
  name: 'Imran S.',
  phone: '+91 98450 22117',
  vehicle: 'KA 03 MJ 9021',
  zone: 'Indiranagar',
  rating: 4.9,
};

// Restaurants and customers from the Rush food delivery demo.
const restaurants = [
  { name: 'Firecracker Momos', address: '100 Feet Road, Indiranagar', lat: 12.9719, lng: 77.6412 },
  { name: 'Midnight Biryani Co.', address: '12th Main, HAL 2nd Stage', lat: 12.9698, lng: 77.6399 },
  { name: 'Dosa District', address: 'CMH Road, Indiranagar', lat: 12.9784, lng: 77.6408 },
  { name: 'Tandoor Theory', address: 'Old Airport Road, Domlur', lat: 12.9609, lng: 77.6387 },
];
const drops = [
  { customer: 'Ananya', address: 'Flat 4B, Lakeview Apartments, 12th Main Road', lat: 12.9762, lng: 77.6455, floor: 'Basement parking, then lift to 4th floor' },
  { customer: 'Rohan', address: 'Prestige Tower, 22nd floor, Residency Road', lat: 12.9692, lng: 77.6061, floor: '22nd floor, security at the lobby' },
  { customer: 'Meera', address: '3rd Cross, Defence Colony', lat: 12.9748, lng: 77.6481, floor: 'Ground floor' },
  { customer: 'Karthik', address: 'Embassy Golf Links, Block C, 9th floor', lat: 12.9512, lng: 77.6449, floor: 'Lift lobby has no signal' },
];

let state;
function reset() {
  state = {
    online: false,
    onlineSince: null,
    nextOrderSeq: 1,
    orders: new Map(),
    locations: [],
    clients: new Map(),
    completed: [
      { id: 'ord_0998', restaurant: 'Dosa District', payout: 4200, deliveredAt: new Date(Date.now() - 3 * 3600e3).toISOString(), proof: 'uploaded' },
      { id: 'ord_0999', restaurant: 'Tandoor Theory', payout: 5600, deliveredAt: new Date(Date.now() - 2 * 3600e3).toISOString(), proof: 'uploaded' },
    ],
  };
}
reset();

function makeOrder() {
  const n = state.nextOrderSeq++;
  const r = restaurants[(n - 1) % restaurants.length];
  const d = drops[(n - 1) % drops.length];
  const order = {
    id: `ord_${String(1000 + n)}`,
    status: 'offered',
    restaurant: r,
    drop: d,
    items: 2 + (n % 3),
    distanceKm: Math.round((1.8 + (n % 4) * 0.9) * 10) / 10,
    payout: 4500 + (n % 4) * 700, // paise
    proof: 'none',
    proofBytes: 0,
  };
  state.orders.set(order.id, order);
  return order;
}

function json(res, status, body) {
  res.writeHead(status, { 'content-type': 'application/json' });
  res.end(JSON.stringify(body));
}

async function readJson(req) {
  let raw = '';
  for await (const chunk of req) raw += chunk;
  return raw ? JSON.parse(raw) : {};
}

function clientStats(req) {
  const id = String(req.headers['x-client-id'] ?? req.socket.remoteAddress);
  if (!state.clients.has(id)) state.clients.set(id, { uploadsStarted: 0, uploadsCompleted: 0, uploadsDropped: 0, bytesReceived: 0 });
  return state.clients.get(id);
}

/**
 * Reads an upload body. On a weak signal it reads at UPLOAD_KBPS and drops
 * the connection at a random moment between DROP_MIN_MS and DROP_MAX_MS.
 * Resolves with the bytes, or null if the connection dropped.
 */
function readUpload(req, weak, stats) {
  return new Promise((resolve) => {
    const chunks = [];
    let received = 0;
    const started = Date.now();
    const bytesPerMs = (UPLOAD_KBPS * 1000) / 8 / 1000;
    let dropTimer = null;
    if (weak) {
      dropTimer = setTimeout(() => {
        stats.uploadsDropped++;
        req.socket.destroy();
        resolve(null);
      }, DROP_MIN_MS + Math.random() * (DROP_MAX_MS - DROP_MIN_MS));
    }
    req.on('data', (chunk) => {
      chunks.push(chunk);
      received += chunk.length;
      stats.bytesReceived += chunk.length;
      if (weak) {
        // Hold the stream back until the clock catches up with the bytes.
        const due = started + received / bytesPerMs;
        const wait = due - Date.now();
        if (wait > 5) {
          req.pause();
          setTimeout(() => req.resume(), wait);
        }
      }
    });
    req.on('end', () => {
      clearTimeout(dropTimer);
      resolve(Buffer.concat(chunks));
    });
    req.on('error', () => {
      clearTimeout(dropTimer);
      resolve(null);
    });
    req.on('close', () => {
      if (!req.complete) {
        clearTimeout(dropTimer);
        resolve(null);
      }
    });
  });
}

const routes = [
  ['GET', /^\/rider$/, async (_req, res) => {
    const today = state.completed;
    json(res, 200, {
      ...rider,
      online: state.online,
      onlineSince: state.onlineSince,
      today: { deliveries: today.length, earnings: today.reduce((s, o) => s + o.payout, 0) },
    });
  }],

  ['POST', /^\/shift$/, async (req, res) => {
    const { online } = await readJson(req);
    state.online = !!online;
    state.onlineSince = state.online ? new Date().toISOString() : null;
    json(res, 200, { online: state.online, onlineSince: state.onlineSince });
  }],

  // The next order on offer, or 204 when there's nothing nearby.
  ['GET', /^\/orders\/next$/, async (_req, res) => {
    if (!state.online) return json(res, 409, { error: 'offline' });
    const active = [...state.orders.values()].find((o) => o.status !== 'delivered');
    if (active) return json(res, 200, active);
    return json(res, 200, makeOrder());
  }],

  ['POST', /^\/orders\/([\w-]+)\/accept$/, async (_req, res, [id]) => {
    const order = state.orders.get(id);
    if (!order) return json(res, 404, { error: 'unknown order' });
    if (order.status === 'offered') order.status = 'accepted';
    json(res, 200, order);
  }],

  // Moves an order along: at_restaurant, picked_up, at_customer, delivered.
  // Delivered may come with proof "uploaded" or "pending": the photo can
  // follow, it's kept against the order.
  ['POST', /^\/orders\/([\w-]+)\/status$/, async (req, res, [id]) => {
    const order = state.orders.get(id);
    if (!order) return json(res, 404, { error: 'unknown order' });
    const { status, proof } = await readJson(req);
    const steps = ['accepted', 'at_restaurant', 'picked_up', 'at_customer', 'delivered'];
    if (steps.indexOf(status) < 0) return json(res, 422, { error: 'unknown_status' });
    if (status === 'delivered' && order.proof !== 'uploaded' && proof !== 'pending') {
      return json(res, 409, { error: 'proof_required' });
    }
    order.status = status;
    if (status === 'delivered') {
      if (order.proof !== 'uploaded') order.proof = 'pending';
      order.deliveredAt = new Date().toISOString();
      state.completed.push({ id: order.id, restaurant: order.restaurant.name, payout: order.payout, deliveredAt: order.deliveredAt, proof: order.proof });
    }
    json(res, 200, order);
  }],

  // The proof-of-delivery photo, as the raw JPEG body.
  ['PUT', /^\/orders\/([\w-]+)\/proof$/, async (req, res, [id]) => {
    const order = state.orders.get(id);
    const stats = clientStats(req);
    stats.uploadsStarted++;
    const weak = NETWORK === 'basement' || req.headers['x-sim-network'] === 'basement';
    const body = await readUpload(req, weak, stats);
    if (!body) return; // the connection dropped
    stats.uploadsCompleted++;
    if (!order) return json(res, 404, { error: 'unknown order' });
    order.proof = 'uploaded';
    order.proofBytes = body.length;
    const done = state.completed.find((c) => c.id === id);
    if (done) done.proof = 'uploaded';
    json(res, 200, { ok: true, bytes: body.length });
  }],

  ['POST', /^\/locations$/, async (req, res) => {
    const { points = [] } = await readJson(req);
    state.locations.push(...points);
    json(res, 200, { accepted: points.length });
  }],

  ['GET', /^\/earnings$/, async (_req, res) => {
    json(res, 200, { deliveries: [...state.completed].reverse() });
  }],

  ['GET', /^\/stats$/, async (req, res) => {
    const id = new URL(req.url, 'http://x').searchParams.get('client');
    json(res, 200, id ? state.clients.get(id) ?? null : Object.fromEntries(state.clients));
  }],

  ['POST', /^\/reset$/, async (_req, res) => { reset(); json(res, 200, { ok: true }); }],
];

createServer(async (req, res) => {
  const started = Date.now();
  const path = new URL(req.url, 'http://x').pathname;
  const route = routes.find(([m, re]) => m === req.method && re.test(path));
  try {
    if (!route) json(res, 404, { error: 'not found' });
    else await route[2](req, res, path.match(route[1]).slice(1));
  } catch (err) {
    if (!res.headersSent) json(res, 500, { error: String(err) });
  }
  const outcome = res.writableEnded ? res.statusCode : 'dropped';
  console.log(`${req.method} ${path} ${outcome} ${Date.now() - started}ms traceparent=${req.headers.traceparent ?? '-'}`);
}).listen(PORT, () => console.log(`rush rider server on :${PORT}, network ${NETWORK} (weak signal: ${UPLOAD_KBPS} kbps up, drops after ${DROP_MIN_MS / 1000}-${DROP_MAX_MS / 1000}s)`));
