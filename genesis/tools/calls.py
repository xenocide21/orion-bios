#!/usr/bin/env python3
"""Summarize and compare BIOS call logs from the Orion debug build of
Genesis Plus GX (tools/gpgx-debug, ORION_CALLS=1 and ORION_MB_FROM=N).

  calls.py seq LOG [--from F] [--to F] [--keep-stat]
      The sub CPU call sequence (CDB/BRM lines), with repeats folded.
      CDBSTAT ($81) polls are left out unless --keep-stat.

  calls.py diff LOG_A LOG_B [--from-a F] [--from-b F] [--context N]
      Compare two runs (for example Orion and a real BIOS) by call order,
      not by frame: real BIOS runs start hundreds of frames later. Prints
      the first place the sequences part, with context.

  calls.py main LOG [--from F]
      Main CPU BIOS calls (MBIOS lines) counted per entry, then each call.

Logs are the core's stderr, saved with 2>file.
"""
import argparse
import re
import signal
import sys

signal.signal(signal.SIGPIPE, signal.SIG_DFL)   # quiet when piped into head

LINE = re.compile(r'^(CDB|BRM|WCH|MBIOS) v=(\d+) pc=([0-9a-f]+) d0=([0-9a-f]+)')


def parse(path, kinds, frm=0, to=None, keep_stat=False):
    out = []
    with open(path, errors='replace') as f:
        for line in f:
            m = LINE.match(line)
            if not m or m.group(1) not in kinds:
                continue
            v = int(m.group(2))
            if v < frm or (to is not None and v > to):
                continue
            d0 = int(m.group(4), 16)
            if m.group(1) == 'CDB' and (d0 & 0xFFFF) == 0x81 and not keep_stat:
                continue
            out.append((m.group(1), v, m.group(3), d0 & 0xFFFF, line.rstrip()))
    return out


def fold(calls):
    """Fold runs of the same call into one entry with a count."""
    folded = []
    for c in calls:
        key = (c[0], c[3])
        if folded and folded[-1][0] == key:
            folded[-1][1] += 1
        else:
            folded.append([key, 1, c])
    return folded


def name(kind, fn):
    return '%s %02x' % (kind, fn)


def cmd_seq(a):
    for key, n, c in fold(parse(a.log, {'CDB', 'BRM'}, a.frm, a.to, a.keep_stat)):
        print('%5s x%-4d %s' % ('', n, c[4]))


def cmd_diff(a):
    sa = fold(parse(a.log_a, {'CDB', 'BRM'}, a.from_a))
    sb = fold(parse(a.log_b, {'CDB', 'BRM'}, a.from_b))
    ka = [(k, n) for k, n, _ in sa]
    kb = [(k, n) for k, n, _ in sb]
    i = 0
    while i < len(ka) and i < len(kb) and ka[i][0] == kb[i][0]:
        i += 1
    print('A: %d folded calls, B: %d folded calls, same up to #%d' % (len(ka), len(kb), i))
    if i == len(ka) and i == len(kb):
        print('sequences match')
        return
    lo = max(0, i - a.context)
    for label, s in (('A', sa), ('B', sb)):
        print('--- %s' % label)
        for j in range(lo, min(len(s), i + a.context)):
            mark = '>>' if j == i else '  '
            print('%s x%-4d %s' % (mark, s[j][1], s[j][2][4]))


def cmd_main(a):
    calls = parse(a.log, {'MBIOS'}, a.frm)
    counts = {}
    for c in calls:
        counts[c[2]] = counts.get(c[2], 0) + 1
    for pc in sorted(counts):
        print('$%s x%d' % (pc.lstrip('0') or '0', counts[pc]))
    print()
    for c in calls:
        print(c[4])


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    p = sub.add_parser('seq'); p.add_argument('log')
    p.add_argument('--from', dest='frm', type=int, default=0); p.add_argument('--to', type=int)
    p.add_argument('--keep-stat', action='store_true'); p.set_defaults(fn=cmd_seq)
    p = sub.add_parser('diff'); p.add_argument('log_a'); p.add_argument('log_b')
    p.add_argument('--from-a', type=int, default=0); p.add_argument('--from-b', type=int, default=0)
    p.add_argument('--context', type=int, default=8); p.set_defaults(fn=cmd_diff)
    p = sub.add_parser('main'); p.add_argument('log')
    p.add_argument('--from', dest='frm', type=int, default=0); p.set_defaults(fn=cmd_main)
    a = ap.parse_args()
    a.fn(a)


if __name__ == '__main__':
    main()
