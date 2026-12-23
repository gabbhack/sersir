#!/usr/bin/env python3
"""Compile each runtime fixture once per revision and backend; alternate executions."""

import argparse
import csv
import json
import os
import platform
import re
import shutil
import subprocess as sp
import tempfile
from pathlib import Path

from cases import scale
from run import NIMONY, add_revisions, export_sources, pinned_compiler, revisions

BENCHES = [  # project, fixture, source, defines
    ('sersir', 'core', 'codecs', []),
    ('sersir_json', 'owned-keys', 'strings', ['-d:sersirJsonOwnedKeys']),
    ('sersir_json', 'slice-keys', 'strings', []),
    ('sersir_msgpack', 'mp', 'records', []),
    ('sersir', 'json', 'readers', []),
    ('sersir', 'traversal', 'traversal', []),
]
FLAGS = ['-d:release', '-d:nimTypeNames', '--mm:./bench/counted.nim']
ROW = re.compile(r'([^\t]+)\t(\d+) ns/op\t(\d+) allocations / (\d+) ops\tchecksum=(\d+)')


def reader(case, name, data, check, iterations, no_alloc=True):
    _, app = scale(case)
    model = app.split('try: discard ', 1)[0].splitlines()[1:]
    model[0] = model[0].replace('Row0', name)
    wire = json.dumps(data, separators=(',', ':'))
    return '\n'.join(model) + f'''
proc read{name}(): int =
  try:
    let row = fromJson("""{wire}""", {name})
    if not ({check}): panic "bad {case}"
    result = 1
  except SerdeFailure as e: panic diagnostic(e).message
measure("{case}", {iterations}, read{name}, noAlloc = {str(no_alloc).lower()})
'''


def fixtures():
    wide = {f'f{i}': i for i in reversed(range(128))}
    check = ' and '.join(f'row.{k} == {v}' for k, v in wide.items())
    mixed = {f'f{i}': (i, i, True, f'long-name-{i}-larger-than-an-inline-string')[i % 4] for i in range(64)}
    mixed_check = ' and '.join(f'row.{k} == {json.dumps(v)}' for k, v in mixed.items())
    choices = {f'v{i}': i for i in range(0, 8, 2)}
    choices.update({f'flag{i}': not i % 2 for i in range(8)})
    verify = ' and '.join(f'row.flag{i} and row.v{i} == {i}' if not i % 2 else f'not row.flag{i}' for i in range(8))
    return ('import sersir, sersir_json, measure\n' + reader('wideread128', 'Wide', wide, check, 1500)
            + reader('mixed64', 'Mixed', mixed, mixed_check, 1500, no_alloc=False)
            + reader('choices8', 'Choices', choices, verify, 10000))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('out', type=Path)
    parser.add_argument('--reps', type=int, default=5)
    labels = [label for _, label, _, _ in BENCHES]
    parser.add_argument('--fixtures', nargs='+', choices=labels,
                        default=[label for label in labels if label != 'traversal'],
                        help='fixtures to run (default: all except traversal)')
    add_revisions(parser, 'HEAD')
    args = parser.parse_args()
    if args.reps <= 0:
        parser.error('Choose a positive repetition count')
    if len(set(args.fixtures)) != len(args.fixtures):
        parser.error('Choose each fixture only once')
    benches = [b for b in BENCHES if b[1] in args.fixtures]
    compiler = pinned_compiler()
    versions = revisions(args, paired=True)
    args.out.mkdir(parents=True)
    meta = dict(revisions={k: pins['sersir'] for k, pins in versions.items()},
                pins=versions['before'], nimony=NIMONY, flags=FLAGS, fixtures=benches, reps=args.reps,
                system=platform.platform(), affinity=sorted(os.sched_getaffinity(0)),
                cc=sp.check_output(['cc', '--version'], text=True).splitlines()[0])
    (args.out / 'meta.json').write_text(json.dumps(meta, indent=2) + '\n')
    with tempfile.TemporaryDirectory(prefix='sersir-runtime-') as tmp, (args.out / 'raw.csv').open('w') as raw:
        writer = csv.writer(raw, lineterminator='\n')
        writer.writerow(['rep', 'version', 'backend', 'fixture', 'case', 'ns', 'allocs', 'ops', 'checksum'])
        bins = {}
        env = dict(os.environ, XDG_CACHE_HOME=tmp + '/xdg')
        for version, pins in versions.items():
            root = Path(tmp) / version
            export_sources(root, vars(args), ('src', 'tests', 'bench'), pins)
            # Supply identical fixtures even when the measured checkout predates them.
            if 'json' in args.fixtures:
                (root / 'sersir/bench/readers.nim').write_text(fixtures())
            if 'traversal' in args.fixtures:
                shutil.copyfile(Path(__file__).with_name('traversal.nim'), root / 'sersir/bench/traversal.nim')
            paths = ['--path:' + str(root / key / 'src') for key in pins] + ['--path:tests']
            for backend in ('c', 'n'):
                for repo, fixture, source, defines in benches:
                    exe = root / (backend + '-' + fixture)
                    bins[version, backend, fixture] = exe
                    print('Build', version, backend, fixture, flush=True)
                    sp.run([compiler, '--silentMake', backend, *FLAGS, *defines, *paths,
                            '-o:' + str(exe), f'bench/{source}.nim'], cwd=root / repo, env=env, check=True)
        checks = {}
        for rep in range(1, args.reps + 1):
            for backend in ('c', 'n'):
                for _, fixture, _, _ in benches:
                    for version in (versions if rep % 2 else reversed(versions)):
                        output = sp.check_output([bins[version, backend, fixture]], text=True)
                        if not output:
                            raise ValueError(f'No samples: {fixture}')
                        for line in output.splitlines():
                            case, ns, allocs, ops, check = ROW.fullmatch(line).groups()
                            signature = allocs, ops, check
                            if checks.setdefault((backend, fixture, case), signature) != signature:
                                raise ValueError(f'Allocation or output changed: {line}')
                            writer.writerow([rep, version, backend, fixture, case, ns, *signature])


if __name__ == '__main__':
    main()
