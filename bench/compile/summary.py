#!/usr/bin/env python3
"""Validate complete runs and tabulate medians. Inputs are never pooled."""

import argparse
import csv
import json
from collections import defaultdict
from pathlib import Path
from statistics import median


def phases(suite, case, backend):
    if suite == 'cold':
        return ['cold']
    if suite == 'scale':
        if case.startswith(('bare', 'unused')):
            return ['first', 'hit']
        extra = ['flags', 'bodies'] if case == 'flat16' else []
        if backend == 'check':
            extra.append('need')
        return ['first', 'hit', 'miss'] + extra
    return ['clean'] if case.startswith('test-') else ['clean', 'noop', 'client', 'schema']


def load(path):
    meta = json.loads((path / 'meta.json').read_text())
    groups = defaultdict(dict)
    with (path / 'raw.csv').open() as raw:
        for row in csv.DictReader(raw):
            key = row.pop('backend'), row.pop('case'), row.pop('phase')
            rep = int(row.pop('rep'))
            if rep in groups[key]:
                raise ValueError(f'{path}: duplicate {key} {rep}')
            groups[key][rep] = {k: float(v) for k, v in row.items()}
    expected = [(b, c, p) for b in meta['backends'] for c in meta['cases']
                for p in phases(meta['suite'], c, b)]
    for key in expected:
        if groups[key].keys() != set(range(1, meta['reps'] + 1)):
            raise ValueError(f'{path}: incomplete {key}')
    if set(expected) != groups.keys():
        raise ValueError(f'{path}: unexpected samples')
    return {k: groups[k] for k in expected}


def summarize(rows):
    times = [r['ms'] for r in rows.values()]
    result = {k: median(r[k] for r in rows.values()) for k in rows[1]}
    return dict(result, n=len(times), mad=median(abs(t - result['ms']) for t in times),
                low=min(times), high=max(times))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('paths', nargs='+', type=Path)
    parser.add_argument('--phase', nargs='+')
    parser.add_argument('--case', nargs='+')
    parser.add_argument('--cols', nargs='+', default='n ms mad pluginbuild nimsem hexer arkham cc link new_out'.split())
    args = parser.parse_args()
    for path in args.paths:
        groups = load(path)
        print(path)
        print(f'{"build":<27}' + ''.join(f'{k:>12}' for k in args.cols))
        for key, rows in groups.items():
            if (args.phase and key[2] not in args.phase) or (args.case and key[1] not in args.case):
                continue
            data = summarize(rows)
            print(f'{"/".join(key):<27}' + ''.join(f'{data[k]:12.1f}' for k in args.cols))


if __name__ == '__main__':
    main()
