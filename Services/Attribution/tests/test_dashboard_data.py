import json
from datetime import date, datetime, timedelta, timezone

from attribution.dashboard_data import app_store, pro, take_home


def test_rating_activity_counts_distinct_installations_in_range():
    def row(install, platform, name, detail='', day='2026-01-10'):
        return dict(installation=install, platform=platform, name=name, detail=detail, day=day)

    usage = [
        row('old', 'iPad', 'ratingRequested', day='2026-01-09'),
        row('tv', 'AppleTV', 'rateTapped'),
        row('tv', 'AppleTV', 'rateTapped', 'settings'),
        row('tv', 'AppleTV', 'rateTapped', 'help'),
        row('phone', 'iPhone', 'ratingDeferred', 'ad'),
        row('phone', 'iPhone', 'ratingDeferred', 'ad', '2026-01-11'),
        row('phone', 'iPhone', 'ratingDeferred', 'playback'),
        row('phone', 'iPhone', 'ratingRequested'),
        row('phone', 'iPhone', 'ratingRequested', day='2026-01-11'),
    ]
    rating = pro(usage, date(2026, 1, 10))['rating']
    assert rating['ratingRequested'] == rating['rateTapped'] == 1
    assert rating['deferred'] == {'ad': 1, 'playback': 1}
    assert rating['tvSources'] == {'help': 1, 'settings': 1}
    assert rating['byPlatform'] == [
        {'platform': 'iPhone', 'requests': 1, 'manual': 0},
        {'platform': 'iPad', 'requests': 0, 'manual': 0},
        {'platform': 'AppleTV', 'requests': 0, 'manual': 1},
    ]


def test_store_separates_product_page_and_list_downloads(tmp_path):
    def row(day, metric, count):
        return dict(date=day, metric=metric, source='search', device='iPhone', count=count)

    report = tmp_path / 'store.json'
    report.write_text(json.dumps({'rows': [
        row('2025-03-01', 'downloads', 3),
        row('2025-03-01', 'listDownloads', 3),
        row('2025-03-02', 'pageViews', 10),
        row('2025-03-02', 'downloads', 5),
        row('2025-03-02', 'pageDownloads', 2),
        row('2025-03-02', 'listDownloads', 3),
    ]}))
    all_time = app_store(report, None)
    assert all_time['totals']['downloads'] == 8
    assert all_time['byDevice'][0]['listDownloads'] == 6
    assert all_time['bySource'][0]['pageDownloads'] == 2
    recent = app_store(report, date(2025, 3, 2))
    assert recent['totals']['downloads'] == 5
    assert recent['totals']['pageViews'] == 10
    assert recent['totals']['pageDownloads'] == 2


def test_estimates_stay_provisional_after_stable_payouts_and_refunds(tmp_path):
    today = datetime.now(timezone.utc).date()
    start = today - timedelta(days=5)

    def report_row(day, units, amount):
        return dict(date=day.isoformat(), territory='US', purchases=units, proceedsUSD=amount)

    def purchase(day, country='USA'):
        noon = datetime(day.year, day.month, day.day, 12, tzinfo=timezone.utc)
        return dict(day=day, purchased_at=int(noon.timestamp() * 1000), storefront=country)

    yesterday = today - timedelta(days=1)
    rows = [report_row(start + timedelta(days=i), 1, 7) for i in range(3)]
    rows += [report_row(today - timedelta(days=2), 1, 8.49), report_row(yesterday, -1, -7)]
    report = tmp_path / 'proceeds.json'
    report.write_text(json.dumps({'through': yesterday.isoformat(), 'rows': rows}))
    amounts = take_home(report, [purchase(yesterday, 'CAN'), purchase(today)], today, today, start)
    assert amounts['unmatchedPurchases'] == 1
    assert amounts['estimatedPurchases'] == 1
    assert amounts['today'] == {'amount': 8.49, 'estimated': True}
    assert amounts['yesterday'] == {'amount': 0, 'estimated': False}
    assert amounts['allTime'] == {'amount': 30.98, 'estimated': True}


def test_weekly_tables_expose_only_aggregate_counts(tmp_path):
    from attribution.dashboard_data import weekly_comparison
    path = tmp_path / 'weekly.json'
    period = dict(start='2025-02-03', end='2025-02-09')
    search = dict(period, allDownloads=10, searchImpressions=100, searchDownloads=5,
                  phoneImpressions=60, phoneDownloads=4, referrals=1)
    setup = dict(period, registrations=10, watched=3, minutes15=2, noServer=3, plexEmpty=2,
                 jellyfinEmpty=2, both=1, manual=1, connected=1, recovered=1, paid=1, refunds=0,
                 retries=1, retryConnected=1, preview=2, help=1, previewWatched=1, milestones=True)
    data = dict(asOf=100, discoveryThrough=period['end'], downloadsThrough=period['end'],
                reach=[search, dict(search, webReferrals=1, appReferrals=0)],
                setup=[setup, setup], pages=[dict(period, downloads=3)],
                website=[dict(period, plex=1, homepage=1, siteReferrer=1, other='unused')], notes='unused')
    path.write_text(json.dumps(data))
    result = weekly_comparison(path)
    assert 'unused' not in json.dumps(result)
    assert result['pages'] == [dict(period, downloads=3)]
    assert result['website'] == [dict(period, plex=1, homepage=1, siteReferrer=1)]
    assert result['reach'] == [search, dict(search, webReferrals=1, appReferrals=0)]
    assert result['setup'][0]['milestones'] is True
    assert 'purchases' not in result['pages'][0]
    for invalid in (None, {}, dict(data, reach=[None, search]), dict(data, pages=[dict(period, views='bad')])):
        path.write_text(json.dumps(invalid))
        assert weekly_comparison(path) is None
