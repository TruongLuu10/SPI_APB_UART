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
if failed:
    sys.exit("Failed metrics: " + ", ".join(failed))
