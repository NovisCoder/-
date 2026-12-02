"""Convert the checked Higgsfield results to the Godot art sizes."""

import argparse
import json
from pathlib import Path
from PIL import Image, ImageOps


ZONES = {"playground", "mall", "amusement", "theme", "cafe"}
SHEETS = {"props", "ui", "effects"}


def trim(image, limit):
    image = image.convert("RGBA")
    alpha = image.getchannel("A")
    shape = alpha.point(lambda value: 255 if value > 32 else 0).getbbox()
    if shape is None:
        raise ValueError("Empty asset")
    image = image.crop(shape)
    image.thumbnail((limit, limit), Image.LANCZOS)
    return image


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("results", type=Path)
    parser.add_argument("originals", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    manifest = json.loads(args.results.read_text(encoding="utf-8"))
    jobs = {j["index"]: j for j in manifest["states"] if j["status"] == "completed"}
    assets = {}
    for definition in manifest["definitions"]:
        key = definition["key"]
        job = jobs.get(definition["index"])
        source = args.originals / f"{key}.png"
        if not job or not source.is_file():
            continue
        with Image.open(source) as image:
            if key in ZONES:
                target = args.output / f"{key}.jpg"
                framed = ImageOps.fit(image.convert("RGB"), (3840, 2160), Image.LANCZOS)
                framed.save(target, quality=90, optimize=True)
            elif key in SHEETS:
                half_width, half_height = image.width // 2, image.height // 2
                for i in range(4):
                    x, y = (i % 2) * half_width, (i // 2) * half_height
                    cell = image.crop((x, y, x + half_width, y + half_height))
                    trim(cell, 384).save(args.output / f"{key}_{i}.png", optimize=True)
            elif key.endswith("_portrait"):
                if image.convert("RGBA").getchannel("A").getextrema()[0] != 0:
                    raise ValueError(f"{key} has no transparent pixels")
                image.thumbnail((1024, 1024), Image.LANCZOS)
                image.save(args.output / f"{key}.png", optimize=True)
            else:
                if image.convert("RGBA").getchannel("A").getextrema()[0] != 0:
                    raise ValueError(f"{key} has no transparent pixels")
                trim(image, 384).save(args.output / f"{key}.png", optimize=True)
        assets[key] = {"generation_id": job["job_id"], "reference_ids": definition["refs"]}
    (args.output / "higgsfield_sources.json").write_text(
        json.dumps(assets, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    print(f"Converted {len(assets)} generated images")


if __name__ == "__main__":
    main()
