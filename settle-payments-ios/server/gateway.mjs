// Mock card account, payment gateway and bank pages for the Settle demo.
// Node 18+, no dependencies.
//
//   node server/gateway.mjs                          # month end: bank confirms in ~7s
//   CONFIRM_DELAY_MS=1500 node server/gateway.mjs    # a quiet day
//
// Payment flow: the app creates a payment, opens the bank page in Safari, the
// customer approves, the bank redirects to settle://payment-return, and the
// payment moves processing -> succeeded after CONFIRM_DELAY_MS.
//
// Every request logs its W3C traceparent header. GET /ledger lists charges
// and flags duplicates. POST /reset puts the demo back to its first state.

import { createServer } from 'node:http';
import { randomUUID } from 'node:crypto';

const PORT = Number(process.env.PORT ?? 4242);
const CONFIRM_DELAY_MS = Number(process.env.CONFIRM_DELAY_MS ?? 7000);
const MIN_PAYMENT = 100_00; // ₹100, in paise

const customer = {
  id: 'cust_7f3a91',
  name: 'Aarav Mehta',
  phone: '+91 98200 41736',
  email: 'aarav.mehta@example.com',
  memberSince: '2023-03-14',
};

const card = {
  name: 'Settle Platinum',
  network: 'Visa',
  last4: '4417',
  creditLimit: 3_00_000_00,
  rewardPoints: 12_480,
};

const statement = {
  id: 'bill_2026_12',
  period: '21 Nov – 20 Dec 2026',
  generatedOn: '2026-12-21',
  dueDate: '2027-01-08',
  totalDue: 18_450_00,
  minimumDue: 923_00,
};

const banks = [
  { id: 'unity', name: 'Unity Bank', color: '#1f4e9c' },
  { id: 'coastal', name: 'Coastal Bank', color: '#0b7a75' },
  { id: 'saffron', name: 'Saffron Bank', color: '#c76a14' },
  { id: 'metro', name: 'Metro Co-operative Bank', color: '#6b3fa0' },
];

const transactions = [
  ['txn_01', 'Blue Tokai Coffee', 'Food & drinks', 420_00, '2026-12-19'],
  ['txn_02', 'IndiGo', 'Travel', 8_920_00, '2026-12-17'],
  ['txn_03', 'BigBasket', 'Groceries', 2_316_00, '2026-12-15'],
  ['txn_04', 'BookMyShow', 'Entertainment', 780_00, '2026-12-13'],
  ['txn_05', 'Uber', 'Travel', 346_00, '2026-12-12'],
  ['txn_06', 'Croma', 'Shopping', 4_999_00, '2026-12-08'],
  ['txn_07', 'Refund: Croma', 'Shopping', -1_200_00, '2026-12-06'],
  ['txn_08', 'Swiggy', 'Food & drinks', 612_00, '2026-12-03'],
  ['txn_09', 'Airtel Postpaid', 'Bills', 999_00, '2026-11-28'],
  ['txn_10', 'Decathlon', 'Shopping', 1_258_00, '2026-11-24'],
].map(([id, merchant, category, amount, date]) => ({ id, merchant, category, amount, date }));

let payments;    // id -> payment
let idempotency; // Idempotency-Key -> id

function reset() {
  payments = new Map();
  idempotency = new Map();
  // Last two months, paid on time.
  for (const [id, billId, amount, bankId, createdAt, reference] of [
    ['pay_9c41e2aa', 'bill_2026_11', 21_380_00, 'unity', '2026-12-04T10:12:00+05:30', 'UNB612830441'],
    ['pay_51d0b7c3', 'bill_2026_10', 15_904_00, 'unity', '2026-11-05T19:47:00+05:30', 'UNB598114027'],
  ]) {
    payments.set(id, { id, billId, amount, bankId, status: 'succeeded', actionUrl: `http://localhost:${PORT}/bank/${id}`, createdAt, reference });
  }
}
reset();

const rupees = (paise) => `₹${(paise / 100).toLocaleString('en-IN')}`;
const bankName = (id) => banks.find((b) => b.id === id)?.name ?? 'NetBank';

function paidOn(billId) {
  return [...payments.values()]
    .filter((p) => p.billId === billId && p.status === 'succeeded')
    .reduce((sum, p) => sum + p.amount, 0);
}

function account() {
  const paid = paidOn(statement.id);
  return {
    customer,
    card: { ...card, available: card.creditLimit - Math.max(0, statement.totalDue - paid) },
    statement: {
      ...statement,
      paid,
      outstanding: Math.max(0, statement.totalDue - paid),
      // More than the bill was paid: usually the same bill paid twice.
      excess: Math.max(0, paid - statement.totalDue),
    },
  };
}

function json(res, status, body) {
  res.writeHead(status, { 'content-type': 'application/json' });
  res.end(JSON.stringify(body));
}

async function readBody(req) {
  let raw = '';
  for await (const chunk of req) raw += chunk;
  return raw;
}

function bankPage(p) {
  const bank = banks.find((b) => b.id === p.bankId) ?? { name: 'NetBank', color: '#333' };
  return `<!doctype html><meta name="viewport" content="width=device-width">
<title>${bank.name}</title>
<style>body{font:17px -apple-system,sans-serif;margin:0;color:#111}
header{background:${bank.color};color:#fff;padding:20px 24px;font-weight:600}
main{padding:24px}.amt{font-size:34px;font-weight:600;margin:6px 0 4px}
.muted{color:#666;font-size:15px}
button{font:inherit;width:100%;padding:14px;margin:6px 0;border-radius:10px;border:0}
.ok{background:${bank.color};color:#fff}.no{background:#eee}</style>
<header>${bank.name} NetBanking</header>
<main>
<p class="muted">Pay to Settle Card Services</p>
<div class="amt">${rupees(p.amount)}</div>
<p class="muted">Reference ${p.id}</p>
<form method="post" action="/bank/${p.id}/approve"><button class="ok">Approve</button></form>
<form method="post" action="/bank/${p.id}/decline"><button class="no">Decline</button></form>
</main>`;
}

function redirectToApp(res, p) {
  res.writeHead(302, { location: `settle://payment-return?payment_id=${p.id}` });
  res.end();
}

const routes = [
  ['GET', /^\/account$/, async (_req, res) => json(res, 200, account())],
  ['GET', /^\/transactions$/, async (_req, res) => json(res, 200, transactions)],
  ['GET', /^\/banks$/, async (_req, res) => json(res, 200, banks)],
  ['GET', /^\/payments$/, async (_req, res) => {
    const list = [...payments.values()].sort((a, b) => b.createdAt.localeCompare(a.createdAt));
    return json(res, 200, list);
  }],
  ['POST', /^\/payments$/, async (req, res) => {
    const key = req.headers['idempotency-key'];
    if (key && idempotency.has(key)) return json(res, 200, payments.get(idempotency.get(key)));
    const body = JSON.parse((await readBody(req)) || '{}');
    // Like many real gateways, the human-readable message names the customer.
    // The app may show it; it must never send it to telemetry.
    const who = `${customer.name} (${customer.email}, ${customer.phone})`;
    if (!Number.isInteger(body.amount) || body.amount < MIN_PAYMENT) {
      return json(res, 422, { error: 'amount_too_small', message: `Payment for ${who} rejected: the minimum is ${rupees(MIN_PAYMENT)}.` });
    }
    if (!banks.some((b) => b.id === body.bankId)) {
      return json(res, 422, { error: 'unknown_bank', message: `Payment for ${who} rejected: unknown bank ${body.bankId}.` });
    }
    const id = `pay_${randomUUID().slice(0, 8)}`;
    const p = {
      id,
      billId: body.billId,
      amount: body.amount,
      bankId: body.bankId,
      status: 'requires_action',
      actionUrl: `http://${req.headers.host}/bank/${id}`,
      createdAt: new Date().toISOString(),
      reference: null,
    };
    payments.set(id, p);
    if (key) idempotency.set(key, id);
    return json(res, 201, p);
  }],
  ['GET', /^\/payments\/([\w-]+)$/, async (_req, res, [id]) => {
    const p = payments.get(id);
    return p ? json(res, 200, p) : json(res, 404, { error: 'unknown payment' });
  }],
  ['GET', /^\/bank\/([\w-]+)$/, async (_req, res, [id]) => {
    const p = payments.get(id);
    if (!p) return json(res, 404, { error: 'unknown payment' });
    res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
    res.end(bankPage(p));
  }],
  ['POST', /^\/bank\/([\w-]+)\/approve$/, async (_req, res, [id]) => {
    const p = payments.get(id);
    if (!p) return json(res, 404, { error: 'unknown payment' });
    if (p.status !== 'requires_action') return redirectToApp(res, p);
    p.status = 'processing';
    // The bank settles asynchronously. At month end this is slow.
    setTimeout(() => {
      p.status = 'succeeded';
      p.reference = `${p.bankId.slice(0, 3).toUpperCase()}${Date.now().toString().slice(-9)}`;
      const charged = [...payments.values()].filter((x) => x.billId === p.billId && x.status === 'succeeded');
      if (charged.length > 1 && paidOn(p.billId) > statement.totalDue) {
        console.log(`!! duplicate charge on bill ${p.billId}: ${charged.map((x) => x.id).join(', ')}`);
      }
    }, CONFIRM_DELAY_MS);
    return redirectToApp(res, p);
  }],
  ['POST', /^\/bank\/([\w-]+)\/decline$/, async (_req, res, [id]) => {
    const p = payments.get(id);
    if (!p) return json(res, 404, { error: 'unknown payment' });
    if (p.status === 'requires_action') p.status = 'failed';
    return redirectToApp(res, p);
  }],
  ['GET', /^\/ledger$/, async (_req, res) => {
    const charges = [...payments.values()].filter((p) => p.status === 'succeeded' && p.billId === statement.id);
    const total = charges.reduce((sum, p) => sum + p.amount, 0);
    const duplicates = total > statement.totalDue && charges.length > 1
      ? [{ billId: statement.id, paymentIds: charges.map((p) => p.id), overpaid: total - statement.totalDue }]
      : [];
    return json(res, 200, { charges, duplicates });
  }],
  ['POST', /^\/reset$/, async (_req, res) => { reset(); return json(res, 200, { ok: true }); }],
];

createServer(async (req, res) => {
  const started = Date.now();
  const path = new URL(req.url, 'http://x').pathname;
  const route = routes.find(([m, re]) => m === req.method && re.test(path));
  if (!route) return json(res, 404, { error: 'not found' });
  try {
    await route[2](req, res, path.match(route[1]).slice(1));
  } catch (err) {
    json(res, 500, { error: String(err) });
  }
  console.log(`${req.method} ${path} ${res.statusCode} ${Date.now() - started}ms traceparent=${req.headers.traceparent ?? '-'}`);
}).listen(PORT, () => console.log(`settle gateway on :${PORT} (bank confirms in ${CONFIRM_DELAY_MS}ms)`));
