"""Run repo unit TBs and an externally supplied public/encrypted-hidden suite.

The grading suite is never copied into the repository or uploaded to Actions.
Every simulation gets an isolated output directory and must print a PASS
summary; a process exit code alone is insufficient.
"""
import argparse, concurrent.futures, csv, hashlib, json, re, shutil, subprocess, time
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'build/ci/cdc_reset_validation'
OUT.mkdir(parents=True,exist_ok=True)
INI=OUT/'modelsim.ini'
RTL=[ROOT/'rtl'/s.strip() for s in (ROOT/'rtl/rtl.f').read_text().splitlines() if s.strip()]
RTL_SHA256={str(f.relative_to(ROOT)):hashlib.sha256(f.read_bytes()).hexdigest() for f in RTL}
RTL_FINGERPRINT=hashlib.sha256(b''.join(hashlib.sha256(f.read_bytes()).digest() for f in RTL)).hexdigest()

def command(args,folder,log,timeout=240):
    folder.mkdir(parents=True,exist_ok=True)
    start=time.monotonic()
    try:
        p=subprocess.run([a.as_posix() if isinstance(a,Path) else str(a) for a in args],cwd=folder,capture_output=True,text=True,encoding='utf-8',errors='replace',timeout=timeout)
        code=p.returncode;text=p.stdout+p.stderr
    except subprocess.TimeoutExpired as e:
        code=124;text=str(e.stdout or '')+str(e.stderr or '')+'\nWATCHDOG TIMEOUT'
    (folder/log).write_text(text,encoding='utf-8')
    return code,text,round(time.monotonic()-start,3)

def checked(args,folder,log):
    rc,text,_=command(args,folder,log)
    if rc:raise RuntimeError(text[-3500:])
    return text

def library(name):
    path=OUT/name
    if not path.exists():checked(['vlib',path],OUT,f'vlib_{name}.log')
    checked(['vmap','-modelsimini',INI,name,path],OUT,f'vmap_{name}.log')
    return name

def compile_tb(lib,files,extra=()):
    checked(['vlog','-modelsimini',INI,'-sv','-timescale','1ns/1ps','-work',lib,*extra,*RTL,*files],OUT,f'compile_{lib}.log')

def simulate(lib,top,name,extra=(),success=None,resume=False):
    folder=OUT/'sim'/name
    if resume and (folder/'result.json').is_file() and (folder/'simulation.log').is_file():
        cached=json.loads((folder/'result.json').read_text())
        text=(folder/'simulation.log').read_text(encoding='utf-8')
        newer=(folder/'simulation.log').stat().st_mtime>=max(f.stat().st_mtime for f in RTL)
        coverage_match=('-nocvg' in text)==('-nocvg' in extra)
        if cached.get('status')=='PASS' and cached.get('rtl_fingerprint')==RTL_FINGERPRINT and newer and coverage_match:
            cached['reused']=True
            return cached
    rc,text,seconds=command(['vsim','-ini',INI,'-c',f'{lib}.{top}',*extra,
        '-do','onerror {quit -code 1}; onbreak {quit -code 1}; run -all; quit -code 0'],folder,'simulation.log',timeout=180)
    matched=re.search(success or r'PASS\s+\S+\s+checks=(\d+)\s+errors=0',text)
    good=rc==0 and matched is not None and not re.search(r'\*\*\s+(?:Fatal|Error):',text)
    row={'name':name,'status':'PASS' if good else 'FAIL','returncode':rc,'seconds':seconds,'rtl_fingerprint':RTL_FINGERPRINT}
    if matched and matched.lastindex:
        row['checks']=int(matched[1])
    if not good:row['tail']=text[-1600:]
    if 'Error loading design' in text:
        raise RuntimeError(text[-1800:])
    (folder/'result.json').write_text(json.dumps(row,indent=2))
    print(json.dumps(row),flush=True)
    return row

def main():
    ap=argparse.ArgumentParser();ap.add_argument('--official-suite',type=Path)
    ap.add_argument('--seeds',default='1,7,2026');ap.add_argument('--workers',type=int,default=1)
    ap.add_argument('--unit-only',action='store_true')
    ap.add_argument('--official-only',action='store_true')
    ap.add_argument('--no-functional-coverage',action='store_true',help='Use supported vsim -nocvg; functional checks/assertions remain enabled.')
    ap.add_argument('--resume',action='store_true',help='Reuse PASS logs newer than all RTL, with matching coverage mode.')
    args=ap.parse_args()
    for tool in ['vlib','vmap','vlog','vsim']:
        if not shutil.which(tool):raise RuntimeError('Missing '+tool)
    if not INI.exists():checked(['vmap','-c'],OUT,'vmap_copy.log')
    units=['apb_regs_tb','baud_gen_tb','uart_tx_rx_tb','apb_uart_tb','apb_uart_spec_matrix_tb','spi2apb_tb','tt_um_hust_apb_uart_tb']
    if args.official_only:units=[]
    if units:
        unit_lib=library('unit_work')
        compile_tb(unit_lib,[ROOT/'dv/unit_tb'/f'{n}.v' for n in units],extra=[f'+incdir+{ROOT / "dv/unit_tb"}'])
    results=[]
    for name in units:
        folder=OUT/'sim'/name;folder.mkdir(parents=True,exist_ok=True)
        if name=='baud_gen_tb':shutil.copy2(ROOT/'dv/unit_tb/baudrate.hex',folder/'baudrate.hex')
        success=(r'SUMMARY (?:bridge|wrapper) checks=(\d+) errors=0' if name in ['spi2apb_tb','tt_um_hust_apb_uart_tb'] else
            r'SPEC_MATRIX_SUMMARY .*checks=(\d+) errors=0' if name=='apb_uart_spec_matrix_tb' else
            r'100% VERIFICATION SUCCESSFUL' if name=='baud_gen_tb' else r'ALL ([1-9][0-9]*) .*PASSED PERFECTLY')
        results.append(simulate(unit_lib,name,name,success=success))
    if args.official_suite and not args.unit_only:
        suite=args.official_suite.resolve()
        lines=(suite/'files_hidden.f').read_text().splitlines()
        common=[suite/line.strip() for line in lines if line.strip() and not line.startswith('+')]
        for kind in ['public','hidden']:
            files=[suite/'tb/tests_pkg.sv' if kind=='public' and str(f).endswith('tests_pkg.svp') else f for f in common]
            lib=library(kind+'_work');compile_tb(lib,files,extra=[f'+incdir+{suite/"tb"}'])
        jobs=[]
        for kind in ['public','hidden']:
            names=[x.strip() for x in (suite/f'suites/{kind}.txt').read_text().splitlines() if x.strip() and not x.lstrip().startswith('#')]
            jobs.extend((kind,name,int(seed)) for name in names for seed in args.seeds.split(','))
        def run_case(job):
            kind,name,seed=job
            extra=(['-nocvg'] if args.no_functional_coverage else [])+[f'+TEST={name}',f'+SEED={seed}']
            row=simulate(kind+'_work','tb_top',f'{kind}_{name}_s{seed}',extra=extra,resume=args.resume)
            row.update(suite=kind,test=name,seed=seed)
            return row
        with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as pool:
            for row in pool.map(run_case,jobs):results.append(row)
    summary={'rtl_sha256':RTL_SHA256,
        'external_suite_supplied':bool(args.official_suite and not args.unit_only),'suite_scope':'local supplied public/encrypted-hidden suite; not the instructor grading service','functional_covergroups_enabled':not args.no_functional_coverage,'results':results,
        'total':len(results),'passed':sum(r['status']=='PASS' for r in results),'failed':sum(r['status']!='PASS' for r in results)}
    (OUT/'regression_summary.json').write_text(json.dumps(summary,indent=2))
    print('REGRESSION_SUMMARY',summary['total'],summary['passed'],summary['failed'])
    if summary['failed']:raise SystemExit(1)

if __name__=='__main__':main()
