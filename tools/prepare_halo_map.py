"""Prepare the supplied GLB for Godot and Web export. Requires Pillow."""
import argparse
import io
import json
import struct
from pathlib import Path

from PIL import Image


def prepare(source: Path, target: Path, max_size: int) -> None:
    with source.open("rb") as stream:
        magic, version, _ = struct.unpack("<4sII", stream.read(12))
        if magic != b"glTF" or version != 2:
            raise ValueError("Expected a glTF 2.0 binary")
        length, kind = struct.unpack("<II", stream.read(8))
        if kind != 0x4E4F534A:
            raise ValueError("Missing JSON chunk")
        document = json.loads(stream.read(length))
        length, kind = struct.unpack("<II", stream.read(8))
        if kind != 0x004E4942:
            raise ValueError("Missing binary chunk")
        binary = stream.read(length)
    image_views = {image["bufferView"]: image for image in document.get("images", []) if "bufferView" in image}
    output = bytearray()
    for index, view in enumerate(document["bufferViews"]):
        if view.get("buffer", 0) != 0:
            raise ValueError("Only a single embedded buffer is supported")
        start = view.get("byteOffset", 0)
        data = binary[start:start + view["byteLength"]]
        if index in image_views:
            with Image.open(io.BytesIO(data)) as image:
                if max(image.size) > max_size:
                    image.thumbnail((max_size, max_size), Image.Resampling.LANCZOS)
                    result = io.BytesIO()
                    format_name = "JPEG" if image_views[index].get("mimeType") == "image/jpeg" else "PNG"
                    image.save(result, format=format_name, **({"quality": 90} if format_name == "JPEG" else {}))
                    data = result.getvalue()
        output.extend(b"\0" * (-len(output) % 4))
        view["byteOffset"] = len(output)
        view["byteLength"] = len(data)
        output.extend(data)
    document["buffers"][0]["byteLength"] = len(output)
    encoded = json.dumps(document, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    encoded += b" " * (-len(encoded) % 4)
    output.extend(b"\0" * (-len(output) % 4))
    target.parent.mkdir(parents=True, exist_ok=True)
    with target.open("wb") as stream:
        stream.write(struct.pack("<4sII", b"glTF", 2, 12 + 8 + len(encoded) + 8 + len(output)))
        stream.write(struct.pack("<II", len(encoded), 0x4E4F534A))
        stream.write(encoded)
        stream.write(struct.pack("<II", len(output), 0x004E4942))
        stream.write(output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("target", type=Path)
    parser.add_argument("--max-size", type=int, default=1024)
    args = parser.parse_args()
    prepare(args.source, args.target, args.max_size)
