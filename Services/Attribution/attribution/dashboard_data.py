"""Read-only summaries for the private dashboard.

Two kinds of day appear, and the page names both:
- Installs and purchases have exact times, so they are grouped by local day in
  `DASHBOARD_TIMEZONE` (an IANA name such as Europe/London; UTC when unset).
- App activity (devices active, programs watched, setup steps) arrives as one
  mark per device per UTC day, so it can only be grouped by UTC day.

Take-home pay comes from Apple, not this service: `DASHBOARD_PROCEEDS_FILE` names a
JSON file of Apple's purchase reports ({"rows": [{date, territory, purchases,
proceedsUSD, salesUSD}], "dayZone", "through"}), which say what each sale paid out after
Apple's commission and taxes, per day in `dayZone`. Days through `through` are final;
purchases after it are estimated from those figures. (A file without "through" is
treated as UTC days that keep filling in for a few days.)
`DASHBOARD_STORE_FILE` names Apple's App Store reports the same way ({"rows": [{date,
metric, source, device, count}]}): impressions, product page views, downloads,
deletions and sessions, per UTC day.
"""
from collections import defaultdict
from datetime import date, datetime, timedelta, timezone
import json
import os
import sqlite3
from pathlib import Path
from zoneinfo import ZoneInfo
from .countries import alpha2

DEFAULT_TIMEZONE = 'UTC'
RECENT_PURCHASES = 15
# Apple's purchase reports keep filling in for about this many days after a day ends.
LATE_REPORT_DAYS = 4
# A country's per-sale payout counts as exact when its last few sales paid the same.
EXACT_SALES = 3
CENT = 0.005
MILLIS = 1000
PLATFORMS = ('iPhone', 'iPad', 'AppleTV', 'Mac')
WHY = ('playbackFailed', 'setupProblem', 'setupFailed', 'libraryFailed')
# Setup and viewing steps, in the order people reach them.
FUNNEL = (('serverConnected', 'Server connected'), ('lineupReady', 'Channels built'),
          ('watched', 'Watched a program'), ('proViewed', 'Opened Pro page'), ('purchased', 'Bought Pro'))
# Days after the first one that retention looks at.
RETENTION_DAYS = (1, 7, 30)
PLAYERS = ('retroguide', 'apple')
TUNE_TIMES = ('0-1s', '1-3s', '3-10s', '10s+')
WATCH_TIMES = ('15m', '1h', '3h', '6h')
PURCHASE_STEPS = ('started', 'completed', 'pending', 'cancelled', 'failed', 'unverified')
STORE_METRICS = ('impressions', 'pageViews', 'downloads', 'redownloads', 'deletions', 'sessions', 'sessionSeconds',
                 'downloadingUsers', 'optedIn')
SYSTEM_NAMES = {'iPhone': 'iOS', 'iPad': 'iPadOS', 'AppleTV': 'tvOS', 'Mac': 'iOS on Mac'}

def connect(path):
    """A connection that cannot write, even by mistake."""
    db = sqlite3.connect(f'file:{path}?mode=ro', uri=True, timeout=10)
    db.row_factory = sqlite3.Row
    return db

def local_zone():
    return ZoneInfo(os.getenv('DASHBOARD_TIMEZONE', DEFAULT_TIMEZONE))

def summary(path, days, now=None):
    """Everything the page shows; ranged parts cover the last `days` days (0 = all).

    Local-day data (installs, purchases) and UTC-day data (activity) each get
    their own bounds over the same number of days, and every series says from
    which day it was recorded, so a series never looks empty before it began.
    """
    zone = local_zone()
    now = now or datetime.now(timezone.utc)
    today, utc_today = now.astimezone(zone).date(), now.date()
    db = connect(path)
    try:
        installs = [{'id': r['id'], 'day': local_day(r['first_seen'], zone), 'utcDay': local_day(r['first_seen'], timezone.utc)}
                    for r in db.execute('SELECT id, first_seen FROM installations')]
        purchases = [dict(r) for r in db.execute(
            '''SELECT purchased_at, price, currency, storefront, account_token, revoked_at FROM purchases
               WHERE environment='Production' AND ownership='PURCHASED' ORDER BY purchased_at''')]
        usage = db.execute('SELECT installation, name, detail, day, platform, version FROM usage_events').fetchall()
        context_rows = [dict(r) for r in db.execute('SELECT * FROM installation_context')]
    finally:
        db.close()
    contexts = {r['installation']: r['storefront'] for r in context_rows}
    systems = {r['installation']: r.get('os') for r in context_rows}
    for p in purchases:
        p['day'] = local_day(p['purchased_at'], zone)
    paid = [p for p in purchases if (p['price'] or 0) > 0 and p['revoked_at'] is None]
    since = {'installs': min((i['day'] for i in installs), default=None),
             'purchases': min((p['day'] for p in purchases), default=None),
             'activity': min((date.fromisoformat(r['day']) for r in usage), default=None)}
    if days > 0:
        start, utc_start = today - timedelta(days=days - 1), utc_today - timedelta(days=days - 1)
    else:
        start = min([d for d in since.values() if d] + [today])
        utc_start = min(start, utc_today)
    return {
        'timezone': str(zone),
        # When the database file last changed: on a copy, when it was copied.
        'dataAsOf': datetime.fromtimestamp(os.path.getmtime(path), timezone.utc).isoformat(),
        'since': {k: v.isoformat() if v else None for k, v in since.items()},
        'headline': headline(installs, paid, usage, today, utc_today),
        'daily': daily(installs, paid, start, today, since),
        'activity': activity(usage, utc_start, utc_today, since['activity']),
        'funnel': funnel(installs, paid, usage, utc_start, since['activity']),
        'reasons': reasons(usage, utc_start),
        'sales': sales(purchases, start),
        'countries': countries(installs, paid, contexts, start),
        'versions': versions(usage, utc_start),
        'recent': recent(paid, usage, zone, start),
        'takeHome': take_home(os.getenv('DASHBOARD_PROCEEDS_FILE'), paid, today, utc_today, utc_start),
        'appStore': app_store(os.getenv('DASHBOARD_STORE_FILE'), utc_start),
        'retention': retention(installs, usage, utc_start, utc_today, since['activity']),
        'playback': playback(usage, utc_start),
        'pro': pro(usage, utc_start),
        'stability': stability(usage, systems, utc_start),
    }

def app_store(path, utc_start):
    """Apple's App Store reports over the range: totals, and the App Store figures by
    where people came from and by device. Deletions and sessions count only people
    who share analytics with developers; `optInShare` says what share that is."""
    try:
        stored = json.loads(Path(path).read_text()) if path else {}
        rows = stored['rows'] if stored else None
    except (OSError, ValueError, KeyError):
        stored, rows = {}, None
    if not rows:
        return {'available': False}
    start = utc_start.isoformat()
    totals = defaultdict(int)
    by = {'source': defaultdict(lambda: defaultdict(int)), 'device': defaultdict(lambda: defaultdict(int))}
    for r in rows:
        if r['date'] < start:
            continue
        totals[r['metric']] += r['count']
        if r['metric'] in ('impressions', 'pageViews', 'downloads'):
            by['source'][r['source']][r['metric']] += r['count']
            by['device'][r['device']][r['metric']] += r['count']
    def split(kind):
        return sorted(({kind: k, **{m: v[m] for m in ('impressions', 'pageViews', 'downloads')}} for k, v in by[kind].items()),
                      key=lambda r: (-r['downloads'], -r['pageViews']))
    return {
        'available': True, 'through': max(r['date'] for r in rows),
        'totals': {m: totals[m] for m in STORE_METRICS},
        'optInShare': totals['optedIn'] / totals['downloadingUsers'] if totals['downloadingUsers'] else None,
        'bySource': split('source'), 'byDevice': split('device'),
        # Star ratings on the App Store right now, per country (not limited to the range).
        'ratings': sorted(({'region': k, **v} for k, v in stored.get('ratings', {}).items()), key=lambda r: -r['count']),
    }

def retention(installs, usage, utc_start, utc_today, since):
    """Of the installs first seen in the range, how many opened the app again 1, 7 and
    30 days later (only installs old enough to have had that day), and how soon
    they first watched something."""
    if since is None:
        return {'days': [], 'firstWatch': None}
    active, watched = defaultdict(set), defaultdict(set)
    for r in usage:
        if r['name'] == 'active':
            active[r['installation']].add(r['day'])
        elif r['name'] == 'watched':
            watched[r['installation']].add(r['day'])
    first = max(utc_start, since)
    cohort = [(i['id'], i['utcDay']) for i in installs if first <= i['utcDay'] < utc_today]
    days = []
    for n in RETENTION_DAYS:
        eligible = [(i, d) for i, d in cohort if d + timedelta(days=n) < utc_today]
        back = sum((d + timedelta(days=n)).isoformat() in active[i] for i, d in eligible)
        days.append({'day': n, 'installs': len(eligible), 'returned': back})
    soon = defaultdict(int)
    for i, d in cohort:
        if watched[i]:
            gap = (date.fromisoformat(min(watched[i])) - d).days
            soon['sameDay' if gap <= 0 else 'withinWeek' if gap < 7 else 'later'] += 1
    return {'since': first.isoformat(), 'days': days,
            'firstWatch': {'installs': len(cohort), 'sameDay': soon['sameDay'], 'withinWeek': soon['withinWeek'],
                           'later': soon['later']}}

def device_days(usage, start, name):
    """{detail: {(installation, day)}} for event `name` from `start` on."""
    seen = defaultdict(set)
    for r in usage:
        if r['name'] == name and r['day'] >= start:
            seen[r['detail']].add((r['installation'], r['day']))
    return seen

def playback(usage, utc_start):
    """Per player: device-days that played, hit No Signal or buffered, why, and how long
    channel changes took. Plus how long devices watched on the days they watched.
    Recorded from 1.11.4 on; `played` is the denominator for every share."""
    start = utc_start.isoformat()
    played, failed = device_days(usage, start, 'played'), device_days(usage, start, 'playerFailed')
    stalled, tuned = device_days(usage, start, 'playerStalled'), device_days(usage, start, 'tuneTime')
    def of(player, seen):
        return {k.split('.', 1)[1]: v for k, v in seen.items() if k.startswith(player + '.')}
    players = []
    for player in PLAYERS:
        failures, stalls, times = of(player, failed), of(player, stalled), of(player, tuned)
        players.append({
            'player': player, 'played': len(played.get(player, ())),
            'failed': len(set().union(*failures.values())), 'stalled': len(set().union(*stalls.values())),
            'reasons': sorted(((r, len(v)) for r, v in failures.items()), key=lambda x: -x[1]),
            'tuneTimes': {t: len(times.get(t, ())) for t in TUNE_TIMES},
        })
    reached = device_days(usage, start, 'watchTime')
    watch_days = set().union(*played.values()) if played else set()
    return {'players': players, 'watchDays': len(watch_days), 'watchTime': {t: len(reached.get(t, ())) for t in WATCH_TIMES}}

def pro(usage, utc_start):
    """Devices that opened the Pro page, by where from, and the steps of buying it.
    Where-from and purchase steps are recorded from 1.11.4 on (earlier: 'unknown')."""
    start = utc_start.isoformat()
    entries, steps, rating = defaultdict(set), defaultdict(set), defaultdict(set)
    for r in usage:
        if r['day'] < start:
            continue
        if r['name'] == 'proViewed':
            entries[r['detail'] or 'unknown'].add(r['installation'])
        elif r['name'] == 'proPurchase':
            steps[r['detail']].add(r['installation'])
        elif r['name'] in ('ratingRequested', 'rateTapped'):
            rating[r['name']].add(r['installation'])
    return {'entries': sorted(((e, len(i)) for e, i in entries.items()), key=lambda x: -x[1]),
            'steps': [(s, len(steps.get(s, ()))) for s in PURCHASE_STEPS],
            'rating': {k: len(rating.get(k, ())) for k in ('ratingRequested', 'rateTapped')}}

def stability(usage, systems, utc_start):
    """Devices with a crash or hang (MetricKit, iPhone and iPad) per build, and devices
    active in the range by system version (as each last reported it)."""
    start = utc_start.isoformat()
    builds = defaultdict(lambda: {'crashed': set(), 'hung': set()})
    platform_of = {}
    for r in usage:
        if r['day'] < start:
            continue
        if r['name'] in ('crashed', 'hung'):
            builds[r['detail']][r['name']].add(r['installation'])
        elif r['name'] == 'active':
            platform_of[r['installation']] = r['platform']
    counts = defaultdict(int)
    for install, platform in platform_of.items():
        version = systems.get(install)
        counts[f"{SYSTEM_NAMES.get(platform, platform)} {version}" if version else f"{SYSTEM_NAMES.get(platform, platform)} (not reported)"] += 1
    return {'builds': sorted(({'build': b, 'crashed': len(v['crashed']), 'hung': len(v['hung'])} for b, v in builds.items()),
                             key=lambda r: r['build'], reverse=True),
            'systems': sorted(counts.items(), key=lambda x: -x[1])}

def take_home(path, paid, today, utc_today, utc_start):
    """What Apple pays out, in US dollars, per day in the report's own time zone (`dayZone`:
    Pacific for Apple's sales reports, UTC for older files).

    Apple's own figures count wherever it has reported. Its last few days fill in
    late, so for those days (and since) any purchase this service saw that Apple
    hasn't reported yet is estimated from what sales in the same App Store country
    paid, or from the average sale where there's none yet.

    Today and yesterday follow the local days of the purchase counts beside them:
    each of those purchases is valued at what Apple paid per sale in its country,
    exactly where that has always been the same amount (a US sale: $7.00).
    """
    try:
        report = json.loads(Path(path).read_text()) if path else {}
        rows = report['rows'] if report else None
    except (OSError, ValueError, KeyError):
        rows = None
    if not rows:
        return {'available': False}
    zone_name = report.get('dayZone', 'UTC')
    zone = ZoneInfo(zone_name)
    reported, reported_count = defaultdict(float), defaultdict(int)
    # Per sale, newest first, for each country: prices change, so the latest counts.
    per_sale = defaultdict(list)
    for row in sorted(rows, key=lambda r: r['date'], reverse=True):
        reported[row['date']] += row['proceedsUSD']
        reported_count[row['date']] += row['purchases']
        if row['purchases']:
            per_sale[row['territory']].append(row['proceedsUSD'] / row['purchases'])
    final = report.get('through')
    through = final or max(reported)
    latest = [amounts[0] for amounts in per_sale.values()]
    fallback = sum(latest) / len(latest) if latest else 0.0
    def estimate(purchase):
        amounts = per_sale.get(alpha2(purchase['storefront']) or '')
        return amounts[0] if amounts else fallback
    def exact(purchase):
        # The same amount for this country's recent sales: no taxes or rates moving it.
        recent = per_sale.get(alpha2(purchase['storefront']) or '', [])[:EXACT_SALES]
        return len(recent) == EXACT_SALES and max(recent) - min(recent) < CENT
    seen = defaultdict(list)
    for p in paid:
        seen[local_day(p['purchased_at'], zone).isoformat()].append(p)
    # Final reports: only days Apple hasn't published are estimated. Older files keep
    # filling in for a few days, so their last few days are estimated too.
    estimate_from = (date.fromisoformat(through) + timedelta(days=1) if final
                     else date.fromisoformat(through) - timedelta(days=LATE_REPORT_DAYS)).isoformat()
    estimated, estimated_count, unmatched = defaultdict(float), 0, 0
    for day, purchases in seen.items():
        missing = len(purchases) - reported_count.get(day, 0)
        if missing <= 0:
            continue
        if day >= estimate_from:
            estimated[day] = sum(estimate(p) for p in purchases[-missing:])
            estimated_count += missing
        else:
            # Seen here, but Apple's final report for that day doesn't have it: not money.
            unmatched += missing
    days = sorted(set(reported) | set(estimated))
    running, series = 0.0, []
    for day in days:
        amount = reported.get(day, 0.0) + estimated.get(day, 0.0)
        running += amount
        if day >= utc_start.isoformat():
            series.append({'day': day, 'amount': round(amount, 2), 'estimated': day in estimated, 'total': round(running, 2)})
    def on(day):
        bought = [p for p in paid if p['day'] == day]
        return {'amount': round(sum(estimate(p) for p in bought), 2), 'estimated': not all(exact(p) for p in bought)}
    # The month and the chart's days follow the money's own days, not UTC's: a Pacific
    # day ends at 2 AM Central, so a UTC month would start (and a UTC day appear) early.
    zone_today = datetime.now(zone).date()
    month = zone_today.replace(day=1).isoformat()
    chart_days = [(utc_start + timedelta(days=n)).isoformat() for n in range((zone_today - utc_start).days + 1)]
    return {
        'available': True, 'through': through, 'estimatedPurchases': estimated_count,
        'unmatchedPurchases': unmatched, 'dayZone': zone_name,
        'today': on(today), 'yesterday': on(today - timedelta(days=1)),
        'allTime': {'amount': round(running, 2), 'estimated': bool(estimated)},
        'thisMonth': {'amount': round(sum(reported.get(d, 0.0) + estimated.get(d, 0.0) for d in days if d >= month), 2),
                      'estimated': any(d >= month for d in estimated)},
        'daily': series, 'days': chart_days,
    }

def local_day(millis, zone):
    return datetime.fromtimestamp(millis / MILLIS, timezone.utc).astimezone(zone).date()

def headline(installs, paid, usage, today, utc_today):
    """Today, yesterday and all time for each headline number."""
    yesterday, utc_yesterday = today - timedelta(days=1), (utc_today - timedelta(days=1)).isoformat()
    def counted(days):
        return {'today': days.count(today), 'yesterday': days.count(yesterday), 'allTime': len(days)}
    def devices(name):
        on = lambda day: len({r['installation'] for r in usage if r['name'] == name and r['day'] == day})
        return {'today': on(utc_today.isoformat()), 'yesterday': on(utc_yesterday),
                'allTime': len({r['installation'] for r in usage if r['name'] == name})}
    return {'installs': counted([i['day'] for i in installs]), 'purchases': counted([p['day'] for p in paid]),
            'active': devices('active'), 'watched': devices('watched')}

def days_between(start, end):
    return [start + timedelta(days=n) for n in range((end - start).days + 1)]

def daily(installs, paid, start, today, since):
    """Installs and purchases per local day; today's row is still in progress."""
    counts = defaultdict(lambda: {'installs': 0, 'purchases': 0})
    for i in installs:
        counts[i['day']]['installs'] += 1
    for p in paid:
        counts[p['day']]['purchases'] += 1
    recorded = lambda key, d: since[key] is not None and d >= since[key]
    return [{'day': d.isoformat(), **counts[d], 'partial': d == today,
             'installsRecorded': recorded('installs', d), 'purchasesRecorded': recorded('purchases', d)}
            for d in days_between(start, today)]

def activity(usage, start, utc_today, since):
    """Devices active by type, and devices that watched, per UTC day; days before
    activity was recorded say so."""
    seen = defaultdict(lambda: defaultdict(set))
    for r in usage:
        if r['name'] in ('active', 'watched'):
            seen[r['day']][r['platform'] if r['name'] == 'active' else 'watched'].add(r['installation'])
    rows = []
    for d in days_between(start, utc_today):
        day = d.isoformat()
        rows.append({'day': day, **{k: len(seen[day][k]) for k in PLATFORMS + ('watched',)},
                     'recorded': since is not None and d >= since, 'partial': d == utc_today})
    return rows

def funnel(installs, paid, usage, utc_start, since):
    """How far installations first seen in the range (once activity was recorded) got.
    Admission uses the UTC day, the same clock as the activity it is compared with."""
    if since is None:
        return {'since': None, 'steps': []}
    since = max(utc_start, since)
    cohort = {i['id'] for i in installs if i['utcDay'] >= since}
    reached = defaultdict(set)
    for r in usage:
        if r['installation'] in cohort and not (r['name'] == 'lineupReady' and r['detail'] == '0'):
            reached[r['name']].add(r['installation'])
    reached['purchased'] = {p['account_token'] for p in paid if p['account_token'] in cohort}
    steps = [{'label': 'Installed', 'count': len(cohort)}]
    steps += [{'label': label, 'count': len(reached[name])} for name, label in FUNNEL]
    return {'since': since.isoformat(), 'steps': steps}

def reasons(usage, start):
    """Devices per reason, per kind of problem, most common first."""
    counts = defaultdict(lambda: defaultdict(set))
    for r in usage:
        if r['day'] >= start.isoformat() and r['name'] in WHY and r['detail']:
            counts[r['name']][r['detail']].add(r['installation'])
    return {name: sorted(((d, len(i)) for d, i in counts[name].items()), key=lambda x: -x[1])
            for name in WHY if name in counts}

def sales(purchases, start):
    """Paid purchases per currency in the range, in milliunits (formatted per currency
    on the page), plus what was left out of them and why."""
    rows = defaultdict(lambda: {'purchases': 0, 'amountMilli': 0})
    left_out = {'free': 0, 'unknownPrice': 0, 'refunded': 0}
    for p in purchases:
        if p['day'] < start:
            continue
        if p['revoked_at'] is not None:
            left_out['refunded'] += 1
        elif p['price'] is None:
            left_out['unknownPrice'] += 1
        elif p['price'] == 0:
            left_out['free'] += 1
        else:
            row = rows[p['currency']]
            row['purchases'] += 1
            row['amountMilli'] += p['price']
    currencies = [{'currency': c, **r} for c, r in rows.items()]
    return {'currencies': sorted(currencies, key=lambda r: (-r['purchases'], r['currency'] or '')), **left_out}

def countries(installs, paid, contexts, start):
    """Installs and purchases per App Store country in the range (`region` is its two-letter
    code, for its name); None when not reported."""
    rows = defaultdict(lambda: {'installs': 0, 'purchases': 0})
    for i in installs:
        if i['day'] >= start:
            rows[contexts.get(i['id'])]['installs'] += 1
    for p in paid:
        if p['day'] >= start:
            rows[p['storefront']]['purchases'] += 1
    return sorted(({'country': k, 'region': alpha2(k), **v} for k, v in rows.items()),
                  key=lambda r: (r['country'] is None, -r['purchases'], -r['installs']))

def versions(usage, start):
    """Devices active in the range, by the app version each last reported."""
    latest = {}
    for r in usage:
        if r['name'] == 'active' and r['day'] >= start.isoformat():
            # Latest day wins; on the same day the newer version does (people update, not downgrade).
            seen = (r['day'], version_key(r['version']), r['version'])
            if r['installation'] not in latest or seen > latest[r['installation']]:
                latest[r['installation']] = seen
    counts = defaultdict(int)
    for _, _, version in latest.values():
        counts[version] += 1
    # Newest first: an update ladder, read top to bottom.
    return sorted(({'version': v, 'devices': n} for v, n in counts.items()), key=lambda r: version_key(r['version']), reverse=True)

def version_key(version):
    return tuple(int(part) for part in version.split('.') if part.isdigit())

def recent(paid, usage, zone, start):
    """The latest paid purchases in the range, newest first; None where a detail wasn't reported."""
    platform = {r['installation']: r['platform'] for r in usage}
    rows = []
    for p in reversed([p for p in paid if p['day'] >= start][-RECENT_PURCHASES:]):
        when = datetime.fromtimestamp(p['purchased_at'] / MILLIS, timezone.utc).astimezone(zone)
        rows.append({'time': when.strftime('%b %-d, %-I:%M %p'), 'priceMilli': p['price'],
                     'currency': p['currency'], 'country': p['storefront'], 'region': alpha2(p['storefront']), 'platform': platform.get(p['account_token'])})
    return rows

if __name__ == '__main__':
    print(json.dumps(summary(os.environ['ATTRIBUTION_DATABASE'], 30), indent=1))
