#!/usr/bin/env python3
"""Fetch ICS feeds listed in proton.ics.url and print events as JSON for the bar calendar.

Output: {"status": "ok"|"nourl"|"error", "message": str, "events": [
  {"date": "YYYY-MM-DD", "start": "HH:MM"|"", "end": "HH:MM"|"", "title": str, "location": str, "allday": bool}]}
Only a window of about -2 months .. +14 months around today is expanded.
"""
import hashlib, json, os, re, sys, urllib.request
from datetime import date, datetime, timedelta, timezone
from dateutil import tz
from dateutil import rrule
from dateutil.rrule import rrulestr

HERE = os.path.dirname(os.path.abspath(__file__))
# user data (calendar links, local events) lives outside the script dir when packaged by the flake
DATA = os.environ.get("QS_DATA_DIR") or HERE
URL_FILE = os.path.join(DATA, "proton.ics.url")
CACHE = os.path.expanduser("~/.cache/quickshell-cal")
LOCAL = tz.tzlocal()
NOW = datetime.now(LOCAL)
WIN_START = (NOW - timedelta(days=62)).replace(hour=0, minute=0, second=0, microsecond=0)
WIN_END = NOW + timedelta(days=430)


def unfold(text):
    return re.sub(r"\r?\n[ \t]", "", text).splitlines()


def unescape(v):
    return re.sub(r"\\([nN,;\\])", lambda m: "\n" if m.group(1) in "nN" else m.group(1), v)


def parse_line(line):
    if ":" not in line:
        return None
    head, val = line.split(":", 1)
    parts = head.split(";")
    params = {}
    for p in parts[1:]:
        if "=" in p:
            k, v = p.split("=", 1)
            params[k.upper()] = v.strip('"')
    return parts[0].upper(), params, val


def parse_dt(val, params):
    """-> (datetime aware-local | date, is_date)"""
    val = val.strip()
    if params.get("VALUE") == "DATE" or (len(val) == 8 and val.isdigit()):
        return datetime.strptime(val[:8], "%Y%m%d").date(), True
    if val.endswith("Z"):
        return datetime.strptime(val, "%Y%m%dT%H%M%SZ").replace(tzinfo=timezone.utc).astimezone(LOCAL), False
    dt = datetime.strptime(val[:15], "%Y%m%dT%H%M%S")
    zone = tz.gettz(params["TZID"]) if "TZID" in params else None
    return dt.replace(tzinfo=zone or LOCAL).astimezone(LOCAL), False


def events_of(text):
    vevents, cur = [], None
    for line in unfold(text):
        if line == "BEGIN:VEVENT":
            cur = []
        elif line == "END:VEVENT" and cur is not None:
            vevents.append(cur)
            cur = None
        elif cur is not None:
            p = parse_line(line)
            if p:
                cur.append(p)
    return vevents


def fix_rule(rule, start_is_date, aware):
    def until(m):
        u = m.group(1)
        if len(u) == 8:
            u += "T235959"
        if aware and not u.endswith("Z"):
            u += "Z"
        if not aware and u.endswith("Z"):
            u = u[:-1]
        return "UNTIL=" + u
    return re.sub(r"UNTIL=([0-9TZ]+)", until, rule)


def expand(ev, out, overrides):
    props = {}
    exdates = []
    for name, params, val in ev:
        if name == "EXDATE":
            for v in val.split(","):
                try:
                    exdates.append(parse_dt(v, params)[0])
                except Exception:
                    pass
        else:
            props.setdefault(name, (params, val))
    if "DTSTART" not in props or props.get("STATUS", ({}, ""))[1].upper() == "CANCELLED":
        return
    sp, sv = props["DTSTART"]
    start, is_date = parse_dt(sv, sp)
    if "DTEND" in props:
        end, _ = parse_dt(props["DTEND"][1], props["DTEND"][0])
    elif "DURATION" in props:
        m = re.match(r"P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$", props["DURATION"][1])
        w, d, h, mi, s = (int(x or 0) for x in m.groups()) if m else (0,) * 5
        end = start + timedelta(weeks=w, days=d, hours=h, minutes=mi, seconds=s)
    else:
        end = start + (timedelta(days=1) if is_date else timedelta())
    dur = end - start
    title = unescape(props.get("SUMMARY", ({}, "(no title)"))[1]) or "(no title)"
    loc = unescape(props.get("LOCATION", ({}, ""))[1])
    uid = props.get("UID", ({}, ""))[1]

    def to_dt(x):  # normalise date -> aware local midnight for comparison
        return datetime(x.year, x.month, x.day, tzinfo=LOCAL) if is_date else x

    starts = [start]
    if "RRULE" in props:
        rule = fix_rule(props["RRULE"][1], is_date, not is_date)
        base = to_dt(start)
        base_naive = base.replace(tzinfo=None) if is_date else base
        try:
            rr = rrulestr(rule, dtstart=base_naive if is_date else base)
            lo = WIN_START.replace(tzinfo=None) if is_date else WIN_START
            hi = WIN_END.replace(tzinfo=None) if is_date else WIN_END
            starts = [d.date() if is_date else d for d in rr.between(lo - dur, hi, inc=True)]
        except Exception:
            starts = [start]
    ex = {to_dt(x) if isinstance(x, date) and not isinstance(x, datetime) else x for x in exdates}
    for st in starts:
        key = to_dt(st)
        if key in ex or (uid, key) in overrides.get("skip", set()):
            continue
        emit(out, st, st + dur, is_date, title, loc)


def emit(out, st, en, is_date, title, loc):
    if is_date:
        d = st
        last = max(st, en - timedelta(days=1))
        while d <= last:
            out.append({"date": d.isoformat(), "start": "", "end": "", "title": title, "location": loc, "allday": True})
            d += timedelta(days=1)
    else:
        out.append({"date": st.date().isoformat(), "start": st.strftime("%H:%M"),
                    "end": en.strftime("%H:%M") if en != st else "", "title": title, "location": loc, "allday": False})


def fetch(url):
    os.makedirs(CACHE, mode=0o700, exist_ok=True)
    path = os.path.join(CACHE, hashlib.sha256(url.encode()).hexdigest()[:16] + ".ics")
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "quickshell-cal"})
        with urllib.request.urlopen(req, timeout=20) as r:
            data = r.read().decode("utf-8", "replace")
        if "BEGIN:VCALENDAR" not in data:
            raise ValueError("not an ICS feed")
        with open(path, "w") as f:
            f.write(data)
        os.chmod(path, 0o600)
        return data, None
    except Exception as e:
        if os.path.exists(path):
            return open(path).read(), "offline, showing cached data"
        return None, type(e).__name__


LOCAL_FILE = os.path.join(DATA, "local-events.txt")
LOCAL_RE = re.compile(
    r"^(\d{4}-\d\d-\d\d)(?:\.\.(\d{4}-\d\d-\d\d))?"      # date or date..date
    r"(?:\s+(\d\d?:\d\d)(?:-(\d\d?:\d\d))?)?"                # optional time or time-time
    r"\s+(.+?)"                                                  # title
    r"(?:\s+@\s+(.+?))?"                                          # optional @ location
    r"(?:\s+\|\s*(daily|weekly|monthly|yearly))?\s*$", re.I)    # optional | repeat
FREQ = {"daily": rrule.DAILY, "weekly": rrule.WEEKLY, "monthly": rrule.MONTHLY, "yearly": rrule.YEARLY}


def local_events(out):
    """Hand-written events from local-events.txt. Returns number of lines that could not be parsed."""
    bad = 0
    try:
        lines = open(LOCAL_FILE).read().splitlines()
    except FileNotFoundError:
        return 0
    for line in lines:
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        m = LOCAL_RE.match(line)
        if not m:
            bad += 1
            continue
        d1, d2, t1, t2, title, loc, rep = m.groups()
        try:
            day = datetime.strptime(d1, "%Y-%m-%d")
            last = datetime.strptime(d2, "%Y-%m-%d") if d2 else day
            span = (last - day).days
            starts = [day]
            if rep:
                starts = rrule.rrule(FREQ[rep.lower()], dtstart=day, until=WIN_END.replace(tzinfo=None))
            for st in starts:
                if st.date() < WIN_START.date() - timedelta(days=span):
                    continue
                for i in range(span + 1):
                    dd = (st + timedelta(days=i)).date()
                    out.append({"date": dd.isoformat(), "start": (t1 or "").zfill(5), "end": (t2 or "").zfill(5) if t2 else "",
                                "title": title, "location": loc or "", "allday": t1 is None})
        except Exception:
            bad += 1
    return bad


PALETTE = ["#50fa7b", "#8be9fd", "#ffb86c", "#ff79c6", "#bd93f9", "#f1fa8c"]
KNOWN = {"proton.me": "Proton", "makeshift.ca": "Makeshift"}


def parse_feeds():
    """proton.ics.url lines: [Name] [#color] URL   (# at line start = comment)"""
    feeds = []
    try:
        lines = open(URL_FILE).read().splitlines()
    except FileNotFoundError:
        return feeds
    for line in lines:
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        m = re.search(r"((?:https?|file)://\S+)", line)
        if not m:
            continue
        url = m.group(1)
        rest = (line[:m.start()] + " " + line[m.end():]).split()
        color = next((t for t in rest if re.fullmatch(r"#[0-9a-fA-F]{6}", t)), None)
        name = " ".join(t for t in rest if t != color)
        if not name:
            host = re.sub(r"^\w+://([^/:?#]+).*", r"\1", url)
            name = next((v for k, v in KNOWN.items() if host.endswith(k)), host)
        feeds.append({"name": name, "color": color, "url": url})
    return feeds


def feed_events(text):
    out = []
    vevs = events_of(text)
    overrides = {"skip": set()}
    for ev in vevs:  # individually edited instances of a recurring event
        d = {n: (p, v) for n, p, v in ev}
        if "RECURRENCE-ID" in d:
            rp, rv = d["RECURRENCE-ID"]
            try:
                k, isd = parse_dt(rv, rp)
                k = datetime(k.year, k.month, k.day, tzinfo=LOCAL) if isd else k
                overrides["skip"].add((d.get("UID", ({}, ""))[1], k))
            except Exception:
                pass
    for ev in vevs:
        try:
            expand(ev, out, overrides)
        except Exception:
            continue
    return out


def main():
    feeds = parse_feeds()
    cals, allev, msgs = [], [], []
    lo, hi = WIN_START.date().isoformat(), WIN_END.date().isoformat()

    def add(name, color, evs):
        idx = len(cals)
        cals.append({"name": name, "color": color or PALETTE[idx % len(PALETTE)]})
        seen = set()
        for e in evs:
            if not (lo <= e["date"] <= hi):
                continue
            k = (e["date"], e["start"], e["end"], e["title"])
            if k in seen:  # exact duplicates inside one calendar
                continue
            seen.add(k)
            e["cal"] = idx
            allev.append(e)

    local = []
    bad = local_events(local)
    if bad:
        msgs.append(str(bad) + " line(s) in local-events.txt not understood")
    for f in feeds:
        text, err = fetch(f["url"])
        if text is None:
            msgs.append(f["name"] + ": fetch failed (" + err + ")")
            cals.append({"name": f["name"], "color": f["color"] or PALETTE[len(cals) % len(PALETTE)]})
            continue
        if err:
            msgs.append(f["name"] + ": " + err)
        add(f["name"], f["color"], feed_events(text))
    if local:
        add("Local", None, local)
    if not cals:
        print(json.dumps({"status": "nourl", "message": "No calendar yet", "calendars": [], "events": []}))
        return
    allev.sort(key=lambda e: (e["date"], not e["allday"], e["start"]))
    print(json.dumps({"status": "ok", "message": "; ".join(msgs), "calendars": cals, "events": allev}))


main()
