"""Build the meadow's plants (``assets/environment/meadow/meadow_kit.glb``) from Quaternius' kit.

The CC0 Stylized Nature MegaKit has fuller models than the first plants, in other sizes. This
puts the chosen ones in one file, one mesh per vegetation type and named after it, so that
``VegetationLook`` can draw them in the old ones' place:

* scaled to the size of the model they replace, so instance scales, collision, shade and fruit
  stay as they are,
* without the small branches that the leaves hide,
* with fewer triangles in grass and flowers, which grow by the hundred,
* with a ``<type>_far`` version of the trees for distant chunks: a coarser trunk and fewer,
  bigger leaf cards,
* with small textures; the grass has none (the look gives its colour).

Needs Pillow (not a project dependency) and the unpacked kit::

    python tools/make_meadow_kit.py path/to/kit/glTF [path/to/meadow_kit.glb]

The geometry helpers are plain Python (tested in ``tools/tests``); only :func:`main` needs Pillow.
"""

from __future__ import annotations

import array
import io
import json
import struct
import sys
from collections.abc import Callable
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TARGET = ROOT / "assets/environment/meadow/meadow_kit.glb"

Vec = tuple[float, ...]

#: glTF component types: array typecode.
COMPONENTS = {5121: "B", 5123: "H", 5125: "I", 5126: "f"}
#: glTF accessor types: numbers per element.
WIDTHS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


@dataclass
class Surface:
    """Triangles of one material: parallel vertex lists and an index list."""

    material: str
    positions: list[Vec] = field(default_factory=list)
    normals: list[Vec] = field(default_factory=list)
    uvs: list[Vec] = field(default_factory=list)
    indices: list[int] = field(default_factory=list)


@dataclass(frozen=True)
class Plant:
    """One vegetation type of the meadow and the kit's model that draws it."""

    #: Vegetation type id (the mesh's name).
    name: str
    #: Model of the kit.
    source: str
    #: Size of the replaced model over the kit's.
    scale: float
    #: Shift of the flowers' texture coordinates, to another flower of the sheet.
    flower_shift: tuple[float, float] = (0.0, 0.0)
    #: How much bigger its petals get about their centre, to be seen from the fox's height.
    flower_growth: float = 1.0
    #: Branches shorter than this (m, in the kit's size) are left out.
    min_branch: float = 0.0
    #: Grid its vertices snap to (m, in the kit's size; 0 = as they are), for small plants that
    #: grow by the hundred: stems and blades, and petals.
    grid: float = 0.0
    petal_grid: float = 0.0
    #: Whether it also gets a far version.
    far: bool = False


PLANTS = (
    Plant("tree_oak", "CommonTree_1", 0.176, min_branch=1.0, far=True),
    Plant("tree_default", "CommonTree_3", 0.18, min_branch=1.0, far=True),
    Plant("berry_bush", "Bush_Common", 0.625),
    Plant("grass", "Grass_Wispy_Short", 0.35, grid=0.08),
    Plant("grass_large", "Grass_Common_Short", 0.31),
    Plant("plant_bushSmall", "Bush_Common", 0.2),
    Plant("rock_smallA", "Rock_Medium_2", 0.15),
    Plant("flower_yellowA", "Flower_4_Single", 0.123, grid=0.08, petal_grid=0.2),
    Plant(
        "flower_redA",
        "Flower_3_Single",
        0.137,
        flower_shift=(-0.31, 0.24),
        flower_growth=1.7,
        grid=0.12,
    ),
    Plant(
        "flower_purpleA",
        "Flower_3_Single",
        0.137,
        flower_shift=(0.25, -0.3),
        flower_growth=1.7,
        grid=0.12,
    ),
)

#: Texture of each material and its size in the game; the others are drawn plain.
TEXTURES = {
    "Bark_NormalTree": ("Bark_NormalTree.png", 512),
    "Leaves_NormalTree": ("Leaves_NormalTree_C.png", 512),
    "Leaves_TwistedTree": ("Leaves_TwistedTree_C.png", 512),
    "Leaves": ("Leaves.png", 1024),
    "Flowers": ("Flowers.png", 512),
    "Rocks": ("Rocks_Diffuse.png", 512),
}

#: Far trees: grid the trunk's vertices snap to (m, in the kit's size), one leaf card kept in
#: every so many, and how much bigger it gets.
FAR_GRID = 0.45
FAR_CARD_STEP = 4
FAR_CARD_GROWTH = 1.7


def parts(surface: Surface) -> list[list[int]]:
    """Return the triangles (their first index) of each connected part, biggest part first.

    Vertices at the same place count as one, so a texture seam does not split a part.
    """
    place: dict[Vec, int] = {}
    weld = [
        place.setdefault(tuple(round(c, 4) for c in p), i) for i, p in enumerate(surface.positions)
    ]
    parent = list(range(len(weld)))

    def root(i: int) -> int:
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for t in range(0, len(surface.indices), 3):
        a, b, c = (root(weld[i]) for i in surface.indices[t : t + 3])
        parent[b] = a
        parent[root(c)] = a
    found: dict[int, list[int]] = {}
    for t in range(0, len(surface.indices), 3):
        found.setdefault(root(weld[surface.indices[t]]), []).append(t)
    return sorted(found.values(), key=len, reverse=True)


def pick(surface: Surface, triangles: list[int]) -> Surface:
    """Return only some triangles (given by their first index), without unused vertices."""
    out = Surface(surface.material)
    new: dict[int, int] = {}
    for t in triangles:
        for i in surface.indices[t : t + 3]:
            if i not in new:
                new[i] = len(out.positions)
                out.positions.append(surface.positions[i])
                out.normals.append(surface.normals[i])
                out.uvs.append(surface.uvs[i])
            out.indices.append(new[i])
    return out


def extent(surface: Surface, triangles: list[int]) -> float:
    """Return the longest side of the box around some triangles."""
    points = [surface.positions[i] for t in triangles for i in surface.indices[t : t + 3]]
    return max(max(p[k] for p in points) - min(p[k] for p in points) for k in range(3))


def without_small_parts(surface: Surface, smallest: float) -> Surface:
    """Return the surface without the parts shorter than ``smallest``; the biggest stays."""
    found = parts(surface)
    kept = [p for n, p in enumerate(found) if n == 0 or extent(surface, p) >= smallest]
    return pick(surface, [t for p in kept for t in p])


def coarser(surface: Surface, grid: float) -> Surface:
    """Return a rougher surface: vertices in one cell of the grid become one, at their mean."""
    cells: dict[Vec, list[int]] = {}
    for i, p in enumerate(surface.positions):
        cells.setdefault(tuple(round(c / grid) for c in p), []).append(i)
    out = Surface(surface.material)
    new = [0] * len(surface.positions)
    for members in cells.values():
        for i in members:
            new[i] = len(out.positions)
        mean = [sum(surface.positions[i][k] for i in members) / len(members) for k in range(3)]
        normal = [sum(surface.normals[i][k] for i in members) for k in range(3)]
        length = sum(c * c for c in normal) ** 0.5
        out.positions.append(tuple(mean))
        # Opposite sides of a thin branch cancel out: keep one of them.
        out.normals.append(
            tuple(c / length for c in normal) if length > 1e-6 else surface.normals[members[0]]
        )
        out.uvs.append(surface.uvs[members[0]])
    seen: set[tuple[int, ...]] = set()
    for t in range(0, len(surface.indices), 3):
        triangle = [new[i] for i in surface.indices[t : t + 3]]
        key = tuple(sorted(triangle))
        if len(set(triangle)) == 3 and key not in seen:
            seen.add(key)
            out.indices.extend(triangle)
    return out


def fewer_cards(surface: Surface, step: int, growth: float) -> Surface:
    """Return one leaf card in every ``step``, each ``growth`` times bigger about its centre."""
    out = Surface(surface.material)
    # In the file's order, which walks over the whole crown.
    for card in sorted(parts(surface), key=lambda p: p[0])[::step]:
        one = pick(surface, card)
        first = len(out.positions)
        out.positions += grown(one.positions, growth)
        out.normals += one.normals
        out.uvs += one.uvs
        out.indices += [first + i for i in one.indices]
    return out


def lighter(surface: Surface, plant: Plant) -> Surface:
    """Return the surface with the detail the plant asks for."""
    grid = plant.petal_grid if surface.material == "Flowers" else plant.grid
    return coarser(surface, grid) if grid > 0.0 else surface


def far_version(surface: Surface) -> Surface:
    """Return a tree's surface as seen from afar."""
    if surface.material.startswith("Leaves"):
        return fewer_cards(surface, FAR_CARD_STEP, FAR_CARD_GROWTH)
    return coarser(surface, FAR_GRID)


def grown(points: list[Vec], growth: float) -> list[Vec]:
    """Return the points ``growth`` times as far from their centre."""
    centre = [sum(p[k] for p in points) / len(points) for k in range(3)]
    return [tuple(centre[k] + (p[k] - centre[k]) * growth for k in range(3)) for p in points]


def moved(surface: Surface, plant: Plant) -> Surface:
    """Return the surface in the game's size, with the plant's own flowers."""
    positions, uvs = surface.positions, surface.uvs
    if surface.material == "Flowers":
        positions = grown(positions, plant.flower_growth)
        uvs = [(u + plant.flower_shift[0], v + plant.flower_shift[1]) for u, v in uvs]
    return Surface(
        surface.material,
        [tuple(c * plant.scale for c in p) for p in positions],
        surface.normals,
        uvs,
        surface.indices,
    )


def meshes(plant: Plant, source: list[Surface]) -> dict[str, list[Surface]]:
    """Return the plant's meshes by name: itself and, for a tree, its far version."""
    near = [
        without_small_parts(s, plant.min_branch) if s.material.startswith("Bark") else s
        for s in source
    ]
    out = {plant.name: [moved(lighter(s, plant), plant) for s in near]}
    if plant.far:
        out[plant.name + "_far"] = [moved(far_version(s), plant) for s in near]
    return out


def read_model(path: Path) -> list[Surface]:
    """Read the single mesh of a ``.gltf`` file with its ``.bin`` next to it."""
    doc = json.loads(path.read_text())
    blob = (path.parent / doc["buffers"][0]["uri"]).read_bytes()

    def read(index: int) -> list[Vec]:
        accessor = doc["accessors"][index]
        view = doc["bufferViews"][accessor["bufferView"]]
        width = WIDTHS[accessor["type"]]
        numbers = array.array(COMPONENTS[accessor["componentType"]])
        start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        numbers.frombytes(blob[start : start + accessor["count"] * width * numbers.itemsize])
        return [tuple(numbers[i : i + width]) for i in range(0, len(numbers), width)]

    out = []
    for primitive in doc["meshes"][0]["primitives"]:
        attributes = primitive["attributes"]
        out.append(
            Surface(
                doc["materials"][primitive["material"]]["name"],
                read(attributes["POSITION"]),
                read(attributes["NORMAL"]),
                read(attributes["TEXCOORD_0"]),
                [i[0] for i in read(primitive["indices"])],
            )
        )
    return out


def glb(named: dict[str, list[Surface]], texture: Callable[[str], bytes | None]) -> bytes:
    """Return a binary glTF file with one node per mesh; ``texture`` gives a material's PNG."""
    blob = bytearray()
    doc: dict = {"asset": {"version": "2.0", "generator": "tools/make_meadow_kit.py"}, "scene": 0}
    for key in ("scenes", "nodes", "meshes", "materials", "accessors", "bufferViews"):
        doc[key] = []
    materials: dict[str, int] = {}

    def view(data: bytes) -> int:
        blob.extend(b"\0" * (-len(blob) % 4))
        doc["bufferViews"].append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data)})
        blob.extend(data)
        return len(doc["bufferViews"]) - 1

    def accessor(values: list[Vec], kind: str) -> int:
        flat = array.array("f", [c for v in values for c in v])
        entry = {"bufferView": view(flat.tobytes()), "componentType": 5126, "type": kind}
        entry["count"] = len(values)
        if kind == "VEC3":
            entry["min"] = [min(v[k] for v in values) for k in range(3)]
            entry["max"] = [max(v[k] for v in values) for k in range(3)]
        doc["accessors"].append(entry)
        return len(doc["accessors"]) - 1

    def material(name: str) -> int:
        if name in materials:
            return materials[name]
        look: dict = {"metallicFactor": 0}
        png = texture(name)
        if png is not None:
            image = {"name": name, "mimeType": "image/png", "bufferView": view(png)}
            doc.setdefault("images", []).append(image)
            doc.setdefault("textures", []).append({"source": len(doc["images"]) - 1})
            look["baseColorTexture"] = {"index": len(doc["textures"]) - 1}
        doc["materials"].append({"name": name, "doubleSided": True, "pbrMetallicRoughness": look})
        materials[name] = len(doc["materials"]) - 1
        return materials[name]

    for name, surfaces in named.items():
        primitives = []
        for s in surfaces:
            attributes = {
                "POSITION": accessor(s.positions, "VEC3"),
                "NORMAL": accessor(s.normals, "VEC3"),
                "TEXCOORD_0": accessor(s.uvs, "VEC2"),
            }
            data = array.array("I", s.indices)
            entry = {"bufferView": view(data.tobytes()), "componentType": 5125, "type": "SCALAR"}
            doc["accessors"].append(entry | {"count": len(data)})
            indices = len(doc["accessors"]) - 1
            primitives.append(
                {"attributes": attributes, "indices": indices, "material": material(s.material)}
            )
        doc["meshes"].append({"name": name, "primitives": primitives})
        doc["nodes"].append({"name": name, "mesh": len(doc["meshes"]) - 1})
    doc["scenes"].append({"nodes": list(range(len(doc["nodes"])))})
    blob.extend(b"\0" * (-len(blob) % 4))
    doc["buffers"] = [{"byteLength": len(blob)}]
    text = json.dumps(doc, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    size = 12 + 8 + len(text) + 8 + len(blob)
    return (
        struct.pack("<4sII", b"glTF", 2, size)
        + struct.pack("<I4s", len(text), b"JSON")
        + text
        + struct.pack("<I4s", len(blob), b"BIN\0")
        + bytes(blob)
    )


def main(argv: list[str]) -> int:
    """Read the kit's models, build the meadow's meshes and write the ``.glb``."""
    from PIL import Image  # only here: not needed by the helpers

    kit = Path(argv[1])
    target = Path(argv[2]) if len(argv) > 2 else TARGET

    def texture(material: str) -> bytes | None:
        if material not in TEXTURES:
            return None
        name, size = TEXTURES[material]
        picture = Image.open(kit / name)
        picture = picture.convert("RGB" if material.startswith(("Bark", "Rocks")) else "RGBA")
        out = io.BytesIO()
        picture.resize((size, size), Image.Resampling.LANCZOS).save(out, "PNG", optimize=True)
        return out.getvalue()

    named: dict[str, list[Surface]] = {}
    for plant in PLANTS:
        named |= meshes(plant, read_model(kit / f"{plant.source}.gltf"))
    for name, surfaces in named.items():
        print(name, {s.material: len(s.indices) // 3 for s in surfaces})
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(glb(named, texture))
    print(f"wrote {target} ({target.stat().st_size / 1e6:.1f} MB)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
