"""Private offline MLX worker. Never share the history of separate commands."""
import base64
import io
import json
import os
import sys
from pathlib import Path

root = Path(sys.prefix).parent
os.environ.update(HF_HOME=str(root / "cache"), HF_HUB_OFFLINE="1",
                  HF_HUB_DISABLE_TELEMETRY="1", TOKENIZERS_PARALLELISM="false")
result_stream = sys.stdout
sys.stdout = sys.stderr
from PIL import Image
from mlx_vlm.models.skycua.model import load_skycua_from_bundle
from mlx_vlm.models.skycua.prompts import compile_prompt_mlx
from mlx_vlm.models.skycua.quantize import verify_precision_contract
from mlx_vlm.models.skycua.protocol import _safe

assets = root / "SkyCUA/src/skycua/agent_venus_assets"
if not (assets / "system.txt").is_file():
    raise RuntimeError("Missing local SkyCUA assets")
model, processor = load_skycua_from_bundle(root / "SkyCUA-27B-mlx-4bit")
precision = verify_precision_contract(model)
if not precision["ok"] or precision["lora_adapters"] != len(model.config.lora_targets()):
    raise RuntimeError("SkyCUA precision contract failed")


def predict(request, history):
    task = _safe(request["task"])
    if not 1 <= len(task) <= 4096:
        raise ValueError("Invalid instruction length")
    with Image.open(io.BytesIO(base64.b64decode(request["image"], validate=True))) as image:
        if image.width * image.height > 8_000_000:
            raise ValueError("Invalid screenshot dimensions")
        rgb = image.convert("RGB")

    # Keep just the actions acknowledged by the desktop executor.
    if history:
        task += ("\n\nActions already performed on this window, in order:\n"
                 + "\n".join(history)
                 + "\nUse the latest screenshot. If the instruction is complete, return Finished.")
    search = request.get("search") is True
    if search:
        query = _safe(request["keywords"])
        task += f"\nSearch for this literal query: {query}"
        task += ("\n\nThe web search field is focused. Use Type to enter only the exact search keywords "
                 "from the user's request in the original language. Omit polite prefixes.")
    batch = compile_prompt_mlx(processor, [rgb], task, domain="desktop",
                               cfg=model.config, assets_dir=assets)
    batch.pop("closing_think_pos")
    batch.pop("action_pos")
    pred = model.predict_fast(**batch, tokenizer=processor.tokenizer, domain="desktop",
                              capabilities=["type"] if search else None,
                              max_writer_tokens=48 if search else 96)
    if pred.writer_finish and pred.writer_finish != "closed":
        raise ValueError("Incomplete model output")
    result = dict(pred.action.to_dict(), uncertainty=float(pred.uncertainty))
    return result, str(pred.action)


actions = []
pending = None
while True:
    line = sys.stdin.buffer.readline(16 * 1024 * 1024)
    if not line or not line.endswith(b"\n"):
        break
    try:
        request = json.loads(line)
        if request.get("reset") is True or request.get("clear") is True:
            actions.clear()
            pending = None
        if request.get("clear") is True:
            request = line = result = reply = None
            continue
        if request.get("accepted") is True and pending is not None:
            actions.append(pending)
        result, pending = predict(request, actions)
        reply = json.dumps(result, allow_nan=False)
    except Exception:
        reply = '{"error":"inference"}'
    print(reply, file=result_stream, flush=True)
