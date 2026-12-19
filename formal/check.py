"""Compare repository RTL and a flat routed netlist using SKY130 Liberty."""
import argparse
import json
import re
import os
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[1]
os.chdir(root)
parser = argparse.ArgumentParser()
parser.add_argument('--final', type=Path, default=Path('layout/final'))
parser.add_argument('--mode', choices=['eqy', 'bmc'], default='eqy')
parser.add_argument('--out', type=Path, default=Path('build/ci/formal'))
args = parser.parse_args()
resolved = args.final.parent / 'resolved.json'
if resolved.is_file():
    lib = Path(json.loads(resolved.read_text())['LIB']['*_tt_025C_1v80'][0])
else:
    lib = Path(os.environ['PDK_ROOT']) / 'sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib'
net = args.final / 'nl/tt_um_hust_apb_uart.nl.v'
for f in [lib, net]:
    if not f.is_file():
        raise FileNotFoundError(f)
out = args.out
out.mkdir(parents=True, exist_ok=True)
mode = args.mode
src = Path('formal') / ('flat.eqy' if mode == 'eqy' else 'yosys_bmc.ys')
script = out / src.name
script.write_text(src.read_text().replace('@LIB@', str(lib)).replace('@NET@', str(net)))
cmd = ['eqy','-f','-j','4','-d',str(out/'eqy'),str(script)] if mode == 'eqy' else ['yosys','-s',str(script)]
log = out / (mode+'.log')
with log.open('w') as stream:
    result = subprocess.run(cmd, stdout=stream, stderr=subprocess.STDOUT)
print(log, *log.read_text().splitlines()[-8:], sep='\n')
if result.returncode:
    raise SystemExit(result.returncode)
if mode == 'eqy':
    report = log.read_text()
    expected = {f'tt_um_hust_apb_uart.{port}.{bit}'
                for port in ('uo_out', 'uio_out', 'uio_oe') for bit in range(8)}
    proved = set(re.findall(r'Successfully proved equivalence of partition (\S+)', report))
    if proved != expected or 'DONE (PASS, rc=0)' not in report:
        raise SystemExit(f'Unexpected proof coverage: missing={expected-proved}, extra={proved-expected}')
    print(f'LEC PASS: {len(proved)}/{len(expected)} output bits after reset')
