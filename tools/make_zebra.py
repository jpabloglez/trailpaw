"""Build the zebra model (``assets/animals/zebra/zebra.glb``) from the CC0 Quaternius horse.

The zebra keeps the horse's rig and animation clips (so it walks, gallops and grazes like one),
with its own coat and a slightly stockier shape:

* stripes across the neck and body that turn level down the legs, as a small texture: every
  vertex gets a UV whose ``u`` counts stripes and whose ``v`` is how much of them is black, so
  the edges are crisp up close and fade to grey far away (mipmaps) instead of flickering,
* a black muzzle, hooves and tail tip, a white belly and a striped mane.

Plain Python, no Blender needed::

    python -m tools.make_zebra [path/to/horse.glb] [path/to/zebra.glb]
"""

from __future__ import annotations

import json
import math
import struct
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "assets/animals/horse/horse.glb"
TARGET = ROOT / "assets/animals/zebra/zebra.glb"

Vec = tuple[float, float, float]

#: Rig space of the horse: X sideways, -Y forward, Z up (metres / ~45).
#: Stripes per rig unit along the body, and down the legs.
BODY_STRIPES = 300.0
LEG_STRIPES = 420.0
#: Height where the stripes start to turn level: at the shoulder and at the rump.
SHOULDER_TURN = 0.0225
RUMP_TURN = 0.0300
#: How gradually they turn (rig units).
TURN_SOFTNESS = 0.0025
#: Middle of the front and hind legs (Y), and where the body changes from one to the other.
FRONT_LEG = -0.0145
HIND_LEG = 0.0150
#: The neck: in front of this Y and above this Z the stripes lean back with it.
NECK_Y = -0.0150
NECK_Z = 0.0330
NECK_LEAN = 0.75
#: Share of black in the coat, and in the solid parts.
COAT_BLACK = 0.48
ALL_BLACK = 1.0
ALL_WHITE = 0.0
#: Coat colours (sRGB).
WHITE = (232, 226, 214)
BLACK = (30, 27, 26)
#: Side of the square stripe texture (pixels): one stripe cycle across, black share down.
TEXTURE_SIDE = 64
#: The horse's materials that become the striped coat, the mane, and solid black.
COAT = ("Main", "Main_Dark", "Main_Light")
MANE = ("Hair",)
SOLID = ("Muzzle", "Hooves")


def smooth(low: float, high: float, value: float) -> float:
    """Return 0 below ``low``, 1 above ``high`` and an S-curve between them."""
    t = min(1.0, max(0.0, (value - low) / (high - low)))
    return t * t * (3.0 - 2.0 * t)


def soft_below(value: float, limit: float, softness: float) -> float:
    """Return how far ``value`` is below ``limit`` (positive), easing in around it."""
    x = (limit - value) / softness
    return softness * (x if x > 30.0 else math.log1p(math.exp(x)))


def stripe_phase(point: Vec) -> float:
    """Return how many stripes lie before ``point``: across the body, level on the legs."""
    _, y, z = point
    rump = smooth(-0.002, 0.012, y)
    turn = SHOULDER_TURN + (RUMP_TURN - SHOULDER_TURN) * rump
    leg = HIND_LEG if y > 0.0 else FRONT_LEG
    across = smooth(turn - 0.010, turn + 0.002, z)
    along = leg + (y - leg) * across
    neck = smooth(0.0, 0.010, NECK_Y - y) * max(0.0, z - NECK_Z)
    return BODY_STRIPES * (along - NECK_LEAN * neck) + LEG_STRIPES * soft_below(
        z, turn, TURN_SOFTNESS
    ) * (1.0 if y > 0.0 else -1.0)


def black_share(point: Vec, material: str) -> float:
    """Return how much of the stripes is black at ``point`` for one of the horse's materials."""
    x, y, z = point
    if material in SOLID:
        return ALL_BLACK
    if material in MANE:  # striped mane, black tail
        return ALL_BLACK if y > 0.0 else COAT_BLACK + 0.1
    between_legs = smooth(-0.012, -0.008, y) * (1.0 - smooth(0.008, 0.012, y))
    belly = between_legs * (1.0 - smooth(0.0215, 0.0265, z))
    nose = smooth(0.0305, 0.0325, -y)
    share = COAT_BLACK * (1.0 - belly)
    return share + (ALL_BLACK - share) * nose


def shaped(point: Vec) -> Vec:
    """Return a vertex of the horse moved to the zebra's shape: a rounder trunk."""
    x, y, z = point
    trunk = smooth(0.020, 0.026, z) * smooth(-0.020, -0.014, y)
    x *= 1.0 + 0.12 * trunk
    return (x, y, z)


def stripe_texture(side: int = TEXTURE_SIDE) -> list[list[tuple[int, int, int]]]:
    """Return the texture's rows: one stripe across, from all white (top) to all black."""
    rows = []
    for row in range(side):
        share = row / (side - 1)
        line = []
        for column in range(side):
            away = abs((column + 0.5) / side - 0.5)  # from the middle of the black stripe
            black = min(1.0, max(0.0, (share * 0.5 - away) * side + 0.5))
            if row == 0:
                black = 0.0
            line.append(
                tuple(round(w + (b - w) * black) for w, b in zip(WHITE, BLACK, strict=True))
            )
        rows.append(line)
    return rows


def png(rows: list[list[tuple[int, int, int]]]) -> bytes:
    """Return ``rows`` of RGB pixels as a PNG file."""

    def chunk(kind: bytes, data: bytes) -> bytes:
        check = zlib.crc32(kind + data)
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", check)

    raw = b"".join(b"\0" + bytes(c for pixel in row for c in pixel) for row in rows)
    header = struct.pack(">IIBBBBB", len(rows[0]), len(rows), 8, 2, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", header)
        + chunk(b"IDAT", zlib.compress(raw, 9))
        + chunk(b"IEND", b"")
    )


def read_glb(data: bytes) -> tuple[dict, bytearray]:
    """Return the JSON document and the binary buffer of a ``.glb`` file."""
    length = struct.unpack_from("<I", data, 12)[0]
    return json.loads(data[20 : 20 + length]), bytearray(data[28 + length :])


def write_glb(document: dict, binary: bytearray) -> bytes:
    """Return a ``.glb`` file from its JSON document and binary buffer."""
    binary = binary + bytes(-len(binary) % 4)
    document["buffers"] = [{"byteLength": len(binary)}]
    text = json.dumps(document, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    total = 28 + len(text) + len(binary)
    return (
        struct.pack("<4sII", b"glTF", 2, total)
        + struct.pack("<I4s", len(text), b"JSON")
        + text
        + struct.pack("<I4s", len(binary), b"BIN\0")
        + bytes(binary)
    )


def repainted(source: bytes) -> bytes:
    """Return the horse ``.glb`` in ``source`` as a zebra."""
    document, binary = read_glb(source)

    def append(data: bytes) -> int:
        binary.extend(bytes(-len(binary) % 4))
        document["bufferViews"].append(
            {"buffer": 0, "byteOffset": len(binary), "byteLength": len(data)}
        )
        binary.extend(data)
        return len(document["bufferViews"]) - 1

    names = [material["name"] for material in document["materials"]]
    coat = len(names)
    image = append(png(stripe_texture()))
    document["images"] = [{"name": "stripes", "mimeType": "image/png", "bufferView": image}]
    document["samplers"] = [{"magFilter": 9729, "minFilter": 9987, "wrapS": 10497, "wrapT": 10497}]
    document["textures"] = [{"source": 0, "sampler": 0}]
    document["materials"].append(
        {
            "name": "Stripes",
            "pbrMetallicRoughness": {
                "baseColorTexture": {"index": 0},
                "metallicFactor": 0.0,
                "roughnessFactor": 0.85,
            },
        }
    )
    for mesh in document["meshes"]:
        mesh["name"] = "Zebra"
        for primitive in mesh["primitives"]:
            material = names[primitive["material"]]
            if material not in COAT + MANE + SOLID:
                continue  # the eyes
            accessor = document["accessors"][primitive["attributes"]["POSITION"]]
            view = document["bufferViews"][accessor["bufferView"]]
            start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
            uvs = bytearray()
            points = []
            for i in range(accessor["count"]):
                point = struct.unpack_from("<3f", binary, start + i * 12)
                half = 0.5 / TEXTURE_SIDE
                share = min(1.0 - half, max(half, black_share(point, material)))
                solid = share == 1.0 - half  # the middle of a stripe: no edges to show
                uvs += struct.pack("<2f", 0.5 if solid else stripe_phase(point), share)
                point = shaped(point)
                points.append(point)
                struct.pack_into("<3f", binary, start + i * 12, *point)
            accessor["min"] = [min(p[axis] for p in points) for axis in range(3)]
            accessor["max"] = [max(p[axis] for p in points) for axis in range(3)]
            document["accessors"].append(
                {
                    "componentType": 5126,
                    "type": "VEC2",
                    "count": accessor["count"],
                    "bufferView": append(bytes(uvs)),
                }
            )
            primitive["attributes"]["TEXCOORD_0"] = len(document["accessors"]) - 1
            primitive["material"] = coat
    return write_glb(document, binary)


def main(source: Path = SOURCE, target: Path = TARGET) -> None:
    """Build the zebra from ``source`` and write it to ``target``."""
    target.write_bytes(repainted(source.read_bytes()))


if __name__ == "__main__":
    main(*(Path(arg) for arg in sys.argv[1:3]))
