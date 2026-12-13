import os, subprocess, re, shutil
from pathlib import Path

VLIB = shutil.which('vlib')
VLOG = shutil.which('vlog')
VSIM = shutil.which('vsim')

BASE = str(Path(__file__).resolve().parent)
PROJECT = Path(__file__).resolve().parents[2]
NL = str(PROJECT/'layout/final/nl/tt_um_hust_apb_uart.nl.v')
SDF_BASE = str(PROJECT/'layout/final/sdf')
PDK_V = r"\\wsl.localhost\Ubuntu\home\skun\eda\pdks\ciel\sky130\versions\8afc8346a57fe1ab7934ba5a6056ea8b43078e71\sky130A\libs.ref\sky130_fd_sc_hd\verilog"

# Copy sky130 verilog models locally once so Windows Questa has zero UNC path issues
os.makedirs(BASE, exist_ok=True)
local_pdk = os.path.join(BASE, "pdk_v")
os.makedirs(local_pdk, exist_ok=True)

for model in ['primitives.v','sky130_fd_sc_hd.v']:
    if not Path(local_pdk,model).exists():shutil.copy2(Path(PDK_V,model),Path(local_pdk,model))

work = os.path.join(BASE, "work").replace("\\", "/")
subprocess.run([VLIB, work], check=True)
comp_v = subprocess.run([VLOG, "-suppress", "2892", "-suppress", "13522", "-work", work,
                         os.path.join(local_pdk, "primitives.v"),
                         os.path.join(local_pdk, "sky130_fd_sc_hd.v"),
                         NL],
                        capture_output=True, encoding="utf-8", errors="replace")
if comp_v.returncode != 0:
    print("VLOG VERILOG FAIL:\n", comp_v.stdout, comp_v.stderr)
    raise SystemExit(1)
comp = subprocess.run([VLOG, "-sv", "-work", work,
                       os.path.join(BASE, "tb_b4_gls.sv")],
                      capture_output=True, encoding="utf-8", errors="replace")
with open(os.path.join(BASE, "vlog.log"), "w", encoding="utf-8") as f:
    f.write((comp.stdout or "") + "\n" + (comp.stderr or ""))
if comp.returncode != 0:
    print("GLS_COMPILE_FAIL")
    print((comp.stdout or "")[-1000:])
    raise SystemExit(1)

corners = [
    ("tt", "-sdftyp", os.path.join(SDF_BASE, "nom_tt_025C_1v80", "tt_um_hust_apb_uart__nom_tt_025C_1v80.sdf")),
    ("ss", "-sdfmax", os.path.join(SDF_BASE, "max_ss_100C_1v60", "tt_um_hust_apb_uart__max_ss_100C_1v60.sdf")),
    ("ff", "-sdfmin", os.path.join(SDF_BASE, "min_ff_n40C_1v95", "tt_um_hust_apb_uart__min_ff_n40C_1v95.sdf")),
]

for cname, flag, sdf_path in corners:
    sdf_fwd = sdf_path.replace("\\", "/")
    cmd = [VSIM, "-c", "-quiet", "-lib", work, "tb_b4_gls",
           flag, f"/tb_b4_gls/dut={sdf_fwd}",
           "+sdf_verbose",
           "-do", "run -all; quit -f"]
    sim = subprocess.run(cmd, capture_output=True, encoding="utf-8", errors="replace", timeout=60)
    out = (sim.stdout or "") + "\n" + (sim.stderr or "")
    with open(os.path.join(BASE, f"sim_gls_{cname}.log"), "w", encoding="utf-8") as f:
        f.write(out)
    res_line = [l for l in out.splitlines() if "PASS B4_GLS" in l or "FAIL B4_GLS" in l or "TIMEOUT B4_GLS" in l]
    timing_errs = [l for l in out.splitlines() if "Timing violation" in l or "$setup" in l or "$hold" in l or "$recovery" in l or "$removal" in l]
    print(f"GLS {cname}: {res_line} | timing_vios={len(timing_errs)}")
