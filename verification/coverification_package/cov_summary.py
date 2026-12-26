#!/usr/bin/env python3
"""
cov_summary.py -- Summarize a Verilator coverage.dat file.

Parses the SystemC::Coverage-3 record format (one 'C' record per coverage
point: line, branch, toggle, or user coverage) and writes a human-readable
coverage_report.txt with:
  - per-page (v_line / v_branch / v_toggle / v_user) hit percentages
  - per-file line-coverage breakdown
  - the list of uncovered source lines (DUT files only)
  - SVA cover-property hit counts

Usage: python3 cov_summary.py <coverage.dat> [out_report.txt]
"""
import os
import re
import sys
from collections import defaultdict

REC = re.compile(r"^C\s+'(.*?)'\s+(-?\d+)\s*$")
# keys look like (field separator \x01, name/value separator \x02):
#   \x01f\x02<file>\x01l\x02<line>\x01n\x02<col>\x01page\x02<v_page>/<module>...
# only file / line / page-type are needed for the report
# Supports both legacy Verilator and Verilator 5.054+ (which adds \x01t\x02<type>
# between column \x01n\x02 and \x01page\x02).
TOK = re.compile(
    r"\x01f\x02(?P<file>.*?)\x01l\x02(?P<line>\d+)\x01n\x02\d+(?:\x01t\x02[^\x01]+)?\x01page\x02(?P<page>v_[a-z_]+)"
)


def main():
    dat = sys.argv[1] if len(sys.argv) > 1 else "coverage.dat"
    out = sys.argv[2] if len(sys.argv) > 2 else "coverage_report.txt"

    recs = []
    skipped = 0
    for line in open(dat, encoding="utf-8", errors="replace"):
        m = REC.match(line.strip())
        if not m:
            continue
        tm = TOK.search(m.group(1))
        if not tm:
            skipped += 1
            continue
        recs.append((tm.group("page"), tm.group("file"), int(tm.group("line")),
                     int(m.group(2))))

    if skipped:
        print(f"note: {skipped} records did not match the key format")

    by_page = defaultdict(list)
    for page, f, ln, cnt in recs:
        by_page[page].append((f, ln, cnt))

    rep = []
    rep.append("=" * 68)
    rep.append("VERILATOR CODE COVERAGE SUMMARY  (source: %s)" % dat)
    rep.append("=" * 68)

    tot_hit = tot_all = 0
    for page in sorted(by_page):
        items = by_page[page]
        hit = sum(1 for _, _, c in items if c > 0)
        tot_hit += hit
        tot_all += len(items)
        rep.append("%-10s : %6d / %6d points covered = %6.2f%%"
                   % (page, hit, len(items), 100.0 * hit / max(1, len(items))))

    if tot_all:
        rep.append("%-10s : %6d / %6d points covered = %6.2f%%"
                   % ("TOTAL", tot_hit, tot_all, 100.0 * tot_hit / tot_all))

    # per-file line coverage
    line_items = by_page.get("v_line", [])
    if line_items:
        rep.append("")
        rep.append("-" * 68)
        rep.append("LINE COVERAGE PER FILE")
        rep.append("-" * 68)
        by_file = defaultdict(lambda: [0, 0])
        for f, _, c in line_items:
            by_file[f][1] += 1
            if c > 0:
                by_file[f][0] += 1
        for f in sorted(by_file):
            h, t = by_file[f]
            rep.append("  %-52s %5d / %5d = %6.2f%%"
                       % (os.path.basename(f), h, t, 100.0 * h / max(1, t)))

        # uncovered DUT lines
        rep.append("")
        rep.append("-" * 68)
        rep.append("UNCOVERED SOURCE LINES (design files only)")
        rep.append("-" * 68)
        dut_unc = [(f, ln) for f, ln, c in line_items
                   if c == 0 and "coverification" not in f]
        if not dut_unc:
            rep.append("  (none - 100% of design lines executed)")
        else:
            by_file2 = defaultdict(list)
            for f, ln in dut_unc:
                by_file2[f].append(ln)
            for f in sorted(by_file2):
                lns = sorted(by_file2[f])
                rep.append("  %s:" % f)
                rep.append("    %d uncovered lines: %s" % (len(lns), ", ".join(map(str, lns[:30])) +
                          (" ..." if len(lns) > 30 else "")))

    # user coverage (SVA cover property)
    user_items = by_page.get("v_user", [])
    if user_items:
        rep.append("")
        rep.append("-" * 68)
        rep.append("SVA USER COVERAGE (cover property hits)")
        rep.append("-" * 68)
        for f, ln, c in sorted(user_items, key=lambda x: (x[0], x[1])):
            rep.append("  %-30s line %4d  hits=%-10d %s"
                       % (os.path.basename(f), ln, c, "COVERED" if c > 0 else "NOT-COVERED"))

    rep.append("=" * 68)
    text = "\n".join(rep) + "\n"
    with open(out, "w") as fh:
        fh.write(text)
    print(text)


if __name__ == "__main__":
    main()
