"""Read-only summaries for the private dashboard.

Two kinds of day appear, and the page names both:
- Installs and purchases have exact times, so they are grouped by local day in
  `DASHBOARD_TIMEZONE` (an IANA name such as Europe/London; UTC when unset).
- App activity (devices active, programs watched, setup steps) arrives as one
  mark per device per day, dated by the app. Apps before 1.11.7 date it by UTC;
  from 1.11.7 they date it in US Central time, the dashboard's own zone. Set
  `DASHBOARD_USAGE_DAYS=local` once that version is out, so activity days line up
  with installs and purchases (marks from older versions stay UTC dates).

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
# Which days the app's activity marks are dated by: 'utc' (apps before 1.11.7) or 'local'.
DEFAULT_USAGE_DAYS = 'utc'
RECENT_PURCHASES = 15
# Apple's purchase reports keep filling in for about this many days after a day ends.
LATE_REPORT_DAYS = 4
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
STORE_DISCOVERY = ('impressions', 'pageViews', 'downloads', 'pageDownloads', 'listDownloads')
STORE_METRICS = STORE_DISCOVERY + ('redownloads', 'deletions', 'sessions', 'sessionSeconds',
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

    Local-day data (installs, purchases) and the app's activity days each get
    their own bounds over the same number of days, and every series says from
    which day it was recorded, so a series never looks empty before it began.
    """
    zone = local_zone()
    now = now or datetime.now(timezone.utc)
    usage_local = os.getenv('DASHBOARD_USAGE_DAYS', DEFAULT_USAGE_DAYS) == 'local'
    usage_zone = zone if usage_local else timezone.utc
    today, usage_today = now.astimezone(zone).date(), now.astimezone(usage_zone).date()
    db = connect(path)
    try:
        installs = [{'id': r['id'], 'day': local_day(r['first_seen'], zone), 'usageDay': local_day(r['first_seen'], usage_zone)}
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
        start, usage_start = today - timedelta(days=days - 1), usage_today - timedelta(days=days - 1)
    else:
        start = min([d for d in since.values() if d] + [today])
        usage_start = min(start, usage_today)
    return {
        'timezone': str(zone),
        'usageDays': 'local' if usage_local else 'utc',
        # When the database file last changed: on a copy, when it was copied.
        'dataAsOf': datetime.fromtimestamp(os.path.getmtime(path), timezone.utc).isoformat(),
        'since': {k: v.isoformat() if v else None for k, v in since.items()},
        'headline': headline(installs, paid, usage, today, usage_today),
        'daily': daily(installs, paid, start, today, since),
        'activity': activity(usage, usage_start, usage_today, since['activity']),
        'funnel': funnel(installs, paid, usage, usage_start, since['activity']),
        'reasons': reasons(usage, usage_start),
        'sales': sales(purchases, start),
        'countries': countries(installs, paid, contexts, start),
        'versions': versions(usage, usage_start),
        'recent': recent(paid, usage, zone, start),
        'takeHome': take_home(os.getenv('DASHBOARD_PROCEEDS_FILE'), paid, today, usage_today, usage_start),
        'appStore': app_store(os.getenv('DASHBOARD_STORE_FILE'), usage_start if days else None),
        'weekly': weekly_comparison(os.getenv('DASHBOARD_WEEKLY_FILE')),
        'retention': retention(installs, usage, usage_start, usage_today, since['activity']),
        'playback': playback(usage, usage_start),
        'pro': pro(usage, usage_start),
        'stability': stability(usage, systems, usage_start),
    }

def weekly_comparison(path):
    """Expose only the dates and counts used by the optional weekly tables."""
    if not path:
        return None

    def period(row, fields, required=False):
        dates = {k: date.fromisoformat(row[k]).isoformat() for k in ('start', 'end')}
        values = {k: row[k] for k in fields.split() if required or k in row}
        if any(type(v) is not int for v in values.values()):
            raise ValueError('Invalid weekly count')
        return {**dates, **values}

    try:
        data = json.loads(Path(path).read_text())
        if (type(data['asOf']) is not int or len(data['reach']) != 2 or len(data['setup']) != 2
                or not data['pages']):
            return None
        reach = 'allDownloads searchImpressions searchDownloads phoneImpressions phoneDownloads referrals'
        setup = ('registrations watched minutes15 noServer plexEmpty jellyfinEmpty both manual '
                 'connected recovered paid refunds retries retryConnected preview help previewWatched')
        recovery = ('plexLink plexOpened plexLists plexClosed plexSaved plexRetrySaved plexSwitched '
                    'jellySearched jellyNoAnswer jellySaved jellyRetrySaved jellySubmitted previewConnected '
                    'plexAuthorized plexUsableServers plexSwitchFoundServers plexOpenInvitations '
                    'plexAccountEmpty plexMissingAccess plexMissingAddress plexSignInFailed '
                    'jellyfinStart jellyfinNoLocalNetwork jellyfinDiscoveredSignIn jellyfinAddressSignIn '
                    'jellyfinDiscoveredSaved jellyfinAddressSaved lateConnected')
        return {
            'asOf': data['asOf'],
            'discoveryThrough': date.fromisoformat(data['discoveryThrough']).isoformat(),
            'downloadsThrough': date.fromisoformat(data['downloadsThrough']).isoformat(),
            'reach': [{**period(row, reach, True), **period(row, 'webReferrals appReferrals')}
                      for row in data['reach']],
            'setup': [dict(period(row, setup, True), **period(row, recovery), milestones=row.get('milestones') is True)
                      for row in data['setup']],
            'pages': [period(row, 'impressions views downloads search purchases') for row in data['pages']],
            'website': [period(row, 'plex jellyfin retro homepage siteReferrer')
                        for row in data.get('website', [])],
        }
    except (ValueError, OSError, KeyError, TypeError, AttributeError):
        return None


def app_store(path, usage_start):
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
    # Store reports can predate the first installation registered by the app.
    start = usage_start.isoformat() if usage_start else min(r['date'] for r in rows)
    totals = defaultdict(int)
    by = {'source': defaultdict(lambda: defaultdict(int)), 'device': defaultdict(lambda: defaultdict(int))}
    for r in rows:
        if r['date'] < start:
            continue
        totals[r['metric']] += r['count']
        if r['metric'] in STORE_DISCOVERY:
            by['source'][r['source']][r['metric']] += r['count']
            by['device'][r['device']][r['metric']] += r['count']
    def split(kind):
        return sorted(({kind: k, **{m: v[m] for m in STORE_DISCOVERY}} for k, v in by[kind].items()),
                      key=lambda r: (-r['downloads'], -r['pageViews']))
    return {
        'available': True, 'through': max(r['date'] for r in rows),
        'hasDownloadSources': any(r['metric'] in ('pageDownloads', 'listDownloads') for r in rows),
        'totals': {m: totals[m] for m in STORE_METRICS},
        'optInShare': totals['optedIn'] / totals['downloadingUsers'] if totals['downloadingUsers'] else None,
        'bySource': split('source'), 'byDevice': split('device'),
        # Star ratings on the App Store right now, per country (not limited to the range).
        'ratings': sorted(({'region': k, **v} for k, v in stored.get('ratings', {}).items()), key=lambda r: -r['count']),
    }

def retention(installs, usage, usage_start, usage_today, since):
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
    first = max(usage_start, since)
    cohort = [(i['id'], i['usageDay']) for i in installs if first <= i['usageDay'] < usage_today]
    days = []
    for n in RETENTION_DAYS:
        eligible = [(i, d) for i, d in cohort if d + timedelta(days=n) < usage_today]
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

def playback(usage, usage_start):
    """Per player: device-days that played, hit No Signal or buffered, why, and how long
    channel changes took. Plus how long devices watched on the days they watched.
    Recorded from 1.11.4 on; `played` is the denominator for every share."""
    start = usage_start.isoformat()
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

def pro(usage, usage_start):
    """Devices that opened the Pro page, by where from, and the steps of buying it.
    Where-from and purchase steps are recorded from 1.11.4 on (earlier: 'unknown')."""
    start = usage_start.isoformat()
    entries, steps, rating = defaultdict(set), defaultdict(set), defaultdict(set)
    by_platform = {platform: defaultdict(set) for platform in PLATFORMS}
    deferred, tv_sources = defaultdict(set), defaultdict(set)
    for r in usage:
        if r['day'] < start:
            continue
        if r['name'] == 'proViewed':
            entries[r['detail'] or 'unknown'].add(r['installation'])
        elif r['name'] == 'proPurchase':
            steps[r['detail']].add(r['installation'])
        elif r['name'] in ('ratingRequested', 'rateTapped'):
            rating[r['name']].add(r['installation'])
            if r['platform'] in by_platform:
                by_platform[r['platform']][r['name']].add(r['installation'])
            if r['name'] == 'rateTapped' and r['platform'] == 'AppleTV':
                # The original QR code was available only from the main Settings screen.
                tv_sources[r['detail'] or 'settings'].add(r['installation'])
        elif r['name'] == 'ratingDeferred':
            deferred[r['detail']].add(r['installation'])
    return {'entries': sorted(((e, len(i)) for e, i in entries.items()), key=lambda x: -x[1]),
            'steps': [(s, len(steps.get(s, ()))) for s in PURCHASE_STEPS],
            'rating': {
                'ratingRequested': len(rating['ratingRequested']),
                'rateTapped': len(rating['rateTapped']),
                'byPlatform': [{'platform': platform, 'requests': len(events['ratingRequested']),
                                'manual': len(events['rateTapped'])}
                               for platform, events in by_platform.items() if platform != 'Mac' or events],
                'tvSources': {k: len(v) for k, v in sorted(tv_sources.items())},
                'deferred': {k: len(v) for k, v in sorted(deferred.items())},
            }}

def stability(usage, systems, usage_start):
    """Devices with a crash or hang (MetricKit, iPhone and iPad) per build, and devices
    active in the range by system version (as each last reported it)."""
    start = usage_start.isoformat()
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

def take_home(path, paid, today, usage_today, usage_start):
    """What Apple pays out, in US dollars, per day in the report's own time zone (`dayZone`:
    Pacific for Apple's sales reports, UTC for older files).

    Apple's own figures count wherever it has reported. Its last few days fill in
    late, so for those days (and since) any purchase this service saw that Apple
    hasn't reported yet is estimated from what sales in the same App Store country
    paid, or from the average sale where there's none yet.

    Today and yesterday follow the local days of the purchase counts beside them:
    use the matching report day's proceeds where available. Local-day amounts
    without a matching report are estimates even when past payouts were stable.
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
    daily_rates, sale_days = {}, set()
    for row in sorted(rows, key=lambda r: r['date'], reverse=True):
        reported[row['date']] += row['proceedsUSD']
        refunds = row.get('refunds', max(0, -row['purchases']))
        reported_count[row['date']] += row['purchases'] + refunds
        if row['purchases'] + refunds > 0:
            sale_days.add((row['date'], row['territory']))
        if row['purchases'] > 0 and not refunds:
            amount = row['proceedsUSD'] / row['purchases']
            daily_rates[row['date'], row['territory']] = amount
            per_sale[row['territory']].append(amount)
    final = report.get('through')
    through = final or max(reported)
    latest = [amounts[0] for amounts in per_sale.values()]
    fallback = sum(latest) / len(latest) if latest else 0.0
    def estimate(purchase):
        amounts = per_sale.get(alpha2(purchase['storefront']) or '')
        return amounts[0] if amounts else fallback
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
        if day >= usage_start.isoformat():
            series.append({'day': day, 'amount': round(amount, 2), 'estimated': day in estimated, 'total': round(running, 2)})
    def on(day):
        amount = 0.0
        approximate = False
        for p in paid:
            if p['day'] != day:
                continue
            key = local_day(p['purchased_at'], zone).isoformat(), alpha2(p['storefront'])
            if key not in daily_rates:
                if key[0] < estimate_from and key not in sale_days:
                    continue
                approximate = True
            amount += daily_rates.get(key, estimate(p))
        return {'amount': round(amount, 2), 'estimated': approximate}
    # The month and the chart's days follow the money's own days, not UTC's: a Pacific
    # day ends at 2 AM Central, so a UTC month would start (and a UTC day appear) early.
    zone_today = datetime.now(zone).date()
    month = zone_today.replace(day=1).isoformat()
    chart_days = [(usage_start + timedelta(days=n)).isoformat() for n in range((zone_today - usage_start).days + 1)]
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

def headline(installs, paid, usage, today, usage_today):
    """Today, yesterday and all time for each headline number."""
    yesterday, usage_yesterday = today - timedelta(days=1), (usage_today - timedelta(days=1)).isoformat()
    def counted(days):
        return {'today': days.count(today), 'yesterday': days.count(yesterday), 'allTime': len(days)}
    def devices(name):
        on = lambda day: len({r['installation'] for r in usage if r['name'] == name and r['day'] == day})
        return {'today': on(usage_today.isoformat()), 'yesterday': on(usage_yesterday),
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

def activity(usage, start, usage_today, since):
    """Devices active by type, and devices that watched, per UTC day; days before
    activity was recorded say so."""
    seen = defaultdict(lambda: defaultdict(set))
    for r in usage:
        if r['name'] in ('active', 'watched'):
            seen[r['day']][r['platform'] if r['name'] == 'active' else 'watched'].add(r['installation'])
    rows = []
    for d in days_between(start, usage_today):
        day = d.isoformat()
        rows.append({'day': day, **{k: len(seen[day][k]) for k in PLATFORMS + ('watched',)},
                     'recorded': since is not None and d >= since, 'partial': d == usage_today})
    return rows

def funnel(installs, paid, usage, usage_start, since):
    """How far installations first seen in the range (once activity was recorded) got.
    Admission uses the UTC day, the same clock as the activity it is compared with."""
    if since is None:
        return {'since': None, 'steps': []}
    since = max(usage_start, since)
    cohort = {i['id'] for i in installs if i['usageDay'] >= since}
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
