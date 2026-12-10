"""Generate an image with Codex CLI's built-in image tool (ChatGPT login, no API key).

    python tools/imagegen/codex_image.py "<prompt>" --out path/to/image.png [-i reference.png ...]

Reference images (-i, repeatable) are attached for Codex to edit or follow. The newest image Codex
writes under ~/.codex/generated_images is copied to --out, and the prompt, references and source file
are recorded next to it in <out>.prompt.md, so its provenance is kept (as the chimney_corner plates were).
"""
import argparse, datetime, glob, os, shutil, subprocess, sys, tempfile, time

GEN_DIR = os.path.join(os.path.expanduser("~"), ".codex", "generated_images")


def newest_since(t0):
    files = [f for f in glob.glob(os.path.join(GEN_DIR, "**", "*.png"), recursive=True) if os.path.getmtime(f) >= t0]
    return max(files, key=os.path.getmtime) if files else None


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("prompt")
    p.add_argument("--out", required=True, help="where to save the PNG")
    p.add_argument("-i", "--image", action="append", default=[], help="reference image to attach (repeatable)")
    a = p.parse_args()

    refs = [os.path.abspath(r) for r in a.image]
    for r in refs:
        if not os.path.isfile(r):
            sys.exit(f"reference not found: {r}")
    instruction = (
        "Use your built-in image generation tool exactly once to produce the image described below"
        + (", using the attached image(s) as described" if refs else "")
        + ". Do not run shell commands, do not copy or save files yourself, and do not describe the image; "
        "just generate it and reply DONE.\n\n" + a.prompt
    )
    cmd = ["codex", "exec", "--skip-git-repo-check", "-s", "read-only"]
    for r in refs:
        cmd += ["-i", r]
    cmd += ["-"]

    t0 = time.time() - 1
    work = tempfile.mkdtemp(prefix="codex_image_")
    print("generating with Codex ...", flush=True)
    r = subprocess.run(cmd, input=instruction.encode(), cwd=work, capture_output=True, shell=(os.name == "nt"))
    src = newest_since(t0)
    if not src:
        sys.stderr.write(r.stdout.decode(errors="replace")[-2000:] + r.stderr.decode(errors="replace")[-2000:])
        sys.exit("Codex produced no image (check `codex login status`, or usage limits).")

    out = os.path.abspath(a.out)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    shutil.copyfile(src, out)
    with open(out + ".prompt.md", "w", encoding="utf-8") as f:
        f.write(f"# {os.path.basename(out)}\n\nGenerated {datetime.date.today()} with Codex CLI built-in image generation.\n\n")
        f.write(f"Source: `{src}`\n\n")
        if refs:
            f.write("References:\n" + "".join(f"- `{x}`\n" for x in refs) + "\n")
        f.write("Prompt:\n\n" + a.prompt.strip() + "\n")
    print(f"saved {out}\nprompt recorded in {out}.prompt.md")


if __name__ == "__main__":
    main()
