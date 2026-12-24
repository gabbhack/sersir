"""Evidence boundaries for same-protocol and explicitly paired studies."""

import argparse
import csv
import io
import json
from contextlib import redirect_stdout
from pathlib import Path
from struct import pack
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import compare
import plugin_bif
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


def bif(tokens, tags, strings=()):
    """Tiny BIF v5 fixtures: one-byte counts, no symbols, files or index entries."""
    counts = bytes([len(tokens), len(tags), len(strings), 0, 0])
    block = pack(f'<{len(tokens)}I', *tokens)
    pools = b''.join(bytes([len(s)]) + s.encode('ascii') for s in (*tags, *strings))
    body = counts + bytes(3) + block + pools
    return b'NIFBIN\x00\x05' + pack('<Q', 16 + len(body)) + body + b'\0'


def tag(index, children=0):
    return 9 | index << 4 | children << 13


def ident(index):
    return 8 | index << 5


def request(name, model='EntryPayloadX'):
    # (unusedname ...) (stmts NAME MODEL), including line info on stmts.
    return bif([tag(1, 1), ident(1), tag(2, 2), 11, ident(2), ident(1)],
               ['unusedname', 'stmts'], [model, name])


class PluginMetrics(unittest.TestCase):
    def test_operations(self):
        with TemporaryDirectory() as tmp:
            paths = []
            names = ('keyLiteral', 'ssHasMarker', 'ssRegister', 'ssWriteBody', 'ssBindExpr', 'ssCheckBinding')
            reply = bif([0], [])  # dot, not a tagged marker
            for i, op in enumerate(names):
                (Path(tmp) / f'{i}.in.nif').write_bytes(request(op))
                path = Path(tmp) / f'{i}.out.nif'
                path.write_bytes(reply)
                paths.append(path)
            out = run.outputs(paths)
            cols = ('key_literal', 'marker', 'derive', 'write', 'body_bytes', 'binding', 'stdops')
            self.assertEqual([out[k] for k in cols], [1, 1, 1, 1, len(reply), 2, 0])

    def test_stdops(self):
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / 'plugin.out.nif'
            for name in ('optSome', 'tableLookup', 'tableStore'):
                (Path(tmp) / 'plugin.in.nif').write_bytes(request(name, 'readFlagValue'))
                for root, column in [('needtypes', 'need'), ('deferexpansion', 'defer'), ('stmts', 'stdops')]:
                    with self.subTest(name=name, root=root):
                        path.write_bytes(bif([tag(1, 1), ident(1), tag(2)],
                                             ['dependency', root], ['needtypesDemo']))
                        out = run.outputs([path])
                        for key in ('need', 'defer', 'stdops', 'binding', 'flag'):
                            self.assertEqual(out[key], int(key == column), key)

    def test_user_names_and_nested_markers(self):
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / 'plugin.out.nif'
            for model in ('readFlagValue', 'readFlag', 'needtypesDemo', 'deferexpansionDemo'):
                with self.subTest(model=model):
                    (Path(tmp) / 'plugin.in.nif').write_bytes(request('ssReadBody', model))
                    reply = bif([tag(3, 3), ident(1), tag(1), tag(2)],
                                ['needtypes', 'deferexpansion', 'stmts'], [model])
                    path.write_bytes(reply)
                    out = run.outputs([path])
                    self.assertEqual((out['read'], out['body_bytes']), (1, len(reply)))
                    self.assertEqual((out['flag'], out['need'], out['defer']), (0, 0, 0))

    def test_unknown_operation(self):
        with TemporaryDirectory() as tmp:
            (Path(tmp) / 'plugin.in.nif').write_bytes(request('optSomeOther', 'tableStore'))
            with self.assertRaisesRegex(ValueError, 'Unrecognized plugin input'):
                run.op(Path(tmp) / 'plugin.out.nif')

    def test_wide_token_count(self):
        # Token count 2288 uses a three-byte varint instead of a single byte.
        counts = bytes([249, 0, 0, 1, 1, 0, 0, 0])
        block = pack('<II', tag(1, 2287), ident(1)) + bytes(2286 * 4)
        body = counts + block + b'\x05stmts\x07optSome'
        data = b'NIFBIN\x00\x05' + pack('<Q', 16 + len(body)) + body + b'\0'
        self.assertEqual(plugin_bif.header(data, request=True), 'optSome')

    def test_invalid_envelope(self):
        for data in (b'readFlag', request('optSome')[:-2], bif([tag(1, 1)], ['stmts']),
                     bif([tag(1), ident(1)], ['stmts'], ['tableLookup'])):
            with self.assertRaises(ValueError):
                plugin_bif.header(data, request=True)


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
