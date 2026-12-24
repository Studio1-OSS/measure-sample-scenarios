// Mock backend for the Rush demo app. Node 18+, no dependencies.
//
//   node server/rush_server.mjs            # New Year's Eve load (slow quote + capacity)
//   SURGE=0 node server/rush_server.mjs    # a normal Tuesday
//
// Every request logs its W3C traceparent header, so a slow checkout in the
// Measure dashboard can be matched to the backend request that caused it.

import { createServer } from 'node:http';
import { randomUUID } from 'node:crypto';

const PORT = Number(process.env.PORT ?? 8787);
const SURGE = process.env.SURGE !== '0';

const restaurants = [
  {
    id: 'firecracker-momos', name: 'Firecracker Momos', cuisines: ['Momos', 'Tibetan', 'Chinese'],
    rating: 4.5, ratingCount: 12800, priceForTwo: 400, distanceKm: 1.8, prepMinutes: 15,
    opensAt: '16:00', closesAt: '02:00', pureVeg: false, accent: '#E4572E',
    offer: '20% off up to ₹100', tags: ['Open late'],
  },
  {
    id: 'midnight-biryani', name: 'Midnight Biryani Co.', cuisines: ['Biryani', 'Mughlai', 'Kebabs'],
    rating: 4.3, ratingCount: 31500, priceForTwo: 650, distanceKm: 3.2, prepMinutes: 25,
    opensAt: '12:00', closesAt: '01:00', pureVeg: false, accent: '#7B2D26',
    offer: 'Free dessert above ₹799', tags: ['Open late', 'Party packs'],
  },
  {
    id: 'countdown-pizza', name: 'Countdown Pizza', cuisines: ['Pizza', 'Italian', 'Fast Food'],
    rating: 4.1, ratingCount: 9200, priceForTwo: 500, distanceKm: 2.4, prepMinutes: 20,
    opensAt: '11:00', closesAt: '23:59', pureVeg: false, accent: '#2E86AB',
    offer: 'Buy 1 get 1 on mediums', tags: ['Party packs'],
  },
  {
    id: 'dosa-district', name: 'Dosa District', cuisines: ['South Indian', 'Breakfast'],
    rating: 4.6, ratingCount: 22100, priceForTwo: 300, distanceKm: 1.1, prepMinutes: 12,
    opensAt: '07:00', closesAt: '23:00', pureVeg: true, accent: '#C99A2E',
    offer: null, tags: ['Pure veg'],
  },
  {
    id: 'smoke-and-skewer', name: 'Smoke & Skewer', cuisines: ['Barbecue', 'North Indian'],
    rating: 4.4, ratingCount: 6400, priceForTwo: 900, distanceKm: 4.6, prepMinutes: 30,
    opensAt: '18:00', closesAt: '01:30', pureVeg: false, accent: '#3D3B30',
    offer: '₹150 off above ₹1,199', tags: ['Open late'],
  },
  {
    id: 'resolution-salads', name: 'Resolution Salads', cuisines: ['Salads', 'Healthy', 'Bowls'],
    rating: 4.2, ratingCount: 3100, priceForTwo: 550, distanceKm: 2.0, prepMinutes: 10,
    opensAt: '09:00', closesAt: '22:00', pureVeg: true, accent: '#3B8B5A',
    offer: null, tags: ['Pure veg', 'Healthy'],
  },
  {
    id: 'sugar-rush', name: 'Sugar Rush Desserts', cuisines: ['Desserts', 'Ice Cream', 'Bakery'],
    rating: 4.7, ratingCount: 15400, priceForTwo: 350, distanceKm: 1.5, prepMinutes: 10,
    opensAt: '12:00', closesAt: '02:00', pureVeg: true, accent: '#C1467A',
    offer: 'Free cupcake above ₹499', tags: ['Open late', 'Pure veg'],
  },
  {
    id: 'wok-this-way', name: 'Wok This Way', cuisines: ['Chinese', 'Thai', 'Asian'],
    rating: 4.0, ratingCount: 7800, priceForTwo: 600, distanceKm: 3.9, prepMinutes: 20,
    opensAt: '12:00', closesAt: '00:30', pureVeg: false, accent: '#B5443B',
    offer: '15% off up to ₹75', tags: [],
  },
];

const item = (id, category, name, price, veg, description, bestseller = false) =>
  ({ id, category, name, price, veg, description, bestseller });

const menus = {
  'firecracker-momos': [
    item('fm-1', 'Steamed', 'Chicken momos (10)', 199, false, 'Juicy chicken and spring onion, with red chilli chutney.', true),
    item('fm-2', 'Steamed', 'Veg momos (10)', 169, true, 'Cabbage, carrot and paneer, with sesame chutney.'),
    item('fm-3', 'Steamed', 'Jhol momos (8)', 219, false, 'Chicken momos in a spicy tomato and sesame broth.'),
    item('fm-4', 'Fried & Tandoori', 'Tandoori momos (8)', 249, false, 'Chargrilled with a yoghurt and chilli marinade.', true),
    item('fm-5', 'Fried & Tandoori', 'Kurkure momos (8)', 229, true, 'Crumb-fried veg momos with mayo dip.'),
    item('fm-6', 'Platters', 'Momo platter (24)', 549, false, 'Steamed, fried and tandoori. Serves 3 to 4.', true),
    item('fm-7', 'Soups', 'Chicken thukpa', 229, false, 'Noodle soup with vegetables and shredded chicken.'),
  ],
  'midnight-biryani': [
    item('mb-1', 'Biryani', 'Hyderabadi chicken dum biryani', 349, false, 'Slow-cooked in a sealed handi with saffron.', true),
    item('mb-2', 'Biryani', 'Mutton biryani', 449, false, 'Bone-in mutton, Lucknowi style.'),
    item('mb-3', 'Biryani', 'Paneer tikka biryani', 299, true, 'Smoky paneer tikka layered with long-grain rice.'),
    item('mb-4', 'Party packs', 'Biryani party pack (serves 6)', 1499, false, 'Chicken biryani, raita, salan and 6 desserts.', true),
    item('mb-5', 'Kebabs', 'Chicken seekh kebab (6)', 299, false, 'Minced chicken on skewers, mint chutney.'),
    item('mb-6', 'Desserts', 'Double ka meetha', 129, true, 'Hyderabadi bread pudding with dry fruits.'),
  ],
  'countdown-pizza': [
    item('cp-1', 'Pizzas', 'Margherita (medium)', 299, true, 'Tomato, mozzarella, basil.'),
    item('cp-2', 'Pizzas', 'Farmhouse (medium)', 449, true, 'Onion, capsicum, mushroom, tomato.', true),
    item('cp-3', 'Pizzas', 'Pepperoni (medium)', 529, false, 'Double pepperoni, extra cheese.'),
    item('cp-4', 'Combos', 'Midnight combo', 999, false, '2 medium pizzas, garlic bread, 2 drinks.', true),
    item('cp-5', 'Sides', 'Cheesy garlic bread', 179, true, 'Four pieces, with jalapeño dip.'),
  ],
  'dosa-district': [
    item('dd-1', 'Dosas', 'Masala dosa', 129, true, 'Crisp dosa, potato masala, sambar, two chutneys.', true),
    item('dd-2', 'Dosas', 'Ghee podi dosa', 149, true, 'Gunpowder and ghee, no masala.'),
    item('dd-3', 'Idli & Vada', 'Idli vada combo', 119, true, 'Two idlis and one medu vada.'),
    item('dd-4', 'Beverages', 'Filter coffee', 59, true, 'Strong, with chicory.'),
  ],
  'smoke-and-skewer': [
    item('ss-1', 'Grills', 'Smoked chicken wings (8)', 399, false, 'Hickory smoked, peri peri glaze.', true),
    item('ss-2', 'Grills', 'Paneer tikka', 329, true, 'Charred cottage cheese, onions, peppers.'),
    item('ss-3', 'Platters', 'Grill platter for 4', 1599, false, 'Wings, seekh, tikka, fries and dips.', true),
    item('ss-4', 'Breads', 'Butter naan', 69, true, 'From the tandoor.'),
  ],
  'resolution-salads': [
    item('rs-1', 'Salads', 'Greek salad', 279, true, 'Feta, olives, cucumber, cherry tomato.'),
    item('rs-2', 'Bowls', 'Quinoa power bowl', 329, true, 'Quinoa, chickpeas, roasted veg, tahini.', true),
    item('rs-3', 'Bowls', 'Grilled chicken bowl', 369, false, 'Herb chicken, brown rice, greens.'),
  ],
  'sugar-rush': [
    item('sr-1', 'Cakes', 'Chocolate truffle cake (500 g)', 649, true, 'Belgian chocolate. Add a message at checkout.', true),
    item('sr-2', 'Cakes', 'Red velvet jar', 199, true, 'Cream cheese frosting.'),
    item('sr-3', 'Ice cream', 'Sizzling brownie with ice cream', 249, true, 'Served hot on a skillet.', true),
    item('sr-4', 'Ice cream', 'Tender coconut ice cream (tub)', 399, true, '500 ml.'),
  ],
  'wok-this-way': [
    item('ww-1', 'Mains', 'Hakka noodles', 229, true, 'Wok-tossed with vegetables.'),
    item('ww-2', 'Mains', 'Chilli chicken (dry)', 299, false, 'Indo-Chinese classic.', true),
    item('ww-3', 'Mains', 'Thai green curry with rice', 349, false, 'Chicken, basil, coconut milk.'),
  ],
};

const addresses = [
  { id: 'home', label: 'Home', line1: 'Flat 4B, Lakeview Apartments', line2: '12th Main Road, Indiranagar' },
  { id: 'work', label: 'Work', line1: '3rd floor, Prestige Tech Park', line2: 'Marathahalli, Outer Ring Road' },
  { id: 'party', label: "Ananya's place", line1: 'House 22, 5th Cross', line2: 'Koramangala 4th Block' },
];

const riders = [
  { name: 'Ravi K.', vehicle: 'KA 01 HX 4417', rating: 4.8 },
  { name: 'Imran S.', vehicle: 'KA 03 MJ 9021', rating: 4.9 },
  { name: 'Deepa N.', vehicle: 'KA 05 AB 3310', rating: 4.7 },
];

const orders = new Map();      // orderId -> order
const idempotency = new Map(); // Idempotency-Key -> orderId

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const jitter = (base, spread) => base + Math.round((Math.random() - 0.5) * 2 * spread);

function send(res, status, body) {
  res.writeHead(status, { 'content-type': 'application/json' });
  res.end(JSON.stringify(body));
}

async function readJson(req) {
  let raw = '';
  for await (const chunk of req) raw += chunk;
  return raw ? JSON.parse(raw) : {};
}

function resolveLines(restaurantId, lines = []) {
  const menu = menus[restaurantId] ?? [];
  return lines
    .map((l) => ({ item: menu.find((m) => m.id === l.itemId), qty: l.qty }))
    .filter((l) => l.item && l.qty > 0)
    .map((l) => ({ itemId: l.item.id, name: l.item.name, price: l.item.price, veg: l.item.veg, qty: l.qty }));
}

function quoteFor({ restaurantId, lines = [], tip = 0 }) {
  const resolved = resolveLines(restaurantId, lines);
  const subtotal = resolved.reduce((sum, l) => sum + l.price * l.qty, 0);
  const restaurant = restaurants.find((r) => r.id === restaurantId);
  const surgeMultiplier = SURGE ? 1.8 : 1.0;
  const deliveryFee = (restaurant?.distanceKm ?? 2) > 3 ? 49 : 29;
  const surgeFee = Math.round(deliveryFee * (surgeMultiplier - 1));
  const platformFee = 5;
  const taxes = Math.round(subtotal * 0.05);
  const discount = restaurant?.offer?.startsWith('20%') ? Math.min(100, Math.round(subtotal * 0.2)) : 0;
  const total = subtotal + deliveryFee + surgeFee + platformFee + taxes + tip - discount;
  return { subtotal, deliveryFee, surgeFee, platformFee, taxes, tip, discount, total };
}

function orderView(order) {
  const minutes = (Date.now() - order.placedAt) / 60000;
  const status = minutes < 0.5 ? 'placed' : minutes < 1.5 ? 'preparing' : minutes < 3 ? 'out_for_delivery' : 'delivered';
  return { ...order, status };
}

// A delivered order from last week, so the Orders tab has history.
(function seed() {
  const lines = [{ itemId: 'dd-1', qty: 2 }, { itemId: 'dd-4', qty: 2 }];
  const order = {
    id: 'a1b2c3d4', restaurantId: 'dosa-district', restaurantName: 'Dosa District',
    lines: resolveLines('dosa-district', lines), ...quoteFor({ restaurantId: 'dosa-district', lines }),
    address: addresses[0], paymentMethod: 'upi', slot: null,
    placedAt: Date.now() - 6 * 24 * 3600 * 1000, rider: riders[2],
  };
  orders.set(order.id, order);
})();

const routes = [
  ['GET', /^\/restaurants$/, async () => [200, restaurants]],
  ['GET', /^\/restaurants\/([\w-]+)\/menu$/, async (_req, [id]) =>
    menus[id] ? [200, menus[id]] : [404, { error: 'unknown restaurant' }]],
  ['GET', /^\/addresses$/, async () => [200, addresses]],
  // Rider capacity per slot. Slow under surge: it fans out to the dispatch service.
  ['GET', /^\/restaurants\/([\w-]+)\/capacity$/, async (_req, [id]) => {
    await sleep(SURGE ? jitter(1400, 300) : jitter(180, 60));
    return [200, { restaurantId: id, ridersAvailable: SURGE ? 3 : 14, fullSlotCount: SURGE ? 2 : 0 }];
  }],
  // Pricing. Slow under surge: the surge multiplier is recomputed per zone.
  ['POST', /^\/quote$/, async (req) => {
    const body = await readJson(req);
    await sleep(SURGE ? jitter(2300, 500) : jitter(250, 80));
    return [200, quoteFor(body)];
  }],
  ['GET', /^\/orders$/, async () => [200,
    [...orders.values()].map(orderView).sort((a, b) => b.placedAt - a.placedAt)]],
  ['POST', /^\/orders$/, async (req) => {
    const key = req.headers['idempotency-key'];
    if (key && idempotency.has(key)) return [200, orderView(orders.get(idempotency.get(key)))];
    const body = await readJson(req);
    await sleep(SURGE ? jitter(900, 200) : 150);
    const restaurant = restaurants.find((r) => r.id === body.restaurantId);
    if (!restaurant) return [400, { error: 'unknown restaurant' }];
    const order = {
      id: randomUUID().slice(0, 8),
      restaurantId: restaurant.id,
      restaurantName: restaurant.name,
      lines: resolveLines(body.restaurantId, body.lines),
      ...quoteFor(body),
      address: addresses.find((a) => a.id === body.addressId) ?? addresses[0],
      paymentMethod: body.paymentMethod ?? 'upi',
      slot: body.slot ?? null,
      placedAt: Date.now(),
      rider: riders[Math.floor(Math.random() * riders.length)],
    };
    orders.set(order.id, order);
    if (key) idempotency.set(key, order.id);
    return [201, orderView(order)];
  }],
  ['GET', /^\/orders\/([\w-]+)$/, async (_req, [id]) => {
    const order = orders.get(id);
    return order ? [200, orderView(order)] : [404, { error: 'unknown order' }];
  }],
];

createServer(async (req, res) => {
  const started = Date.now();
  const path = new URL(req.url, 'http://x').pathname;
  for (const [method, pattern, handler] of routes) {
    const match = req.method === method && path.match(pattern);
    if (!match) continue;
    try {
      const [status, body] = await handler(req, match.slice(1));
      send(res, status, body);
    } catch (err) {
      send(res, 500, { error: String(err) });
    }
    const tp = req.headers.traceparent ?? '-';
    console.log(`${req.method} ${path} ${res.statusCode} ${Date.now() - started}ms traceparent=${tp}`);
    return;
  }
  send(res, 404, { error: 'not found' });
}).listen(PORT, () => console.log(`rush mock API on :${PORT} (surge ${SURGE ? 'ON' : 'off'})`));
