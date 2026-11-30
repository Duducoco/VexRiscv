"""Validate GenFull images and summarize VCS instance-subtree coverage."""

import argparse
import csv
import re
import sys
from pathlib import Path


METRICS = ('line', 'branch', 'condition', 'toggle', 'fsm')


def check_image(args):
    address = 0
    occupied = set()
    text = re.sub(r'/\*.*?\*/|//[^\n]*', '', args.image.read_text(), flags=re.S)
    for token in text.split():
        if re.fullmatch(r'@[0-9a-fA-F]+', token):
            address = int(token[1:], 16)
        elif re.fullmatch(r'[0-9a-fA-F]{1,8}', token):
            if address >= 64 or address in occupied:
                raise ValueError(f'{args.image}: duplicate or out-of-range ROM word {address:#x}')
            occupied.add(address)
            address += 1
        else:
            raise ValueError(f'{args.image}: invalid ROM token {token!r}')
    if 0 not in occupied:
        raise ValueError(f'{args.image}: missing reset vector at ROM word 0')


def subtree(args):
    totals = dict.fromkeys(METRICS, 0)
    hits = dict.fromkeys(METRICS, 0)
    ids = set()
    with args.coverage.open(newline='') as stream:
        for row in csv.DictReader(stream):
            instance = row['instance']
            if instance != args.instance and not instance.startswith(args.instance + '.'):
                continue
            metric, point_id, hit = row['metric'], int(row['point_id']), row['hit']
            if metric not in totals or hit not in ('0', '1') or point_id in ids:
                raise ValueError(f'invalid or duplicate coverage point {point_id}')
            ids.add(point_id)
            totals[metric] += 1
            hits[metric] += int(hit)
    if not ids:
        raise ValueError(f'no coverage points under {args.instance}')
    writer = csv.writer(sys.stdout)
    writer.writerow(('scope', 'instance', 'metric', 'hits', 'points', 'fraction'))
    for metric in METRICS:
        hit, total = hits[metric], totals[metric]
        writer.writerow(('subtree', args.instance, metric, hit, total, hit / total if total else ''))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(required=True)
    image = commands.add_parser('check-image')
    image.add_argument('image', type=Path)
    image.set_defaults(action=check_image)
    summary = commands.add_parser('subtree')
    summary.add_argument('coverage', type=Path)
    summary.add_argument('instance')
    summary.set_defaults(action=subtree)
    args = parser.parse_args()
    try:
        args.action(args)
    except (ValueError, OSError, KeyError) as error:
        parser.exit(1, f'{error}\n')


if __name__ == '__main__':
    main()
