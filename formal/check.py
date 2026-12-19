"""Compare repository RTL and a flat routed netlist using SKY130 Liberty."""
import argparse
import os
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[1]
os.chdir(root)
parser = argparse.ArgumentParser()
parser.add_argument('--final', type=Path, default=Path('layout/final'))
parser.add_argument('--mode', choices=['eqy', 'bmc'], default='bmc')
args = parser.parse_args()
lib = Path(os.environ['PDK_ROOT']) / 'sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib'
net = args.final / 'nl/tt_um_hust_apb_uart.nl.v'
for f in [lib, net]:
    if not f.is_file():
        raise FileNotFoundError(f)
out = Path('build/ci/formal')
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
raise SystemExit(result.returncode)
