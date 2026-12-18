"""Questa GLS against a fresh flat or full hierarchical routed netlist.

No timing checks disabled. Requires external SKY130 simulation models.
"""
import argparse,hashlib,json,re,shutil,subprocess,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
ap=argparse.ArgumentParser();ap.add_argument('--run-dir',required=True,type=Path)
ap.add_argument('--pdk-models',required=True,type=Path)
ap.add_argument('--out',required=True,type=Path);args=ap.parse_args()
run=args.run_dir.resolve();models=args.pdk_models.resolve();out=args.out.resolve();out.mkdir(parents=True,exist_ok=True)
final=run/'final';cfg=json.loads((run/'resolved.json').read_text())
netlists=[final/'nl/tt_um_hust_apb_uart.nl.v']
for m in (cfg.get('MACROS') or {}).values():netlists.extend(Path(f) for f in m['nl'])
files=[models/'primitives.v',models/'sky130_fd_sc_hd.v',*netlists,ROOT/'dv/gls_sdf/tb_b4_gls.sv']
for f in files:assert f.is_file(),f
def cmd(argv,filename):
    p=subprocess.run([a.as_posix() if isinstance(a,Path) else str(a) for a in argv],cwd=out,capture_output=True,text=True,errors='replace',timeout=180)
    t=p.stdout+p.stderr;(out/filename).write_text(t,encoding='utf-8')
    if p.returncode:raise RuntimeError(t[-2000:])
    return t
if not (out/'work').exists():cmd(['vlib','work'],'vlib.log')
# SKY130's generated Verilog ports omit explicit net types under
# default_nettype none. Questa 2025 reports this as suppressible 2892.
# Limit that compatibility setting to the external models; preserve their
# specify blocks and all simulation timing checks. Do not suppress DUT errors.
# The unused bleeder model also specifies a path to an internal supply.
# Exclude only that model using its own include guard after proving the
# design does not instantiate it. Used cell models remain unmodified.
assert all('sky130_fd_sc_hd__lpflow_bleeder_1' not in f.read_text() for f in netlists)
cmd(['vlog','-suppress','2892','+define+SKY130_FD_SC_HD__LPFLOW_BLEEDER_1_TIMING_V',
     '-work','work',*files[:2]],'compile_models.log')
cmd(['vlog','-work','work',*netlists],'compile_netlist.log')
cmd(['vlog','-sv','-work','work',files[-1]],'compile_tb.log')
results=[]
for pvt,flag,corner in [('tt','-sdftyp','nom_tt_025C_1v80'),('ss','-sdfmax','max_ss_100C_1v60'),('ff','-sdfmin','min_ff_n40C_1v95')]:
    sdf=final/f'sdf/{corner}/tt_um_hust_apb_uart__{corner}.sdf';assert sdf.is_file(),sdf
    text=cmd(['vsim','-c','-onfinish','stop','work.tb_b4_gls',flag,
        '/tb_b4_gls/dut='+sdf.as_posix(),'+sdf_verbose','-do',
        'onerror {quit -code 1}; run -all; quit -code 0'],f'sim_{pvt}.log')
    match=re.search(r'PASS B4_GLS checks=(\d+) errors=0',text)
    violations=re.findall(r'^.*(?:Timing violation|\$(?:setup|hold|setuphold|recovery|removal|recrem|width|period|skew|nochange)\s*\().*$',text,re.M)
    errors=re.findall(r'^.*\*\* (?:Fatal|Error)(?:\s|:).*$',text,re.M)
    warning_lines=[line for line in text.splitlines() if '** Warning:' in line]
    warning_codes=sorted({m[1] for line in warning_lines if (m:=re.search(r'\(((?:vsim|vopt)[^)]*)\)',line))})
    unexpected_warnings=set(warning_codes)-{'vopt-2685','vopt-2718','vsim-SDF-16107','vsim-SDF-3438'}
    count=re.search(r'Timing checks\s*=\s*(\d+)',text)
    good=bool(match and int(match[1])==16 and not violations and not errors and not unexpected_warnings and count and int(count[1])>0
        and 'SDF Backannotation Successfully Completed' in text)
    row={'pvt':pvt,'mode':flag,'status':'PASS' if good else 'FAIL','checks':int(match[1]) if match else 0,
        'timing_checks':int(count[1]) if count else 0,'timing_violations':len(violations),
        'sdf_sha256':hashlib.sha256(sdf.read_bytes()).hexdigest(),
        'warning_codes':warning_codes,'warning_count':len(warning_lines),
        'unexpected_warning_codes':sorted(unexpected_warnings)}
    results.append(row);print(json.dumps(row),flush=True)
summary={'run_dir':str(run),'results':results,'source_sha256':{str(f):hashlib.sha256(f.read_bytes()).hexdigest() for f in files}}
(out/'summary.json').write_text(json.dumps(summary,indent=2))
if any(r['status']!='PASS' for r in results):raise SystemExit(1)
