#!/usr/bin/env python3
"""Validate complete memory.py runs and print medians [min, max] in Markdown."""

import argparse
import csv
import itertools
import json
from collections import defaultdict
from pathlib import Path
from statistics import median

from memory import CHECKS, COLUMNS, MODES, PHASES, validate_check


def observations(row, meta):
    """Never combine stock and counted observations or use a missing value as 0."""
    case = row['case']
    if case.startswith('build/'):
        if case[6:] not in PHASES or row['mode'] != 'release' or int(row['elapsed_ns']) <= 0:
            raise ValueError(row)
        if any(row[k] for k in ('ops', 'checksum', 'allocs', 'peak_kib', 'pending_bytes', 'residual_bytes')):
            raise ValueError(row)
        return {'ms': int(row['elapsed_ns']) / 1e6}
    ops = int(row['ops'])
    if ops <= 0 or ops != meta['ops'][case] or int(row['checksum']) != ops * CHECKS[case] or int(row['residual_bytes']):
        raise ValueError(row)
    if row['mode'] == 'counted':
        if row['elapsed_ns'] or row['peak_kib'] or int(row['allocs']) < 0:
            raise ValueError(row)
        return {'alloc/op': int(row['allocs']) / ops}
    if row['mode'] != 'release' or row['allocs'] or int(row['elapsed_ns']) <= 0 or int(row['peak_kib']) <= 0:
        raise ValueError(row)
    return {'ns/op': int(row['elapsed_ns']) / ops, 'peak KiB': int(row['peak_kib']),
            'pending B': int(row['pending_bytes'])}


def load(root):
    meta = json.loads((root / 'meta.json').read_text())
    if meta['checks'] != CHECKS or meta['phases'] != PHASES:
        raise ValueError('Different fixture contract; use the matching harness')
    versions = list(meta['versions'])
    if versions not in (['single'], ['before', 'after']):
        raise ValueError('Unexpected versions')
    expected = set()
    for key in itertools.product(versions, meta['backends'], meta['managers']):
        for mode in MODES:
            gate = root / 'logs' / '-'.join((*key, mode)) / 'check'
            lines = iter(gate.read_text().splitlines())
            if next(lines) != 'build ' + ' '.join((*key[1:], mode)):
                raise ValueError(f'Wrong build: {gate}')
            validate_check(lines, key[2])
        for rep in range(1, meta['build_reps'] + 1):
            expected.update((*key, 'release', 'build/' + phase, rep) for phase in PHASES)
        for rep in range(1, meta['reps'] + 1):
            expected.update((*key, mode, case, rep) for mode in ('release', 'counted') for case in CHECKS)
    data = defaultdict(dict)
    with (root / 'raw.csv').open(newline='') as f:
        reader = csv.DictReader(f)
        if reader.fieldnames != COLUMNS.split():
            raise ValueError('Unexpected CSV header')
        for row in reader:
            key = row['version'], row['backend'], row['manager']
            case, rep = row['case'], int(row['rep'])
            trial = *key, row['mode'], case, rep
            if trial not in expected or None in row:
                raise ValueError(f'Duplicate or unexpected sample: {trial}')
            expected.remove(trial)
            for metric, value in observations(row, meta).items():
                data[*key, case, metric][rep] = value
    if expected:
        raise ValueError(f'Missing {len(expected)} samples; first: {min(expected)}')
    return meta, data


def spread(values):
    xs = list(values)
    mid, low, high = median(xs), min(xs), max(xs)
    return f'{mid:.8g}' if low == high else f'{mid:.8g} [{low:.8g}, {high:.8g}]'


def report(meta, data):
    print(f"Stock builds n={meta['build_reps']}; timing, RSS and separate counters n={meta['reps']} each. "
          'Median [min, max]; singleton = constant. Paired Δ = after − before by repetition.')
    for version, pins in meta['versions'].items():
        print(f"\n{version}: " + ', '.join(f'{name} `{pin}`' for name, pin in pins.items()))
    managers = meta['managers']
    for backend in meta['backends']:
        for metric in ('ms', 'ns/op', 'alloc/op', 'peak KiB', 'pending B'):
            cases = ['build/' + p for p in PHASES] if metric == 'ms' else CHECKS
            print(f'\n### {backend} · {metric}\n')
            print('| Case | Version | ' + ' | '.join(managers) + ' |')
            print('|---|---|' + '---:|' * len(managers))
            for case in cases:
                pairs = {}
                for version in meta['versions']:
                    pairs[version] = [data[version, backend, mm, case, metric] for mm in managers]
                    cells = [spread(xs.values()) for xs in pairs[version]]
                    print(f'| {case} | {version} | ' + ' | '.join(cells) + ' |')
                if 'after' in pairs:
                    cells = [spread(b[r] - a[r] for r in a) for a, b in zip(pairs['before'], pairs['after'])]
                    print(f'| {case} | Δ | ' + ' | '.join(cells) + ' |')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('run', type=Path)
    report(*load(parser.parse_args().run))
