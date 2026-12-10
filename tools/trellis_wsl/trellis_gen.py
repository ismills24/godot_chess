"""Image -> textured GLB with TRELLIS.2, through the ComfyUI server that `trellis` starts in WSL.

    python tools/trellis_wsl/trellis_gen.py <image> [--out DIR] [--res 1024_cascade] [--seed 42]
                                            [--faces 200000] [--texture 2048] [--quant "GGUF Q8_0"]
                                            [--keep-background]

Copies the image into the WSL ComfyUI input folder, queues the workflow in workflow_api.json with the
given settings, waits, and copies the GLB back next to --out (default: the image's folder).
"""
import argparse, json, os, subprocess, sys, time, urllib.request, uuid

SERVER = "http://localhost:8189"
DISTRO = "Ubuntu-24.04"
HERE = os.path.dirname(os.path.abspath(__file__))


def wsl(cmd, stdin=None):
    env = dict(os.environ, MSYS_NO_PATHCONV="1")
    return subprocess.run(["wsl.exe", "-d", DISTRO, "--", "bash", "-c", cmd], input=stdin,
                          capture_output=True, env=env, check=True).stdout


def api(path, payload=None):
    req = urllib.request.Request(SERVER + path, data=None if payload is None else json.dumps(payload).encode(),
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.loads(r.read())


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("image")
    p.add_argument("--out", help="folder for the GLB (default: next to the image)")
    p.add_argument("--res", default="1024_cascade", choices=["512", "1024", "1024_cascade", "1536_cascade"])
    p.add_argument("--seed", type=int, default=42)
    p.add_argument("--faces", type=int, default=200000, help="target face count after remesh")
    p.add_argument("--texture", type=int, default=2048, help="texture size in px")
    p.add_argument("--quant", default="GGUF Q8_0",
                   help='weights: "GGUF Q8_0" (default) or "GGUF BF16". Q4/Q5/Q6 give broken textures here.')
    p.add_argument("--keep-background", action="store_true", help="image already has a transparent background")
    a = p.parse_args()

    try:
        api("/system_stats")
    except Exception:
        sys.exit("TRELLIS server is not running: start it with `trellis` in another Git Bash window.")

    src = os.path.abspath(a.image)
    stem = os.path.splitext(os.path.basename(src))[0]
    name = f"{stem}_{uuid.uuid4().hex[:6]}{os.path.splitext(src)[1].lower()}"
    with open(src, "rb") as f:
        wsl(f"cat > ~/ComfyUI/input/{name}", stdin=f.read())

    prefix = f"3D/{stem}_{a.res}_s{a.seed}"
    wf = json.load(open(os.path.join(HERE, "workflow_api.json")))
    wf["1"]["inputs"]["image"] = name
    wf["2"]["inputs"]["model_format"] = a.quant
    wf["3"]["inputs"]["remove_background"] = not a.keep_background
    wf["4"]["inputs"].update(seed=a.seed, pipeline_type=a.res)
    wf["5"]["inputs"].update(texture_size=a.texture, target_face_num=a.faces)
    wf["6"]["inputs"]["filename_prefix"] = prefix

    pid = api("/prompt", {"prompt": wf})["prompt_id"]
    print(f"queued {pid}: {a.res}, seed {a.seed}, {a.quant}")
    t0 = time.time()
    while True:
        time.sleep(5)
        try:
            h = api(f"/history/{pid}").get(pid)
        except Exception:
            sys.exit("server stopped responding (check the `trellis` window for a crash)")
        if not h:
            print(f"  ... {int(time.time() - t0)} s", end="\r")
            continue
        st = h["status"]
        if st.get("status_str") == "error":
            msg = [m[1].get("exception_message", "") for m in st["messages"] if m[0] == "execution_error"]
            sys.exit("failed: " + " | ".join(msg))
        if st.get("completed"):
            break

    remote = wsl(f"ls -t ~/ComfyUI/output/{prefix}_*.glb | head -1").decode().strip()
    out_dir = os.path.abspath(a.out or os.path.dirname(src))
    os.makedirs(out_dir, exist_ok=True)
    dst = os.path.join(out_dir, os.path.basename(remote))
    with open(dst, "wb") as f:
        f.write(wsl(f"cat '{remote}'"))
    print(f"done in {int(time.time() - t0)} s -> {dst}")


if __name__ == "__main__":
    main()
