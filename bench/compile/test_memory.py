"""Fast failure-path checks for the study's evidence gates (no compiler needed)."""

import csv
import json
import tempfile
import unittest
from pathlib import Path
from contextlib import redirect_stdout
from io import StringIO

import memory
import memory_report as report


class Evidence(unittest.TestCase):
    def test_exception_protocol(self):
        self.assertFalse(memory.uses_exceptions('const SersirProtocolVersion* = 1'))
        for version in (2, 3):
            self.assertTrue(memory.uses_exceptions(f'const\n  SersirProtocolVersion* = {version}'))
        with self.assertRaises(ValueError):
            memory.uses_exceptions('# SersirProtocolVersion* = 2')

    def test_offline_evidence(self):
        # One complete, compiler-free run. Only mutate one piece at a time.
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            ops = {c: memory.iterations(c, 10) for c in memory.CHECKS}
            meta = dict(versions={'single': memory.BASE}, nimony=memory.NIMONY, managers=['arc'],
                        backends=['c'], jobs=1, build_reps=1, reps=1, ops=ops, checks=memory.CHECKS,
                        phases=memory.PHASES, date='today', command='run', system='linux', cpu='cpu',
                        python='3', compiler='0.6.5', cc='gcc', **{k: {'x': '0' * 64}
                        for k in ('binaries', 'harness', 'collectors')})
            info = root / 'meta.json'
            info.write_text(json.dumps(meta))
            rows = []
            for mode in memory.MODES:
                folder = root / 'logs' / ('single-c-arc-' + mode)
                folder.mkdir(parents=True)
                commands = []

                def log(name, text, build=False):
                    if build:
                        jobs = '' if name == '1-noop' else '    nimsem 0.1s (1 invocations)\n'
                        (folder / (name + '.build')).write_text('--- nifmake profile ---\n' + jobs + 'nifmake-report total=0')
                        counter = ' "/counter/arc.nim"' if mode == 'counted' else ''
                        (folder / (name + '.deps')).write_text('"/std/system/arc.nim"' + counter)
                        commands.append(name + '.build')
                    commands.append(name)
                    (folder / name).write_text(f'build c arc {mode}\n{text}')

                cleanup = ''.join(f'cleanup {i} {j} {n} {2*n} {2*n}\n'
                                  for n in (1, 8192) for i in range(3) for j in range(3))
                log('check', cleanup + ''.join(f'sample {c} 4096 {4096*v} 0 0 0\n'
                                              for c, v in memory.CHECKS.items()), True)
                fixed = dict(version='single', backend='c', manager='arc', mode=mode, rep=1)
                if mode == 'counted':
                    log('control-core-flat', 'sample core/flat 4096 32768 4096 0 0\nVmHWM: 10 kB')
                if mode == 'release':
                    log('seed', '1', True)
                    for phase in memory.PHASES:
                        wires = '221:2\n149:2' if phase == 'schema' else '211:2\n142:2'
                        log('1-' + phase, f'1\n{wires}\nclient{int(phase in ("schema", "client"))}', True)
                        rows.append(dict(fixed, case='build/' + phase, elapsed_ns=100))
                if mode != 'debug':
                    for c, n in ops.items():
                        sample = f'sample {c} {n} {n*memory.CHECKS[c]} 100 0 0'
                        log('1-' + c.replace('/', '-'), sample + '\nVmHWM: 10 kB')
                        rows.append(fixed | memory.parse_sample(sample, 'VmHWM: 10 kB', mode, c, n))
                (folder / 'commands').write_text('\n'.join(commands))
            raw = root / 'raw.csv'
            with raw.open('w') as f:
                writer = csv.DictWriter(f, memory.COLUMNS.split())
                writer.writeheader()
                writer.writerows(rows)
            report.load(root)
            for change in (dict(reps=0), dict(build_reps=-1), dict(jobs=True), dict(managers=[]),
                           dict(managers=['arc', 'arc']), dict(backends=['l']), dict(versions={'single': {}}),
                           dict(ops=ops | {'core/flat': 10}), dict(nimony='wrong')):
                with self.subTest(change=change), self.assertRaises(ValueError):
                    report.validate_meta(meta | change)
            control = folder / 'control-core-flat'
            for path, replacement in [(control, None), (control, control.read_text().replace('32768 4096', '32768 0')),
                                      (folder / 'check', 'build c arc counted'), (folder / 'check.deps', ''),
                                      (folder / '1-core-write', None), (folder / 'commands', ''),
                                      (raw, raw.read_text().rsplit('\n', 2)[0])]:
                original = path.read_bytes()
                if replacement is None:
                    path.unlink()
                else:
                    path.write_text(replacement)
                with self.subTest(path=path), self.assertRaises(ValueError):
                    report.load(root)
                path.write_bytes(original)

    def test_projection_sizes(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            path = folder / 'check.sizes'
            valid = dict(sha256='0'*64, binary_bytes=50, need=4, out_bytes=99, body_bytes=90)
            path.write_text(json.dumps(valid))
            self.assertEqual(report.sizes(folder, 'check')['body B'], 90)
            for change in (dict(sha256=''), dict(body_bytes=100), dict(binary_bytes=0), dict(need=False)):
                path.write_text(json.dumps(valid | change))
                with self.assertRaises(ValueError):
                    report.sizes(folder, 'check')

    def test_partial_cleanup(self):
        for mm, line in [('arc', 'cleanup 0 0 1 0 2'), ('yrc', 'cleanup 0 0 1 0 1')]:
            with self.assertRaises(ValueError):
                memory.validate_check(iter([line]), mm)

    def test_mixed_samples(self):
        row = dict(case='core/flat', ops='100', checksum='800', mode='release', elapsed_ns='5000',
                   allocs='', peak_kib='512', pending_bytes='64', residual_bytes='0')
        meta = {'ops': {'core/flat': 100}}
        self.assertEqual(report.observations(row, meta)['ns/op'], 50)
        for change in (dict(checksum='801'), dict(ops='50'), dict(residual_bytes='64'),
                       dict(allocs='0'), dict(mode='counted'), dict(peak_kib='')):
            with self.assertRaises(ValueError):
                report.observations(row | change, meta)

    def test_paired_delta_joins_by_repetition_not_row_order(self):
        meta = dict(versions=dict(before={}, after={}), managers=['arc'], backends=['c'], reps=3, build_reps=3)
        data = {}
        for metric in ('ms', 'ns/op', 'alloc/op', 'peak KiB', 'pending B'):
            cases = ['build/' + p for p in memory.PHASES] if metric == 'ms' else memory.CHECKS
            for case in cases:
                data['before', 'c', 'arc', case, metric] = {1: 10, 2: 90, 3: 20}
                data['after', 'c', 'arc', case, metric] = {2: 80, 1: 100, 3: 25}
        stream = StringIO()
        with redirect_stdout(stream):
            report.report(meta, data)
        self.assertIn('| core/flat | Δ | 5 [-10, 90] |', stream.getvalue())
        meta['versions']['layouts'] = {}
        for key in list(data):
            data['layouts', *key[1:]] = {1: 101, 2: 90, 3: 30}
        for version in meta['versions']:
            for case in ('runtime', 'build/clean'):
                for metric in ('exe B', 'out B', 'body B', 'requests'):
                    data[version, 'c', 'arc', case, metric] = {1: 1}
        with redirect_stdout(stream):
            report.report(meta, data)
        self.assertIn('| core/flat | Projection Δ | 5 [1, 10] |', stream.getvalue())


if __name__ == '__main__':
    unittest.main()
