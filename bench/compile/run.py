#!/usr/bin/env python3
"""Time Nimony, not source generation, cache setup, or running the consumer."""

import argparse
import csv
from contextlib import ExitStack, chdir, closing
import datetime
import hashlib
import io
import json
import os
import platform
import random
import re
import shutil
import subprocess as sp
import tarfile
import tempfile
import time
import uuid
from collections import Counter
from pathlib import Path

from cases import DIRECTIONS, PROBES, PROJECTS, SCALE, formats, project, scale

HERE = Path(__file__).resolve().parent
PINS = {
    'sersir': '04bd9c8718e2cd415cfd23434e9f70331131fe33',
    'sersir_json': 'dee690a24fd93d781e7d66ad1a7637ca4a903ec2',
    'sersir_msgpack': '10e800b4807b3c09a75a87f027ece8dbb9b6b243',
}
NIMONY = 'e5cbbd7794d574cfa4be22057ba1f9c851d80b74'
TOOLS = 'pluginbuild nimsem hexer dceLive dceEmit arkham lengc cc link'.split()
OPS = ('writeFlag', 'readFlag', 'ssWriteBody', 'ssReadBody', 'ssBindExpr',
       'ssCheckBinding', 'ssHasMarker', 'keyLiteral', 'ssRegister',
       'deriveSerde', 'deriveSerialize', 'deriveDeserialize')
PROFILE = re.compile(r'^    (\w+) +(\d+\.\d+)s +\((\d+) invocations\)', re.M)


def git(root, *args):
    return sp.check_output(['git', '-C', root, *args])


def pinned_compiler():
    path = shutil.which(os.getenv('NIMONY', 'nimony'))
    if not path:
        raise SystemExit('Set NIMONY or put nimony on PATH')
    compiler = Path(path).resolve()
    root = compiler.parent.parent
    if git(root, 'rev-parse', 'HEAD').decode().strip() != NIMONY:
        raise SystemExit('Set NIMONY to bin/nimony from ' + NIMONY)
    git(root, 'diff', '--exit-code', '--quiet', 'HEAD', '--', 'lib', 'src')
    if not (compiler.parent / 'validator').is_file():
        raise SystemExit('Build validator first (bin/hastur build all)')
    return compiler


def export_sources(work, roots, paths=('src', 'tests'), pins=PINS):
    for key, pin in pins.items():
        checkout = Path(roots[key]).resolve()
        archive = git(checkout, 'archive', pin, *paths)
        with tarfile.open(fileobj=io.BytesIO(archive)) as files:
            files.extractall(work / key, filter='data')


def setup(args, work, pins, pair=None, run_id=None, arm=None):
    compiler = pinned_compiler()
    export_sources(work, vars(args), pins=pins)
    cmd = [str(compiler), '--silentMake', '--profile', '--report',
           '--parallelBuild:' + str(args.jobs), '--nimcache:' + str(work / 'build'),
           '--stdcache:' + str(work / 'std'), *['--path:' + k + '/src' for k in pins]]
    if args.cc_o0:
        cmd.append('--opt:none')
    cpu = Path('/proc/cpuinfo').read_text().split('model name')[1].splitlines()[0]
    meta = dict(date=datetime.datetime.now().astimezone().isoformat(), system=platform.platform(),
                cpu=cpu.partition(':')[2].strip(), cpus=len(os.sched_getaffinity(0)),
                python=platform.python_version(), pins=pins, nimony=NIMONY,
                compiler=sp.check_output([compiler, '--version'], stderr=sp.STDOUT, text=True).strip(),
                binaries={f.name: hashlib.sha256(f.read_bytes()).hexdigest()
                          for f in sorted(compiler.parent.iterdir()) if f.is_file()},
                cc=sp.check_output(['cc', '--version'], text=True).splitlines()[0],
                command=[s.replace(str(work), '$TMP') for s in cmd] + ['BACKEND', '-o:build/program', 'app.nim'],
                suite=args.suite, cases=args.cases, backends=args.backends, jobs=args.jobs,
                seed=args.seed, reps=args.reps)
    if pair:
        meta.update(pair=pair, run_id=run_id, arm=arm)
    (args.out / 'meta.json').write_text(json.dumps(meta, indent=2) + '\n')
    return cmd


# nifmake switches from integer MiB to one-decimal GiB at 1024 MiB.
RSS = r'(\d+(?:\.\d+)?) (MiB|GiB)\b'


def mib(value, unit):
    return float(value) * (1024 if unit == 'GiB' else 1)


def profile(log, tools=TOOLS):
    if '--- nifmake profile ---' not in log or 'nifmake-report' not in log:
        raise ValueError('Missing nifmake profile/report')
    # Multiple DAGs (e.g. stdlib, project, final). Durations may overlap.
    stats = Counter()
    for name, sec, count in PROFILE.findall(log):
        if name not in tools:
            raise ValueError('Unexpected command: ' + name)
        stats[name] += round(float(sec) * 1000)
        stats[name + '_n'] += int(count)
    # Reports exclude stdlib jobs, so they give a lower bound on profile counts.
    reported = Counter()
    for line in log.splitlines():
        if line.startswith('nifmake-report '):
            reported.update({k: int(v) for k, v in re.findall(r'(\w+)=(\d+)', line)})
    total = reported.pop('total', 0)
    if sum(reported.values()) != total or any(stats[t + '_n'] < n for t, n in reported.items()):
        raise ValueError('Profile disagrees with command counts')
    # Keep peaks across DAGs, not their sum. nifmake's concurrent estimate
    # adds per-command maxima for overlapping jobs; it isn't a measured peak.
    result = {col: stats[col] for tool in tools for col in (tool, tool + '_n')}
    peaks = Counter()
    for tool, value, unit in re.findall(r'^    (\w+) +[\d.]+s +\(\d+ invocations\) +peak ' + RSS, log, re.M):
        peaks[tool] = max(peaks[tool], mib(value, unit))
    result.update({tool + '_mib': peaks[tool] for tool in tools})
    bounds = re.findall(r'^  concurrent RSS: ' + RSS, log, re.M)
    result['rss_bound_mib'] = max((mib(*entry) for entry in bounds), default=0)
    return result


def memos():
    return {f: f.stat().st_mtime_ns for f in Path('build').glob('*.out.nif')}


def op(f):
    data = f.with_suffix('').with_suffix('.in.nif').read_bytes()
    for name in OPS:
        if name.encode() in data:
            return name
    raise ValueError(f'Unrecognized plugin input for {f}')


def outputs(paths):
    counts = Counter()
    for f in paths:
        name = op(f)
        payload = f.read_bytes()
        counts['out_bytes'] += len(payload)
        if b'needtypes' in payload:
            counts['need'] += 1
        elif b'deferexpansion' in payload:
            counts['defer'] += 1
        elif name.endswith('Body'):
            counts['body_bytes'] += len(payload)
            counts['read' if name == 'ssReadBody' else 'write'] += 1
        elif name.endswith('Flag'):
            counts['flag'] += 1
        elif name == 'keyLiteral':
            counts['key_literal'] += 1
        elif name == 'ssHasMarker':
            counts['marker'] += 1
        elif name == 'ssRegister' or name.startswith('derive'):
            counts['derive'] += 1
        else:
            counts['binding'] += 1
    cols = 'out_bytes need defer flag marker derive binding key_literal write read body_bytes'.split()
    return dict(new_out=len(paths), **{key: counts[key] for key in cols})


def build(cmd, backend, log, expected):
    before = memos()
    exe = Path('build/program')
    argv = cmd + [backend, '-o:' + str(exe), 'app.nim']
    start = time.perf_counter_ns()
    p = sp.run(argv, capture_output=True, timeout=180)
    elapsed = (time.perf_counter_ns() - start) / 1e6
    text = (p.stdout + p.stderr).decode()
    log.write_text(text)
    if p.returncode:
        raise RuntimeError(f'{log}\n{text[:1500]}')
    if backend != 'check':
        actual = sp.check_output([exe], text=True, timeout=10).splitlines()
        if actual != expected:
            raise RuntimeError(f'{log}: expected {expected}, got {actual}')
    changed = [path for path, stamp in memos().items() if before.get(path) != stamp]
    return dict(ms=round(elapsed, 3), **profile(text), **outputs(changed),
                sem_bytes=next(Path('build').glob('app*.s.nif')).stat().st_size)


def client(app, number):
    line = f'client{number}'
    Path('app.nim').write_text(app + f'echo "{line}"\n')
    return [line]


def reset():
    if Path('build').exists():
        shutil.rmtree('build')


def cycle(case, cold, measure):
    reset()
    if cold and Path('std').exists():
        shutil.rmtree('std')
    if case.startswith('test-'):
        repo = 'sersir_json' if case == 'test-json' else 'sersir_msgpack'
        tests = Path(repo) / 'tests'
        shutil.copyfile(tests / 'tmodels.nim', 'app.nim')
        shutil.copyfile(tests / 'checkcalls.nim', 'checkcalls.nim')
        if case == 'test-json':
            shutil.copyfile(tests / 'sumtypes.nim', 'sumtypes.nim')
        measure('clean', [])
        return
    domain, app, transport = project(case)
    if transport:
        Path('transport.nim').write_text(transport)
    if case in ('tiny', 'parser'):
        stub = 'import plugins\nsaveTree createTree()\n'
        if case == 'parser':
            stub = """import plugins, nimparser
proc tree(): NifBuilder =
  result = createTree()
  result.addSubtree parseStmt("discard")
saveTree tree()
"""
        Path('stub.nim').write_text(stub)
    Path('domain.nim').write_text(domain)
    wire = {'Json': '211:2', 'MsgPack': '142:2'}
    fmt = formats(case)
    expected = ['1'] + [wire[f] for f in fmt] + client(app, 0)
    measure('cold' if cold else 'clean', expected)
    if cold:
        return
    measure('noop', expected)
    edited = client(app, 1)
    measure('client', expected[:-1] + edited)
    Path('domain.nim').write_text(domain + '    retry*: int\n')
    wire = {'Json': '221:2', 'MsgPack': '149:2'}
    measure('schema', ['1'] + [wire[f] for f in fmt] + edited)


def scaling(case, seed, measure, rng, frontend):
    reset()
    # Restore to the original path, including mtimes and the plugin executable.
    shutil.copytree(seed, 'build')
    base = memos()
    _, app = scale(case)
    measure('first', client(app, 1))
    new = memos().keys() - base.keys()
    phases = ['hit', 'miss'] if new else ['hit']
    if case == 'flat16':
        phases += ['flags', 'bodies']
    if frontend and new:
        phases += ['need']
    rng.shuffle(phases)
    for i, phase in enumerate(phases, 2):
        if phase in ('flags', 'bodies'):
            suffix = 'Flag' if phase == 'flags' else 'Body'
            evict = {f for f in new if op(f).endswith(suffix)}
        elif phase == 'need':
            evict = {f for f in new if b'needtypes' in f.read_bytes()}
        else:
            evict = new if phase == 'miss' else set()
        for path in evict:
            path.unlink()
        stats = measure(phase, client(app, i))
        if stats['new_out'] != len(evict):
            raise RuntimeError(f'{case}-{phase}: expected {len(evict)} new plugin outputs')


def trials(args, cmd):
    logs = args.out / 'logs'
    logs.mkdir()
    seeds = {}
    if args.suite != 'cold':
        for backend in args.backends:
            # Warm stdlib and nested host builds before any project samples.
            reset()
            code = 'import std/[opt, tables, assertions]\n' + scale('both16')[0]
            build(cmd, backend, logs / f'prime-{backend}', client(code, 0))
            if args.suite == 'scale':
                for case in args.cases:
                    header, _ = scale(case)
                    if (backend, header) not in seeds:
                        reset()
                        name = f'seed{len(seeds)}'
                        build(cmd, backend, logs / name, client(header, 0))
                        Path('build').rename(name)
                        seeds[backend, header] = name

    yield  # Finish all untimed setup before measuring either revision.
    rng = random.Random(args.seed)
    with (args.out / 'raw.csv').open('w', newline='') as raw:
        writer = None
        for rep in range(1, args.reps + 1):
            order = [(b, c) for b in args.backends for c in args.cases]
            rng.shuffle(order)
            for backend, case in order:
                def measure(phase, expected):
                    nonlocal writer
                    name = f'{rep}-{backend}-{case}-{phase}'
                    stats = build(cmd, backend, logs / name, expected)
                    if phase == 'noop' and any(stats[t + '_n'] for t in TOOLS):
                        raise RuntimeError(f'{name}: unexpected rebuild')
                    if phase != 'noop' and not stats['nimsem_n']:
                        raise RuntimeError(f'{name}: no semantic work')
                    if phase not in ('clean', 'cold') and stats['pluginbuild_n']:
                        raise RuntimeError(f'{name}: unexpected plugin build')
                    row = dict(rep=rep, backend=backend, case=case, phase=phase, **stats)
                    if not writer:
                        writer = csv.DictWriter(raw, fieldnames=row.keys(), lineterminator='\n')
                        writer.writeheader()
                    writer.writerow(row)
                    raw.flush()
                    print(name, stats['ms'], 'ms', flush=True)
                    return stats

                if args.suite == 'scale':
                    scaling(case, seeds[backend, scale(case)[0]], measure, rng, backend == 'check')
                else:
                    cycle(case, args.suite == 'cold', measure)
            yield


def add_roots(parser):
    for key in PINS:
        root = HERE.parents[1] if key == 'sersir' else HERE.parents[2] / key
        parser.add_argument('--' + key.replace('_', '-'), default=root, type=Path)


def add_revisions(parser, core_default):
    add_roots(parser)
    parser.add_argument('--base-ref', help='paired core baseline (default: Protocol 2 pin)')
    parser.add_argument('--core-ref', default=core_default, help='core revision (default: %(default)s)')
    for name in ('json', 'msgpack'):
        parser.add_argument('--' + name + '-ref', default=PINS['sersir_' + name])
        parser.add_argument('--base-' + name + '-ref', help='override the baseline adapter (set both together)')


def commit(root, ref):
    return git(root, 'rev-parse', '--verify', '--end-of-options', ref + '^{commit}').decode().strip()


def revisions(args, paired):
    # Same adapters by default. Change complete triplets explicitly, never
    # silently compare one old adapter to an incompatible new core.
    if args.base_json_ref is not None or args.base_msgpack_ref is not None:
        if not (paired and args.base_ref and args.base_json_ref and args.base_msgpack_ref):
            raise ValueError('Specify all three baseline refs for a paired protocol comparison')
    pins = dict(sersir=commit(args.sersir, args.core_ref),
                sersir_json=commit(args.sersir_json, args.json_ref),
                sersir_msgpack=commit(args.sersir_msgpack, args.msgpack_ref))
    if not paired:
        return {'': pins}
    base = commit(args.sersir, args.base_ref or PINS['sersir'])
    before = dict(pins, sersir=base)
    if args.base_json_ref:
        before.update(sersir_json=commit(args.sersir_json, args.base_json_ref),
                      sersir_msgpack=commit(args.sersir_msgpack, args.base_msgpack_ref))
    return {'before': before, 'after': pins}


def run(args):
    # Each revision owns its working tree and both caches. The same seed
    # gives the same order within a repetition. Alternate whole repetitions.
    with ExitStack() as stack:
        runners = []
        versions = revisions(args, args.paired)
        # Revision tuples identify the experiment, not the invocation.
        pair = versions if args.paired else None
        run_id = uuid.uuid4().hex if args.paired else None
        for name, pins in versions.items():
            config = argparse.Namespace(**dict(vars(args), out=args.out / name))
            config.out.mkdir(parents=True)
            tmp = stack.enter_context(tempfile.TemporaryDirectory(prefix='sersir-'))
            cmd = setup(config, Path(tmp), pins, pair, run_id, arm=name)
            runners.append((tmp, stack.enter_context(closing(trials(config, cmd)))))
        for rep in range(args.reps + 1):  # zero primes both runs
            for tmp, runner in (runners if rep % 2 else reversed(runners)):
                with chdir(tmp):
                    os.environ.update(LC_ALL='C', XDG_CACHE_HOME=tmp + '/xdg')
                    next(runner)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('suite', choices=['project', 'cold', 'scale', 'probe'])
    parser.add_argument('out', type=Path, help='new output directory')
    parser.add_argument('--cases', nargs='+')
    parser.add_argument('--backends', nargs='+', choices=['c', 'n', 'check'], default=['n', 'c'])
    parser.add_argument('--cc-o0', action='store_true', help='use --opt:none (C only)')
    parser.add_argument('--jobs', type=int, default=4)
    parser.add_argument('--reps', type=int, default=5)
    parser.add_argument('--seed', type=int, default=303)
    add_revisions(parser, PINS['sersir'])
    parser.add_argument('--paired', action='store_true', help='alternate --base-ref and --core-ref repetitions')
    args = parser.parse_args()
    if args.base_ref is not None and not args.paired:
        parser.error('--base-ref requires --paired')
    cases = {'project': PROJECTS, 'probe': PROBES, 'cold': ['plain', 'both'], 'scale': SCALE}[args.suite]
    args.cases = args.cases or cases
    if args.cc_o0 and args.backends != ['c']:
        parser.error('--cc-o0 requires --backends c')
    if args.suite == 'scale':
        cases = cases + DIRECTIONS
    if len(set(args.cases)) != len(args.cases) or len(set(args.backends)) != len(args.backends):
        parser.error('Choose each backend and case only once')
    if set(args.cases) - set(cases) or args.reps <= 0 or args.jobs <= 0:
        parser.error('Choose positive counts and cases from ' + ', '.join(cases))
    args.out = args.out.resolve()
    run(args)


if __name__ == '__main__':
    main()
