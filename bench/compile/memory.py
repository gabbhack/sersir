#!/usr/bin/env python3
"""Gate, then measure stock builds and separate counted binaries (Linux x86-64)."""

import argparse
import csv
import datetime
import hashlib
import itertools
import json
import os
import platform
import random
import re
import shlex
import shutil
import subprocess as sp
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from cases import project
from run import HERE, NIMONY, TOOLS, add_roots, commit, export_sources, outputs, pinned_compiler, profile

BASE = dict(sersir='972511a900d7f5092fea60a1cdc347bbaf87feb9',
            sersir_json='5dc1052f543586705effe423c3c81c330cb0109f',
            sersir_msgpack='2f02d9348dd05acfc8532ee6f59508fdf33bdc64')
MANAGERS = ['atomicArc', 'arc', 'orc', 'yrc']
MODES = ['debug', 'release', 'counted']
PHASES = ['clean', 'noop', 'client', 'schema', 'first']
# Independent per-operation checksum contract, in the order printed by app check.
CHECKS = {
    f'{fmt}/{case}': value
    for fmt, values in [('core', [8, 8, 10, 202, 308, 13, 40, 40]),
                        ('json', [8, 8, 266, 202, 654, 11, 136, 136, 136]),
                        ('mp', [8, 8, 334, 202, 684, 11, 136, 136])]
    for case, value in zip(['value', 'flat', 'write', 'tree', 'encode', 'fail', 'owned'] +
                           (['retained'] if fmt == 'json' else []) + ['borrowed'], values, strict=True)
}
COLUMNS = 'rep version backend manager mode case ops checksum elapsed_ns allocs peak_kib pending_bytes residual_bytes'


def uses_exceptions(protocol):
    """Version 1 returns Result; 2 and 3 use SerdeFailure."""
    version = re.search(r'^\s*(?:const\s+)?SersirProtocolVersion\*\s*=\s*(\d+)\b', protocol, re.M)
    if not version or version[1] not in ('1', '2', '3'):
        raise ValueError('Unrecognized Sersir protocol in benchmark sources')
    return version[1] != '1'


def iterations(case, base):
    if case.endswith(('/value', '/flat', '/write')) or case in ('core/owned', 'core/borrowed'):
        return 10 * base
    return base


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def metadata(args, compiler, versions):
    system = compiler.parents[1] / 'lib/std/system'
    upstream = system / 'upstream'
    if (system / 'upstream.commit').read_text().split()[0] != (upstream / 'upstream.fetched').read_text().strip():
        raise ValueError('Rebuild Nimony with its pinned collectors')
    sources = [HERE / name for name in ('run.py', 'plugin_bif.py', 'cases.py', 'domain.nim', 'memory.py')]
    sources.extend(sorted((HERE / 'mm').glob('*.nim')))
    tools = [p for p in sorted(compiler.parent.iterdir()) if p.is_file()]
    cpu = next(s for s in Path('/proc/cpuinfo').read_text().splitlines() if s.startswith('model name'))
    return dict(date=datetime.datetime.now().astimezone().isoformat(), command=shlex.join(['python3', *sys.argv]),
                system=platform.platform(), cpu=cpu.partition(':')[2].strip(), affinity=sorted(os.sched_getaffinity(0)),
                runtime_cpu=args.cpu, python=platform.python_version(), nimony=NIMONY,
                compiler=sp.check_output([compiler, '--version'], text=True, stderr=sp.STDOUT).strip(),
                binaries={p.name: digest(p) for p in tools}, cc=sp.check_output(['cc', '--version'], text=True).splitlines()[0],
                collectors={p.name: digest(p) for p in sorted(upstream.glob('*.nim'))},
                harness={str(p.relative_to(HERE)): digest(p) for p in sources}, versions=versions,
                backends=args.backends, managers=args.managers, jobs=args.jobs, seed=args.seed,
                build_reps=args.build_reps, reps=args.reps, ops={c: iterations(c, args.ops) for c in CHECKS}, checks=CHECKS, phases=PHASES)


def validate_check(lines, manager):
    for n, fmt, failure in itertools.product((1, 8192), range(3), range(3)):
        prefix = f'cleanup {fmt} {failure} {n} '
        line = next(lines, "")
        prompt, final = map(int, line.removeprefix(prefix).split())
        if not line.startswith(prefix) or not 0 <= prompt <= final == 2 * n:
            raise ValueError(line)
        if manager != 'yrc' and prompt != final:
            raise ValueError('Expected prompt cleanup: ' + line)
    for case, check in CHECKS.items():
        line = next(lines, "")
        if not re.fullmatch(f'sample {case} 4096 {4096 * check} 0 -?[0-9]+ 0', line):
            raise ValueError(line)
    if list(lines):
        raise ValueError('Unexpected check output')


def parse_sample(sample, peak, mode, case, ops):
    prefix = f'sample {case} {ops} {ops * CHECKS[case]} '
    if not sample.startswith(prefix):
        raise ValueError(sample)
    metric, pending, residual = map(int, sample[len(prefix):].split())
    match = re.fullmatch(r'VmHWM:\s+(\d+) kB', peak)
    if not match:
        raise ValueError(peak)
    rss = int(match[1])
    if residual or rss <= 0 or metric < 0 or (mode == 'release' and not metric):
        raise ValueError(sample)
    if mode == 'counted' and case == 'core/flat' and metric < ops:
        raise ValueError('Inactive allocation counter')
    value = dict(elapsed_ns=metric, peak_kib=rss) if mode == 'release' else dict(allocs=metric)
    return dict(case=case, ops=ops, checksum=ops * CHECKS[case], pending_bytes=pending,
                residual_bytes=residual, **value)


def validate_build(phase, stats, lines):
    if phase == 'noop':
        if any(stats.values()):
            raise ValueError('Unexpected rebuild')
    elif not stats['nimsem_n'] or (phase != 'clean' and stats['pluginbuild_n']):
        raise ValueError(f'Unexpected jobs: {phase} {stats}')
    wires = ['221:2', '149:2'] if phase == 'schema' else ['211:2', '142:2']
    marker = int(phase in ('client', 'schema'))
    if list(lines) != ['1', *wires, f'client{marker}']:
        raise ValueError(f'Wrong consumer output: {phase}')


class Build:
    """One fixed source tree, project, stdlib and nested host cache per configuration."""

    def __init__(self, args, compiler, root, version, backend, manager, mode):
        self.key = version, backend, manager, mode
        self.log = args.out / 'logs' / '-'.join(self.key)
        self.log.mkdir(parents=True)
        self.work = root.joinpath(*self.key)
        self.work.mkdir(parents=True)
        self.env = dict(os.environ, LC_ALL='C', XDG_CACHE_HOME=str(self.work / 'xdg'))
        self.system = compiler.parents[1] / 'lib/std/system'
        self.manager = manager.lower()
        self.backend = backend
        self.mode = mode
        self.pin = ['taskset', '-c', str(args.cpu)] if args.cpu is not None else []
        for path in (HERE / 'mm').glob('*.nim'):
            shutil.copyfile(path, self.work / path.name)
        flags = [] if mode == 'debug' else ['-d:release']
        self.layouts = version == 'layouts'
        if self.layouts:
            flags.append('-d:sersirLayouts')
        mm = manager
        if mode == 'counted':
            # Path basenames drive defined(gcName). Include the actual pinned
            # strategy (including its enableTrace hooks), not a copy of ARC.
            flags.append('-d:nimTypeNames')
            mm = f'./counter/{self.manager}.nim'
            (self.work / 'counter').mkdir()
            (self.work / mm).write_text(f'include std/system/{self.manager}\n'
                                        'proc allocations*(): int = getMemCounters(allocator)[0]\n')
        src = root / version
        self.raises = uses_exceptions((src / 'sersir/src/sersir/protocol.nim').read_text())
        self.cmd = [str(compiler), '--silentMake', '--profile', '--report', f'--parallelBuild:{args.jobs}',
                    '--nimcache:' + str(self.work / 'build'), '--stdcache:' + str(self.work / 'std'),
                    '--depfile:' + str(self.work / 'deps'), '--mm:' + mm, *flags,
                    *['--path:' + str(src / k / 'src') for k in BASE], '--path:' + str(src / 'sersir/tests'), backend]

    def invoke(self, name, cmd):
        start = time.perf_counter_ns()
        p = sp.run(cmd, cwd=self.work, env=self.env, stdout=sp.PIPE, stderr=sp.STDOUT, timeout=240)
        elapsed = time.perf_counter_ns() - start
        log = self.log / name
        log.write_bytes(p.stdout)
        with (self.log / 'commands').open('a') as f:
            print(name, self.work, self.env['XDG_CACHE_HOME'], shlex.join(cmd), file=f)
        if p.returncode:
            raise RuntimeError(f'{log}: exit {p.returncode}\n{p.stdout[:800].decode(errors="replace")}')
        return p.stdout.decode(), elapsed

    def compile(self, name, source, exe):
        deps = self.work / 'deps'
        deps.unlink(missing_ok=True)
        text, elapsed = self.invoke(name + '.build', self.cmd + ['-o:' + exe, source])
        files = set(re.findall(r'"([^"]+\.nim)"', deps.read_text()))
        actual = files.intersection(str(self.system / (mm.lower() + '.nim')) for mm in MANAGERS)
        counter = str(self.work / 'counter' / (self.manager + '.nim'))
        if actual != {str(self.system / (self.manager + '.nim'))} or (counter in files) != (self.mode == 'counted'):
            raise ValueError(f'{self.key}: unexpected strategy dependencies: {actual}')
        shutil.copyfile(deps, self.log / (name + '.deps'))
        return elapsed, profile(text, TOOLS + ['optimize'])

    def execute(self, name, exe, *argv):
        text, _ = self.invoke(name, self.pin + ['./' + exe, *argv])
        lines = iter(text.splitlines())
        if next(lines) != 'build ' + ' '.join(self.key[1:]):
            raise ValueError(f'{self.key}: build identity mismatch in {self.log / name}')
        return lines

    def sizes(self, name, exe):
        binary = self.work / exe
        sizes = outputs(list((self.work / 'build').glob('*.out.nif')))
        sizes.update(binary_bytes=binary.stat().st_size, sha256=digest(binary))
        (self.log / (name + '.sizes')).write_text(json.dumps(sizes) + '\n')

    def gate(self):
        print('Verify', *self.key, flush=True)
        self.compile('check', 'app.nim', 'runtime')
        validate_check(self.execute('check', 'runtime', 'check'), self.key[2])
        if self.mode == 'counted':
            # Low-cost independent sanity check on the counter; no inference about borrowing.
            self.sample('control', 'core/flat', 4096)
        if self.mode == 'release':
            # Prime the identical import/model-only consumer. Save its project
            # cache at the same path for each first-codec trial.
            self.sizes('check', 'runtime')
            shutil.rmtree(self.work / 'build')
            domain, app, _ = project('imports', layouts=self.layouts)
            (self.work / 'domain.nim').write_text(domain)
            (self.work / 'client.nim').write_text('import std/syncio\ninclude identity\n' + app)
            self.compile('seed', 'client.nim', 'program')
            if list(self.execute('seed', 'program')) != ['1']:
                raise ValueError('Bad seed')
            (self.work / 'build').rename(self.work / 'seed')
            shutil.copy2(self.work / 'domain.nim', self.work / 'original')

    def builds(self, rep):
        domain, app, _ = project('both', raises=self.raises, layouts=self.layouts)
        cache = self.work / 'build'
        for phase in PHASES:
            if phase in ('clean', 'first'):
                if cache.exists():
                    shutil.rmtree(cache)
                if phase == 'first':
                    shutil.copytree(self.work / 'seed', cache)
                shutil.copy2(self.work / 'original', self.work / 'domain.nim')
            if phase == 'schema':
                (self.work / 'domain.nim').write_text(domain + '    retry*: int\n')
            marker = int(phase in ('client', 'schema'))
            if phase not in ('noop', 'schema'):
                (self.work / 'client.nim').write_text('import std/syncio\ninclude identity\n' + app + f'echo "client{marker}"\n')
            name = f'{rep}-{phase}'
            elapsed, stats = self.compile(name, 'client.nim', 'program')
            validate_build(phase, stats, self.execute(name, 'program'))
            if phase == 'clean':
                self.sizes(name, 'program')
            yield dict(case='build/' + phase, elapsed_ns=elapsed)

    def sample(self, rep, case, ops):
        name = f'{rep}-' + case.replace('/', '-')
        sample, peak = self.execute(name, 'runtime', case, str(ops))
        return parse_sample(sample, peak, self.mode, case, ops)


def study(args, root):
    compiler = pinned_compiler()
    versions = {}
    arms = ['before', 'after'] if args.paired else ['single']
    if args.layouts:
        arms.append('layouts')
    for version in arms:
        prefix = 'base_' if version == 'before' else ''
        pins = {k: commit(vars(args)[k], vars(args)[prefix + k + '_ref']) for k in BASE}
        versions[version] = pins
        export_sources(root / version, vars(args), pins=pins)
    meta = metadata(args, compiler, versions)
    (args.out / 'meta.json').write_text(json.dumps(meta, indent=2) + '\n')
    configs = {key: Build(args, compiler, root, *key) for key in
               itertools.product(versions, args.backends, args.managers, MODES)}
    with ThreadPoolExecutor(args.setup_jobs) as pool:
        list(pool.map(Build.gate, configs.values()))
    # No timed sample exists until *all* debug, release and counted builds pass.
    if args.check_only:
        return
    rng = random.Random(args.seed)
    with (args.out / 'raw.csv').open('w', newline='') as raw:
        writer = csv.DictWriter(raw, COLUMNS.split(), lineterminator='\n')
        writer.writeheader()
        for kind in ('build', 'release', 'counted'):
            reps = args.build_reps if kind == 'build' else args.reps
            cases = ['project'] if kind == 'build' else CHECKS
            for rep in range(1, reps + 1):
                print(kind, rep, '/', reps, flush=True)
                order = list(itertools.product(args.backends, args.managers, cases))
                rng.shuffle(order)
                for backend, manager, case in order:
                    mode = 'counted' if kind == 'counted' else 'release'
                    order_arms = list(versions)
                    if args.layouts:
                        # Rotate which arm goes first in a triplet.
                        k = (rep - 1) % 3
                        order_arms = order_arms[k:] + order_arms[:k]
                    elif rep % 2 == 0:
                        order_arms.reverse()
                    for version in order_arms:
                        build = configs[version, backend, manager, mode]
                        rows = build.builds(rep) if kind == 'build' else [build.sample(rep, case, iterations(case, args.ops))]
                        for row in rows:
                            writer.writerow(dict(rep=rep, version=version, backend=backend,
                                                 manager=manager, mode=mode, **row))
                            raw.flush()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('out', type=Path, help='new directory under bench/compile/out')
    parser.add_argument('--backends', nargs='+', choices=['c', 'n'], default=['c', 'n'])
    parser.add_argument('--managers', nargs='+', choices=MANAGERS, default=MANAGERS)
    parser.add_argument('--jobs', type=int, default=4, help='jobs within each Nimony build')
    parser.add_argument('--setup-jobs', type=int, default=1, help='concurrent untimed preflights')
    parser.add_argument('--seed', type=int, default=403)
    parser.add_argument('--cpu', type=int, help='pin executables to one logical CPU via taskset')
    parser.add_argument('--reps', type=int, default=5)
    parser.add_argument('--build-reps', type=int, default=3)
    parser.add_argument('--ops', type=int, default=100000)
    parser.add_argument('--check-only', action='store_true')
    parser.add_argument('--paired', action='store_true', help='alternate two full revision triplets')
    parser.add_argument('--layouts', action='store_true', help='also measure equivalent projected models on the after pins')
    add_roots(parser)
    for key, name in zip(BASE, ('core', 'json', 'msgpack')):
        parser.add_argument(f'--{name}-ref', dest=key + '_ref', default=BASE[key])
        parser.add_argument(f'--base-{name}-ref', dest='base_' + key + '_ref')
    args = parser.parse_args()
    if args.layouts and not args.paired:
        parser.error('--layouts requires --paired')
    for key in BASE:
        field = 'base_' + key + '_ref'
        if vars(args)[field] and not args.paired:
            parser.error('base refs require --paired')
        vars(args)[field] = vars(args)[field] or BASE[key]
    if min(args.jobs, args.setup_jobs, args.build_reps, args.reps, args.ops) < 1:
        parser.error('counts must be positive')
    if any(len(set(xs)) != len(xs) for xs in (args.managers, args.backends)):
        parser.error('duplicate backend or strategy')
    if args.cpu is not None and args.cpu not in os.sched_getaffinity(0):
        parser.error('CPU not available')
    args.out = args.out.resolve()
    if not args.out.is_relative_to(HERE / 'out'):
        parser.error('write new runs under bench/compile/out/')
    args.out.mkdir(parents=True)
    with tempfile.TemporaryDirectory(prefix='sersir-mm-') as tmp:
        study(args, Path(tmp))


if __name__ == '__main__':
    main()
