"""Evidence boundaries for same-protocol and explicitly paired studies."""

import argparse
import csv
import io
import json
from contextlib import redirect_stdout
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import compare
import run
import runtime


class Settings(unittest.TestCase):
    def test_revision_pairs(self):
        parser = argparse.ArgumentParser()
        run.add_revisions(parser, 'new')
        args = parser.parse_args(['--base-ref', 'old', '--base-json-ref', 'old-json'])
        with self.assertRaises(ValueError):
            run.revisions(args, paired=True)
        args.base_msgpack_ref = 'old-mp'
        with self.assertRaises(ValueError):
            run.revisions(args, paired=False)
        with patch.object(run, 'commit', side_effect=lambda root, ref: ref):
            sources = run.revisions(args, paired=True)
        self.assertEqual(sources['before'], dict(sersir='old', sersir_json='old-json', sersir_msgpack='old-mp'))
        a, b = [dict(pins=pins, date=side, jobs=4) for side, pins in sources.items()]
        with self.assertRaises(ValueError):
            compare.verify_settings(a, b)
        a['pair'] = b['pair'] = sources
        a['arm'], b['arm'] = 'before', 'after'
        with self.assertRaises(ValueError):
            compare.verify_settings(a, b)  # legacy metadata cannot prove pairing
        a['run_id'] = b['run_id'] = 'study-1'
        with self.assertRaises(ValueError):
            compare.verify_settings(a, dict(b, run_id='study-2'))
        compare.verify_settings(a, b)
        for other in (dict(b, jobs=1), dict(b, pins=a['pins']), dict(b, pair={})):
            with self.assertRaises(ValueError):
                compare.verify_settings(a, other)
        with self.assertRaises(ValueError):
            compare.verify_settings(b, a)

    def test_same_revision_arms(self):
        pair = dict(before=run.PINS, after=run.PINS)
        meta = dict(date='1', pins=run.PINS, pair=pair, run_id='control')
        a, b = [dict(meta, arm=side) for side in ('before', 'after')]
        compare.verify_settings(a, b)
        for left, right in ((a, a), (b, b), (b, a), (meta, b), (a, meta)):
            with self.assertRaisesRegex(ValueError, 'arm'):
                compare.verify_settings(left, right)

    def test_shared_adapters(self):
        a = dict(date='1', pins=dict(sersir='old', sersir_json='same', sersir_msgpack='same'))
        b = dict(date='2', pins=dict(sersir='new', sersir_json='same', sersir_msgpack='same'))
        compare.verify_settings(a, b)
        self.assertIn('sersir', a['pins'])

    def test_required_pins(self):
        meta = dict(date='1', pins=run.PINS)
        for missing in run.PINS:
            bad = dict(meta, pins=run.PINS.copy())
            del bad['pins'][missing]
            for first, second in ((meta, bad), (bad, meta), (bad, bad)):
                with self.assertRaisesRegex(ValueError, 'Missing revision'):
                    compare.verify_settings(first, second)

    def test_mixed_rss_units(self):
        profile = """--- nifmake profile ---
    nimsem   0.100s  (1 invocations)  peak 24 MiB (app.s.nif), avg 10 MiB
  concurrent RSS: 49 MiB (upper bound, 2 jobs live)
    nimsem   0.200s  (1 invocations)  peak 1.5 GiB (other.s.nif), avg 22 MiB
  concurrent RSS: 2.0 GiB (upper bound, 1 jobs live)
    nimsem   0.100s  (1 invocations)  peak 999 MiB (last.s.nif), avg 22 MiB
  concurrent RSS: 999 MiB (upper bound, 1 jobs live)
nifmake-report nimsem=3 total=3"""
        row = run.profile(profile)
        self.assertEqual((row['nimsem_mib'], row['rss_bound_mib']), (1536, 2048))

    def test_profile(self):
        profile = '''--- nifmake profile ---
    nimsem   0.100s  (2 invocations)  peak 20 MiB (app.s.nif), avg 10 MiB
  concurrent RSS: 27 MiB (upper bound, 2 jobs live)
    nimsem   0.200s  (1 invocations)  peak 22 MiB (other.s.nif), avg 22 MiB
  concurrent RSS: 22 MiB (upper bound, 1 jobs live)
nifmake-report nimsem=1 total=1'''
        row = run.profile(profile)
        self.assertEqual((row['nimsem'], row['nimsem_mib'], row['rss_bound_mib']), (300, 22, 27))

    def test_operations(self):
        with TemporaryDirectory() as tmp:
            paths = []
            names = ('keyLiteral', 'ssHasMarker', 'ssRegister', 'ssWriteBody', 'ssBindExpr', 'ssCheckBinding')
            for i, op in enumerate(names):
                (Path(tmp) / f'{i}.in.nif').write_text(op)
                path = Path(tmp) / f'{i}.out.nif'
                path.write_bytes(b'abc')
                paths.append(path)
            out = run.outputs(paths)
            cols = ('key_literal', 'marker', 'derive', 'write', 'body_bytes', 'binding', 'stdops')
            self.assertEqual([out[k] for k in cols], [1, 1, 1, 1, 3, 2, 0])

    def test_stdops(self):
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / 'plugin.out.nif'
            for name in ('optSome', 'tableLookup', 'tableStore'):
                (Path(tmp) / 'plugin.in.nif').write_text(name)
                for payload, column in [('needtypes', 'need'), ('deferexpansion', 'defer'), ('done', 'stdops')]:
                    with self.subTest(name=name, payload=payload):
                        path.write_text(payload)
                        out = run.outputs([path])
                        for key in ('need', 'defer', 'stdops', 'binding'):
                            self.assertEqual(out[key], int(key == column), key)

    def test_unknown_operation(self):
        with TemporaryDirectory() as tmp:
            (Path(tmp) / 'plugin.in.nif').write_text('newPluginOp')
            with self.assertRaisesRegex(ValueError, 'Unrecognized plugin input'):
                run.op(Path(tmp) / 'plugin.out.nif')


class Samples(unittest.TestCase):
    def test_inputs(self):
        with TemporaryDirectory() as tmp:
            files = {'sersir/bench/measure.nim', 'sersir/bench/counted.nim', 'sersir_postcard/bench/records.nim'}
            for file in files:
                path = Path(tmp) / file
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text('a')
            records = [b for b in runtime.BENCHES if b[1] == 'postcard']
            initial = runtime.inputs(Path(tmp), records)
            self.assertEqual(set(initial), files)
            self.assertIn('--mm:../sersir/bench/counted.nim', runtime.flags('sersir_postcard'))
            self.assertIn('--mm:./bench/counted.nim', runtime.flags('sersir'))
            path.write_text('b')
            self.assertNotEqual(initial, runtime.inputs(Path(tmp), records))

    def test_allocations(self):
        with TemporaryDirectory() as tmp, redirect_stdout(io.StringIO()) as output:
            path = Path(tmp)
            meta = dict(fixtures=[['sersir', 'core', 'codecs', []]], reps=2)
            samples = [[i, arm, backend, 'core', 'read', 80, alloc, 7, 42] for i in (1, 2)
                       for backend in ('c', 'n') for arm, alloc in [('before', 7), ('after', 0)]]

            def check():
                (path / 'meta.json').write_text(json.dumps(meta))
                with (path / 'raw.csv').open('w', newline='') as raw:
                    writer = csv.writer(raw)
                    writer.writerow('rep version backend fixture case ns allocs ops checksum'.split())
                    writer.writerows(samples)
                compare.runtime(path)

            with self.assertRaises(ValueError):
                check()
            meta['compare_allocations'] = True
            check()
            self.assertIn('allocations per 7 ops: 7 -> 0', output.getvalue())
            for index in (-1, -2, -3):
                samples[-1][index] += 1
                with self.assertRaises(ValueError):
                    check()
                samples[-1][index] -= 1
            samples.pop()
            with self.assertRaises(ValueError):
                check()


if __name__ == '__main__':
    unittest.main()
