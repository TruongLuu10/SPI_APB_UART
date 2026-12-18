"""Fresh local flow using installed PDK and an external TT support-tools checkout.

Run inside the LibreLane Nix shell. Historical layout/final stays unchanged.
"""
import argparse,hashlib,json,subprocess
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
ap=argparse.ArgumentParser()
ap.add_argument('--pdk-root',required=True,type=Path)
ap.add_argument('--support-root',required=True,type=Path)
ap.add_argument('--tag',default='cdc_reset_v1')
args=ap.parse_args()
original=ROOT/'layout/config.json'
cfg=json.loads(original.read_text())
def resolve(value):
    if isinstance(value,str) and value.startswith('dir::'):
        return str((original.parent/value[5:]).resolve())
    if isinstance(value,list):return [resolve(v) for v in value]
    if isinstance(value,dict):return {k:resolve(v) for k,v in value.items()}
    return value
cfg=resolve(cfg)
cfg['FP_DEF_TEMPLATE']=str(args.support_root.resolve()/'tech/sky130A/def/tt_block_1x1_pg.def')
assert Path(cfg['FP_DEF_TEMPLATE']).is_file()
folder=ROOT/'build/ci/fresh_layout';folder.mkdir(parents=True,exist_ok=True)
config=folder/'config.json';config.write_text(json.dumps(cfg,indent=2))
manifest={str(Path(f).relative_to(ROOT)):hashlib.sha256(Path(f).read_bytes()).hexdigest() for f in cfg['VERILOG_FILES']}
(folder/'rtl_manifest.json').write_text(json.dumps(manifest,indent=2))
cmd=['librelane','--manual-pdk','--pdk-root',str(args.pdk_root),'--run-tag',args.tag,'--jobs','4','--condensed',str(config)]
print(' '.join(cmd),flush=True)
with (folder/(args.tag+'.log')).open('w') as log:
    result=subprocess.run(cmd,cwd=ROOT,stdout=log,stderr=subprocess.STDOUT)
print('FLOW_EXIT',result.returncode,'LOG',folder/(args.tag+'.log'),flush=True)
raise SystemExit(result.returncode)
