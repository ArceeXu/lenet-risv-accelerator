"""Verify sample 0000 writes on rising edges in the IP or full SoC VCD."""
from pathlib import Path
import argparse

ROOT = Path(__file__).resolve().parents[1]
SAMPLE = ROOT / 'data/test_vectors/int8/sample_0000'
LAYERS = [(5,'relu1'), (0,'pool1'), (6,'relu2'), (1,'pool2'),
          (2,'relu3'), (3,'relu4'), (4,'fc3')]
BUSY = {5:20311, 6:13281}


def rising_edges(path, full):
    """Keep the pre-edge values even when VCD changes share a timestamp."""
    signals = set('clk start op busy done wr_en wr_data wr_addr bank ram_wr_bank'.split())
    ids, values, scope = {}, {}, []
    with path.open() as wave:
        for line in wave:
            fields = line.split()
            if not fields:
                continue
            token = fields[0]
            if token == '$scope':
                scope.append(fields[2])
            elif token == '$upscope':
                scope.pop()
            elif token == '$var' and scope[-1] == ('u_lenet_icb_reg' if full else 'dut'):
                if fields[4] in signals:
                    ids[fields[3]] = fields[4]
            elif token.startswith('#'):
                time = int(token[1:])
                before = values.copy()
            elif not token.startswith('$'):
                key = fields[-1] if token.startswith('b') else token[1:]
                name = ids.get(key)
                if name:
                    value = token[1:] if token.startswith('b') else token[0]
                    if name == 'clk' and value == '1' and values.get('clk') == '0':
                        yield time if full else time/1000, before
                    values[name] = value


def check(path, full):
    layers = LAYERS if full else [LAYERS[0], LAYERS[2]]
    # 整网测试台使用 25 MHz，独立卷积测试台仍按 50 MHz 驱动。
    period_ns = 40 if full else 20
    completed = 0
    active = False
    for t, v in rising_edges(path, full):
        if v.get('start') == '1':
            assert not active and completed < len(layers), t
            op, name = layers[completed]
            assert int(v['op'], 2) == op, t
            bank = completed % 2 if full else 0
            ref = [int(s, 16) for s in (SAMPLE / (name+'.mem')).read_text().split()]
            seen = set()
            active, launch, cycles = True, t, 0
        if active and v['busy'] == '1':
            cycles += 1
        if v.get('wr_en') == '1':
            addr = int(v['wr_addr'], 2)
            assert active and addr not in seen and addr < len(ref), (t, addr)
            assert int(v['bank'], 2) == bank and int(v['ram_wr_bank'], 2) == 1-bank, t
            assert int(v['wr_data'], 2) == ref[addr], (name, t, addr)
            if not seen:
                first = t
            seen.add(addr)
        if v.get('done') == '1':
            assert active and len(seen) == len(ref), t
            assert cycles == BUSY.get(op, cycles)
            assert t - launch == (cycles + 1) * period_ns, (t, launch, cycles)
            print(f'{name} PASS launch={launch:.0f}ns first_write={first:.0f}ns '
                  f'done_sample={t:.0f}ns busy={cycles} writes={len(seen)}')
            active = False
            completed += 1
    assert completed == len(layers) and not active, completed


if __name__ == '__main__':
    if not __debug__:
        raise RuntimeError('Run Python without -O for waveform checks')
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--full', type=Path, help='full mode waveout.vcd')
    args = parser.parse_args()
    check(args.full or ROOT/'build/conv.vcd', args.full is not None)
