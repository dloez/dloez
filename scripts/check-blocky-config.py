#!/usr/bin/env python3
"""Fail when tom's and casper's Blocky configs would answer differently."""
import sys

import yaml

KEYS = ["upstreams", "bootstrapDns", "customDNS", "blocking", "caching"]
TOM = "homelab/apps/tom/blocky-config.yaml"
CASPER = "homelab/apps/casper/config/blocky/config.yml"


def shared(path):
    with open(path) as f:
        config = yaml.safe_load(f)
    return {key: config.get(key) for key in KEYS}


tom, casper = shared(TOM), shared(CASPER)
differ = [key for key in KEYS if tom[key] != casper[key]]
if differ:
    print(f"{TOM} and {CASPER} differ in {', '.join(differ)}; change both together.", file=sys.stderr)
    sys.exit(1)
print(f"Blocky configs agree on {', '.join(KEYS)}")
