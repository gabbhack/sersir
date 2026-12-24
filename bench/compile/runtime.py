#!/usr/bin/env python3
"""Compile each runtime fixture once per revision and backend; alternate executions."""

import argparse
import csv
import hashlib
import json
import os
import platform
import re
import shutil
import subprocess as sp
import tempfile
from pathlib import Path

from cases import scale
from run import NIMONY, add_revisions, commit, export_sources, pinned_compiler, revisions

BENCHES = [  # project, fixture, source, defines
    ('sersir', 'core', 'codecs', []),
    ('sersir_json', 'owned-keys', 'strings', ['-d:sersirJsonOwnedKeys']),
    ('sersir_json', 'slice-keys', 'strings', []),
    ('sersir_msgpack', 'mp', 'records', []),
    ('sersir', 'json', 'readers', []),
    ('sersir', 'traversal', 'traversal', []),
    ('sersir_json', 'hotpaths', 'hotpaths', []),
    ('sersir_json', 'records', 'records', []),
    ('sersir_postcard', 'postcard', 'records', []),
    ('sersir', 'sequences', 'sequences', []),
    ('sersir', 'streamwrite', 'streamwrite', []),
]
FLAGS = ['--parallelBuild:4', '-d:release', '-d:nimTypeNames']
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


def timer(repo):
    # Postcard uses the core's timer and counted manager (see its bench/run.sh).
    return 'sersir' if repo == 'sersir_postcard' else repo


def flags(repo):
    target = timer(repo)
    if target == repo:
        return [*FLAGS, '--mm:./bench/counted.nim']
    return [*FLAGS, f'--mm:../{target}/bench/counted.nim', f'--path:../{target}/bench']


def inputs(root, benches):
    # Reject changes to a timed workload or its instrumentation, not adapter
    # implementations (e.g. the core's test adapter tracks the protocol).
    files = set()
    for repo, _, source, _ in benches:
        files.add(f'{repo}/bench/{source}.nim')
        files.update(f'{timer(repo)}/bench/{name}.nim' for name in ('measure', 'counted'))
    return {f: hashlib.sha256((root / f).read_bytes()).hexdigest() for f in sorted(files)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('out', type=Path)
    parser.add_argument('--reps', type=int, default=5)
    parser.add_argument('--cpu', type=int, help='pin timed binaries, not their builds')
    parser.add_argument('--after-scan', choices=['fast', 'words'], help='enable optimized JSON scan on after only')
    parser.add_argument('--compare-allocations', action='store_true', help='allow stable changes between revisions')
    parser.add_argument('--sersir-postcard', type=Path, default=Path(__file__).resolve().parents[3] / 'sersir_postcard')
    parser.add_argument('--postcard-ref')
    parser.add_argument('--base-postcard-ref')
    labels = [label for _, label, _, _ in BENCHES]
    parser.add_argument('--fixtures', nargs='+', choices=labels,
                        default=['core', 'owned-keys', 'slice-keys', 'mp', 'json'])
    add_revisions(parser, 'HEAD')
    args = parser.parse_args()
    if args.reps <= 0:
        parser.error('Choose a positive repetition count')
    if len(set(args.fixtures)) != len(args.fixtures):
        parser.error('Choose each fixture only once')
    benches = [b for b in BENCHES if b[1] in args.fixtures]
    compiler = pinned_compiler()
    versions = revisions(args, paired=True)
    if args.cpu is not None and args.cpu not in os.sched_getaffinity(0):
        parser.error('CPU not available')
    if {'sequences', 'postcard'}.intersection(args.fixtures):
        if not args.postcard_ref or not args.base_postcard_ref:
            parser.error('specify --postcard-ref and --base-postcard-ref for Postcard fixtures')
        for version, ref in [('before', args.base_postcard_ref), ('after', args.postcard_ref)]:
            versions[version]['sersir_postcard'] = commit(args.sersir_postcard, ref)
    extra = {'before': [], 'after': []}
    if args.after_scan:
        extra['after'].append('-d:sersirJsonFastScan')
        if args.after_scan == 'words':
            extra['after'].append('-d:sersirJsonNoSimd')
    args.out.mkdir(parents=True)
    build = {repo: flags(repo) for repo, *_ in benches}
    meta = dict(versions=versions, nimony=NIMONY, flags=build, extra=extra, fixtures=benches, reps=args.reps,
                cpu=args.cpu, compare_allocations=args.compare_allocations,
                system=platform.platform(), affinity=sorted(os.sched_getaffinity(0)),
                cc=sp.check_output(['cc', '--version'], text=True).splitlines()[0])
    with tempfile.TemporaryDirectory(prefix='sersir-runtime-') as tmp, (args.out / 'raw.csv').open('w') as raw:
        writer = csv.writer(raw, lineterminator='\n')
        writer.writerow(['rep', 'version', 'backend', 'fixture', 'case', 'ns', 'allocs', 'ops', 'checksum'])
        bins = {}
        for version, pins in versions.items():
            root = Path(tmp) / version
            env = dict(os.environ, XDG_CACHE_HOME=str(root / 'xdg'))
            export_sources(root, vars(args), ('src', 'tests', 'bench'), pins)
            # Supply identical fixtures even when the measured checkout predates them.
            if 'json' in args.fixtures:
                (root / 'sersir/bench/readers.nim').write_text(fixtures())
            for name in ('traversal', 'sequences', 'streamwrite'):
                if name in args.fixtures:
                    shutil.copyfile(Path(__file__).with_name(name + '.nim'), root / 'sersir/bench' / (name + '.nim'))
            digests = inputs(root, benches)
            if meta.setdefault('inputs', digests) != digests:
                raise ValueError('Different benchmark inputs or counters across revisions')
            paths = ['--path:' + str(root / key / 'src') for key in pins] + ['--path:tests']
            for backend in ('c', 'n'):
                for repo, fixture, source, defines in benches:
                    exe = root / (backend + '-' + fixture)
                    bins[version, backend, fixture] = exe
                    print('Build', version, backend, fixture, flush=True)
                    sp.run([compiler, '--silentMake', backend, *build[repo], *defines, *paths, *extra[version],
                            '-o:' + str(exe), f'bench/{source}.nim'], cwd=root / repo, env=env, check=True)
        (args.out / 'meta.json').write_text(json.dumps(meta, indent=2) + '\n')
        prefix = ['taskset', '-c', str(args.cpu)] if args.cpu is not None else []
        checks = {}
        allocations = {}
        for rep in range(1, args.reps + 1):
            for backend in ('c', 'n'):
                for _, fixture, _, _ in benches:
                    for version in (versions if rep % 2 else reversed(versions)):
                        output = sp.check_output([*prefix, bins[version, backend, fixture]], text=True)
                        if not output:
                            raise ValueError(f'No samples: {fixture}')
                        for line in output.splitlines():
                            match = ROW.fullmatch(line)
                            if not match:
                                raise ValueError(f'Bad sample from {fixture}: {line}')
                            case, ns, allocs, ops, check = match.groups()
                            key = backend, fixture, case
                            arm = version if args.compare_allocations else 'both'
                            if checks.setdefault(key, (ops, check)) != (ops, check):
                                raise ValueError(f'Output changed: {line}')
                            if allocations.setdefault((key, arm), allocs) != allocs:
                                raise ValueError(f'Allocation count changed: {line}')
                            writer.writerow([rep, version, backend, fixture, case, ns, allocs, ops, check])
                        raw.flush()


if __name__ == '__main__':
    main()
