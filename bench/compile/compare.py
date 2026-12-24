#!/usr/bin/env python3
"""Compare two compile runs or the two revisions in one runtime run."""

import argparse
import csv
import json
from collections import defaultdict
from pathlib import Path
from statistics import median

from run import PINS
from summary import load


def metadata(path):
    return json.loads((path / 'meta.json').read_text())


def display(key, before, after):
    def stats(values):
        center = median(values)
        return center, median(abs(n - center) for n in values)

    a, da = stats(before)
    b, db = stats(after)
    ratio = f'{b/a-1:+.1%}' if a else '-'
    print(f'{"/".join(key):36} {a:9.1f} {da:7.1f} {b:9.1f} {db:7.1f} {ratio:>8}')


def verify_settings(a, b):
    a, b = a.copy(), b.copy()
    for meta in (a, b):
        pins = meta.get('pins')
        if not isinstance(pins, dict) or not all(isinstance(pins.get(k), str) and pins[k] for k in PINS):
            raise ValueError('Missing revision pin')
    pair = {'before': a['pins'], 'after': b['pins']}
    for arm, meta in (('before', a), ('after', b)):
        meta.pop('date')
        if 'pair' in meta or 'run_id' in meta or 'arm' in meta:
            # Identical pins are valid for a control; repeated arms are not.
            if meta.pop('arm', None) != arm:
                raise ValueError(f'Expected the {arm} arm of a paired run')
            if not isinstance(meta.get('run_id'), str) or not meta['run_id']:
                raise ValueError('Missing paired run identifier')
            if meta.get('pair') != pair:
                raise ValueError('Not the configured before/after pair')
            meta.pop('pins')
        else:
            meta['pins'] = {k: v for k, v in meta['pins'].items() if k != 'sersir'}
    if a != b:
        raise ValueError('Compile settings or tools differ')


def compile_runs(args):
    paths = (args.before, args.after)
    verify_settings(*map(metadata, paths))
    old, new = map(load, paths)
    for key in old:
        if args.phase and key[2] not in args.phase:
            continue
        display(key, *([r[args.column] for r in run[key].values()] for run in (old, new)))


def runtime(path):
    meta = metadata(path)
    samples = defaultdict(dict)
    checks = {}
    allocations = {}
    with (path / 'raw.csv').open() as raw:
        for row in csv.DictReader(raw):
            key = row['backend'], row['fixture'], row['case']
            sample = row['version'], int(row['rep'])
            sig = row['ops'], row['checksum']
            arm = row['version'] if meta.get('compare_allocations') else 'both'
            if allocations.setdefault((key, arm), row['allocs']) != row['allocs']:
                raise ValueError(f'Changed allocation count: {key}')
            if sample in samples[key] or checks.setdefault(key, sig) != sig:
                raise ValueError(f'Duplicate sample or changed output: {key}')
            samples[key][sample] = int(row['ns'])
    expected = {(backend, label) for backend in ('c', 'n') for _, label, _, _ in meta['fixtures']}
    if {key[:2] for key in samples} != expected:
        raise ValueError('Missing or unexpected fixture')
    reps = range(1, meta['reps'] + 1)
    for key, times in samples.items():
        if times.keys() != {(v, r) for v in ('before', 'after') for r in reps}:
            raise ValueError(f'Incomplete runtime samples: {key}')
        display(key, *([times[v, r] for r in reps] for v in ('before', 'after')))
        if meta.get('compare_allocations'):
            a, b = (allocations[key, v] for v in ('before', 'after'))
            if a != b:
                print(f'  allocations per {checks[key][0]} ops: {a} -> {b}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('before', type=Path, help='baseline compile run or paired runtime run')
    parser.add_argument('after', nargs='?', type=Path, help='candidate compile run')
    parser.add_argument('--phase', nargs='+')
    parser.add_argument('--column', default='ms')
    args = parser.parse_args()
    unit = args.column if args.after else 'ns/op'
    print(f'{unit:36} {"before":>9} {"MAD":>7} {"after":>9} {"MAD":>7} {"change":>8}')
    if args.after:
        compile_runs(args)
    else:
        runtime(args.before)


if __name__ == '__main__':
    main()
