'use strict';

const REFRESH_MS = 60_000;
// The copy is refreshed every minute; older than this means it stopped.
const STALE_MS = 5 * 60_000;
const RANGE_KEY = 'retroguide-stats-days';
const DEFAULT_DAYS = 30;
const PLATFORMS = [
  { key: 'iPhone', label: 'iPhone', color: 'var(--series-1)' },
  { key: 'iPad', label: 'iPad', color: 'var(--series-2)' },
  { key: 'AppleTV', label: 'Apple\u00a0TV', color: 'var(--series-3)' },
  { key: 'Mac', label: 'Mac', color: 'var(--series-4)' },
];
const PLATFORM_NAMES = Object.fromEntries(PLATFORMS.map(p => [p.key, p.label]));
const REASON_GROUPS = {
  playbackFailed: 'Playback failed',
  setupProblem: 'Setup problems',
  setupFailed: 'Setup failed',
  libraryFailed: 'Library failed to load',
};
const REASONS = {
  unreachable: 'Server unreachable', timeout: 'Timed out', offline: 'Device offline', notSecure: 'Not a secure connection',
  certificate: 'Certificate problem', unauthorized: 'Not authorized', serverError: 'Server error', rejected: 'Server refused',
  unreadable: 'Unreadable reply', badAddress: 'Bad address', cancelled: 'Cancelled', interrupted: 'Interrupted',
  noLibraries: 'No libraries', player: 'Player error', didNotStart: 'Picture never started', other: 'Other',
  plexNoServers: 'No usable Plex server', plexAccountEmpty: 'No server on Plex account',
  plexMissingAccess: 'Plex access missing', plexMissingAddress: 'Plex address missing',
  plexSignInFailed: 'Plex sign-in failed', jellyfinNoLocalNetwork: 'No local network for Jellyfin', plexSignInClosed: 'Plex: sign-in closed', plexCodeExpired: 'Plex: code expired',
  plexLocalNetworkBlocked: 'Plex: asked for local network', plexLocalNetworkRefused: 'Plex local access still waiting at 10s',
  jellyfinInvalidAddress: 'Jellyfin address format',
  jellyfinFoundNone: 'Jellyfin: none found', jellyfinFoundNotSecure: 'Jellyfin: found, not secure',
  jellyfinFoundUntrusted: 'Jellyfin: found, untrusted', jellyfinNotSecure: 'Jellyfin: not secure',
  jellyfinNotSecureInternet: 'Jellyfin: not secure (internet)', jellyfinUntrusted: 'Jellyfin: untrusted',
  jellyfinNoAnswer: 'Jellyfin: no answer', jellyfinUnencryptedChosen: 'Jellyfin: chose unencrypted',
  jellyfinLocalNetworkBlocked: 'Jellyfin: asked for local network', jellyfinLocalNetworkRefused: 'Jellyfin local access still waiting at 10s',
};
const NOT_REPORTED = '—';
const SVG = 'http://www.w3.org/2000/svg';
const CHART = { top: 8, right: 4, bottom: 22, left: 30, gap: 2, radius: 4, ticks: 4, labelSpacing: 56 };

let days = readRange();
let latest = null;
// Only the newest request may paint: an older, slower one must not overwrite a newer range.
let requestSeq = 0;

// ---- Small helpers ----------------------------------------------------------

function readRange() {
  // Only a range the page offers: anything else saved (an old or broken value) falls back.
  try {
    const v = Number(localStorage.getItem(RANGE_KEY));
    if (localStorage.getItem(RANGE_KEY) !== null && [...document.querySelectorAll('[data-days]')].some(b => Number(b.dataset.days) === v)) return v;
  } catch { /* storage off */ }
  return DEFAULT_DAYS;
}

function saveRange(value) {
  try { localStorage.setItem(RANGE_KEY, String(value)); } catch { /* storage off */ }
}

function el(tag, attrs = {}, ...children) {
  const node = document.createElement(tag);
  // Styles go through the CSSOM: the page's security policy refuses style attributes.
  for (const [k, v] of Object.entries(attrs)) k === 'style' ? (node.style.cssText = v) : node.setAttribute(k, v);
  node.append(...children);
  return node;
}

function svgEl(tag, attrs = {}) {
  const node = document.createElementNS(SVG, tag);
  for (const [k, v] of Object.entries(attrs)) node.setAttribute(k, v);
  return node;
}

const count = n => new Intl.NumberFormat().format(n);
/** Amounts arrive in milliunits so currencies with three decimals keep them; a missing
 *  currency is shown as a plain number instead of breaking the currency formatter. */
function price(milli, currency) {
  const amount = milli / 1000;
  if (!currency) return `${new Intl.NumberFormat(undefined, { maximumFractionDigits: 3 }).format(amount)} (currency unknown)`;
  try { return new Intl.NumberFormat(undefined, { style: 'currency', currency }).format(amount); }
  catch { return `${amount} ${currency}`; }
}
/** One rule for every percentage on the page. */
const percent = (part, whole) => (whole ? `${((100 * part) / whole).toFixed(1)}%` : NOT_REPORTED);

function parseDay(iso) {
  const [y, m, d] = iso.split('-').map(Number);
  return new Date(y, m - 1, d);
}
const regionNames = new Intl.DisplayNames(undefined, { type: 'region' });
/** A country's name, from its two-letter code; the App Store code if there's no name. */
function countryName(c, missing = NOT_REPORTED) {
  if (!c.country) return missing;
  try { return (c.region && regionNames.of(c.region)) || c.country; } catch { return c.country; }
}
const shortDay = iso => parseDay(iso).toLocaleDateString(undefined, { month: 'short', day: 'numeric' });
const clock = date => date.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });

// ---- Header and headline cards ---------------------------------------------

function renderStatus(data) {
  const asOf = new Date(data.dataAsOf);
  const stale = Date.now() - asOf.getTime() > STALE_MS;
  const status = document.getElementById('status');
  status.className = stale ? 'status stale' : 'status';
  status.textContent = stale
    ? `Data as of ${clock(asOf)}: not updating. Check the copy from the server.`
    : `Data as of ${clock(asOf)} · refreshes every minute`;
  const starts = dayStarts(data);
  document.querySelectorAll('[data-day]').forEach(span => { span.textContent = `day starts ${starts[span.dataset.day]}`; });
  document.getElementById('days-note').textContent =
    `Installs and purchases reset at ${starts.local}. ` +
    `Activity resets at ${starts.usage}. Versions before 1.11.7 send UTC dates. Newer versions send US Central dates` +
    (data.since.activity ? ` (recorded since ${shortDay(data.since.activity)})` : '') + '. ' +
    `Apple reports proceeds on Pacific days starting at ${starts.pacific}. ` +
    `Store reports use UTC days starting at ${starts.apple} and may lag by several days. Ratings refresh every 3 hours.`;
}

/** The time on the dashboard's clock when a day starts in each kind of day the page counts (moves with daylight saving). */
function dayStarts(data) {
  const startIn = zone => {
    if (zone === data.timezone) return 'midnight';
    const now = new Date();
    const parts = Object.fromEntries(new Intl.DateTimeFormat('en-US', { timeZone: zone, hourCycle: 'h23',
      year: 'numeric', month: 'numeric', day: 'numeric', hour: 'numeric', minute: 'numeric' })
      .formatToParts(now).map(p => [p.type, Number(p.value)]));
    const wall = Date.UTC(parts.year, parts.month - 1, parts.day, parts.hour, parts.minute);
    const offset = wall - (now.getTime() - (now.getTime() % 60000));
    const midnight = new Date(Date.UTC(parts.year, parts.month - 1, parts.day) - offset);
    const time = midnight.toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit', timeZone: data.timezone }).replace(':00', '');
    return time === '12 AM' ? 'midnight' : time;
  };
  const utc = startIn('UTC');
  return { local: 'midnight', usage: data.usageDays === 'local' ? 'midnight' : utc, apple: utc, pacific: startIn('America/Los_Angeles') };
}

function tile(label, starts, value, yesterday, allTime) {
  const compare = el('div', { class: 'compare' },
    el('div', {}, el('span', {}, 'Yesterday'), el('b', {}, yesterday)),
    el('div', {}, el('span', {}, 'All time'), el('b', {}, allTime)));
  return el('div', { class: 'tile' }, el('div', { class: 'label' }, label), el('div', { class: 'starts' }, `Day starts ${starts}`),
    el('div', { class: 'value' }, value), compare);
}

/** Dollars; "≈" marks a figure that includes sales Apple hasn't reported yet. */
const usd = m => `${m.estimated ? '≈ ' : ''}${new Intl.NumberFormat(undefined, { style: 'currency', currency: 'USD' }).format(m.amount)}`;

function renderTiles(h, starts) {
  const counted = (label, day, m) => tile(label, day, count(m.today), count(m.yesterday), count(m.allTime));
  const rate = key => percent(h.purchases[key], h.installs[key]);
  document.getElementById('tiles').replaceChildren(
    counted('Installs', starts.local, h.installs),
    counted('Purchases', starts.local, h.purchases),
    // Purchases that day over installs that day: not the share of new installs that bought.
    tile('Purchases / installs', starts.local, rate('today'), rate('yesterday'), rate('allTime')),
    counted('Active devices', starts.usage, h.active),
    counted('Watchers', starts.usage, h.watched),
  );
}

// ---- Charts -----------------------------------------------------------------

function niceMax(value) {
  if (value <= CHART.ticks) return CHART.ticks;
  const step = Math.pow(10, Math.floor(Math.log10(value / CHART.ticks)));
  return [1, 2, 5, 10].map(m => m * step).find(s => s * CHART.ticks >= value) * CHART.ticks;
}

function roundedTop(x, y, w, h, r) {
  if (h <= 0) return '';
  return `M${x},${y + h}V${y + r}Q${x},${y} ${x + r},${y}H${x + w - r}Q${x + w},${y} ${x + w},${y + r}V${y + h}Z`;
}

/** Stacked (or single) bars per day. A day still in progress is drawn faded;
 *  days before anything was recorded are left blank. */
function barChart(container, rows, series, describe, recordedKey = 'recorded', format = count) {
  container.replaceChildren();
  const width = container.clientWidth || 600;
  const height = container.clientHeight || 200;
  const plotW = width - CHART.left - CHART.right;
  const plotH = height - CHART.top - CHART.bottom;
  const totals = rows.map(r => series.reduce((sum, s) => sum + (r[s.key] || 0), 0));
  const min = Math.min(0, ...totals);
  const tick = niceMax(Math.max(1, ...totals, -min)) / CHART.ticks;
  const topTick = min < 0 ? Math.max(1, Math.ceil(Math.max(0, ...totals) / tick)) : CHART.ticks;
  const bottomTick = Math.floor(min / tick);
  const scale = plotH / ((topTick - bottomTick) * tick);
  const zero = CHART.top + topTick * tick * scale;
  const svg = svgEl('svg', { viewBox: `0 0 ${width} ${height}`, role: 'img' });
  const slot = plotW / Math.max(rows.length, 1);
  const barW = Math.max(1, slot - CHART.gap);

  for (let i = bottomTick; i <= topTick; i++) {
    const value = tick * i;
    const y = zero - value * scale;
    svg.append(svgEl('line', { x1: CHART.left, x2: width - CHART.right, y1: y, y2: y, class: i ? 'gridline' : 'baseline' }));
    const label = svgEl('text', { x: CHART.left - 6, y: y + 4, 'text-anchor': 'end' });
    label.textContent = format(value);
    svg.append(label);
  }
  const labelEvery = Math.ceil(rows.length / Math.max(1, Math.floor(plotW / CHART.labelSpacing)));
  rows.forEach((row, i) => {
    const x = CHART.left + i * slot + CHART.gap / 2;
    let y = zero;
    const visible = series.filter(s => row[s.key] > 0);
    const group = svgEl('g', row.partial ? { class: 'partial' } : {});
    // A refund can put the net proceeds for a day below zero.
    if (totals[i] < 0) {
      group.append(svgEl('rect', { x, y: zero, width: barW, height: -totals[i] * scale, fill: 'var(--bad)' }));
    }
    visible.forEach((s, j) => {
      const h = row[s.key] * scale;
      // Stacked segments are separated by a thin surface gap.
      const segment = Math.max(0, h - (j > 0 ? CHART.gap : 0));
      y -= h;
      const r = j === visible.length - 1 ? Math.min(CHART.radius, barW / 2, segment) : 0;
      group.append(svgEl('path', { d: roundedTop(x, y + (h - segment), barW, segment, r), fill: s.color }));
    });
    svg.append(group);
    if ((rows.length - 1 - i) % labelEvery === 0) {
      const label = svgEl('text', { x: x + barW / 2, y: height - 6, 'text-anchor': 'middle' });
      label.textContent = shortDay(row.day);
      svg.append(label);
    }
    if (row[recordedKey] === false) return;
    const hit = svgEl('rect', { x: CHART.left + i * slot, y: CHART.top, width: slot, height: plotH, class: 'hit' });
    const title = shortDay(row.day) + (row.partial ? ' (so far)' : '');
    const lines = describe(row);
    hit.addEventListener('pointermove', e => showTip(e, title, lines));
    hit.addEventListener('pointerleave', hideTip);
    svg.append(hit);
  });
  container.append(svg);
}

function showTip(event, title, lines) {
  const tip = document.getElementById('tooltip');
  tip.replaceChildren(el('div', { class: 't' }, title));
  for (const [label, value, color] of lines) {
    tip.append(el('div', { class: 'r' }, el('span', color ? { style: `--swatch:${color}` } : {}, label), el('b', {}, value)));
  }
  tip.hidden = false;
  const pad = 14;
  const rect = tip.getBoundingClientRect();
  const left = Math.min(event.clientX + pad, window.innerWidth - rect.width - 8);
  const top = event.clientY - rect.height - pad < 8 ? event.clientY + pad : event.clientY - rect.height - pad;
  tip.style.left = `${Math.max(8, left)}px`;
  tip.style.top = `${top}px`;
}

function hideTip() { document.getElementById('tooltip').hidden = true; }

function renderCharts(data) {
  barChart(document.getElementById('installs'), data.daily, [{ key: 'installs', color: 'var(--series-1)' }],
    r => [['Installs', count(r.installs)]], 'installsRecorded');
  barChart(document.getElementById('purchases'), data.daily, [{ key: 'purchases', color: 'var(--series-1)' }],
    r => [['Purchases', count(r.purchases)], ['Purchases / installs', percent(r.purchases, r.installs)]], 'purchasesRecorded');
  const used = PLATFORMS.filter(p => data.activity.some(r => r[p.key] > 0));
  document.getElementById('activity-legend').replaceChildren(...used.map(p => el('span', { style: `--swatch:${p.color}` }, p.label)));
  barChart(document.getElementById('activity'), data.activity, used,
    r => [...used.slice().reverse().map(p => [p.label, count(r[p.key]), p.color]),
      ['Active devices', count(used.reduce((s, p) => s + r[p.key], 0))], ['Watchers', count(r.watched)]]);
}

/** One series as a line over days, with a crosshair that snaps to the nearest day. */
function lineChart(container, rows, describe) {
  container.replaceChildren();
  const width = container.clientWidth || 600;
  const height = container.clientHeight || 200;
  const plotW = width - CHART.left - CHART.right;
  const plotH = height - CHART.top - CHART.bottom;
  const max = niceMax(Math.max(1, ...rows.map(r => r.value)));
  const svg = svgEl('svg', { viewBox: `0 0 ${width} ${height}`, role: 'img' });
  for (let i = 0; i <= CHART.ticks; i++) {
    const value = (max / CHART.ticks) * i;
    const y = CHART.top + plotH - (value / max) * plotH;
    svg.append(svgEl('line', { x1: CHART.left, x2: width - CHART.right, y1: y, y2: y, class: i ? 'gridline' : 'baseline' }));
    const label = svgEl('text', { x: CHART.left - 6, y: y + 4, 'text-anchor': 'end' });
    label.textContent = `$${count(value)}`;
    svg.append(label);
  }
  const step = rows.length > 1 ? plotW / (rows.length - 1) : 0;
  const points = rows.map((r, i) => [CHART.left + i * step, CHART.top + plotH - (r.value / max) * plotH]);
  if (points.length) {
    const line = points.map(([x, y], i) => `${i ? 'L' : 'M'}${x},${y}`).join('');
    const last = points[points.length - 1];
    svg.append(svgEl('path', { d: `${line}L${last[0]},${CHART.top + plotH}L${points[0][0]},${CHART.top + plotH}Z`, class: 'area' }));
    svg.append(svgEl('path', { d: line, class: 'line' }));
    svg.append(svgEl('circle', { cx: last[0], cy: last[1], r: 4, class: 'marker' }));
  }
  const labelEvery = Math.ceil(rows.length / Math.max(1, Math.floor(plotW / CHART.labelSpacing)));
  rows.forEach((r, i) => {
    if ((rows.length - 1 - i) % labelEvery !== 0) return;
    const label = svgEl('text', { x: points[i][0], y: height - 6, 'text-anchor': 'middle' });
    label.textContent = shortDay(r.day);
    svg.append(label);
  });
  const crosshair = svgEl('line', { y1: CHART.top, y2: CHART.top + plotH, class: 'crosshair', visibility: 'hidden' });
  svg.append(crosshair);
  const hit = svgEl('rect', { x: CHART.left, y: CHART.top, width: plotW, height: plotH, class: 'hit' });
  hit.addEventListener('pointermove', e => {
    if (!rows.length) return;
    const bounds = svg.getBoundingClientRect();
    const x = (e.clientX - bounds.left) * (width / bounds.width);
    const i = Math.max(0, Math.min(rows.length - 1, Math.round((x - CHART.left) / (step || 1))));
    crosshair.setAttribute('x1', points[i][0]);
    crosshair.setAttribute('x2', points[i][0]);
    crosshair.setAttribute('visibility', 'visible');
    showTip(e, shortDay(rows[i].day), describe(rows[i]));
  });
  hit.addEventListener('pointerleave', () => { crosshair.setAttribute('visibility', 'hidden'); hideTip(); });
  svg.append(hit);
  container.append(svg);
}

const MONEY_KEY = 'retroguide-stats-money-chart';
let moneyChart = (() => { try { return localStorage.getItem(MONEY_KEY) || 'total'; } catch { return 'total'; } })();
const dollars = v => `${v < 0 ? '−' : ''}$${count(Math.round(Math.abs(v)))}`;

/** The money card: the all-time take-home, big, with today, yesterday, this month and the
 *  range beside it; the chart shows the range as a running total or per day. */
function renderTakeHome(t, days) {
  const card = document.getElementById('take-home-card');
  card.hidden = !t.available;
  if (!t.available) return;
  const byDay = Object.fromEntries(t.daily.map(r => [r.day, r]));
  let total = t.daily.length ? t.daily[0].total - t.daily[0].amount : t.allTime.amount;
  let inRange = 0;
  let rangeEstimated = false;
  const rows = days.map(day => {
    const sale = byDay[day];
    if (sale) {
      total = sale.total;
      inRange += sale.amount;
      rangeEstimated = rangeEstimated || sale.estimated;
    }
    return { day, value: total, amount: sale ? sale.amount : 0, estimated: sale ? sale.estimated : false };
  });
  document.getElementById('take-home-total').textContent = usd(t.allTime);
  const span = days.length ? `${shortDay(days[0])} – ${shortDay(days[days.length - 1])}` : 'This range';
  const facts = [['Today', usd(t.today)], ['Yesterday', usd(t.yesterday)], ['This month', usd(t.thisMonth)],
    [span, usd({ amount: inRange, estimated: rangeEstimated })]];
  document.getElementById('take-home-facts').replaceChildren(...facts.flatMap(([k, v]) => [el('dt', {}, k), el('dd', {}, v)]));
  const sales = n => `${count(n)} sale${n === 1 ? '' : 's'}`;
  document.getElementById('take-home-note').textContent =
    `After Apple's commission and taxes, in US dollars · Apple's sales reports through ${shortDay(t.through)}` +
    (t.estimatedPurchases ? ` · ≈ includes ${sales(t.estimatedPurchases)} Apple hasn't reported yet, estimated` : '') +
    (t.unmatchedPurchases ? ` · ${sales(t.unmatchedPurchases)} recorded here ${t.unmatchedPurchases === 1 ? 'isn’t' : 'aren’t'} in Apple's reports and ${t.unmatchedPurchases === 1 ? 'isn’t' : 'aren’t'} counted` : '');
  const starts = dayStarts(latest);
  const dayKind = `day starts ${t.dayZone === 'America/Los_Angeles' ? starts.pacific : starts.apple}`;
  document.getElementById('take-home-range').textContent =
    moneyChart === 'daily' ? `Take-home per day (${dayKind})` : `Running total (${dayKind})`;
  document.querySelectorAll('[data-money]').forEach(b => b.setAttribute('aria-pressed', String(b.dataset.money === moneyChart)));
  const describe = r => [['That day', usd({ amount: r.amount, estimated: r.estimated })],
    ['Running total', usd({ amount: r.value, estimated: false })]];
  const chart = document.getElementById('take-home');
  if (moneyChart === 'daily') {
    barChart(chart, rows, [{ key: 'amount', color: 'var(--series-1)' }], describe, 'recorded', dollars);
  } else {
    lineChart(chart, rows, describe);
  }
}

document.querySelectorAll('[data-money]').forEach(button => button.addEventListener('click', () => {
  moneyChart = button.dataset.money;
  try { localStorage.setItem(MONEY_KEY, moneyChart); } catch { /* a per-viewer convenience only */ }
  if (latest) renderTakeHome(latest.takeHome, latest.takeHome.days ?? latest.activity.map(r => r.day));
}));

function renderFunnel(f) {
  const box = document.getElementById('funnel');
  document.getElementById('funnel-note').textContent = f.since
    ? `Installs first seen since ${shortDay(f.since)} · share of those installs`
    : 'Nothing recorded yet';
  const base = f.steps[0]?.count || 0;
  box.replaceChildren(...f.steps.map((step, i) => {
    const share = base ? (100 * step.count) / base : 0;
    const num = el('div', { class: 'num' }, `${count(step.count)} `, el('small', {}, i ? percent(step.count, base) : ''));
    return el('div', { class: 'row' }, el('div', {}, step.label),
      el('div', { class: 'track' }, el('div', { class: 'bar', style: `width:${share}%` })), num);
  }));
}

// ---- Tables -----------------------------------------------------------------

/** headers: [label, numeric?]; rows: arrays of cells, or { group: title }. */
function table(headers, rows) {
  if (!rows.length) return el('p', { class: 'empty' }, 'Nothing in this range');
  const head = el('tr', {}, ...headers.map(([text, numeric]) => el('th', numeric ? { class: 'n' } : {}, text)));
  const body = rows.map(row => row.group
    ? el('tr', { class: 'group' }, el('td', { colspan: headers.length }, row.group))
    : el('tr', {}, ...row.map((cell, i) => el('td', headers[i][1] ? { class: 'n' } : {}, cell))));
  return el('table', {}, head, ...body);
}

function renderTables(data) {
  const reasons = [];
  for (const [key, title] of Object.entries(REASON_GROUPS)) {
    if (!data.reasons[key]?.length) continue;
    reasons.push({ group: title });
    for (const [reason, devices] of data.reasons[key]) reasons.push([REASONS[reason] || reason, count(devices)]);
  }
  document.getElementById('reasons').replaceChildren(table([['Reason'], ['Devices', true]], reasons));

  const { currencies, free, unknownPrice, refunded } = data.sales;
  const left = [free && `${count(free)} free`, unknownPrice && `${count(unknownPrice)} with no price`,
    refunded && `${count(refunded)} refunded`].filter(Boolean);
  document.getElementById('sales-note').textContent =
    'Price paid, before Apple’s cut; currencies aren’t converted' + (left.length ? ` · not counted: ${left.join(', ')}` : '');
  document.getElementById('sales').replaceChildren(table([['Currency'], ['Purchases', true], ['Sales', true]],
    currencies.map(s => [s.currency ?? 'Unknown', count(s.purchases), price(s.amountMilli, s.currency)])));

  document.getElementById('recent').replaceChildren(table([['When'], ['Device'], ['Country'], ['Price', true]],
    data.recent.map(p => [p.time, PLATFORM_NAMES[p.platform] ?? NOT_REPORTED, countryName(p), price(p.priceMilli, p.currency)])));

  document.getElementById('countries').replaceChildren(table([['Country'], ['Installs', true], ['Purchases', true]],
    data.countries.map(c => [countryName(c, 'Not reported'), count(c.installs), count(c.purchases)])));

  document.getElementById('versions').replaceChildren(table([['Version'], ['Devices', true]],
    data.versions.map(v => [v.version, count(v.devices)])));
}


// ---- Finding and keeping people, playback, Pro, stability ---------------------

const SOURCES = { search: 'App Store search', browse: 'App Store browse', web: 'Web link', app: 'Another app', other: 'Other' };
const DEVICES = { iPhone: 'iPhone', iPad: 'iPad', AppleTV: 'Apple TV', Mac: 'Mac', other: 'Other' };
const PLAYER_NAMES = { retroguide: 'RetroGuide Player', apple: 'Apple Player' };
const WATCH_TIMES = { '15m': '15 minutes', '1h': '1 hour', '3h': '3 hours', '6h': '6 hours' };
const PRO_ENTRIES = {
  settings: 'Settings', theme: 'Themes', channels: 'Custom channels', favorites: 'Favorites', guide: 'Guide',
  reminders: 'Reminders', setup: 'Setup', servers: 'Another server', schedule: 'Schedule options',
  topShelf: 'Top Shelf', widgets: 'Widgets', notice: 'Notice in the guide', other: 'Other', unknown: 'Not recorded (before 1.11.4)',
};
const PURCHASE_STEPS = {
  started: 'Tapped Buy', completed: 'Bought', pending: 'Waiting for approval', cancelled: 'Cancelled',
  failed: 'Failed', unverified: 'Paid, not verified',
};
const RATING_DEFERRALS = {
  watchTime: 'Too little watch time',
  settling: 'First two minutes',
  cooldown: 'Between requests',
  playback: 'Playback not live',
  ad: 'Ad due or showing',
};

function renderRatings(rating) {
  const store = latest?.appStore?.ratings ?? [];
  const rows = store.map(r => [countryName({ country: r.region, region: r.region }), count(r.count), `${r.average.toFixed(1)} ★`]);
  document.getElementById('ratings').replaceChildren(table([['Storefront'], ['Ratings', true], ['Average', true]], rows));
  const platforms = (rating.byPlatform ?? []).map(r => [
    PLATFORM_NAMES[r.platform] ?? r.platform,
    r.platform === 'AppleTV' ? '—' : count(r.requests), count(r.manual),
  ]);
  platforms.push(['All devices', count(rating.ratingRequested), count(rating.rateTapped)]);
  document.getElementById('rating-platforms').replaceChildren(
    table([['Device'], ['Requested', true], ['Opened Rate', true]], platforms));
  const routes = rating.tvSources ?? {};
  const tv = document.getElementById('rating-tv');
  tv.textContent = `Apple TV devices by source · Settings ${count(routes.settings ?? 0)} · Help and About ${count(routes.help ?? 0)}`;
  tv.hidden = !Object.keys(routes).length;
  const deferrals = Object.entries(rating.deferred ?? {}).sort((a, b) => b[1] - a[1]);
  document.getElementById('rating-deferrals').replaceChildren(deferrals.length
    ? table([['Reason'], ['Devices', true]], deferrals.map(([k, n]) => [RATING_DEFERRALS[k] ?? k, count(n)]))
    : el('p', { class: 'empty' }, 'No deferral reports in this period.'));
}

/** Each share uses the preceding step unless the rows are independent totals. */
function steps(container, rows, showShares = true) {
  container.replaceChildren(...rows.map((step, i) => {
    const base = rows[0].count || 0;
    const share = base ? (100 * step.count) / base : 0;
    const note = showShares && i ? percent(step.count, rows[i - 1].count) : '';
    return el('div', { class: 'row' }, el('div', {}, step.label),
      el('div', { class: 'track' }, el('div', { class: 'bar', style: `width:${Math.max(share, 0.5)}%` })),
      el('div', { class: 'num' }, `${count(step.count)} `, el('small', {}, note)));
  }));
}

function renderStore(a) {
  const byId = id => document.getElementById(id);
  if (!a.available) {
    byId('store-note').textContent = "Apple's App Store reports haven't been fetched yet";
    ['store-funnel', 'store-sources', 'store-devices', 'apple-usage'].forEach(id => byId(id).replaceChildren());
    byId('apple-usage-note').textContent = '';
    return;
  }
  const t = a.totals;
  const breakdown = a.hasDownloadSources
    ? ` · ${count(t.pageDownloads)} from the product page, ${count(t.listDownloads)} directly from lists, ${count(t.downloads - t.pageDownloads - t.listDownloads)} elsewhere`
    : '';
  byId('store-note').textContent = `Apple's reports through ${shortDay(a.through)} · first-time downloads${breakdown}`;
  steps(byId('store-funnel'), [
    { label: 'Impressions', count: t.impressions }, { label: 'Page views', count: t.pageViews },
    { label: 'First downloads', count: t.downloads }], false);
  const split = (rows, names, key) => rows.map(r => [names[r[key]] ?? r[key], count(r.impressions), count(r.pageViews),
    count(r.downloads), a.hasDownloadSources ? percent(r.pageDownloads, r.pageViews) : NOT_REPORTED]);
  const heads = label => [[label], ['Impr.', true], ['Views', true], ['Downloads', true], ['Page rate', true]];
  byId('store-sources').replaceChildren(table(heads('Source'), split(a.bySource, SOURCES, 'source')));
  byId('store-devices').replaceChildren(table(heads('Device'), split(a.byDevice, DEVICES, 'device')));
  const share = a.optInShare == null ? 'an unknown share' : `about ${Math.round(100 * a.optInShare)}%`;
  byId('apple-usage-note').textContent =
    `Only from people who share analytics with developers: ${share} of those downloading in this range, so real numbers are higher`;
  const minutes = t.sessions ? t.sessionSeconds / t.sessions / 60 : 0;
  byId('apple-usage').replaceChildren(table([['Measure'], ['Count', true]], [
    ['Redownloads (everyone)', count(t.redownloads)], ['Deletions', count(t.deletions)], ['Sessions', count(t.sessions)],
    ['Average session', t.sessions ? `${minutes.toFixed(1)} min` : NOT_REPORTED]]));
}

function renderRetention(r) {
  const byId = id => document.getElementById(id);
  byId('retention-note').textContent = r.since
    ? `Installs first seen since ${shortDay(r.since)} that opened the app again that many days later · only installs old enough to count`
    : 'Nothing recorded yet';
  byId('retention').replaceChildren(table([['Day'], ['Installs', true], ['Came back', true], ['Share', true]],
    r.days.map(d => [`Day ${d.day}`, count(d.installs), count(d.returned), percent(d.returned, d.installs)])));
  const w = r.firstWatch;
  byId('first-watch').replaceChildren(w ? table([['When'], ['Installs', true], ['Share', true]], [
    ['The first day', count(w.sameDay), percent(w.sameDay, w.installs)],
    ['Within a week', count(w.withinWeek), percent(w.withinWeek, w.installs)],
    ['Later', count(w.later), percent(w.later, w.installs)],
    ['Not yet', count(w.installs - w.sameDay - w.withinWeek - w.later), percent(w.installs - w.sameDay - w.withinWeek - w.later, w.installs)],
  ]) : el('p', { class: 'empty' }, 'Nothing in this range'));
}

function renderPlayback(p) {
  const byId = id => document.getElementById(id);
  const players = p.players.filter(x => x.played || x.failed || x.stalled);
  byId('players').replaceChildren(table([['Player'], ['Played', true], ['No Signal', true], ['Buffering', true]],
    players.map(x => [PLAYER_NAMES[x.player], count(x.played), percent(x.failed, x.played), percent(x.stalled, x.played)])));
  const times = Object.keys(players[0]?.tuneTimes ?? {});
  byId('tune-times').replaceChildren(players.length ? table([['Time'], ...players.map(x => [PLAYER_NAMES[x.player], true])],
    times.map(t => [t.replace('-', '–'), ...players.map(x => count(x.tuneTimes[t]))])) : el('p', { class: 'empty' }, 'Nothing in this range'));
  const reasons = [];
  for (const x of players) {
    if (!x.reasons.length) continue;
    reasons.push({ group: PLAYER_NAMES[x.player] });
    for (const [reason, n] of x.reasons) reasons.push([REASONS[reason] || reason, count(n)]);
  }
  byId('player-reasons').replaceChildren(table([['Reason'], ['Device-days', true]], reasons));
  byId('watch-time-note').textContent = p.watchDays
    ? `Of ${count(p.watchDays)} device-days that played, how many reached at least…` : 'Nothing in this range';
  steps(byId('watch-time'), p.watchDays ? [{ label: 'Played', count: p.watchDays },
    ...Object.entries(p.watchTime).map(([k, n]) => ({ label: WATCH_TIMES[k], count: n }))] : []);
}

function renderProAndStability(pro, s) {
  const byId = id => document.getElementById(id);
  byId('pro-entries').replaceChildren(table([['From'], ['Devices', true]], pro.entries.map(([e, n]) => [PRO_ENTRIES[e] ?? e, count(n)])));
  byId('pro-steps').replaceChildren(table([['Step'], ['Devices', true]],
    pro.steps.filter(([, n]) => n).map(([step, n]) => [PURCHASE_STEPS[step] ?? step, count(n)])));
  renderRatings(pro.rating);
  byId('crashes').replaceChildren(table([['Build'], ['Crashed', true], ['Hung', true]],
    s.builds.map(b => [b.build, count(b.crashed), count(b.hung)])));
  byId('systems').replaceChildren(table([['System'], ['Devices', true]], s.systems.map(([name, n]) => [name, count(n)])));
}

// ---- Loading ----------------------------------------------------------------

function renderWeekly(report) {
  const box = document.getElementById('weekly');
  box.hidden = !report;
  if (!report) return;
  const period = row => shortDay(row.start) + ' – ' + shortDay(row.end);
  const updated = new Date(report.asOf * 1000);
  const current = report.reach.at(-1);
  const change = current.searchDownloads - report.reach[0].searchDownloads;
  const delta = change > 0 ? '+' + count(change) : count(change);
  document.getElementById('weekly-note').textContent =
    `${period(current)} · ${count(current.searchDownloads)} search downloads (${delta}) · Updated ${updated.toLocaleString()}`;
  document.getElementById('weekly-dates').textContent =
    `Discovery through ${shortDay(report.discoveryThrough)} · Downloads through ${shortDay(report.downloadsThrough)}`;
  function compare(id, data, fields) {
    const headers = [['Measure'], ...data.map(r => [period(r), true])];
    const rows = fields.map(([label, key]) => [label, ...data.map(r => {
      const value = typeof key === 'function' ? key(r) : r[key];
      return value == null ? NOT_REPORTED : typeof value === 'number' ? count(value) : value;
    })]);
    document.getElementById(id).replaceChildren(table(headers, rows));
  }
  compare('weekly-search', report.reach, [
    ['Search impressions', 'searchImpressions'], ['First downloads from search', 'searchDownloads'],
    ['US iPhone search impressions', 'phoneImpressions'], ['US iPhone search downloads', 'phoneDownloads'],
    ['US iPhone downloads per 100 impressions', r => r.phoneImpressions ? (100*r.phoneDownloads/r.phoneImpressions).toFixed(2) : null],
    ['First downloads from web and app links', 'referrals'],
    ['Web links, all sites', 'webReferrals'], ['Links in apps', 'appReferrals'],
    ['All first downloads', 'allDownloads']
  ]);
  document.getElementById('weekly-website').hidden = !report.website?.length;
  if (report.website?.length) {
    compare('weekly-links', report.website, [
      ['Homepage', 'homepage'], ['Plex', 'plex'], ['Jellyfin', 'jellyfin'], ['Retro TV', 'retro'],
      ['From retroguide.tv, including tracked links', 'siteReferrer']
    ]);
  }
  compare('weekly-pages', report.pages, [
    ['Impressions', 'impressions'], ['Page views', 'views'], ['First downloads', 'downloads'],
    ['From search', 'search'], ['Pro purchases', 'purchases']
  ]);
  const action = key => row => row.milestones ? row[key] : null;
  compare('weekly-setup', report.setup, [
    ['Registrations', 'registrations'], ['Played a program', 'watched'],
    ['Started watching', r => percent(r.watched, r.registrations)], ['Watched 15 minutes', 'minutes15'],
    ['Empty result on either service', 'noServer'], ['Both services empty', 'both'],
    ['Opened setup help', action('help')], ['Previewed guide', action('preview')],
    ['Connected after preview', action('previewConnected')], ['Played after preview', action('previewWatched')],
    ['Paid purchases', 'paid'], ['Refunds processed', 'refunds']
  ]);
  compare('weekly-plex', report.setup, [
    ['Started linking', 'plexLink'], ['Opened Plex on this device', 'plexOpened'],
    ['Closed sign-in', 'plexClosed'], ['Sign-in failed', 'plexSignInFailed'],
    ['Approved sign-in', 'plexAuthorized'], ['Reached server list', 'plexLists'],
    ['Had a usable server', 'plexUsableServers'], ['No usable server', 'plexEmpty'],
    ['No server on account', 'plexAccountEmpty'], ['Missing access', 'plexMissingAccess'],
    ['Missing address', 'plexMissingAddress'], ['Checked invitations', 'plexOpenInvitations'],
    ['Switched accounts', action('plexSwitched')], ['Found a server after switching', 'plexSwitchFoundServers'],
    ['Connected to Plex', 'plexSaved']
  ]);
  compare('weekly-jellyfin', report.setup, [
    ['Opened Jellyfin setup', 'jellyfinStart'], ['Started local search', 'jellySearched'],
    ['No local network', 'jellyfinNoLocalNetwork'], ['Search found nothing', 'jellyfinEmpty'],
    ['Submitted address', action('jellySubmitted')], ['No answer at address', 'jellyNoAnswer'],
    ['Reached sign-in by search', 'jellyfinDiscoveredSignIn'], ['Connected after search sign-in', 'jellyfinDiscoveredSaved'],
    ['Reached sign-in by address', 'jellyfinAddressSignIn'], ['Connected after address sign-in', 'jellyfinAddressSaved'],
    ['Connected to Jellyfin', 'jellySaved']
  ]);
  compare('weekly-recovery', report.setup, [
    ['Tried again after an empty result', action('retries')], ['Connected after retry', action('retryConnected')],
    ['Submitted address after empty search', action('manual')], ['Plex connected after empty list', 'plexRetrySaved'],
    ['Jellyfin connected after empty search', 'jellyRetrySaved'], ['Connected after either miss', 'connected'],
    ['Played after either miss', 'recovered'], ['Late connections after a miss', 'lateConnected']
  ]);
}

function render(data) {
  latest = data;
  renderStatus(data);
  renderTiles(data.headline, dayStarts(data));
  renderTakeHome(data.takeHome, data.takeHome.days ?? data.activity.map(r => r.day));
  const first = data.daily[0]?.day;
  document.getElementById('range-note').textContent =
    first ? `Charts and tables below cover ${shortDay(first)} – ${shortDay(data.daily[data.daily.length - 1].day)}` : '';
  renderCharts(data);
  renderFunnel(data.funnel);
  renderTables(data);
  renderStore(data.appStore);
  renderWeekly(data.weekly);
  renderRetention(data.retention);
  renderPlayback(data.playback);
  renderProAndStability(data.pro, data.stability);
}

async function load() {
  const seq = ++requestSeq;
  document.querySelectorAll('[data-days]').forEach(b => b.setAttribute('aria-pressed', String(Number(b.dataset.days) === days)));
  try {
    const response = await fetch(`data?days=${days}`, { cache: 'no-store' });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const data = await response.json();
    if (seq === requestSeq) render(data);
  } catch (error) {
    if (seq !== requestSeq) return;
    const status = document.getElementById('status');
    status.className = 'status stale';
    status.textContent = `Couldn't refresh (${error.message}). Showing the last numbers.`;
  } finally {
    if (seq === requestSeq) document.body.classList.remove('loading');
  }
}

document.querySelectorAll('[data-days]').forEach(button => button.addEventListener('click', () => {
  days = Number(button.dataset.days);
  saveRange(days);
  // Keep the current charts, dimmed, until the new range arrives.
  document.body.classList.add('loading');
  load();
}));
let resizeTimer;
window.addEventListener('resize', () => { clearTimeout(resizeTimer); resizeTimer = setTimeout(() => latest && render(latest), 150); });
setInterval(load, REFRESH_MS);
load();
