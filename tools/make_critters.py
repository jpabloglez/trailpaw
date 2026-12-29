"""Build the small animals (``assets/critters/<id>.glb``) from a description of their bodies.

Each animal is a list of rounded cones (:mod:`tools.critter_shapes`). They are blended into
**one continuous skin** (a smooth union of distance fields), meshed (surface nets), lightened
(quadric edge collapses) and coloured by the nearest part. A file holds two meshes: ``<id>`` for
up close and ``<id>_far``.

What ``shaders/critter.gdshader`` needs to move them travels in the vertices:

* ``TEXCOORD_0``: the joint a vertex turns about (Y, Z in metres),
* ``TEXCOORD_1``: which limb it belongs to (``Limb``) and how much it follows it (0 to 1;
  for a spine, how high the vertex stands on the skin in metres),
* the alpha of ``COLOR_0``: 1 minus how much it follows the head.

Birds (:mod:`tools.bird_shapes`, moved by ``shaders/winged.gdshader``) also have open wings, a
tail, legs and a bill apart from the skin. On a wing, how much a vertex follows it is how far out
along the wing it is; on the body, whether it takes the colour of its flock.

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
from dataclasses import dataclass, replace
from pathlib import Path

from tools.bird_shapes import BIRDS
from tools.critter_shapes import (
    ANIMALS,
    GLINT,
    Animal,
    Ball,
    Feathers,
    Fin,
    Limb,
    Part,
    Spines,
    Stick,
    Vec,
)
from tools.small_shapes import SMALL

ROOT = Path(__file__).resolve().parents[1]
TARGET = ROOT / "assets/critters"

Triangle = tuple[int, int, int]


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
            out.append(Part(a, b, *values, part.flat, part.limb, part.tinted))
    return out


def distance(part: Part, p: Vec) -> float:
    """Return how far ``p`` is outside ``part`` (negative inside)."""
    ax, ay, az = part.a
    fx, fy, fz = part.flat
    dx, dy, dz = (part.b[0] - ax) / fx, (part.b[1] - ay) / fy, (part.b[2] - az) / fz
    qx, qy, qz = (p[0] - ax) / fx, (p[1] - ay) / fy, (p[2] - az) / fz
    t = (qx * dx + qy * dy + qz * dz) / (dx * dx + dy * dy + dz * dz)
    t = 0.0 if t < 0.0 else 1.0 if t > 1.0 else t
    qx, qy, qz = qx - t * dx, qy - t * dy, qz - t * dz
    radius = part.radius_a + (part.radius_b - part.radius_a) * t
    return (math.sqrt(qx * qx + qy * qy + qz * qz) - radius) * min(fx, fy, fz)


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


def slope(parts: list[Part], p: Vec) -> Vec:
    """Return how the distance to the skin grows at ``p`` along each axis."""
    e = 0.0004
    return tuple(
        (
            skin(parts, tuple(c + e * (i == axis) for i, c in enumerate(p)))
            - skin(parts, tuple(c - e * (i == axis) for i, c in enumerate(p)))
        )
        / (2 * e)
        for axis in range(3)
    )


def outward(parts: list[Part], p: Vec) -> Vec:
    """Return the unit normal of the skin at ``p``."""
    n = slope(parts, p)
    length = math.sqrt(_dot(n, n)) or 1.0
    return (n[0] / length, n[1] / length, n[2] / length)


def onto_skin(parts: list[Part], p: Vec, lowest: float = 0.0) -> Vec:
    """Return ``p`` moved onto the skin, not below ``lowest`` (the ground)."""
    for _ in range(3):
        d, n = skin(parts, p), slope(parts, p)
        step = 0.9 * d / max(0.1, _dot(n, n))
        p = tuple(c - step * m for c, m in zip(p, n, strict=True))
    return (p[0], max(lowest, p[1]), p[2])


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
        weights = [math.exp((closest - d) / animal.softness) for d in near]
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
        elif any(part.tinted for part in parts):
            follow = sum(w * part.tinted for w, part in zip(weights, parts, strict=True)) / total
        if limb == Limb.EAR and animal.inner_ear:
            inside = ramp((-normal[2] - 0.45) / 0.3) * ramp(follow * 1.5 - 0.5)
            colour = [c + (i - c) * inside for c, i in zip(colour, animal.inner_ear, strict=True)]
        ahead = (animal.neck[1] - p[2]) + 0.5 * (p[1] - animal.neck[0])
        head = 0.0 if limb in (Limb.FORE, Limb.HIND, Limb.TAIL) else ramp(ahead / animal.neck_reach)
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


def placed(ball: Ball, parts: list[Part]) -> list[Ball]:
    """Return ``ball`` where it goes on the skin, with its glint when it is an eye."""
    if not ball.on_skin:
        return [ball]
    at = onto_skin(parts, ball.centre)
    n = outward(parts, at)
    centre = tuple(c + 0.3 * ball.radius * m for c, m in zip(at, n, strict=True))
    out = [replace(ball, centre=centre)]
    if ball.eye:
        look = (n[0] * 0.8, n[1] * 0.8 + 0.45, n[2] * 0.8 - 0.35)
        reach = 0.86 * ball.radius / math.sqrt(_dot(look, look))
        glint = tuple(c + reach * m for c, m in zip(centre, look, strict=True))
        out.append(Ball(glint, ball.radius * 0.26, GLINT, ball.mirrored))
    return out


def add_spines(mesh: Mesh, spines: Spines, parts: list[Part], share: int) -> None:
    """Add every ``share``-th spine to ``mesh``: three-sided, leaning back, pale-tipped."""
    golden = math.pi * (3.0 - math.sqrt(5.0))
    for i in range(0, spines.count, share):
        up = 1.0 - 2.0 * (i + 0.5) / spines.count
        flat = math.sqrt(1.0 - up * up)
        away = (flat * math.cos(golden * i), up, flat * math.sin(golden * i))
        low, high = 0.0, 0.2
        for _ in range(18):  # where this ray leaves the skin
            middle = (low + high) / 2
            inside = skin(parts, _along(spines.centre, away, middle)) < 0.0
            low, high = (middle, high) if inside else (low, middle)
        root = _along(spines.centre, away, low)
        if root[1] < spines.lowest or root[2] < spines.front:
            continue
        n = outward(parts, root)
        wide = spines.width * math.sqrt(share)
        side = _unit(_cross(n, (0.0, 0.0, 1.0)) if abs(n[2]) < 0.9 else (1.0, 0.0, 0.0))
        other = _cross(n, side)
        tip = _along(root, _unit((n[0], n[1], n[2] + 0.55)), spines.length)
        ring = []
        for corner in range(3):
            turn = math.tau * corner / 3
            out = tuple(
                a * math.cos(turn) + b * math.sin(turn) for a, b in zip(side, other, strict=True)
            )
            ring.append((_along(root, out, wide), out))
        for corner in range(3):
            (a, na), (b, nb) = ring[corner], ring[(corner + 1) % 3]
            facing = _unit(_cross(_minus(b, a), _minus(tip, a)))
            order = [a, b, tip]
            if _dot(facing, _unit(tuple(x + y for x, y in zip(na, nb, strict=True)))) < 0.0:
                order = [b, a, tip]
                facing = tuple(-c for c in facing)
            first = len(mesh.vertices)
            for p in order:
                height = spines.length if p is tip else 0.0
                colour = spines.tip if p is tip else spines.base
                limb = (float(Limb.SPINE), height)
                mesh.vertices.append((p, facing, (*colour, 1.0), (0.0, 0.0), limb))
            mesh.triangles.append((first, first + 1, first + 2))


def add_stick(mesh: Mesh, stick: Stick, joints: dict[Limb, tuple[float, float]], n: int) -> None:
    """Add ``stick`` to ``mesh`` as a cone with ``n`` sides, closed at its end."""
    joint = joints.get(stick.limb, (0.0, 0.0))
    limb = (float(stick.limb), 1.0 if stick.limb != Limb.BODY else 0.0)
    colour = (*stick.colour, 0.0 if stick.limb == Limb.BODY else 1.0)
    for side in (-1.0, 1.0) if stick.mirrored else (1.0,):
        a = (stick.a[0] * side, stick.a[1], stick.a[2])
        b = (stick.b[0] * side, stick.b[1], stick.b[2])
        ahead = _unit(_minus(b, a))
        across = _unit(_cross(ahead, (0.0, 1.0, 0.0)) if abs(ahead[1]) < 0.9 else (1.0, 0.0, 0.0))
        up = _cross(across, ahead)
        first = len(mesh.vertices)
        for end, radius in ((a, stick.radius_a), (b, stick.radius_b)):
            for i in range(n):
                turn = math.tau * i / n
                c, s = math.cos(turn), math.sin(turn) * stick.flat
                out = tuple(x * c + y * s for x, y in zip(across, up, strict=True))
                mesh.vertices.append((_along(end, out, radius), _unit(out), colour, joint, limb))
        tip = len(mesh.vertices)
        mesh.vertices.append((_along(b, ahead, stick.radius_b * 0.6), ahead, colour, joint, limb))
        for i in range(n):
            j = (i + 1) % n
            p, q, r, s = first + i, first + j, first + n + i, first + n + j
            mesh.triangles += [(p, q, r), (q, s, r), (r, s, tip)]


def add_sheet(
    mesh: Mesh, corners: list[tuple[Vec, Vec, Vec]], faces: list[Triangle], limb: tuple
) -> None:
    """Add a two-sided sheet: ``corners`` are (position, colour above, colour below).

    ``limb`` is the limb, its joint, its length (0: nothing follows) and the follow it gives.
    """
    which, joint, reach, follow = limb
    normals = [[0.0, 0.0, 0.0] for _ in corners]
    points = [c[0] for c in corners]
    turned = []
    for face in faces:
        n = face_normal(points, face)
        if n[1] < 0.0:
            face, n = (face[0], face[2], face[1]), tuple(-c for c in n)
        turned.append(face)
        for corner in face:
            for axis in range(3):
                normals[corner][axis] += n[axis]
    for up in (1.0, -1.0):
        first = len(mesh.vertices)
        for (p, above, below), n in zip(corners, normals, strict=True):
            out = tuple(c * up for c in _unit(tuple(n)))
            far = min(1.0, abs(p[0]) / reach) if reach else follow
            colour = (*(above if up > 0.0 else below), 1.0)
            mesh.vertices.append((p, out, colour, joint, (float(which), far)))
        for a, b, c in turned:
            face = (a, b, c) if up > 0.0 else (a, c, b)
            mesh.triangles.append(tuple(first + i for i in face))


def _row_at(rows: list[tuple[float, float, float, float]], t: float) -> tuple[float, ...]:
    """Return the row at ``t`` (0 the first, 1 the last), between the given ones."""
    place = t * (len(rows) - 1)
    i = min(int(place), len(rows) - 2)
    return tuple(a + (b - a) * (place - i) for a, b in zip(rows[i], rows[i + 1], strict=True))


def _mix(a: Vec, b: Vec, t: float) -> Vec:
    return tuple(x + (y - x) * t for x, y in zip(a, b, strict=True))


def add_wings(mesh: Mesh, wing: Feathers, joint: tuple[float, float], near: bool) -> None:
    """Add both open wings: coverts in front, flight feathers behind, a notched back edge."""
    count = 13 if near else 5
    span = wing.rows[-1][0] + wing.finger
    for side in (-1.0, 1.0):
        corners, faces = [], []
        for i in range(count):
            t = i / (count - 1)
            x, front, back, y = _row_at(wing.rows, t)
            chord = back - front
            notch = 0.07 * chord if near and i % 2 else 0.0
            dark = ramp((t - 0.7) / 0.3)
            for at, colour, rise in (
                (0.0, wing.front, 0.0),
                (0.45, wing.front, 0.06),
                (0.55, wing.back, 0.055),
                (1.0, wing.back, 0.0),
            ):
                p = (x * side, y + rise * chord, front + at * chord - (notch if at == 1.0 else 0))
                under = _mix(wing.under, wing.back, 0.0 if at < 0.5 else 0.6)
                corners.append((p, _mix(colour, wing.tip, dark), _mix(under, wing.tip, dark)))
        for i in range(count - 1):
            for k in range(3):
                a, b = i * 4 + k, i * 4 + k + 1
                faces += [(a, a + 4, b), (b, a + 4, b + 4)]
        x, front, back, y = wing.rows[-1]
        for f in range(wing.fingers):
            t = (f + 0.5) / wing.fingers
            root, half = front + (back - front) * t, 0.42 * (back - front) / wing.fingers
            turn = -0.25 + 1.15 * t  # fanning backwards
            reach = wing.finger * (1.0 - 0.35 * abs(t - 0.35))
            end = (x + reach * math.cos(turn), root + reach * math.sin(turn))
            first = len(corners)
            for px, pz in (
                (x - 0.12 * reach, root - half),
                (x - 0.12 * reach, root + half),
                (_between(x, end[0], 0.75), _between(root, end[1], 0.75) - half * 0.8),
                (_between(x, end[0], 0.75), _between(root, end[1], 0.75) + half * 0.8),
                (end[0], end[1]),
            ):
                lift = 0.12 * (px - x)
                corners.append(((px * side, y + lift, pz), wing.tip, wing.tip))
            faces += [(first + a, first + b, first + c) for a, b, c in ((0, 1, 2), (1, 3, 2))]
            faces.append((first + 2, first + 3, first + 4))
        add_sheet(mesh, corners, faces, (Limb.WING, joint, span, 0.0))


def add_fin(mesh: Mesh, fin: Fin, joint: tuple[float, float], reach: float) -> None:
    """Add ``fin``, showing from both sides; ``reach`` is how far out the wings go (m)."""

    def put(corners: list[Vec], colour: Vec, faces: list[Triangle], lift: float = 0.0) -> None:
        normal = _unit(face_normal(corners, faces[0]))
        for face_side in (1.0, -1.0):
            first = len(mesh.vertices)
            out = tuple(c * face_side for c in normal)
            for p in corners:
                far = min(1.0, abs(p[0]) / reach) if fin.limb == Limb.WING else 0.0
                limb = (float(fin.limb), far)
                mesh.vertices.append((_along(p, out, lift), out, (*colour, 1.0), joint, limb))
            for a, b, c in faces:
                face = (a, b, c) if face_side > 0.0 else (a, c, b)
                mesh.triangles.append(tuple(first + i for i in face))

    count = len(fin.outline)
    for side in (-1.0, 1.0) if fin.mirrored else (1.0,):
        root = (fin.root[0] * side, fin.root[1], fin.root[2])
        outer = [(p[0] * side, p[1], p[2]) for p in fin.outline]
        inner = [_mix(root, p, fin.rim) for p in outer]
        put([root, *inner], fin.colour, [(0, i + 1, i + 2) for i in range(count - 1)])
        if fin.rim < 1.0:
            ring = []
            for i in range(count - 1):
                ring += [(i, count + i, i + 1), (i + 1, count + i, count + i + 1)]
            put([*inner, *outer], fin.edge, ring)
        for centre, radius, colour in fin.dots:
            disc = [
                (
                    centre[0] * side + radius * math.cos(math.tau * i / 6),
                    centre[1],
                    centre[2] + radius * math.sin(math.tau * i / 6),
                )
                for i in range(6)
            ]
            put(disc, colour, [(0, i, i + 1) for i in range(1, 5)], 0.0004)


def _between(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def add_tail(mesh: Mesh, tail: Feathers, near: bool) -> None:
    """Add the tail: a slightly arched fan with a notched end."""
    across = 8 if near else 4
    corners, faces = [], []
    for i, (z, _, half, y) in enumerate(tail.rows):
        last = i == len(tail.rows) - 1
        for k in range(across + 1):
            u = 2.0 * k / across - 1.0
            back = z
            if last:
                length = z - tail.rows[0][0]
                back -= 0.10 * length * u * u + (0.05 * length if near and k % 2 else 0.0)
            above = tail.tip if last else tail.front if i == 0 else tail.back
            p = (half * u, y - 0.22 * half * u * u, back)
            corners.append((p, above, tail.tip if last else tail.under))
    for i in range(len(tail.rows) - 1):
        for k in range(across):
            a, b = i * (across + 1) + k, (i + 1) * (across + 1) + k
            faces += [(a, a + 1, b), (a + 1, b + 1, b)]
    add_sheet(mesh, corners, faces, (Limb.BODY, (0.0, 0.0), 0.0, float(tail.tinted)))


def _along(start: Vec, direction: Vec, reach: float) -> Vec:
    return tuple(a + b * reach for a, b in zip(start, direction, strict=True))


def _unit(v: Vec) -> Vec:
    length = math.sqrt(_dot(v, v)) or 1.0
    return (v[0] / length, v[1] / length, v[2] / length)


def build(animal: Animal) -> tuple[Mesh, Mesh]:
    """Return the animal's near and far meshes."""
    parts = both_sides(animal.parts)
    points, faces = surface_net(parts, animal.cell)
    points = [onto_skin(parts, p, animal.lowest) for p in points]
    balls = [b for ball in animal.balls for b in placed(ball, parts)]
    out = []
    for count, near in zip(animal.triangles, (True, False), strict=True):
        points, faces = lighter(points, faces, count, lambda p: onto_skin(parts, p, animal.lowest))
        mesh = dressed(animal, parts, points, list(faces))
        for ball in balls:
            if near or ball.colour != GLINT:
                add_ball(mesh, ball, *((8, 5) if near else (4, 2)))
        if animal.spines:
            add_spines(mesh, animal.spines, parts, 1 if near else 4)
        for stick in animal.sticks:
            add_stick(mesh, stick, animal.joints, 6 if near else 3)
        reach = [abs(p[0]) for f in animal.fins if f.limb == Limb.WING for p in f.outline]
        for fin in animal.fins:
            add_fin(mesh, fin, animal.joints.get(fin.limb, (0.0, 0.0)), max(reach, default=0.0))
        if animal.wing:
            add_wings(mesh, animal.wing, animal.joints[Limb.WING], near)
        if animal.tail:
            add_tail(mesh, animal.tail, near)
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
    animals = ANIMALS | BIRDS | SMALL
    for name in argv or list(animals):
        near, far = build(animals[name]())
        path = TARGET / f"{name}.glb"
        path.write_bytes(glb({name: near, f"{name}_far": far}))
        print(f"{path.name}: {len(near.triangles)} and {len(far.triangles)} triangles")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
