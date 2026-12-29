"""Tests for tools.make_critters: one closed skin, lighter meshes and how the limbs move."""

from __future__ import annotations

from collections import Counter
from dataclasses import replace

import pytest

from tools import make_critters as critters
from tools.make_critters import Limb, Mesh, Part


@pytest.fixture(scope="module")
def rabbit() -> tuple[Mesh, Mesh]:
    """Return a rabbit's meshes, built coarser to be quick."""
    return critters.build(replace(critters.rabbit(), cell=0.013, triangles=(900, 380)))


def _open_edges(triangles: list[critters.Triangle]) -> int:
    edges = Counter((t[i], t[(i + 1) % 3]) for t in triangles for i in range(3))
    return sum(1 for (a, b), n in edges.items() if n != 1 or edges[(b, a)] != 1)


def test_parts_blend_into_one_skin() -> None:
    """Between two parts that almost touch, the blended skin is closer than either part."""
    grey = (0.5, 0.5, 0.5)
    left = Part((-0.05, 0, 0), (-0.05, 0.01, 0), 0.045, 0.045, grey, 0.03)
    right = Part((0.05, 0, 0), (0.05, 0.01, 0), 0.045, 0.045, grey, 0.03)
    middle = (0.0, 0.0, 0.0)
    assert critters.distance(left, middle) > 0.0
    assert critters.skin([left, right], middle) < 0.0


def test_a_lighter_mesh_stays_closed_and_faces_outwards() -> None:
    """Collapsing edges leaves no holes, reaches the count and turns no triangle inside out."""
    ball = [Part((0, 0.1, 0), (0, 0.12, 0), 0.05, 0.05, (1, 1, 1))]
    points, faces = critters.surface_net(ball, 0.012)
    assert _open_edges(faces) == 0
    points, light = critters.lighter(points, faces, 100, lambda p: critters.onto_skin(ball, p))
    assert _open_edges(light) == 0
    assert len(light) <= 100
    for triangle in light:
        middle = tuple(sum(points[c][i] for c in triangle) / 3 for i in range(3))
        out = critters.outward(ball, middle)
        assert critters._dot(critters.face_normal(points, triangle), out) > 0.0


def test_the_rabbit_stands_on_its_origin(rabbit: tuple[Mesh, Mesh]) -> None:
    """Both meshes stand on the ground, are as tall as a rabbit and look the same size."""
    for mesh in rabbit:
        heights = [v[0][1] for v in mesh.vertices]
        assert min(heights) == pytest.approx(0.0, abs=0.004)
        assert max(heights) == pytest.approx(0.325, abs=0.02)
    assert len(rabbit[1].triangles) < 450


def test_limbs_follow_their_joints(rabbit: tuple[Mesh, Mesh]) -> None:
    """Feet and ear tips move with their limb, the back stays with the body, eyes with the head."""
    vertices = rabbit[0].vertices
    lowest = [v for v in vertices if v[0][1] < 0.01]
    assert {v[4][0] for v in lowest} == {float(Limb.FORE), float(Limb.HIND)}
    assert all(v[4][1] > 0.6 for v in lowest)
    top = max(vertices, key=lambda v: v[0][1])
    assert top[4] == (float(Limb.EAR), 1.0)
    assert top[2][3] == pytest.approx(0.0)  # and the ears with the head
    behind = max(vertices, key=lambda v: v[0][2])
    assert behind[4][0] == float(Limb.BODY)
    assert behind[2][3] == pytest.approx(1.0)


def test_every_animal_describes_its_joints() -> None:
    """Every limb used by an animal's parts has a joint, and both sides are built."""
    for make in critters.ANIMALS.values():
        animal = make()
        used = {part.limb for part in animal.parts} - {Limb.BODY}
        assert used == set(animal.joints)
        mirrored = sum(1 for part in animal.parts if part.mirrored)
        assert len(critters.both_sides(animal.parts)) == len(animal.parts) + mirrored
