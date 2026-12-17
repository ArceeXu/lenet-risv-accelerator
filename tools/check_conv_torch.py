"""Exact Conv2d oracle for the exported integer operands."""
from pathlib import Path
import torch
import torch.nn.functional as F

torch.set_num_threads(1)
root = Path(__file__).resolve().parents[1] / 'data'
def read(path, bits=8):
    def signed(v):
        n = int(v,16)
        return n - (1 << bits) if n >= 1 << (bits-1) else n
    return torch.tensor([signed(v) for v in path.read_text().split()], dtype=torch.long)

for layer, c, h, out in [(1,1,28,6),(2,6,12,16)]:
    def param(name, bits=32):
        return read(root/'weights'/'int8'/f'conv{layer}_{name}.mem', bits)
    w = param('weight',8).reshape(out,c,5,5)
    b = param('bias')
    assert b.abs().max()+c*25*128**2 < 2**31
    m = param('multiplier')[:,None,None]
    s = param('shift')[:,None,None]
    for i in range(10):
        d = root/'test_vectors'/'int8'/f'sample_{i:04}'
        x = read(d/('input.mem' if layer==1 else 'pool1.mem')).reshape(c,h,h)
        a = F.conv2d(x.double(), w.double(), b.double()).long()
        torch.testing.assert_close(a.flatten(),read(d/f'conv{layer}_acc.mem',32))
        y = ((a.clamp_min(0)*m + ((1 << s) >> 1)) >> s).clamp_max(127)
        torch.testing.assert_close(y.flatten(),read(d/f'relu{layer}.mem').long())
    print('PASS PyTorch',torch.__version__,'conv',layer,'points',10*a.numel())
