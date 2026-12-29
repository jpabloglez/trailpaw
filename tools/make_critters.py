"""Build the small animals (``assets/critters/<id>.glb``) from a description of their bodies.

Each animal is a list of rounded cones. They are blended into **one continuous skin** (a smooth
union of distance fields), meshed (surface nets), lightened (quadric edge collapses) and
coloured by the nearest part. A file holds two meshes: ``<id>`` for up close and ``<id>_far``.

What ``shaders/critter.gdshader`` needs to move them travels in the vertices:

* ``TEXCOORD_0``: the joint a vertex turns about (Y, Z in metres),
* ``TEXCOORD_1``: which limb it belongs to (:class:`Limb`) and how much it follows it (0 to 1),
* the alpha of ``COLOR_0``: 1 minus how much it follows the head.

Animals face -Z and stand on their origin, in metres. Plain Python, no Blender needed::

    python -m tools.make_critters [id ...]
"""

from __future__ import annotations

import heapq
import json
import math
import struct
import sys
from collections.abc import Callable
from dataclasses import dataclass, field
from enum import IntEnum
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TARGET = ROOT / "assets/critters"

Vec = tuple[float, float, float]
Triangle = tuple[int, int, int]


class Limb(IntEnum):
    """What a vertex moves with (the numbers are used by the shader)."""

    BODY = 0
    FORE = 1
    HIND = 2
    EAR = 3


@dataclass(frozen=True)
class Part:
    """A rounded cone from ``a`` to ``b``; ``mirrored`` parts exist on both sides."""

    a: Vec
    b: Vec
    radius_a: float
    radius_b: float
    colour: Vec
    blend: float = 0.015
    mirrored: bool = False
    #: Thickness front to back (1 is round).
    flat: float = 1.0
    limb: Limb = Limb.BODY


@dataclass(frozen=True)
class Ball:
    """A small separate ball (an eye, its glint, a nose), moving with the head."""

    centre: Vec
    radius: float
    colour: Vec
    mirrored: bool = False


@dataclass(frozen=True)
class Animal:
    """The description of one animal."""

    parts: list[Part]
    balls: list[Ball]
    #: Joint (Y, Z) of each limb, and how far from it the limb follows fully (m).
    joints: dict[Limb, tuple[float, float]]
    #: Joint (Y, Z) of the head (the neck) and how far ahead of it the head follows fully (m).
    neck: tuple[float, float]
    neck_reach: float
    #: Colour of the inside of the ears.
    inner_ear: Vec
    #: Triangles of the skin up close and far away.
    triangles: tuple[int, int] = (1300, 380)
    #: Cell of the first mesh (m).
    cell: float = 0.0095
    reach: dict[Limb, float] = field(
        default_factory=lambda: {Limb.FORE: 0.05, Limb.HIND: 0.05, Limb.EAR: 0.03}
    )


DARK = (0.035, 0.028, 0.025)
GLINT = (0.95, 0.95, 0.95)


def rabbit() -> Animal:
    """Return the meadow rabbit: round, crouched, with upright ears (about 34 cm tall)."""
    fur, back = (0.52, 0.40, 0.28), (0.40, 0.30, 0.20)
    pale, inner = (0.80, 0.73, 0.62), (0.72, 0.47, 0.41)
    return Animal(
        parts=[
            Part((0, 0.105, 0.070), (0, 0.112, -0.045), 0.078, 0.060, fur, 0.03),
            Part((0, 0.152, 0.065), (0, 0.140, -0.015), 0.044, 0.038, back, 0.03),
            Part((0, 0.120, -0.060), (0, 0.172, -0.105), 0.050, 0.042, fur, 0.03),
            Part((0, 0.192, -0.112), (0, 0.176, -0.156), 0.047, 0.027, fur, 0.015),
            Part((0.015, 0.170, -0.156), (0.015, 0.168, -0.162), 0.018, 0.016, pale, 0.008, True),
            Part((0, 0.083, -0.080), (0, 0.118, -0.098), 0.038, 0.034, pale, 0.02),
            Part((0, 0.062, 0.050), (0, 0.066, -0.040), 0.045, 0.040, pale, 0.02),
            Part((0.048, 0.082, 0.080), (0.054, 0.060, 0.045), 0.056, 0.036, fur, 0.018, True),
            Part(
                (0.058, 0.016, 0.078),
                (0.058, 0.015, -0.005),
                0.016,
                0.017,
                pale,
                0.010,
                True,
                limb=Limb.HIND,
            ),
            Part(
                (0.030, 0.085, -0.065),
                (0.030, 0.018, -0.085),
                0.022,
                0.014,
                fur,
                0.012,
                True,
                limb=Limb.FORE,
            ),
            Part(
                (0.030, 0.014, -0.085),
                (0.030, 0.014, -0.103),
                0.015,
                0.014,
                pale,
                0.008,
                True,
                limb=Limb.FORE,
            ),
            Part(
                (0.018, 0.222, -0.098),
                (0.034, 0.305, -0.072),
                0.014,
                0.021,
                fur,
                0.008,
                True,
                0.5,
                Limb.EAR,
            ),
            Part((0, 0.128, 0.148), (0, 0.136, 0.158), 0.030, 0.026, (0.92, 0.89, 0.83), 0.008),
        ],
        balls=[
            Ball((0.0375, 0.200, -0.136), 0.0092, DARK, True),
            Ball((0.0440, 0.2045, -0.1405), 0.0024, GLINT, True),
            Ball((0, 0.186, -0.183), 0.0062, (0.42, 0.20, 0.18)),
        ],
        joints={Limb.FORE: (0.080, -0.068), Limb.HIND: (0.058, 0.075), Limb.EAR: (0.222, -0.098)},
        neck=(0.140, -0.075),
        neck_reach=0.045,
        inner_ear=inner,
    )


def desert_hare() -> Animal:
    """Return the desert hare: lean and leggy, with very long ears (about 46 cm tall)."""
    fur, back = (0.62, 0.48, 0.30), (0.47, 0.35, 0.21)
    pale, inner = (0.85, 0.78, 0.65), (0.76, 0.52, 0.42)
    return Animal(
        parts=[
            Part((0, 0.158, 0.085), (0, 0.160, -0.055), 0.066, 0.052, fur, 0.03),
            Part((0, 0.198, 0.080), (0, 0.186, -0.020), 0.036, 0.032, back, 0.03),
            Part((0, 0.165, -0.070), (0, 0.228, -0.125), 0.042, 0.034, fur, 0.03),
            Part((0, 0.246, -0.132), (0, 0.228, -0.186), 0.042, 0.023, fur, 0.015),
            Part((0.013, 0.222, -0.184), (0.013, 0.220, -0.192), 0.016, 0.014, pale, 0.008, True),
            Part((0, 0.128, -0.075), (0, 0.170, -0.112), 0.034, 0.028, pale, 0.02),
            Part((0, 0.118, 0.060), (0, 0.120, -0.050), 0.036, 0.034, pale, 0.02),
            Part((0.044, 0.128, 0.098), (0.052, 0.080, 0.062), 0.054, 0.026, fur, 0.018, True),
            Part(
                (0.052, 0.078, 0.062),
                (0.052, 0.018, 0.112),
                0.024,
                0.014,
                fur,
                0.012,
                True,
                limb=Limb.HIND,
            ),
            Part(
                (0.052, 0.015, 0.108),
                (0.052, 0.014, 0.020),
                0.015,
                0.016,
                pale,
                0.010,
                True,
                limb=Limb.HIND,
            ),
            Part(
                (0.028, 0.135, -0.075),
                (0.028, 0.018, -0.096),
                0.021,
                0.012,
                fur,
                0.012,
                True,
                limb=Limb.FORE,
            ),
            Part(
                (0.028, 0.013, -0.096),
                (0.028, 0.013, -0.116),
                0.014,
                0.013,
                pale,
                0.008,
                True,
                limb=Limb.FORE,
            ),
            Part(
                (0.016, 0.272, -0.118),
                (0.040, 0.405, -0.082),
                0.013,
                0.024,
                fur,
                0.008,
                True,
                0.45,
                Limb.EAR,
            ),
            Part((0, 0.176, 0.150), (0, 0.186, 0.164), 0.024, 0.020, (0.92, 0.89, 0.83), 0.008),
        ],
        balls=[
            Ball((0.0325, 0.254, -0.158), 0.0092, DARK, True),
            Ball((0.0390, 0.2585, -0.1625), 0.0024, GLINT, True),
            Ball((0, 0.235, -0.209), 0.0056, (0.40, 0.22, 0.18)),
        ],
        joints={Limb.FORE: (0.130, -0.075), Limb.HIND: (0.105, 0.085), Limb.EAR: (0.272, -0.118)},
        neck=(0.190, -0.085),
        neck_reach=0.050,
        inner_ear=inner,
    )


ANIMALS: dict[str, Callable[[], Animal]] = {"rabbit": rabbit, "desert_hare": desert_hare}


def both_sides(parts: list[Part]) -> list[Part]:
    """Return ``parts`` with each mirrored one as two plain ones."""
    out = []
    for part in parts:
        if not part.mirrored:
            out.append(part)
            continue
        for side in (-1.0, 1.0):
            a = (part.a[0] * side, part.a[1], part.a[2])
            b = (part.b[0] * side, part.b[1], part.b[2])
            values = (part.radius_a, part.radius_b, part.colour, part.blend, False)
            out.append(Part(a, b, *values, part.flat, part.limb))
    return out


def distance(part: Part, p: Vec) -> float:
    """Return how far ``p`` is outside ``part`` (negative inside)."""
    ax, ay, az = part.a
    dx, dy, dz = part.b[0] - ax, part.b[1] - ay, (part.b[2] - az) / part.flat
    qx, qy, qz = p[0] - ax, p[1] - ay, (p[2] - az) / part.flat
    t = (qx * dx + qy * dy + qz * dz) / (dx * dx + dy * dy + dz * dz)
    t = 0.0 if t < 0.0 else 1.0 if t > 1.0 else t
    qx, qy, qz = qx - t * dx, qy - t * dy, qz - t * dz
    radius = part.radius_a + (part.radius_b - part.radius_a) * t
    return (math.sqrt(qx * qx + qy * qy + qz * qz) - radius) * part.flat


def skin(parts: list[Part], p: Vec) -> float:
    """Return the distance from ``p`` to the skin that joins ``parts`` (negative inside)."""
    total = 9.0
    for part in parts:
        d = distance(part, p)
        h = 0.5 + 0.5 * (total - d) / part.blend
        if h >= 1.0:
            total = d
        elif h > 0.0:
            total = total * (1.0 - h) + d * h - part.blend * h * (1.0 - h)
    return total


def outward(parts: list[Part], p: Vec) -> Vec:
    """Return the unit normal of the skin at ``p``."""
    e = 0.0004
    n = [
        skin(parts, tuple(c + e * (i == axis) for i, c in enumerate(p)))
        - skin(parts, tuple(c - e * (i == axis) for i, c in enumerate(p)))
        for axis in range(3)
    ]
    length = math.sqrt(sum(c * c for c in n)) or 1.0
    return (n[0] / length, n[1] / length, n[2] / length)


def onto_skin(parts: list[Part], p: Vec) -> Vec:
    """Return ``p`` moved onto the skin, not under the ground."""
    for _ in range(3):
        d, n = skin(parts, p), outward(parts, p)
        p = tuple(c - 0.8 * d * m for c, m in zip(p, n, strict=True))
    return (p[0], max(0.0, p[1]), p[2])


def surface_net(parts: list[Part], cell: float) -> tuple[list[Vec], list[Triangle]]:
    """Return a closed mesh of the skin, with cells of ``cell`` metres."""
    ends = [(end, r) for q in parts for end, r in ((q.a, q.radius_a), (q.b, q.radius_b))]
    low = [min(e[i] - r for e, r in ends) - 2 * cell for i in range(3)]
    high = [max(e[i] + r for e, r in ends) + 2 * cell for i in range(3)]
    nx, ny, nz = (math.ceil((h - lo) / cell) + 1 for lo, h in zip(low, high, strict=True))

    def at(i: int, j: int, k: int) -> Vec:
        return (low[0] + i * cell, low[1] + j * cell, low[2] + k * cell)

    values = [[[skin(parts, at(i, j, k)) for k in range(nz)] for j in range(ny)] for i in range(nx)]
    corners = [(i, j, k) for i in (0, 1) for j in (0, 1) for k in (0, 1)]
    edges = [(a, b) for a in corners for b in corners if a < b and _apart(a, b) == 1]
    points: list[Vec] = []
    index: dict[Triangle, int] = {}
    for i in range(nx - 1):
        for j in range(ny - 1):
            for k in range(nz - 1):
                v = {c: values[i + c[0]][j + c[1]][k + c[2]] for c in corners}
                if all(x < 0 for x in v.values()) or all(x >= 0 for x in v.values()):
                    continue
                cuts = []
                for a, b in edges:
                    if (v[a] < 0) != (v[b] < 0):
                        t = v[a] / (v[a] - v[b])
                        cuts.append([c + (d - c) * t for c, d in zip(a, b, strict=True)])
                middle = [sum(c[n] for c in cuts) / len(cuts) for n in range(3)]
                index[(i, j, k)] = len(points)
                points.append(at(i + middle[0], j + middle[1], k + middle[2]))
    triangles: list[Triangle] = []
    for i in range(1, nx - 1):
        for j in range(1, ny - 1):
            for k in range(1, nz - 1):
                inside = values[i][j][k] < 0
                for axis in range(3):
                    step = [int(axis == n) for n in range(3)]
                    if (values[i + step[0]][j + step[1]][k + step[2]] < 0) == inside:
                        continue
                    u = [int((axis + 1) % 3 == n) for n in range(3)]
                    w = [int((axis + 2) % 3 == n) for n in range(3)]
                    quad = [
                        index[
                            (
                                i - a * u[0] - b * w[0],
                                j - a * u[1] - b * w[1],
                                k - a * u[2] - b * w[2],
                            )
                        ]
                        for a, b in ((1, 1), (0, 1), (0, 0), (1, 0))
                    ]
                    if not inside:
                        quad.reverse()
                    triangles += [(quad[0], quad[1], quad[2]), (quad[0], quad[2], quad[3])]
    return points, triangles


def _apart(a: Triangle, b: Triangle) -> int:
    return sum(abs(x - y) for x, y in zip(a, b, strict=True))


def _minus(a: Vec, b: Vec) -> Vec:
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def _cross(a: Vec, b: Vec) -> Vec:
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def _dot(a: Vec, b: Vec) -> float:
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def face_normal(points: list[Vec], triangle: Triangle) -> Vec:
    """Return the normal of a triangle, as long as twice its area (counter-clockwise front)."""
    a, b, c = (points[i] for i in triangle)
    return _cross(_minus(b, a), _minus(c, a))


def lighter(
    points: list[Vec], triangles: list[Triangle], count: int, settle: Callable[[Vec], Vec]
) -> tuple[list[Vec], list[Triangle]]:
    """Return the mesh with about ``count`` triangles, flat areas losing the most.

    Edges are collapsed cheapest first (quadric error); ``settle`` puts the merged vertex back
    on the surface. Closed meshes stay closed.
    """
    points = list(points)
    faces: dict[int, Triangle] = dict(enumerate(triangles))
    around: list[set[int]] = [set() for _ in points]
    quadrics = [[0.0] * 10 for _ in points]
    for name, triangle in faces.items():
        normal = face_normal(points, triangle)
        size = math.sqrt(_dot(normal, normal))
        for corner in triangle:
            around[corner].add(name)
        if size < 1e-14:
            continue
        a, b, c = (x / size for x in normal)
        d = -_dot((a, b, c), points[triangle[0]])
        plane = (a * a, a * b, a * c, a * d, b * b, b * c, b * d, c * c, c * d, d * d)
        for corner in triangle:
            for i in range(10):
                quadrics[corner][i] += plane[i] * size

    def error(q: list[float], p: Vec) -> float:
        x, y, z = p
        return (
            q[0] * x * x + 2 * q[1] * x * y + 2 * q[2] * x * z + 2 * q[3] * x
            + q[4] * y * y + 2 * q[5] * y * z + 2 * q[6] * y
            + q[7] * z * z + 2 * q[8] * z + q[9]
        )  # fmt: skip

    version = [0] * len(points)
    heap: list[tuple[float, int, int, int, int, Vec]] = []

    def neighbours(v: int) -> set[int]:
        return {c for name in around[v] for c in faces[name]} - {v}

    def offer(a: int, b: int) -> None:
        q = [x + y for x, y in zip(quadrics[a], quadrics[b], strict=True)]
        middle = tuple((x + y) / 2 for x, y in zip(points[a], points[b], strict=True))
        best = min((points[a], points[b], middle), key=lambda p: error(q, p))
        edge = _minus(points[a], points[b])
        cost = error(q, best) + 1e-9 * _dot(edge, edge)  # short edges first where it is flat
        heapq.heappush(heap, (cost, a, b, version[a], version[b], best))

    for v in range(len(points)):
        for other in neighbours(v):
            if v < other:
                offer(v, other)
    while len(faces) > count and heap:
        _, a, b, seen_a, seen_b, best = heapq.heappop(heap)
        if version[a] != seen_a or version[b] != seen_b:
            continue
        if len(neighbours(a) & neighbours(b)) != 2:
            continue  # would pinch the mesh
        best = settle(best)
        shared = around[a] & around[b]
        if any(_flips(points, faces[name], v, best) for v in (a, b) for name in around[v] - shared):
            continue
        points[a] = best
        quadrics[a] = [x + y for x, y in zip(quadrics[a], quadrics[b], strict=True)]
        for name in shared:
            for corner in faces.pop(name):
                around[corner].discard(name)
        for name in around[b]:
            faces[name] = tuple(a if c == b else c for c in faces[name])
            around[a].add(name)
        around[b] = set()
        version[a] += 1
        version[b] += 1
        for other in neighbours(a):
            offer(a, other)
    used = sorted({c for triangle in faces.values() for c in triangle})
    renamed = {old: new for new, old in enumerate(used)}
    return [points[i] for i in used], [tuple(renamed[c] for c in t) for t in faces.values()]


def _flips(points: list[Vec], triangle: Triangle, corner: int, moved: Vec) -> bool:
    before = face_normal(points, triangle)
    a, b, c = (moved if i == corner else points[i] for i in triangle)
    after = _cross(_minus(b, a), _minus(c, a))
    lengths = math.sqrt(_dot(before, before) * _dot(after, after))
    return _dot(before, after) < 0.25 * lengths or lengths == 0.0


def ramp(value: float) -> float:
    """Return an S-curve from 0 to 1."""
    t = min(1.0, max(0.0, value))
    return t * t * (3.0 - 2.0 * t)


@dataclass
class Mesh:
    """Vertices as (position, normal, colour with alpha, joint, limb and follow) and triangles."""

    vertices: list[tuple[Vec, Vec, tuple[float, ...], tuple[float, float], tuple[float, float]]]
    triangles: list[Triangle]


def dressed(animal: Animal, parts: list[Part], points: list[Vec], faces: list[Triangle]) -> Mesh:
    """Return the skin's mesh with its normals, colours and how each vertex moves."""
    vertices = []
    for p in points:
        normal = outward(parts, p)
        near = [distance(part, p) for part in parts]
        closest = min(near)
        weights = [math.exp((closest - d) / 0.0035) for d in near]
        total = sum(weights)
        colour = [
            sum(w * part.colour[i] for w, part in zip(weights, parts, strict=True)) / total
            for i in range(3)
        ]
        owner = parts[near.index(closest)]
        limb, joint, follow = Limb.BODY, (0.0, 0.0), 0.0
        if owner.limb != Limb.BODY:
            limb, joint = owner.limb, animal.joints[owner.limb]
            follow = ramp(math.dist(joint, p[1:]) / animal.reach[limb])
        if limb == Limb.EAR:
            inside = ramp((-normal[2] - 0.45) / 0.3) * ramp(follow * 1.5 - 0.5)
            colour = [c + (i - c) * inside for c, i in zip(colour, animal.inner_ear, strict=True)]
        ahead = (animal.neck[1] - p[2]) + 0.5 * (p[1] - animal.neck[0])
        head = 0.0 if limb == Limb.FORE else ramp(ahead / animal.neck_reach)
        vertices.append((p, normal, (*colour, 1.0 - head), joint, (float(limb), follow)))
    return Mesh(vertices, faces)


def add_ball(mesh: Mesh, ball: Ball, segments: int, rings: int) -> None:
    """Add ``ball`` to ``mesh`` as a small sphere following the head."""
    for side in (-1.0, 1.0) if ball.mirrored else (1.0,):
        centre = (ball.centre[0] * side, ball.centre[1], ball.centre[2])
        first = len(mesh.vertices)
        for ring in range(rings + 1):
            down = math.pi * ring / rings
            for s in range(segments):
                turn = math.tau * s / segments
                n = (
                    math.sin(down) * math.cos(turn),
                    math.cos(down),
                    math.sin(down) * math.sin(turn),
                )
                p = tuple(c + ball.radius * d for c, d in zip(centre, n, strict=True))
                mesh.vertices.append((p, n, (*ball.colour, 0.0), (0.0, 0.0), (0.0, 0.0)))
        for ring in range(rings):
            for s in range(segments):
                a, b = first + ring * segments + s, first + ring * segments + (s + 1) % segments
                c, d = a + segments, b + segments
                if ring > 0:
                    mesh.triangles.append((a, b, c))
                if ring < rings - 1:
                    mesh.triangles.append((b, d, c))


def build(animal: Animal) -> tuple[Mesh, Mesh]:
    """Return the animal's near and far meshes."""
    parts = both_sides(animal.parts)
    points, faces = surface_net(parts, animal.cell)
    points = [onto_skin(parts, p) for p in points]
    out = []
    for count, segments, rings in ((animal.triangles[0], 8, 5), (animal.triangles[1], 4, 2)):
        points, faces = lighter(points, faces, count, lambda p: onto_skin(parts, p))
        mesh = dressed(animal, parts, points, list(faces))
        for ball in animal.balls:
            if segments == 8 or ball.radius > 0.004:  # no glints far away
                add_ball(mesh, ball, segments, rings)
        out.append(mesh)
    return out[0], out[1]


def glb(named: dict[str, Mesh]) -> bytes:
    """Return the meshes as a ``.glb`` file, one node each."""
    binary = bytearray()
    views: list[dict] = []
    accessors: list[dict] = []

    def add(rows: list[tuple[float, ...]], kind: str, code: str = "f", bounds: bool = False) -> int:
        binary.extend(bytes(-len(binary) % 4))
        start = len(binary)
        for row in rows:
            binary.extend(struct.pack(f"<{len(row)}{code}", *row))
        views.append({"buffer": 0, "byteOffset": start, "byteLength": len(binary) - start})
        accessor = {
            "bufferView": len(views) - 1,
            "componentType": 5126 if code == "f" else 5123,
            "count": len(rows),
            "type": kind,
        }
        if bounds:
            columns = list(zip(*rows, strict=True))
            accessor["min"] = [struct.unpack("<f", struct.pack("<f", min(c)))[0] for c in columns]
            accessor["max"] = [struct.unpack("<f", struct.pack("<f", max(c)))[0] for c in columns]
        accessors.append(accessor)
        return len(accessors) - 1

    meshes = []
    for name, mesh in named.items():
        columns = list(zip(*mesh.vertices, strict=True))
        attributes = {
            "POSITION": add(columns[0], "VEC3", bounds=True),
            "NORMAL": add(columns[1], "VEC3"),
            "COLOR_0": add(columns[2], "VEC4"),
            "TEXCOORD_0": add(columns[3], "VEC2"),
            "TEXCOORD_1": add(columns[4], "VEC2"),
        }
        indices = add([(i,) for t in mesh.triangles for i in t], "SCALAR", "H")
        primitive = {"attributes": attributes, "indices": indices, "material": 0}
        meshes.append({"name": name, "primitives": [primitive]})
    binary.extend(bytes(-len(binary) % 4))
    pbr = {"metallicFactor": 0.0, "roughnessFactor": 0.9}
    document = {
        "asset": {"version": "2.0", "generator": "Trailpaw tools/make_critters.py"},
        "scene": 0,
        "scenes": [{"nodes": list(range(len(meshes)))}],
        "nodes": [{"name": m["name"], "mesh": i} for i, m in enumerate(meshes)],
        "meshes": meshes,
        "materials": [{"name": "Fur", "pbrMetallicRoughness": pbr}],
        "accessors": accessors,
        "bufferViews": views,
        "buffers": [{"byteLength": len(binary)}],
    }
    text = json.dumps(document, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    return (
        struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(binary))
        + struct.pack("<I4s", len(text), b"JSON")
        + text
        + struct.pack("<I4s", len(binary), b"BIN\0")
        + bytes(binary)
    )


def main(argv: list[str]) -> int:
    """Build the animals named in ``argv`` (all of them by default)."""
    TARGET.mkdir(parents=True, exist_ok=True)
    for name in argv or list(ANIMALS):
        near, far = build(ANIMALS[name]())
        path = TARGET / f"{name}.glb"
        path.write_bytes(glb({name: near, f"{name}_far": far}))
        print(f"{path.name}: {len(near.triangles)} and {len(far.triangles)} triangles")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
