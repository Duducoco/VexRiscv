import csv
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

from index_vcs_conditions import FIELDS, HEADER, MAGIC, RECORD, point_table, query, verify_urg


class ConditionIndexTest(unittest.TestCase):
    def test_sparse_query_restores_zero_and_rejects_changed_catalog(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            points, counts, output = (folder / name for name in ('points.csv', 'counts.bin', 'output.csv'))
            with points.open('w', newline='') as stream:
                writer = csv.writer(stream)
                writer.writerow(FIELDS)
                writer.writerows((index, 'DataCache', 'dut', '1', index, 0, 42, 1, 'enable', bit)
                                 for index, bit in enumerate(('1', '0')))
            rows, digest = point_table(points)
            counts.write_bytes(HEADER.pack(MAGIC, digest, 2) + RECORD.pack(1, 7))
            args = SimpleNamespace(points=points, counts=counts, output=output, module='DataCache')
            query(args)
            with output.open(newline='') as stream:
                self.assertEqual([(row['vector'], row['count']) for row in csv.DictReader(stream)],
                                 [('1', '0'), ('0', '7')])
            report = folder / 'modinfo.txt'
            report.write_text('Cond Coverage for Module : DataCache\n LINE 42\n 0 7\n 1 0\n')
            verify_urg(rows, [0, 7], report)
            with self.assertRaisesRegex(ValueError, 'URG Condition rows disagree'):
                verify_urg(rows, [7, 0], report)
            points.write_text(points.read_text().replace('enable', 'ready'))
            with self.assertRaisesRegex(ValueError, 'do not match'):
                query(args)
