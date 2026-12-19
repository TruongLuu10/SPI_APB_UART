"""Check the routed flat design using the supplied wrapper SDC."""
import os, re, subprocess
from pathlib import Path

os.chdir(Path(__file__).resolve().parents[1])
out = Path('build/ci/wrapper_sta')
out.mkdir(parents=True, exist_ok=True)
rows = ['pvt,rc,setup_ns,hold_ns,total_mW,slew_violations,cap_violations,fanout_violations']
for pvt in ['tt_025C_1v80', 'ss_100C_1v60', 'ff_n40C_1v95']:
    for rc in ['nom', 'min', 'max']:
        proc = subprocess.run(['sta', '-no_init', '-exit', 'sta/wrapper.tcl'],
                              env=dict(os.environ, PVT=pvt, RC=rc),
                              capture_output=True, text=True)
        report = proc.stdout + proc.stderr
        (out / f'{rc}_{pvt}.rpt').write_text(report)
        proc.check_returncode()
        if 'Error:' in report:
            raise ValueError(report[-1000:])
        setup, hold = re.search(r'setup_ns=(\S+) hold_ns=(\S+)',report).groups()
        power = float(re.search(r'^Total\s+\S+\s+\S+\s+\S+\s+(\S+)',report,re.M)[1])*1000
        counts = dict.fromkeys(['slew','capacitance','fanout'],0)
        rule = None
        for line in report.splitlines():
            if line.strip().startswith('max '):
                rule = line.strip()[4:]
            if '(VIOLATED)' in line and 'slack' not in line:
                counts[rule] += 1
        rows.append(f'{pvt},{rc},{float(setup):.6f},{float(hold):.6f},{power:.8f},'+','.join(map(str,counts.values())))
summary = '\n'.join(rows)+'\n'
(out/'summary.csv').write_text(summary)
print(summary)
