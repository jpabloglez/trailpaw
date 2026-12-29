"""Tests for tools.make_critters: one closed skin, lighter meshes and how the limbs move."""

from __future__ import annotations

from collections import Counter
from dataclasses import replace

import pytest

from tools import make_critters as critters
from tools.bird_shapes import BIRDS, songbird
from tools.critter_shapes import ANIMALS, GLINT, Ball, Fin, Limb, Part, hedgehog, rabbit
from tools.make_critters import Mesh
from tools.small_shapes import SMALL


@pytest.fixture(scope="module")
def built() -> tuple[Mesh, Mesh]:
    """Return a rabbit's meshes, built coarser to be quick."""
    return critters.build(replace(rabbit(), cell=0.013, triangles=(900, 380)))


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


def test_the_rabbit_stands_on_its_origin(built: tuple[Mesh, Mesh]) -> None:
    """Both meshes stand on the ground, are as tall as a rabbit and look the same size."""
    for mesh in built:
        heights = [v[0][1] for v in mesh.vertices]
        assert min(heights) == pytest.approx(0.0, abs=0.004)
        assert max(heights) == pytest.approx(0.325, abs=0.02)
    assert len(built[1].triangles) < 450


def test_limbs_follow_their_joints(built: tuple[Mesh, Mesh]) -> None:
    """Feet and ear tips move with their limb, the back stays with the body, eyes with the head."""
    vertices = built[0].vertices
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
    for make in (ANIMALS | BIRDS | SMALL).values():
        animal = make()
        used = {part.limb for part in [*animal.parts, *animal.sticks]} - {Limb.BODY}
        used |= {Limb.WING} if animal.wing else set()
        used |= {fin.limb for fin in animal.fins} - {Limb.BODY}
        assert used == set(animal.joints)
        mirrored = sum(1 for part in animal.parts if part.mirrored)
        assert len(critters.both_sides(animal.parts)) == len(animal.parts) + mirrored


def test_eyes_sit_on_the_skin_with_a_glint() -> None:
    """A ball on the skin is sunk a third into it, and an eye's glint is nearer the viewer."""
    head = [Part((0, 0.1, 0), (0, 0.12, 0), 0.05, 0.05, (1, 1, 1))]
    eye, glint = critters.placed(
        Ball((0.06, 0.12, 0), 0.01, (0, 0, 0), on_skin=True, eye=True), head
    )
    assert critters.skin(head, eye.centre) == pytest.approx(0.003, abs=5e-4)
    assert glint.colour == GLINT
    assert critters.skin(head, glint.centre) > critters.skin(head, eye.centre)


def test_spines_stand_out_of_the_back_only() -> None:
    """Every spine is rooted on the skin, ends outside it and leaves face and belly free."""
    animal = hedgehog()
    parts = critters.both_sides(animal.parts)
    mesh = Mesh([], [])
    critters.add_spines(mesh, animal.spines, parts, 6)
    assert len(mesh.triangles) >= 60
    for position, _, _, _, (limb, height) in mesh.vertices:
        assert limb == float(Limb.SPINE)
        out = critters.skin(parts, position)
        if height > 0.0:
            assert out > 0.008
        else:
            assert abs(out) < 0.006
            assert position[1] > animal.spines.lowest - 0.012


def test_a_bird_has_two_sided_wings_and_takes_its_flocks_colour() -> None:
    """Wings are alike on both sides and show from above and below; belly and eyes keep theirs."""
    near, far = critters.build(replace(songbird(), cell=0.008, triangles=(400, 150)))
    for mesh in (near, far):
        wing = [v for v in mesh.vertices if v[4][0] == float(Limb.WING)]
        assert min(v[0][0] for v in wing) == pytest.approx(-max(v[0][0] for v in wing))
        assert max(v[4][1] for v in wing) == pytest.approx(1.0)
        assert sum(v[1][1] > 0 for v in wing) == sum(v[1][1] < 0 for v in wing) == len(wing) // 2
        for a, b, c in mesh.triangles:
            corners = [mesh.vertices[i] for i in (a, b, c)]
            if corners[0][4][0] == float(Limb.WING):
                facing = critters.face_normal([v[0] for v in corners], (0, 1, 2))
                assert critters._dot(facing, corners[0][1]) > 0.0
    body = [v for v in near.vertices if v[4][0] == float(Limb.BODY)]
    assert max(body, key=lambda v: v[0][1])[4][1] > 0.9  # the crown is tinted
    assert min(v[4][1] for v in body) == pytest.approx(0.0, abs=0.05)


def test_a_fin_shows_from_both_sides_and_has_a_border() -> None:
    """A mirrored wing has two faces a side, its border's colour outside and grows along X."""
    outline = [(0.01, 0, -0.02), (0.05, 0, -0.02), (0.05, 0, 0.02), (0.01, 0, 0.02)]
    red, black = (1.0, 0.0, 0.0), (0.0, 0.0, 0.0)
    fin = Fin((0, 0, 0), outline, red, black, 0.8, mirrored=True, limb=Limb.WING)
    mesh = Mesh([], [])
    critters.add_fin(mesh, fin, (0.0, 0.0), 0.05)
    assert len(mesh.triangles) == 2 * 2 * (3 + 6)  # sides, faces, fan and border
    for a, b, c in mesh.triangles:
        corners = [mesh.vertices[i] for i in (a, b, c)]
        facing = critters.face_normal([v[0] for v in corners], (0, 1, 2))
        assert critters._dot(facing, corners[0][1]) > 0.0
    for position, _, _, _, (limb, along) in mesh.vertices:
        assert limb == float(Limb.WING)
        assert along == pytest.approx(abs(position[0]) / 0.05)
    assert {v[2][:3] for v in mesh.vertices if abs(v[0][0]) == 0.05} == {black}
