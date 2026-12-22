#!/usr/bin/env python3
"""Profile a single generated C translation unit. Not a Nimony wall sample."""

import argparse
import os
import statistics
import subprocess as sp
import tempfile
import time
from pathlib import Path

from cases import scale
from run import add_roots, client, export_sources, pinned_compiler


def probe(compiler):
    print(sp.check_output(['gcc', '--version'], text=True).splitlines()[0])
    for case in ('wideread128', 'widewrite128'):
        _, app = scale(case)
        client(app, 1)
        sp.run([compiler, '--silentMake', '--parallelBuild:4', '--nimcache:build',
                '--stdcache:' + str(Path('std').resolve()), '--path:sersir/src',
                '--path:sersir_json/src', 'c', '-o:build/program', 'app.nim'], check=True)
        source, = Path('build/c').glob('app*/app*.c')
        # Replay the pinned compiler's gcc command on exactly the same bytes.
        cc = ['gcc', '-c', '-Wno-attributes', '-fwrapv', '-fno-math-errno',
              '-Wno-stringop-overflow', '-O1', '-I.', source, '-o', 'probe.o']
        print(case, source.stat().st_size, 'bytes')
        report = sp.run(cc + ['-ftime-report'], capture_output=True, text=True, check=True)
        print(report.stderr.strip())
        timings = {'-O1': [], '-O1 -fno-tree-dse': []}
        for rep in range(3):
            order = reversed(timings) if rep % 2 else timings
            for opts in order:
                start = time.perf_counter_ns()
                sp.run(cc + opts.split()[1:], check=True)
                timings[opts].append(round((time.perf_counter_ns() - start) / 1e6, 3))
        for opts, times in timings.items():
            print(case, opts, 'ms:', times, 'median:', statistics.median(times))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    add_roots(parser)
    args = parser.parse_args()
    compiler = pinned_compiler()
    with tempfile.TemporaryDirectory(prefix='sersir-gcc-') as tmp:
        export_sources(Path(tmp), vars(args))
        os.environ.update(LC_ALL='C', XDG_CACHE_HOME=tmp + '/xdg')
        os.chdir(tmp)
        probe(compiler)
