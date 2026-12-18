"""Deterministic synthesis-graph checks for the two reviewed structures.

This is not a substitute for a commercial CDC/RDC sign-off or MTBF analysis.
Run inside a shell providing Yosys.
"""
import argparse,hashlib,json,subprocess
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
ap=argparse.ArgumentParser();ap.add_argument('--rtl-dir',type=Path,default=ROOT/'rtl')
ap.add_argument('--out',type=Path,default=ROOT/'build/ci/cdc_reset_structure');args=ap.parse_args()
OUT=args.out.resolve();OUT.mkdir(parents=True,exist_ok=True)
files=[args.rtl_dir.resolve()/s.strip() for s in (ROOT/'rtl/rtl.f').read_text().splitlines() if s.strip()]
script='read_verilog '+' '.join(str(f) for f in files)+'\nhierarchy -check -top tt_um_hust_apb_uart\nproc\nopt\ncheck -assert\nwrite_json '+str(OUT/'structure.json')+'\n'
(OUT/'run.ys').write_text(script)
p=subprocess.run(['yosys','-ql',str(OUT/'yosys.log'),str(OUT/'run.ys')],cwd=ROOT)
if p.returncode:raise SystemExit(p.returncode)
mods=json.loads((OUT/'structure.json').read_text())['modules']
rx=mods['uart_rx_datapath'];s1=rx['netnames']['rx_sync1']['bits'];s2=rx['netnames']['rx_sync2']['bits']
sinks=[]
for name,cell in rx['cells'].items():
    for port,bits in cell['connections'].items():
        if cell['port_directions'][port]=='input' and any(bit in s1 for bit in bits):
            sinks.append((name,port,cell['type'],cell['connections'].get('Q')))
assert len(sinks)==1 and sinks[0][1]=='D' and sinks[0][3]==s2,sinks
regs=mods['apb_regs']
assert 'peripheral_rst_n' in regs['ports'],'Missing dedicated registered peripheral reset output'
reset=regs['ports']['peripheral_rst_n']['bits']
drivers=[(n,c) for n,c in regs['cells'].items() if any(c['port_directions'][p]=='output' and any(bit in reset for bit in b) for p,b in c['connections'].items())]
assert len(drivers)==1 and drivers[0][1]['type']=='$adff',drivers
assert drivers[0][1]['connections']['Q']==reset
core=mods['apb_uart_core'];internal=core['netnames']['internal_rst_n']['bits']
assert core['cells']['u_apb_regs']['connections']['peripheral_rst_n']==internal
for name in ['u_baud_gen','u_uart_tx','u_uart_rx']:
    assert core['cells'][name]['connections']['presetn']==internal
other=[]
for n,c in core['cells'].items():
    for port,bits in c['connections'].items():
        if c['port_directions'][port]=='output' and any(bit in internal for bit in bits):other.append((n,port))
assert other==[('u_apb_regs','peripheral_rst_n')],other
result={'status':'PASS','rx_FF1_functional_fanout':False,'rx_FF1_sinks':sinks,
 'peripheral_reset_driver_type':drivers[0][1]['type'],'peripheral_reset_comb_gate':False,
 'raw_reset_release_contract':'External presetn must meet system reset deassertion/recovery/removal requirements; not waived by this structural check.',
 'rtl_sha256':{str(f.relative_to(ROOT)):hashlib.sha256(f.read_bytes()).hexdigest() for f in files}}
(OUT/'result.json').write_text(json.dumps(result,indent=2))
print('CDC_RESET_STRUCTURE PASS: RX FF1 feeds FF2 D only; peripheral reset is a dedicated FF Q.')
