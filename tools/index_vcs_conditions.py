"""Index native VCS Condition slots and store sparse post-reset counts."""

import argparse
import csv
import hashlib
import io
import re
import struct
from collections import Counter, defaultdict
from pathlib import Path

from native_count_delta import load_xml, read_counts


INSTANCES = {'VexRiscv': 'genfull_compare_tb.dut',
             'DataCache': 'genfull_compare_tb.dut.dataCache_1',
             'InstructionCache': 'genfull_compare_tb.dut.IBusCachedPlugin_cache'}
SHAPE_DIR = 'snps/coverage/db/shape'
FIELDS = ('id', 'module', 'instance', 'shape', 'slot', 'file_id', 'line',
          'registration', 'expression', 'vector')
HEADER = struct.Struct('<8s32sI')
RECORD = struct.Struct('<IQ')
MAGIC = b'VCSCOND1'


def catalog(build):
    shape_dir = build / SHAPE_DIR
    root = load_xml(shape_dir / 'cond.verilog.shape.xml')
    definitions = {node.get('chksum'): node for node in root.iter('conddef')}
    instances = load_xml(shape_dir / 'cond.verilog.info.xml')
    hashes = {node.get('name'): node.get('chksum') for node in instances.iter('instance_data')}
    for module, instance in sorted(INSTANCES.items(), key=lambda item: item[1]):
        shape = hashes[instance]
        expressions = [(int(expr.get('condregid')), spec, expr)
                       for spec in definitions[shape].iter('condspec')
                       for expr in spec.iter('expr_monitored')]
        ids = sorted(registration for registration, _, _ in expressions)
        if ids != list(range(1, len(expressions) + 1)):
            raise ValueError(f'{instance}: unsupported Condition registration order')
        slot = 0
        for registration, spec, expr in sorted(expressions, key=lambda item: item[0]):
            table = expr.find('truth_table')
            rows, columns = (int(table.get(key)) for key in ('nrows', 'ncols'))
            bits = table.get('vecs')
            if rows <= 0 or columns <= 0 or len(bits) != rows * columns or set(bits) - set('01-'):
                raise ValueError(f'{instance}: malformed Condition table {registration}')
            for end in range(len(bits), 0, -columns):
                yield (module, instance, shape, slot, spec.get('file'), spec.get('lines'),
                       registration, expr.get('exprstr'), bits[end - columns:end])
                slot += 1


def point_table(path):
    content = path.read_bytes()
    reader = csv.DictReader(io.StringIO(content.decode('utf-8'), newline=''))
    rows = list(reader)
    if tuple(reader.fieldnames or ()) != FIELDS or not rows:
        raise ValueError('Invalid Condition point table')
    if any(int(row['id']) != index for index, row in enumerate(rows)):
        raise ValueError('Condition point IDs are out of sequence')
    return rows, hashlib.sha256(content).digest()


def snapshot(points, vdb, test):
    checksum, instances = read_counts(vdb, 'cond', test)
    expected = defaultdict(list)
    for point in points:
        expected[point['instance']].append(point)
    for instance, rows in expected.items():
        shape, counts = instances[instance]
        if len(rows) != len(counts) or any(row['shape'] != shape or int(row['slot']) != index
                                           for index, row in enumerate(rows)):
            raise ValueError(f'{instance}: Condition slots differ from the point table')
    return checksum, [instances[row['instance']][1][int(row['slot'])] for row in points]


def verify_urg(points, counts, report):
    expected = defaultdict(Counter)
    for point, count in zip(points, counts):
        expected[point['module']][point['line'], point['vector'], count] += 1
    sections = re.split(r'^Cond Coverage for Module : (\w+)[ \t]*$', report.read_text(), flags=re.M)
    if len(set(sections[1::2])) != len(sections[1::2]):
        raise ValueError('Repeated URG Condition module sections')
    for module, section in zip(sections[1::2], sections[2::2]):
        if module not in expected:
            continue
        actual = Counter()
        line = None
        for row in re.split(r'^\s*(?:Instance|Module) :', section, maxsplit=1, flags=re.M)[0].splitlines():
            if match := re.fullmatch(r' LINE\s+(\d+)\s*', row):
                line = match[1]
            if line and (match := re.fullmatch(r'\s+((?:[01-]\s+)+)(\d+)\s*', row)):
                actual[line, ''.join(match[1].split()), int(match[2])] += 1
        if actual != expected.pop(module):
            raise ValueError(f'{report}: URG Condition rows disagree for {module}')
    if expected:
        raise ValueError(f'{report}: missing URG DUT module sections')


def collect(args):
    points, digest = point_table(args.points)
    full_checksum, full = snapshot(points, args.full, args.test)
    reset_checksum, reset = snapshot(points, args.reset, args.test)
    if full_checksum != reset_checksum or any(end < start or start < 0 for end, start in zip(full, reset)):
        raise ValueError('Incompatible Condition snapshots')
    if args.urg:
        verify_urg(points, full, args.urg[0])
        verify_urg(points, reset, args.urg[1])
    data = bytearray(HEADER.pack(MAGIC, digest, len(points)))
    for index, (end, start) in enumerate(zip(full, reset)):
        if end > start:
            data.extend(RECORD.pack(index, end - start))
    args.output.write_bytes(data)


def sparse_counts(path, digest, size):
    data = path.read_bytes()
    if (len(data) < HEADER.size or (len(data) - HEADER.size) % RECORD.size
            or HEADER.unpack_from(data) != (MAGIC, digest, size)):
        raise ValueError('Condition counters and point table do not match')
    sparse = {}
    previous = -1
    for index, count in RECORD.iter_unpack(data[HEADER.size:]):
        if not previous < index < size or not count:
            raise ValueError('Invalid sparse Condition counter')
        sparse[index] = count
        previous = index
    return sparse


def query(args):
    points, digest = point_table(args.points)
    sparse = sparse_counts(args.counts, digest, len(points))
    with args.output.open('w', newline='') as stream:
        writer = csv.DictWriter(stream, (*FIELDS, 'count', 'hit'))
        writer.writeheader()
        for index, point in enumerate(points):
            if args.module and point['module'] != args.module:
                continue
            count = sparse.get(index, 0)
            writer.writerow(dict(point, count=count, hit=int(count > 0)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    index = commands.add_parser('catalog')
    index.add_argument('build', type=Path)
    index.add_argument('output', type=Path)
    gather = commands.add_parser('collect')
    for name in ('points', 'full', 'reset', 'output'):
        gather.add_argument(name, type=Path)
    gather.add_argument('--urg', type=Path, nargs=2, metavar=('FULL', 'RESET'))
    gather.add_argument('--test', default='test')
    lookup = commands.add_parser('query')
    for name in ('points', 'counts', 'output'):
        lookup.add_argument(name, type=Path)
    lookup.add_argument('--module')
    args = parser.parse_args()
    if args.command == 'catalog':
        rows = list(catalog(args.build))
        with args.output.open('w', newline='') as stream:
            writer = csv.writer(stream)
            writer.writerow(FIELDS)
            writer.writerows((index, *row) for index, row in enumerate(rows))
    elif args.command == 'collect':
        collect(args)
    else:
        query(args)


if __name__ == '__main__':
    main()
