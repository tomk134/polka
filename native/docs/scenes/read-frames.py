"""Reads the <log>.frames.csv that the card's clock writes beside the log (render/clock.rs, write_down).

    python read-frames.py play.frames.csv              one block per frame
    python read-frames.py play.frames.csv --frame 1    also that frame's lists and work, longest first

Per queue it says:
  span   from the queue's first beginning to its last end in the frame
  busy   how long at least one of its lists ran (work side by side counts once)
  idle   span less busy, and the longest single gap
  sum    all durations added up (more than busy where lists overlap)

Times count from the first work of either queue in that frame. The file does not say when the next frame begins, so none of these is the frame time.

It also points out:
  CAPPED        a list that used up its marks: its last line holds the time of everything behind it, not only of the work it names
  list reused   one list number that stands for several lists in the frame
Work that is named more than once in a frame has its count (marks, not dispatches: the clock takes one mark for equal work in a row).
"""

import argparse
import csv
import sys
from collections import defaultdict
from typing import NamedTuple

HEADER = ["frame", "queue", "list", "from_ms", "to_ms", "work"]
QUEUES = ("graphics", "compute")
# MARKS - 1 in render/clock.rs: the last timestamp is for the list's end.
MOST_MARKS = 511


class Row(NamedTuple):
    line: int
    queue: str
    list: int
    start: float
    end: float
    work: str


def read(stream):
    """The rows of each (run, frame). A log that was used again has the header again, and its frames count from 0 again."""
    frames = defaultdict(list)
    run, last = 0, -1
    reader = csv.reader(stream, strict=True)
    for cells in reader:
        line = reader.line_num
        if cells == HEADER:
            run, last = run + 1, -1
            continue
        if run == 0:
            raise ValueError(f"line {line}: the file does not begin with {','.join(HEADER)}")
        if len(cells) != len(HEADER):
            raise ValueError(f"line {line}: {len(cells)} fields, not {len(HEADER)}")
        try:
            frame, number, start, end = int(cells[0]), int(cells[2]), float(cells[3]), float(cells[4])
        except ValueError as why:
            raise ValueError(f"line {line}: {why}") from why
        if cells[1] not in QUEUES:
            raise ValueError(f"line {line}: no queue is called {cells[1]!r}")
        if not 0 <= start <= end < float("inf"):
            raise ValueError(f"line {line}: from {cells[3]} to {cells[4]} is no stretch of time")
        if frame < last:
            run += 1
        last = frame
        frames[run, frame].append(Row(line, cells[1], number, start, end, cells[5]))
    if not frames:
        raise ValueError("no frames in it")
    return frames


def union(rows):
    """How long at least one of them ran, and the longest gap between them as (length, from, to)."""
    rows = sorted(rows, key=lambda r: (r.start, r.end))
    busy, reached, gap = 0.0, rows[0].start, (0.0, 0.0, 0.0)
    for r in rows:
        if r.start > reached:
            gap = max(gap, (r.start - reached, reached, r.start))
        busy += max(0.0, r.end - max(r.start, reached))
        reached = max(reached, r.end)
    return busy, gap


def total(rows):
    return sum(r.end - r.start for r in rows)


def lists(rows):
    """The lists by (queue, number), each as its runs of rows: within one list a row begins where the row before it ends."""
    found = defaultdict(list)
    for r in rows:
        runs = found[r.queue, r.list]
        if runs and runs[-1][-1].end == r.start:
            runs[-1].append(r)
        else:
            runs.append([r])
    return found


def show(name, rows, details):
    print(name)
    for queue in QUEUES:
        of = [r for r in rows if r.queue == queue]
        if not of:
            print(f"  {queue:<8} no work")
            continue
        first, end = min(r.start for r in of), max(r.end for r in of)
        busy, (longest, gap_from, gap_to) = union(of)
        gap = f" (longest {longest:.4f}, {gap_from:.4f} to {gap_to:.4f})" if longest else ""
        print(f"  {queue:<8} {first:.4f} to {end:.4f}: span {end - first:.4f}, busy {busy:.4f}, idle {end - first - busy:.4f}{gap}, sum {total(of):.4f}")

    found = lists(rows)
    for (queue, number), runs in found.items():
        for run in runs:
            if len(run) >= MOST_MARKS:
                r = run[-1]
                print(f"  CAPPED {queue} list {number}: {len(run)} marks; line {r.line} has {r.end - r.start:.4f} ms for {r.work} and everything behind it")
    reused = [f"{queue} {number} ({len(runs)}x)" for (queue, number), runs in found.items() if len(runs) > 1]
    if reused:
        print(f"  list reused: {', '.join(reused)}")

    if details:
        print("  lists by number:         ms  marks  lines")
        for (queue, number), runs in sorted(found.items(), key=lambda f: -sum(map(total, f[1]))):
            of = [r for run in runs for r in run]
            print(f"    {queue:<8} {number:>5} {total(of):>10.4f} {len(of):>6}  {of[0].line}-{of[-1].line}")
        work = defaultdict(list)
        for r in rows:
            work[r.queue, r.work].append(r)
        print("  work:                    ms  marks")
        for (queue, what), of in sorted(work.items(), key=lambda w: -total(w[1])):
            print(f"    {queue:<14} {total(of):>10.4f} {len(of):>6}  {what}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("file")
    parser.add_argument("--frame", type=int, help="only this frame, with its lists and work")
    args = parser.parse_args()
    try:
        with open(args.file, encoding="utf-8", newline="") as stream:
            frames = read(stream)
    except (OSError, ValueError, csv.Error) as why:
        print(f"read-frames: {args.file} was not read: {why}", file=sys.stderr)
        return 1
    chosen = {key: rows for key, rows in frames.items() if args.frame in (None, key[1])}
    if not chosen:
        print(f"read-frames: {args.file} has no frame {args.frame}", file=sys.stderr)
        return 1
    several = len({run for run, _ in frames}) > 1
    for (run, frame), rows in chosen.items():
        name = f"run {run}, frame {frame}" if several else f"frame {frame}"
        show(f"{name} (lines {rows[0].line}-{rows[-1].line})", rows, args.frame is not None)
    return 0


if __name__ == "__main__":
    sys.exit(main())
