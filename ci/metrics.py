"""Check the freshly built SKY130 macro and print its signoff summary."""
import json
import math
import sys
from pathlib import Path

folder = Path(sys.argv[1])
gds = folder / "gds/tt_um_hust_apb_uart.gds"
if not gds.stat().st_size:
    sys.exit("Empty GDS")
metrics = json.loads((folder / "metrics.json").read_text())
failed = []
for key in ("magic__drc_error__count", "klayout__drc_error__count",
            "design__lvs_error__count", "route__drc_errors",
            "timing__setup__ws", "timing__hold__ws"):
    value = float(metrics[key])
    print(f"- {key} = {value:g}")
    if not math.isfinite(value) or (value < 0 if key.startswith("timing") else value != 0):
        failed.append(key)
# A missing or stale aggregate must not hide a failing post-route corner.
for rule in ("max_cap", "max_slew"):
    count = f"design__{rule}_violation__count"
    keys = [count] + [
        f"{count}__corner:{rc}_{pvt}"
        for rc in ("min", "nom", "max")
        for pvt in ("tt_025C_1v80", "ss_100C_1v60", "ff_n40C_1v95")
    ]
    for key in keys:
        value = metrics.get(key)
        if key == count or value != 0:
            print(f"- {key} = {value}")
        if value != 0:
            failed.append(key)

if failed:
    sys.exit("Failed metrics: " + ", ".join(failed))
