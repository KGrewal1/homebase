"""Print the newest nixpkgs-unstable revision that is at least N days old.

Reads the channel's release history, so the answer is always a revision that
passed the channel's tests and is in the binary cache. Exits non-zero instead
of guessing if the history can't be read.
"""
import datetime as dt
import re
import sys
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

BUCKET = "https://nix-releases.s3.amazonaws.com/"
NS = {"s": "http://s3.amazonaws.com/doc/2006-03-01/"}


def get(url):
    with urllib.request.urlopen(url, timeout=30) as r:
        return r.read()


def releases():
    """All nixpkgs-unstable releases as (number, prefix), newest first."""
    found, token = [], None
    while True:
        q = {"list-type": "2", "delimiter": "/", "prefix": "nixpkgs/nixpkgs-"}
        if token:
            q["continuation-token"] = token
        root = ET.fromstring(get(BUCKET + "?" + urllib.parse.urlencode(q)))
        for p in root.iterfind("s:CommonPrefixes/s:Prefix", NS):
            m = re.fullmatch(r"nixpkgs/nixpkgs-\d+\.\d+pre(\d+)\.[0-9a-f]+/", p.text)
            if m:
                found.append((int(m[1]), p.text))
        token = root.findtext("s:NextContinuationToken", None, NS)
        if not token:
            return sorted(found, reverse=True)


def main():
    days = float(sys.argv[1])
    cutoff = dt.datetime.now(dt.timezone.utc) - dt.timedelta(days=days)
    # Releases land about daily; 60 is far more than any sensible delay needs
    for _, prefix in releases()[:60]:
        key = prefix + "git-revision"
        q = urllib.parse.urlencode({"list-type": "2", "prefix": key})
        when = ET.fromstring(get(BUCKET + "?" + q)).findtext(
            "s:Contents/s:LastModified", None, NS)
        if when is None:
            continue
        released = dt.datetime.fromisoformat(when.replace("Z", "+00:00"))
        if released > cutoff:
            continue
        rev = get(BUCKET + key).decode().strip()
        if not re.fullmatch(r"[0-9a-f]{40}", rev):
            sys.exit(f"delayed-rev: bad revision for {prefix}: {rev!r}")
        print(f"delayed-rev: {prefix} released {released:%Y-%m-%d %H:%M} UTC",
              file=sys.stderr)
        print(rev)
        return
    sys.exit(f"delayed-rev: no release at least {days:g} days old")


main()
