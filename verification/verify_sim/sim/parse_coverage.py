#!/usr/bin/env python3
"""
parse_coverage.py - Verilator coverage.dat analyzer for the cnn_top_industrial
verification package. Splits DUT coverage from verification-environment
coverage, reports percentages, and lists every uncovered item so gaps can be
closed with directed tests or closed out with documented exclusions.

Usage: python3 parse_coverage.py <coverage.dat> [--dut-only] [--gaps]
"""
import re, sys, collections

# Verilator coverage.dat tokenizes on \x01? It uses ASCII separators: the
# format is C '<key>' <count> where the key embeds \x01-style separators
# rendered as control chars. We parse robustly with regex on known fields.
FIELD = re.compile(r'(?P<name>[ftlnpoh])?(?P<val>[^\x00-\x1f\' ]+)')


def parse_dat(path):
    entries = []
    with open(path, errors='replace') as f:
        for line in f:
            if not line.startswith('C '):
                continue
            m = re.match(r"C '(.*?)'\s+(\d+)\s*$", line)
            if not m:
                continue
            key, cnt = m.group(1), int(m.group(2))
            # extract fields: f=file, l=line, n=col, t=type, page=..., o=object, h=hier
            d = {}
            for k in ('f', 'l', 'n', 't', 'page', 'o', 'h'):
                mm = re.search(r'\x01' + re.escape(k) + r'\x02([^\x01]*)', key)
                if mm:
                    d[k] = mm.group(1)
            # some builds use literal control chars already stripped; fallback parse
            if 't' not in d:
                mm = re.search(r'ttoggle|tline|tuser|tpage|tbranch|texpr|tfsm_state|tfsm_arc', key)
                for cat in ('toggle', 'line', 'user', 'branch', 'expr', 'fsm_state', 'fsm_arc'):
                    if 't' + cat in key:
                        d['t'] = cat
                        break
            if 'o' not in d:
                mo = re.search(r'o\x01?([^\'\x01]*)', key)
                if mo:
                    d['o'] = mo.group(1)
            d['cnt'] = cnt
            d['raw'] = key
            entries.append(d)
    return entries


def is_dut(e):
    f = e.get('f', '')
    return ('cnn_top_industrial' in f or 'cnn_memories' in f or
            'fc1_weight_rom' in f)


def main():
    path = sys.argv[1]
    entries = parse_dat(path)

    dut = [e for e in entries if is_dut(e)]
    env = [e for e in entries if not is_dut(e)]

    def pct(items):
        tot = len(items)
        hit = sum(1 for e in items if e['cnt'] > 0)
        return hit, tot, (100.0 * hit / tot if tot else 0.0)

    print("=" * 70)
    print("DUT CODE COVERAGE (cnn_top_industrial.v, cnn_memories.v, fc1_rom)")
    print("=" * 70)
    for cat in ('line', 'toggle', 'branch', 'expr', 'user'):
        items = [e for e in dut if e.get('t') == cat]
        h, t, p = pct(items)
        if t:
            print(f"  {cat:8s}: {p:6.2f}%  ({h}/{t})")

    print()
    print("=" * 70)
    print("VERIFICATION ENVIRONMENT COVERAGE (tb + bound checker)")
    print("=" * 70)
    for cat in ('line', 'toggle', 'branch', 'expr', 'user'):
        items = [e for e in env if e.get('t') == cat]
        h, t, p = pct(items)
        if t:
            print(f"  {cat:8s}: {p:6.2f}%  ({h}/{t})")

    print()
    print("=" * 70)
    print("FUNCTIONAL COVERAGE BINS (user category, all scopes)")
    print("=" * 70)
    user = [e for e in entries if e.get('t') == 'user']
    uh, ut, up = pct(user)
    print(f"  total: {up:.2f}% ({uh}/{ut})")
    missed = [e for e in user if e['cnt'] == 0]
    print(f"  missed bins: {len(missed)}")
    for e in missed:
        print(f"    MISS o={e.get('o','?')}")

    print()
    print("=" * 70)
    print("UNCOVERED DUT ITEMS (gap-closure list)")
    print("=" * 70)
    for cat in ('line', 'branch'):
        for e in dut:
            if e.get('t') == cat and e['cnt'] == 0:
                print(f"  [{cat}] file={e.get('f','?').split('/')[-1]} "
                      f"line={e.get('l','?')} col={e.get('n','?')} o={e.get('o','?')}")
    # toggle gaps grouped by signal
    tog_gaps = collections.Counter()
    for e in dut:
        if e.get('t') == 'toggle' and e['cnt'] == 0:
            sig = e.get('o', '?')
            sig = re.sub(r'\[\d+\]:\d+->\d+', '', sig).strip()
            tog_gaps[sig] += 1
    print(f"  [toggle] uncovered bit-transitions across {len(tog_gaps)} signals:")
    for sig, n in sorted(tog_gaps.items(), key=lambda x: -x[1]):
        print(f"      {n:5d}  {sig}")


if __name__ == '__main__':
    main()
