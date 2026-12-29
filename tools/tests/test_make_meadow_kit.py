"""Tests for tools.make_meadow_kit (the geometry; reading the kit needs its files and Pillow)."""

from __future__ import annotations

import json
import math
import struct

from tools.make_meadow_kit import (
    Plant,
    Surface,
    coarser,
    fewer_cards,
    glb,
    grown,
    meshes,
    parts,
    without_small_parts,
)


def card(x: float, size: float, material: str = "Leaves_NormalTree") -> Surface:
    """Return one square card standing at ``x``."""
    return Surface(
        material,
        [(x, 0.0, 0.0), (x + size, 0.0, 0.0), (x + size, size, 0.0), (x, size, 0.0)],
        [(0.0, 0.0, 1.0)] * 4,
        [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)],
        [0, 1, 2, 0, 2, 3],
    )


def together(*surfaces: Surface) -> Surface:
    """Return several surfaces as one."""
    out = Surface(surfaces[0].material)
    for s in surfaces:
        first = len(out.positions)
        out.positions += s.positions
        out.normals += s.normals
        out.uvs += s.uvs
        out.indices += [first + i for i in s.indices]
    return out


def test_parts_are_joined_by_place_not_by_index() -> None:
    """Two cards sharing an edge are one part even with their own vertices."""
    assert len(parts(together(card(0.0, 1.0), card(1.0, 1.0)))) == 1
    assert len(parts(together(card(0.0, 1.0), card(5.0, 1.0)))) == 2


def test_small_branches_go_and_the_trunk_stays() -> None:
    """Only parts of at least the given size stay, and always the biggest one."""
    bark = together(card(0.0, 4.0), card(10.0, 0.5), card(20.0, 2.0))
    kept = without_small_parts(bark, 1.0)
    assert len(parts(kept)) == 2
    assert max(kept.indices) == len(kept.positions) - 1
    assert len(parts(without_small_parts(bark, 100.0))) == 1


def test_fewer_cards_are_bigger_about_their_centre() -> None:
    """One card in every four stays, grown where it was."""
    crown = together(*(card(10.0 * i, 1.0) for i in range(8)))
    far = fewer_cards(crown, 4, 2.0)
    assert len(far.indices) == 2 * 6
    assert far.positions[0] == (-0.5, -0.5, 0.0)
    assert far.positions[2] == (1.5, 1.5, 0.0)


def test_coarser_joins_near_vertices_and_drops_flat_triangles() -> None:
    """Details below the grid vanish; no triangle is left with two equal corners."""
    rough = coarser(together(card(0.0, 4.0), card(0.0, 0.1)), 1.0)
    assert len(rough.indices) == 6
    for n in rough.normals:
        assert math.isclose(sum(c * c for c in n), 1.0)


def test_only_trees_get_a_far_mesh_and_everything_is_scaled() -> None:
    """The names follow the vegetation types; sizes follow the plant's scale."""
    tree = Plant("oak", "x", 0.5, min_branch=1.0, far=True)
    built = meshes(tree, [card(0.0, 4.0, "Bark"), card(0.0, 2.0)])
    assert list(built) == ["oak", "oak_far"]
    assert built["oak"][0].positions[2] == (2.0, 2.0, 0.0)
    assert list(meshes(Plant("bush", "x", 1.0), [card(0.0, 1.0)])) == ["bush"]


def test_small_plants_lose_the_detail_below_their_grid() -> None:
    """Stems and petals have their own grid; without one nothing changes."""
    detailed = together(card(0.0, 4.0, "Leaves"), card(0.0, 0.1))
    petals = together(card(0.0, 4.0, "Flowers"), card(0.0, 0.1))
    built = meshes(Plant("red", "x", 1.0, grid=1.0), [detailed, petals])["red"]
    assert [len(s.indices) for s in built] == [6, 12]
    built = meshes(Plant("red", "x", 1.0, petal_grid=1.0), [detailed, petals])["red"]
    assert [len(s.indices) for s in built] == [12, 6]


def test_flowers_take_their_own_drawing_and_size() -> None:
    """Only the petals move on the sheet and grow."""
    plant = Plant("red", "x", 1.0, flower_shift=(0.5, 0.0), flower_growth=2.0)
    stem, petals = meshes(plant, [card(0.0, 1.0, "Leaves"), card(0.0, 1.0, "Flowers")])["red"]
    assert stem.uvs[0] == (0.0, 0.0)
    assert petals.uvs[0] == (0.5, 0.0)
    assert petals.positions == grown(card(0.0, 1.0).positions, 2.0)


def test_the_file_is_a_valid_binary_gltf() -> None:
    """Header, chunk sizes, one node per mesh and shared materials."""
    named = {"a": [card(0.0, 1.0)], "b": [card(0.0, 2.0)]}
    data = glb(named, lambda _name: b"png")
    magic, version, size = struct.unpack_from("<4sII", data)
    assert (magic, version, size) == (b"glTF", 2, len(data))
    length = struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20 : 20 + length])
    assert [n["name"] for n in doc["nodes"]] == ["a", "b"]
    assert len(doc["materials"]) == len(doc["images"]) == 1
    assert doc["accessors"][0]["max"] == [1.0, 1.0, 0.0]
    assert doc["buffers"][0]["byteLength"] == len(data) - 20 - length - 8
