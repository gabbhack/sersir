#!/usr/bin/env python3
"""Validate complete memory.py runs and print medians [min, max] in Markdown."""

import argparse
import csv
import itertools
import json
import re
from collections import defaultdict
from pathlib import Path
from statistics import median

from memory import (BASE, CHECKS, COLUMNS, MANAGERS, MODES, PHASES, iterations,
                    parse_sample, validate_build, validate_check)
from run import NIMONY, TOOLS, profile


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
    pending = int(row['pending_bytes'])
    if row['mode'] == 'counted':
        if row['elapsed_ns'] or row['peak_kib'] or int(row['allocs']) < 0:
            raise ValueError(row)
        return {'alloc/op': int(row['allocs']) / ops}
    if row['mode'] != 'release' or row['allocs'] or int(row['elapsed_ns']) <= 0 or int(row['peak_kib']) <= 0:
        raise ValueError(row)
    return {'ns/op': int(row['elapsed_ns']) / ops, 'peak KiB': int(row['peak_kib']),
            'pending B': pending}


def validate_meta(meta):
    if meta['checks'] != CHECKS or meta['phases'] != PHASES or meta['nimony'] != NIMONY:
        raise ValueError('Different fixture or compiler; use the matching harness')
    versions = meta['versions']
    if not isinstance(versions, dict) or list(versions) not in (['single'], ['before', 'after'], ['before', 'after', 'layouts']):
        raise ValueError('Unexpected versions')
    if 'layouts' in versions and versions['layouts'] != versions['after']:
        raise ValueError('Different pins for manual and annotated models')
    for pins in versions.values():
        if not isinstance(pins, dict) or pins.keys() != BASE.keys() or not all(
                re.fullmatch('[0-9a-f]{40}', str(pin)) for pin in pins.values()):
            raise ValueError('Expected full revision triplet')
    for field, choices in [('backends', ('c', 'n')), ('managers', MANAGERS)]:
        xs = meta[field]
        if not isinstance(xs, list) or not xs or any(x not in choices for x in xs) or len(set(xs)) != len(xs):
            raise ValueError('Invalid ' + field)
    ops = meta['ops']
    if not isinstance(ops, dict) or ops.keys() != CHECKS.keys():
        raise ValueError('Missing or unexpected fixture')
    for count in (meta['reps'], meta['build_reps'], meta['jobs'], *ops.values()):
        if type(count) is not int or count < 1:
            raise ValueError('Expected positive integer counts')
    if any(n != iterations(case, ops['core/tree']) for case, n in ops.items()):
        raise ValueError('Inconsistent operation counts')
    for field in ('date', 'command', 'system', 'cpu', 'python', 'compiler', 'cc'):
        if not isinstance(meta[field], str) or not meta[field].strip():
            raise ValueError('Missing ' + field)
    for field in ('binaries', 'harness', 'collectors'):
        hashes = meta[field]
        if not isinstance(hashes, dict) or not hashes or not all(
                re.fullmatch('[0-9a-f]{64}', str(h)) for h in hashes.values()):
            raise ValueError('Invalid ' + field)


def transcript(folder, name, key):
    lines = iter((folder / name).read_text().splitlines())
    if next(lines, '') != 'build ' + ' '.join(key[1:]):
        raise ValueError(f'Wrong build: {folder / name}')
    return lines


def build_evidence(folder, name, key):
    manager, mode = key[-2:]
    deps = (folder / (name + '.deps')).read_text()
    for path, expected in [('std/system', {manager.lower()}), ('counter', {manager.lower()} if mode == 'counted' else set())]:
        files = set(re.findall(r'/' + path + r'/([a-z]+)\.nim"', deps))
        if files.intersection(mm.lower() for mm in MANAGERS) != expected:
            raise ValueError(f'Wrong dependencies: {folder / name}')
    return profile((folder / (name + '.build')).read_text(), TOOLS + ['optimize'])


def sizes(folder, name):
    obj = json.loads((folder / (name + '.sizes')).read_text())
    if not re.fullmatch('[a-f0-9]{64}', obj['sha256']):
        raise ValueError(f'Bad executable hash: {folder}')
    metrics = {'body B': 'body_bytes', 'out B': 'out_bytes', 'exe B': 'binary_bytes', 'requests': 'need'}
    if any(type(obj[k]) is not int or obj[k] < 1 for k in metrics.values()) or obj['body_bytes'] > obj['out_bytes']:
        raise ValueError(f'Bad sizes: {folder}')
    return {metric: obj[k] for metric, k in metrics.items()}


def load(root):
    try:
        return read_run(root)
    except (OSError, KeyError, TypeError) as exc:
        raise ValueError(f'Incomplete evidence: {exc}') from exc


def read_run(root):
    meta = json.loads((root / 'meta.json').read_text())
    validate_meta(meta)
    expected = set()
    data = defaultdict(dict)
    for key in itertools.product(meta['versions'], meta['backends'], meta['managers']):
        for mode in MODES:
            config = *key, mode
            folder = root / 'logs' / '-'.join(config)
            build_evidence(folder, 'check', config)
            validate_check(transcript(folder, 'check', config), key[2])
            lines = (folder / 'commands').read_text().splitlines()
            commands = [line.split()[0] for line in lines if line.strip()]
            if 'layouts' in meta['versions']:
                for command in lines:
                    if '.build ' in command and ('-d:sersirLayouts ' in command) != (key[0] == 'layouts'):
                        raise ValueError(f'Wrong layout: {command}')
                if mode == 'release':
                    for metric, n in sizes(folder, 'check').items():
                        data[*key, 'runtime', metric][1] = n
                    for rep in range(1, meta['build_reps'] + 1):
                        for metric, n in sizes(folder, f'{rep}-clean').items():
                            data[*key, 'build/clean', metric][rep] = n
            names = ['check.build', 'check']
            if mode == 'counted':
                names.append('control-core-flat')
                sample, peak = transcript(folder, 'control-core-flat', config)
                parse_sample(sample, peak, mode, 'core/flat', 4096)
            if mode == 'release':
                names.extend(['seed.build', 'seed'])
                build_evidence(folder, 'seed', config)
                if list(transcript(folder, 'seed', config)) != ['1']:
                    raise ValueError('Bad seed')
                for rep in range(1, meta['build_reps'] + 1):
                    for phase in PHASES:
                        name = f'{rep}-{phase}'
                        names.extend([name + '.build', name])
                        validate_build(phase, build_evidence(folder, name, config), transcript(folder, name, config))
            if mode != 'debug':
                names.extend(f'{rep}-' + case.replace('/', '-') for rep in range(1, meta['reps'] + 1) for case in CHECKS)
            if sorted(commands) != sorted(names):
                raise ValueError(f'Incomplete command log: {folder}')
        for rep in range(1, meta['build_reps'] + 1):
            expected.update((*key, 'release', 'build/' + phase, rep) for phase in PHASES)
        for rep in range(1, meta['reps'] + 1):
            expected.update((*key, mode, case, rep) for mode in ('release', 'counted') for case in CHECKS)
    with (root / 'raw.csv').open(newline='') as f:
        reader = csv.DictReader(f)
        if reader.fieldnames != COLUMNS.split():
            raise ValueError('Unexpected CSV header')
        for row in reader:
            key = row['version'], row['backend'], row['manager']
            case, rep = row['case'], int(row['rep'])
            trial = *key, row['mode'], case, rep
            if trial not in expected or None in row or None in row.values():
                raise ValueError(f'Duplicate or unexpected sample: {trial}')
            if case in CHECKS:
                config = *key, row['mode']
                folder = root / 'logs' / '-'.join(config)
                sample, peak = transcript(folder, f'{rep}-' + case.replace('/', '-'), config)
                recorded = parse_sample(sample, peak, row['mode'], case, meta['ops'][case])
                if any(row[k] != str(v) for k, v in recorded.items()):
                    raise ValueError(f'Sample disagrees with log: {trial}')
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
    layouts = 'layouts' in meta['versions']
    if layouts:
        print('Projection Δ = layouts − after. Sizes: runtime executable n=1; clean project n=build_reps.')
    for version, pins in meta['versions'].items():
        print(f"\n{version}: " + ', '.join(f'{name} `{pin}`' for name, pin in pins.items()))
    managers = meta['managers']
    for backend in meta['backends']:
        metrics = {'ms': ['build/' + p for p in PHASES]}
        if layouts:
            metrics.update(dict.fromkeys(('body B', 'out B', 'exe B', 'requests'), ['build/clean', 'runtime']))
        metrics.update(dict.fromkeys(('ns/op', 'alloc/op', 'peak KiB', 'pending B'), CHECKS))
        for metric, cases in metrics.items():
            print(f'\n### {backend} · {metric}\n')
            print('| Case | Version | ' + ' | '.join(managers) + ' |')
            print('|---|---|' + '---:|' * len(managers))
            for case in cases:
                pairs = {}
                for version in meta['versions']:
                    pairs[version] = [data[version, backend, mm, case, metric] for mm in managers]
                    cells = [spread(xs.values()) for xs in pairs[version]]
                    print(f'| {case} | {version} | ' + ' | '.join(cells) + ' |')
                for left, right, label in [('before', 'after', 'Δ'), ('after', 'layouts', 'Projection Δ')]:
                    if right in pairs:
                        cells = [spread(b[r] - a[r] for r in a) for a, b in zip(pairs[left], pairs[right])]
                        print(f'| {case} | {label} | ' + ' | '.join(cells) + ' |')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('run', type=Path)
    report(*load(parser.parse_args().run))
