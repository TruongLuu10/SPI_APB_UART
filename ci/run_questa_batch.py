"""Run the supplied public/encrypted hidden suite in one Questa session.

Reload the design for every test/seed; functional assertions stay enabled.
Functional covergroups are disabled explicitly for Questa Starter licensing.
The suite itself is external and is never modified or published by this runner.
"""
import argparse,hashlib,json,re,subprocess
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
ap=argparse.ArgumentParser();ap.add_argument('--suite',required=True,type=Path)
ap.add_argument('--seeds',default='1,7,2026');ap.add_argument('--probe',action='store_true')
ap.add_argument('--resume',action='store_true',help='Reuse complete PASS cases only for unchanged RTL and suite files.')
args=ap.parse_args();suite=args.suite.resolve()
out=ROOT/'build/ci/plain_batch';out.mkdir(parents=True,exist_ok=True)
if args.probe:out=out/'probe';out.mkdir(exist_ok=True)
ini=out/'modelsim.ini'
rtl=[ROOT/'rtl'/s.strip() for s in (ROOT/'rtl/rtl.f').read_text().splitlines() if s.strip()]
sha={str(f.relative_to(ROOT)):hashlib.sha256(f.read_bytes()).hexdigest() for f in rtl}
previous_sha=json.loads((out/'rtl_inputs_at_compile.json').read_text()) if (out/'rtl_inputs_at_compile.json').exists() else None
if args.resume and previous_sha!=sha:
    raise RuntimeError('Resume refused: RTL inputs differ from the previous compile.')
(out/'rtl_inputs_at_compile.json').write_text(json.dumps(sha,indent=2))
def command(argv,log,timeout=120):
    p=subprocess.run([a.as_posix() if isinstance(a,Path) else str(a) for a in argv],cwd=out,capture_output=True,text=True,errors='replace',timeout=timeout)
    (out/log).write_text(p.stdout+p.stderr,encoding='utf-8')
    if p.returncode:raise RuntimeError((p.stdout+p.stderr)[-1800:])
if not ini.exists():command(['vmap','-c'],'vmap_copy.log')
source_lines=(suite/'files_hidden.f').read_text().splitlines()
common=[suite/l.strip() for l in source_lines if l.strip() and not l.startswith('+')]
suite_files=sorted(set(f for f in [*common,*suite.glob('tb/*'),*suite.glob('suites/*.txt'),suite/'files_hidden.f'] if f.is_file()))
suite_sha={str(f.relative_to(suite)):hashlib.sha256(f.read_bytes()).hexdigest() for f in suite_files}
fingerprint=hashlib.sha256(json.dumps({'rtl':sha,'suite':suite_sha},sort_keys=True).encode()).hexdigest()
(out/'simulation_inputs.json').write_text(json.dumps({'rtl_sha256':sha,'suite_sha256':suite_sha,'fingerprint':fingerprint},indent=2))
previous_compile=min((out/f'compile_{k}.log').stat().st_mtime for k in ['public','hidden']) if args.resume else 0
if args.resume and any(f.stat().st_mtime>previous_compile for f in [*common,*suite.glob('tb/*'),suite/'files_hidden.f'] if f.is_file()):
    raise RuntimeError('Resume refused: suite files changed after the previous compile.')
for kind in ['public','hidden']:
    lib=kind+'_work';folder=out/lib
    if not folder.exists():command(['vlib',folder],f'vlib_{kind}.log')
    command(['vmap','-modelsimini',ini,lib,folder],f'vmap_{kind}.log')
    files=[suite/'tb/tests_pkg.sv' if kind=='public' and str(f).endswith('tests_pkg.svp') else f for f in common]
    command(['vlog','-modelsimini',ini,'-sv','-timescale','1ns/1ps','-work',lib,
             '+incdir+'+(suite/'tb').as_posix(),*rtl,*files],f'compile_{kind}.log')
jobs=[]
for kind in ['public','hidden']:
    names=[l.strip() for l in (suite/f'suites/{kind}.txt').read_text().splitlines() if l.strip() and not l.startswith('#')]
    assert all(re.fullmatch(r'[A-Za-z0-9_.-]+',name) for name in names)
    jobs.extend((kind,name,int(seed)) for name in names for seed in args.seeds.split(','))
if args.probe:jobs=[('public','P1.1',1),('public','P1.2',1)]
def cached_ok(job):
    kind,name,seed=job;folder=out/'sim'/f'{kind}_{name}_s{seed}'
    log=folder/'simulation.log';status=folder/'sim.status';stamp=folder/'inputs.fingerprint'
    if not (log.is_file() and status.is_file() and stamp.is_file()):return False
    if stamp.read_text().strip()!=fingerprint:return False
    t=log.read_text(encoding='utf-8',errors='replace')
    return bool(status.read_text().strip()=='0' and re.search(r'PASS\s+'+re.escape(name)+r'\s+checks=\d+\s+errors=0',t)
        and not re.search(r'\*\* (?:Error|Fatal):',t))
pending=[job for job in jobs if not (args.resume and cached_ok(job))]
print('Pending simulations:',len(pending),'of',len(jobs),flush=True)
job_text='\n'.join('{'+f'{k} {n} {s}'+'}' for k,n,s in pending)
script=r'''
onerror {quit -code 1}
set root {@ROOT@}
set jobs {
@JOBS@
}
set progress [open [file join $root progress.tsv] w]
puts $progress "suite\ttest\tseed\tstatus"
close $progress
foreach job $jobs {
    lassign $job kind name seed
    set folder [file join $root sim ${kind}_${name}_s${seed}]
    file mkdir $folder
    cd $folder
    file delete -force sim.status
    set stamp [open inputs.fingerprint w]
    puts $stamp {@FINGERPRINT@}
    close $stamp
    transcript file [file join $folder simulation.log]
    transcript on
    vsim -onfinish stop -nocvg ${kind}_work.tb_top +TEST=$name +SEED=$seed
    run -all
    if {![file exists sim.status]} {error "No sim.status for $job"}
    set handle [open sim.status r]
    set status [string trim [read $handle]]
    close $handle
    transcript off
    quit -sim
    cd $root
    set progress [open [file join $root progress.tsv] a]
    puts $progress "$kind\t$name\t$seed\t$status"
    close $progress
    if {$status != 0} {error "Functional failure in $job"}
}
quit -code 0
'''.replace('@ROOT@',out.as_posix()).replace('@JOBS@',job_text).replace('@FINGERPRINT@',fingerprint)
do=out/'batch.do';do.write_text(script)
with (out/'batch_console.log').open('w',encoding='utf-8') as log:
    p=subprocess.run(['vsim','-ini',ini.as_posix(),'-c','-do',do.as_posix()],cwd=out,stdout=log,stderr=subprocess.STDOUT,timeout=7200)
rows=[]
for kind,name,seed in jobs:
    f=out/'sim'/f'{kind}_{name}_s{seed}'/'simulation.log'
    text=f.read_text(encoding='utf-8',errors='replace') if f.is_file() else ''
    match=re.search(r'PASS\s+'+re.escape(name)+r'\s+checks=(\d+)\s+errors=0',text)
    good=bool(cached_ok((kind,name,seed)) and match and not re.search(r'\*\* (?:Error|Fatal):',text))
    rows.append({'suite':kind,'test':name,'seed':seed,'status':'PASS' if good else 'FAIL','checks':int(match[1]) if match else 0})
summary={'rtl_sha256_at_compile':sha,'coverage':'vsim -nocvg; functional covergroups disabled, checkers/assertions enabled',
 'scope':'supplied local public/encrypted-hidden suite, not an instructor grading run',
 'returncode':p.returncode,'results':rows,'total':len(rows),'passed':sum(r['status']=='PASS' for r in rows)}
(out/'summary.json').write_text(json.dumps(summary,indent=2))
print('BATCH_SUMMARY',len(rows),summary['passed'], 'returncode',p.returncode)
if p.returncode or summary['passed']!=len(rows):raise SystemExit(1)
