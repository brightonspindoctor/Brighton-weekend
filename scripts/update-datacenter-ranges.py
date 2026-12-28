#!/usr/bin/env python3
"""Build the list of data-centre address ranges that guest counting ignores.

Some scanners and crawlers pose as ordinary browsers, so the app can't tell
them from people by their user agent. What gives them away is where they come
from: cloud and hosting providers, not home broadband or mobile networks.
bw_is_bot_request() (supabase/v88-datacenter-filter.sql) checks each guest
visit's IP address against bw_datacenter_ranges; this script works out what
goes in that table.

Sources:
  * every prefix announced by the hosting and cloud networks in HOSTING_ASNS,
    from RIPEstat (stat.ripe.net), which covers all regions' registries
  * Palo Alto Networks' published Cortex Xpanse scanning and crawler ranges,
    whose scanners run partly from other providers' addresses

Only networks that people don't browse from belong in HOSTING_ASNS. Meta's own network is only its servers (Facebook's link previews); people
browsing inside Facebook or Instagram come from their own provider. Leave out
Cloudflare, Akamai and Fastly (iCloud Private Relay and VPN users come through
them) and Apple.

Writes one "cidr<TAB>source" line per range to the file given (default
datacenter-ranges.tsv). Stops with an error, writing nothing, if a source fails
or the list looks too short, so a bad week never empties the table.

Run from the repo root:  python scripts/update-datacenter-ranges.py [out.tsv]
"""
from __future__ import annotations

import ipaddress
import json
import re
import sys
import time
import urllib.request

# ASN: name. Cloud, hosting and crawler networks only.
HOSTING_ASNS = {
    15169: 'Google', 396982: 'Google Cloud', 8075: 'Microsoft',
    16509: 'Amazon AWS', 14618: 'Amazon AWS', 14061: 'DigitalOcean',
    24940: 'Hetzner', 16276: 'OVH', 63949: 'Linode', 31898: 'Oracle Cloud',
    20473: 'Vultr', 12876: 'Scaleway', 51167: 'Contabo', 45102: 'Alibaba Cloud',
    132203: 'Tencent Cloud', 136907: 'Huawei Cloud', 55990: 'Huawei Cloud',
    32934: 'Meta (link previews)', 36236: 'NetActuate',
}
# Scanner ranges found in our own logs that the sources above miss: address
# space loaned to a scanner but announced by an ordinary ISP's network, so the
# ISP's ASN can't be listed. CIDR: who and how it was found.
EXTRA_RANGES = {
    '205.169.39.0/24': 'Palo Alto Networks (loaned CenturyLink space; scanner visits 20 Dec 2026)',
    '5.183.91.0/24': 'Chiron Software (hosting; scanner visits 28 Dec 2026)',
    '77.247.117.0/24': 'Zenu Software (hosting; scanner visits 28 Dec 2026)',
    '217.177.87.0/24': 'NetActuate (hosting, London; scanner visit 28 Dec 2026)',
}
XPANSE_URL = 'https://cortex-docs.paloaltonetworks.com/cortex-xpanse/reference/scanning-activity.md'
RIPESTAT = 'https://stat.ripe.net/data/announced-prefixes/data.json?resource=AS{asn}&sourceapp=brighton-weekend'
MIN_RANGES = 5000          # the ASNs above announce tens of thousands
HEADERS = {'User-Agent': 'brighton-weekend-datacenter-ranges (github.com/brightonspindoctor/brighton-weekend)'}


def fetch(url: str, tries: int = 3) -> bytes:
    for attempt in range(1, tries + 1):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=HEADERS), timeout=60) as r:
                return r.read()
        except Exception as exc:  # network blips: retry, then give up
            if attempt == tries:
                raise SystemExit(f'Could not fetch {url}: {exc}')
            time.sleep(5 * attempt)
    raise AssertionError


def asn_prefixes(asn: int) -> list[str]:
    data = json.loads(fetch(RIPESTAT.format(asn=asn)))
    return [p['prefix'] for p in data.get('data', {}).get('prefixes', [])]


def xpanse_ranges() -> list[str]:
    text = fetch(XPANSE_URL).decode('utf-8', 'replace')
    found = re.findall(r'\b[0-9a-fA-F:.]+/\d{1,3}\b', text)
    if len(found) < 5:
        raise SystemExit('Palo Alto Xpanse page: no ranges found, its layout may have changed.')
    return found


def main() -> None:
    out = sys.argv[1] if len(sys.argv) > 1 else 'datacenter-ranges.tsv'
    ranges: dict[str, str] = {}

    def add(cidr: str, source: str) -> None:
        try:
            net = ipaddress.ip_network(cidr.strip(), strict=False)
        except ValueError:
            return
        if net.prefixlen == 0:
            return
        ranges.setdefault(str(net), source)

    for asn, name in HOSTING_ASNS.items():
        got = asn_prefixes(asn)
        print(f'AS{asn} {name}: {len(got)} prefixes')
        for p in got:
            add(p, f'AS{asn} {name}')
        time.sleep(1)  # be gentle with RIPEstat
    xp = xpanse_ranges()
    print(f'Palo Alto Xpanse: {len(xp)} ranges')
    for p in xp:
        add(p, 'Palo Alto Networks Xpanse')

    for cidr, why in EXTRA_RANGES.items():
        add(cidr, why)

    if len(ranges) < MIN_RANGES:
        raise SystemExit(f'Only {len(ranges)} ranges found (expected at least {MIN_RANGES}): not updating.')
    with open(out, 'w', encoding='utf-8') as f:
        for net, source in sorted(ranges.items()):
            f.write(f'{net}\t{source}\n')
    print(f'Wrote {len(ranges)} ranges to {out}')


if __name__ == '__main__':
    main()
