"""Subtract two VCS native count snapshots from the same build."""

import argparse
import csv
import gzip
from pathlib import Path
from xml.etree import ElementTree as ET


def load_xml(path):
    data = path.read_bytes()
    return ET.fromstring(gzip.decompress(data) if data.startswith(b'\x1f\x8b') else data)


def read_counts(vdb, metric, test):
    path = vdb / f'snps/coverage/db/testdata/{test}/{metric}.verilog.data.xml'
    root = load_xml(path)
    if root.get('count') != '1':
        raise ValueError(f'{path}: execution counts are required')
    return root.get('metric_checksum'), {
        row.get('name'): (row.get('chksum'), list(map(int, row.get('value').split())))
        for row in root.iter('instance_data')
    }


def subtract(full, reset, metric, test):
    full_checksum, full_counts = read_counts(full, metric, test)
    reset_checksum, reset_counts = read_counts(reset, metric, test)
    if full_checksum != reset_checksum or full_counts.keys() != reset_counts.keys():
        raise ValueError(f'{metric}: coverage catalogs differ')
    for instance, (shape, counts) in full_counts.items():
        reset_shape, reset_vector = reset_counts[instance]
        if shape != reset_shape or len(counts) != len(reset_vector):
            raise ValueError(f'{metric}: coverage shape differs for {instance}')
        for index, (end, start) in enumerate(zip(counts, reset_vector)):
            if end < start:
                raise ValueError(f'{metric}: count decreased for {instance} at index {index}')
            yield instance, shape, index, end, start, end - start


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('full', type=Path)
    parser.add_argument('reset', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--test', default='test')
    parser.add_argument('--metric', nargs='+', choices=('line', 'cond', 'fsm', 'tgl'),
                        default=('line', 'cond', 'fsm'))
    args = parser.parse_args()
    rows = [(metric, *row) for metric in args.metric
            for row in subtract(args.full, args.reset, metric, args.test)]
    with args.output.open('w', newline='') as stream:
        writer = csv.writer(stream)
        writer.writerow(('metric', 'instance', 'shape', 'index', 'full', 'reset', 'post_reset'))
        writer.writerows(rows)
