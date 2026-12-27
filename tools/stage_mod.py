"""Stage only VSML inputs and documentation in a fresh distribution tree."""

import json
from pathlib import Path
import shutil
import sys


PATTERNS = (
    "global_patches.json", "codes/*.gml", "objects/*.json",
    "fonts/**/*.png", "fonts/glyphs_*.csv", "sprites/**/*.png",
    "audios/*.[oO][gG][gG]", "audios/*.[wW][aA][vV]", "excel/*.xlsx",
    "raw/**/*", "README.md", "Plan.md", "Update.md", "docs/**/*", "documents/**/*",
)

SHADER_FILES = (
    "Type.txt", "VertexShaderAttributes.txt",
    *(f"{api}_{stage}.txt" for api in ("GLSL_ES", "GLSL", "HLSL9")
      for stage in ("Fragment", "Vertex")),
    *(f"{api}_{stage}Data.bin" for api in ("HLSL11", "PSSL", "Cg_PSVita", "Cg_PS3")
      for stage in ("Vertex", "Pixel")),
)


def stage(source: Path, target: Path) -> None:
    # Overlay copies can leave deleted scripts in a later VSML import batch.
    if target.exists() and (not target.is_dir() or any(target.iterdir())):
        sys.exit(f"stage_mod: use a new or empty output directory: {target}")
    files = set()
    for pattern in (*PATTERNS, *(f"shaders/*/{name}" for name in SHADER_FILES)):
        for path in source.glob(pattern):
            relative = path.relative_to(source)
            if path.is_file() and not any(part.startswith(".") for part in relative.parts):
                files.add(relative)

    # ExternalFile can name any file below codepatches/, not just *.gml.
    for name in ("codepatches.json", "codepatches.final.json"):
        manifest = source / name
        if not manifest.is_file():
            continue
        files.add(Path(name))
        for patch in json.loads(manifest.read_text(encoding="utf-8-sig")):
            external = patch.get("ExternalFile")
            if external:
                path = Path(external.replace("\\", "/"))
                if path.is_absolute() or ".." in path.parts:
                    sys.exit(f"dist_build: invalid ExternalFile in {manifest}: {external}")
                files.add(Path("codepatches") / path)

    for relative in sorted(files):
        src = source / relative
        if not src.is_file() or not src.resolve().is_relative_to(source):
            sys.exit(f"dist_build: missing or out-of-tree input: {src}")
        dst = target / relative
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, dst)


if __name__ == "__main__":
    stage(Path(sys.argv[1]).resolve(), Path(sys.argv[2]))
