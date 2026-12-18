"""Portable post-route STA/power sweep; run inside LibreLane Nix shell.

Example: python3 ci/measure_ppa.py --run-dir layout/runs/ci --out build/ci/ppa
Requires full final netlist/SPEF and resolved.json from the SAME fresh run.
"""
import argparse,concurrent.futures,hashlib,json,math,re,subprocess
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
ap=argparse.ArgumentParser()
ap.add_argument('--run-dir',required=True,type=Path)
ap.add_argument('--out',required=True,type=Path)
ap.add_argument('--jobs',type=int,default=2)
args=ap.parse_args()
run=args.run_dir.resolve();out=args.out.resolve();out.mkdir(parents=True,exist_ok=True)
cfg=json.loads((run/'resolved.json').read_text());final=run/'final'
metrics=json.loads((final/'metrics.json').read_text())
pvt_names=['tt_025C_1v80','ss_100C_1v60','ff_n40C_1v95']
def q(x):return '{'+str(x)+'}'
def one(task):
    rc,pvt=task;folder=out/(rc+'_'+pvt);folder.mkdir(exist_ok=True)
    files=[Path(cfg['LIB']['*_'+pvt][0]),final/'nl/tt_um_hust_apb_uart.nl.v']
    commands=[f'read_liberty {q(files[0])}',f'read_verilog {q(files[1])}']
    macros=cfg.get('MACROS') or {}
    for m in macros.values():
        for path in m['nl']:
            files.append(Path(path));commands.append(f'read_verilog {q(path)}')
    commands.append('link_design tt_um_hust_apb_uart')
    spef=final/f'spef/{rc}/tt_um_hust_apb_uart.{rc}.spef'
    files.append(spef);commands.append(f'read_spef {q(spef)}')
    for m in macros.values():
        for inst in m['instances']:
            path=m['spef'][rc+'_*'][0]
            files.append(Path(path));commands.append(f'read_spef -path {q(inst)} {q(path)}')
    manifest={}
    for f in files:
        assert f.is_file(),f
        manifest[str(f)]=hashlib.sha256(f.read_bytes()).hexdigest()
    (folder/'inputs_sha256.json').write_text(json.dumps(manifest,indent=2))
    commands=[f'set out {q(folder)}']+commands+[f'source {q(ROOT/"ci/sta_measure.tcl")}']
    script=folder/'run.tcl';script.write_text('\n'.join(commands)+'\n')
    with (folder/'sta.log').open('w') as log:
        p=subprocess.run(['sta','-no_splash','-exit',str(script)],stdout=log,stderr=subprocess.STDOUT)
    text=(folder/'sta.log').read_text();errors=re.findall(r'^Error:.*',text,re.M)
    result={'rc':rc,'pvt':pvt,'returncode':p.returncode,'errors':errors,'complete':'PPA_COMPLETE' in text}
    if (folder/'summary.txt').is_file():
        for line in (folder/'summary.txt').read_text().splitlines():
            k,v=line.split('=',1)
            try:v=float(v)
            except ValueError:pass
            result[k]=v
    power=folder/'power_25MHz.rpt'
    if power.is_file():
        t=power.read_text();assert 'Power (Watts)' in t
        match=re.search(r'^Total\s+([\deE.+-]+)\s+([\deE.+-]+)\s+([\deE.+-]+)\s+([\deE.+-]+)',t,re.M)
        if match:
            for k,v in zip(['internal_mW','switching_mW','leakage_mW','total_mW'],match.groups()):result[k]=float(v)*1000
    if result['complete']:
        result['pulse_checks_pass']='VIOLATED' not in (folder/'pulse_at_setup_limit.rpt').read_text()
        result['drv_25MHz_pass']='VIOLATED' not in (folder/'drv_25MHz.rpt').read_text()
    (folder/'result.json').write_text(json.dumps(result,indent=2))
    print(json.dumps(result),flush=True)
    return result

with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
    results=list(pool.map(one,[(r,p) for r in ['nom','min','max'] for p in pvt_names]))
(out/'results.json').write_text(json.dumps(results,indent=2))
if any(r['returncode'] or r['errors'] or not r['complete'] for r in results):raise SystemExit('STA sweep failed; see case logs.')
if any(r['setup_limit_hold_ws_ns']<0 or not r['pulse_checks_pass'] or not r['drv_25MHz_pass'] for r in results):raise SystemExit('A timing/DRV check failed; do not publish Fmax as sign-off.')
limit=min(results,key=lambda r:r['setup_limit_MHz'])
summary={'run_dir':str(run),'fmax_MHz':limit['setup_limit_MHz'],'fmax_publish_MHz':math.floor(limit['setup_limit_MHz']*100)/100,
 'limiting_case':limit['rc']+'_'+limit['pvt'],'power_clock_MHz':25,'power_RC':'nom',
 'power_model':{'global_activity':0.1,'duty':0.5,'VCD_SAIF':False},
 'power_nom_rc_mW':{p:next(r['total_mW'] for r in results if r['pvt']==p and r['rc']=='nom') for p in pvt_names},
 'area_um2':{'die':metrics['design__die__area'],'core':metrics['design__core__area'],'standard_cell_top':metrics['design__instance__area__stdcell'],'macro_footprint':metrics['design__instance__area__macros']},
 'stdcell_count_top':metrics['design__instance__count__stdcell'],'minimum_hold_ns':min(r['hold_25MHz_ns'] for r in results),
 'constraints':'SDC layout: setup/hold uncertainty 0.5/0.1 ns; input/output max 4 ns, min 0 ns; external reset false path; no wrapper derates',
 'tool':'OpenSTA '+str(results[0]['sta_version'])}
(out/'summary.json').write_text(json.dumps(summary,indent=2))
print('PPA_SUMMARY',json.dumps(summary),flush=True)
