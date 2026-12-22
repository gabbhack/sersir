"""Fast failure-path checks for the study's evidence gates (no compiler needed)."""

import unittest
from contextlib import redirect_stdout
from io import StringIO

import memory
import memory_report as report


class Evidence(unittest.TestCase):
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


if __name__ == '__main__':
    unittest.main()
