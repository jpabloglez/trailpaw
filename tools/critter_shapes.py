"""The small animals built by :mod:`tools.make_critters`, described as rounded cones.

Animals face -Z and stand on their origin, in metres. Colours are linear.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field
from enum import IntEnum

Vec = tuple[float, float, float]


class Limb(IntEnum):
    """What a vertex moves with (the numbers are used by the shader)."""

    BODY = 0
    FORE = 1
    HIND = 2
    EAR = 3
    TAIL = 4
    SPINE = 5
    WING = 6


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
    #: Thickness sideways, up and front to back (1 is round).
    flat: Vec = (1.0, 1.0, 1.0)
    limb: Limb = Limb.BODY
    #: Takes the colour of its flock (songbirds).
    tinted: bool = False


@dataclass(frozen=True)
class Stick:
    """A thin cone apart from the skin: a leg, a toe or a bill (which follows the head)."""

    a: Vec
    b: Vec
    radius_a: float
    radius_b: float
    colour: Vec
    mirrored: bool = False
    limb: Limb = Limb.BODY
    #: Height next to its width (1 is round).
    flat: float = 1.0


@dataclass(frozen=True)
class Feathers:
    """An open wing (one side; both are built) or a tail: a two-sided sheet of feathers.

    ``rows`` go outwards for a wing and backwards for a tail. Each is (distance, start, end,
    height): for a wing X, front Z, back Z and Y; for a tail Z, 0, half its width and Y.
    """

    rows: list[tuple[float, float, float, float]]
    front: Vec
    back: Vec
    under: Vec
    #: Colour of the end of the wing or tail.
    tip: Vec
    #: Spread feathers at the end of a wing, and their length (m).
    fingers: int = 0
    finger: float = 0.0
    tinted: bool = False


@dataclass(frozen=True)
class Fin:
    """A thin two-sided fin or insect's wing: a fan from ``root`` round ``outline``."""

    root: Vec
    outline: list[Vec]
    colour: Vec
    #: Colour of its border, and how far from the root that starts (1: no border).
    edge: Vec = (0.0, 0.0, 0.0)
    rim: float = 1.0
    mirrored: bool = False
    limb: Limb = Limb.BODY
    #: Round marks on both faces: centre, radius and colour.
    dots: tuple[tuple[Vec, float, Vec], ...] = ()


@dataclass(frozen=True)
class Ball:
    """A small separate ball (an eye, its glint, a nose), moving with the head."""

    centre: Vec
    radius: float
    colour: Vec
    mirrored: bool = False
    #: Moved onto the skin, sunk a third into it (with a glint, if it is an eye).
    on_skin: bool = False
    eye: bool = False


@dataclass(frozen=True)
class Spines:
    """Spines standing on the skin above ``lowest`` and behind ``front`` (Y and Z, metres)."""

    centre: Vec
    count: int
    length: float
    width: float
    lowest: float
    front: float
    base: Vec
    tip: Vec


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
    #: Colour of the inside of the ears (none: like the outside).
    inner_ear: Vec | None = None
    #: Triangles of the skin up close and far away.
    triangles: tuple[int, int] = (1300, 380)
    #: Cell of the first mesh (m).
    cell: float = 0.0095
    reach: dict[Limb, float] = field(
        default_factory=lambda: {Limb.FORE: 0.05, Limb.HIND: 0.05, Limb.EAR: 0.03}
    )
    spines: Spines | None = None
    sticks: list[Stick] = field(default_factory=list)
    wing: Feathers | None = None
    tail: Feathers | None = None
    fins: list[Fin] = field(default_factory=list)
    #: How far the colours of two parts run into each other (m).
    softness: float = 0.0035
    #: Nothing of the skin goes below this (m); water birds have a keel under the water.
    lowest: float = 0.0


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
                (1.0, 1.0, 0.5),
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
                (1.0, 1.0, 0.45),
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


def marmot() -> Animal:
    """Return the marmot: stout and low, a dark cap, pale cheeks and a dark tail (24 cm tall)."""
    fur, back, ochre = (0.52, 0.38, 0.23), (0.40, 0.31, 0.22), (0.66, 0.46, 0.24)
    cap, pale, dark = (0.30, 0.22, 0.15), (0.74, 0.65, 0.51), (0.15, 0.11, 0.08)
    fore, hind = {"mirrored": True, "limb": Limb.FORE}, {"mirrored": True, "limb": Limb.HIND}
    return Animal(
        parts=[
            Part((0, 0.115, 0.075), (0, 0.109, -0.060), 0.092, 0.077, fur, 0.03),
            Part((0, 0.155, 0.070), (0, 0.150, -0.030), 0.056, 0.046, back, 0.03),
            Part((0, 0.080, 0.050), (0, 0.076, -0.050), 0.052, 0.050, ochre, 0.02),
            Part((0, 0.125, -0.075), (0, 0.165, -0.130), 0.068, 0.054, fur, 0.03),
            Part((0, 0.180, -0.140), (0, 0.166, -0.190), 0.052, 0.030, cap, 0.015),
            Part((0.017, 0.152, -0.188), (0.017, 0.150, -0.200), 0.021, 0.019, pale, 0.012, True),
            Part((0.037, 0.214, -0.132), (0.041, 0.226, -0.129), 0.014, 0.012, cap, 0.006, True),
            Part((0.055, 0.075, 0.085), (0.060, 0.050, 0.060), 0.058, 0.036, fur, 0.018, True),
            Part((0.062, 0.015, 0.078), (0.062, 0.015, 0.022), 0.016, 0.017, dark, 0.010, **hind),
            Part((0.045, 0.085, -0.085), (0.046, 0.020, -0.100), 0.027, 0.016, fur, 0.012, **fore),
            Part((0.046, 0.014, -0.100), (0.046, 0.014, -0.120), 0.015, 0.014, dark, 0.008, **fore),
            Part((0, 0.085, 0.160), (0, 0.052, 0.262), 0.032, 0.026, dark, 0.015, limb=Limb.TAIL),
        ],
        balls=[
            Ball((0.036, 0.196, -0.172), 0.0088, DARK, True, on_skin=True, eye=True),
            Ball((0, 0.168, -0.222), 0.0095, DARK, on_skin=True),
        ],
        joints={Limb.FORE: (0.085, -0.085), Limb.HIND: (0.055, 0.072), Limb.TAIL: (0.085, 0.150)},
        neck=(0.135, -0.085),
        neck_reach=0.045,
        triangles=(1400, 380),
        reach={Limb.FORE: 0.05, Limb.HIND: 0.04, Limb.TAIL: 0.05},
    )


def hedgehog() -> Animal:
    """Return the hedgehog: a dome of pale-tipped spines and a pointed face (13 cm tall)."""
    base, face, dark = (0.24, 0.18, 0.13), (0.68, 0.55, 0.40), (0.36, 0.27, 0.19)
    fore, hind = {"mirrored": True, "limb": Limb.FORE}, {"mirrored": True, "limb": Limb.HIND}
    return Animal(
        parts=[
            Part((0, 0.076, 0.045), (0, 0.072, -0.030), 0.062, 0.055, base, 0.02),
            Part((0, 0.052, 0.036), (0, 0.050, -0.040), 0.038, 0.036, face, 0.010),
            Part((0, 0.052, -0.070), (0, 0.040, -0.122), 0.038, 0.013, face, 0.014),
            Part((0.027, 0.083, -0.078), (0.030, 0.089, -0.076), 0.011, 0.009, dark, 0.005, True),
            Part((0.034, 0.030, -0.045), (0.036, 0.010, -0.052), 0.014, 0.010, dark, 0.006, **fore),
            Part((0.036, 0.030, 0.050), (0.038, 0.010, 0.046), 0.015, 0.011, dark, 0.006, **hind),
        ],
        balls=[
            Ball((0.021, 0.066, -0.098), 0.0064, DARK, True, on_skin=True, eye=True),
            Ball((0, 0.043, -0.135), 0.0078, DARK, on_skin=True),
        ],
        joints={Limb.FORE: (0.034, -0.045), Limb.HIND: (0.034, 0.050)},
        neck=(0.055, -0.045),
        neck_reach=0.030,
        triangles=(700, 240),
        cell=0.0065,
        reach={Limb.FORE: 0.018, Limb.HIND: 0.018},
        spines=Spines(
            (0, 0.060, 0.012), 280, 0.021, 0.0065, 0.036, -0.078, base, (0.80, 0.71, 0.56)
        ),
    )


def squirrel() -> Animal:
    """Return the red squirrel: slight, tufted ears, a big tail curled up behind (25 cm tall)."""
    fur, deep, cream = (0.60, 0.27, 0.11), (0.42, 0.17, 0.07), (0.88, 0.76, 0.60)
    tail = (0.68, 0.34, 0.15)
    fore, hind = {"mirrored": True, "limb": Limb.FORE}, {"mirrored": True, "limb": Limb.HIND}
    behind = {"limb": Limb.TAIL}
    return Animal(
        parts=[
            Part((0, 0.060, 0.035), (0, 0.078, -0.035), 0.042, 0.033, fur, 0.015),
            Part((0, 0.050, 0.015), (0, 0.074, -0.046), 0.033, 0.027, cream, 0.010),
            Part((0, 0.085, -0.040), (0, 0.112, -0.062), 0.031, 0.027, fur, 0.012),
            Part((0, 0.122, -0.068), (0, 0.112, -0.098), 0.029, 0.015, fur, 0.010),
            Part((0.007, 0.106, -0.096), (0.007, 0.105, -0.101), 0.011, 0.010, cream, 0.005, True),
            Part(
                (0.017, 0.145, -0.060),
                (0.022, 0.176, -0.055),
                0.0095,
                0.0055,
                deep,
                0.005,
                flat=(1.0, 1.0, 0.7),
                mirrored=True,
                limb=Limb.EAR,
            ),
            Part((0.026, 0.048, 0.040), (0.030, 0.034, 0.020), 0.033, 0.020, fur, 0.010, True),
            Part((0.031, 0.010, 0.036), (0.031, 0.010, -0.010), 0.010, 0.010, deep, 0.005, **hind),
            Part((0.018, 0.066, -0.045), (0.020, 0.014, -0.062), 0.013, 0.008, fur, 0.007, **fore),
            Part((0.020, 0.009, -0.062), (0.020, 0.009, -0.074), 0.009, 0.008, deep, 0.005, **fore),
            Part((0, 0.055, 0.074), (0, 0.095, 0.116), 0.016, 0.029, fur, 0.012, **behind),
            Part((0, 0.095, 0.116), (0, 0.170, 0.126), 0.029, 0.036, tail, 0.012, **behind),
            Part((0, 0.170, 0.126), (0, 0.222, 0.098), 0.036, 0.029, tail, 0.012, **behind),
            Part((0, 0.222, 0.098), (0, 0.232, 0.060), 0.027, 0.014, fur, 0.010, **behind),
        ],
        balls=[
            Ball((0.022, 0.127, -0.084), 0.0072, DARK, True, on_skin=True, eye=True),
            Ball((0, 0.113, -0.112), 0.0042, DARK, on_skin=True),
        ],
        joints={
            Limb.FORE: (0.066, -0.045),
            Limb.HIND: (0.036, 0.034),
            Limb.EAR: (0.145, -0.060),
            Limb.TAIL: (0.055, 0.070),
        },
        neck=(0.092, -0.044),
        neck_reach=0.025,
        triangles=(1400, 380),
        cell=0.0058,
        reach={Limb.FORE: 0.03, Limb.HIND: 0.025, Limb.EAR: 0.02, Limb.TAIL: 0.05},
    )


def otter() -> Animal:
    """Return the otter: long and sleek, a pale throat, webbed feet and a thick tail (1 m long)."""
    fur, throat, dark = (0.34, 0.22, 0.13), (0.70, 0.59, 0.45), (0.15, 0.10, 0.07)
    fore, hind = {"mirrored": True, "limb": Limb.FORE}, {"mirrored": True, "limb": Limb.HIND}
    webbed = (1.0, 0.65, 1.0)
    return Animal(
        parts=[
            Part((0, 0.118, 0.160), (0, 0.115, -0.160), 0.080, 0.076, fur, 0.04),
            Part((0, 0.120, -0.160), (0, 0.155, -0.285), 0.073, 0.054, fur, 0.04),
            Part((0, 0.092, -0.180), (0, 0.130, -0.310), 0.054, 0.041, throat, 0.02),
            Part((0, 0.168, -0.310), (0, 0.160, -0.365), 0.055, 0.038, fur, 0.02),
            Part((0.016, 0.145, -0.376), (0.016, 0.143, -0.388), 0.026, 0.023, throat, 0.010, True),
            Part((0.046, 0.194, -0.298), (0.051, 0.201, -0.296), 0.013, 0.011, fur, 0.006, True),
            Part((0, 0.105, 0.215), (0, 0.070, 0.380), 0.056, 0.032, fur, 0.03, limb=Limb.TAIL),
            Part((0, 0.070, 0.380), (0, 0.050, 0.505), 0.032, 0.012, dark, 0.02, limb=Limb.TAIL),
            Part((0.052, 0.098, 0.150), (0.060, 0.070, 0.135), 0.054, 0.036, fur, 0.02, True),
            Part((0.062, 0.070, 0.142), (0.066, 0.022, 0.152), 0.030, 0.019, fur, 0.012, **hind),
            Part(
                (0.067, 0.015, 0.152),
                (0.070, 0.014, 0.095),
                0.018,
                0.024,
                dark,
                0.010,
                flat=webbed,
                **hind,
            ),
            Part((0.052, 0.085, -0.155), (0.058, 0.022, -0.168), 0.030, 0.019, fur, 0.012, **fore),
            Part(
                (0.058, 0.014, -0.168),
                (0.060, 0.014, -0.205),
                0.017,
                0.021,
                dark,
                0.010,
                flat=webbed,
                **fore,
            ),
        ],
        balls=[
            Ball((0.034, 0.190, -0.358), 0.0095, DARK, True, on_skin=True, eye=True),
            Ball((0, 0.166, -0.408), 0.0135, DARK, on_skin=True),
        ],
        joints={Limb.FORE: (0.085, -0.155), Limb.HIND: (0.078, 0.140), Limb.TAIL: (0.105, 0.215)},
        neck=(0.125, -0.190),
        neck_reach=0.080,
        triangles=(1600, 420),
        cell=0.0125,
        reach={Limb.FORE: 0.05, Limb.HIND: 0.05, Limb.TAIL: 0.24},
    )


def beaver() -> Animal:
    """Return the beaver: stout, orange teeth and a broad flat tail (28 cm tall)."""
    fur, back, pale = (0.42, 0.26, 0.14), (0.33, 0.20, 0.11), (0.58, 0.42, 0.27)
    dark, teeth = (0.13, 0.10, 0.08), (0.92, 0.50, 0.13)
    fore, hind = {"mirrored": True, "limb": Limb.FORE}, {"mirrored": True, "limb": Limb.HIND}
    return Animal(
        parts=[
            Part((0, 0.152, 0.095), (0, 0.145, -0.070), 0.120, 0.097, fur, 0.04),
            Part((0, 0.192, 0.080), (0, 0.186, -0.040), 0.082, 0.068, back, 0.04),
            Part((0, 0.106, 0.070), (0, 0.098, -0.080), 0.070, 0.064, pale, 0.02),
            Part((0, 0.155, -0.100), (0, 0.184, -0.178), 0.084, 0.070, fur, 0.04),
            Part((0, 0.196, -0.188), (0, 0.180, -0.252), 0.070, 0.046, fur, 0.02),
            Part((0.023, 0.163, -0.258), (0.023, 0.160, -0.272), 0.031, 0.027, pale, 0.010, True),
            Part(
                (0, 0.150, -0.286),
                (0, 0.134, -0.290),
                0.016,
                0.015,
                teeth,
                0.002,
                flat=(1.0, 1.0, 0.55),
            ),
            Part((0.051, 0.243, -0.172), (0.056, 0.252, -0.169), 0.016, 0.014, back, 0.006, True),
            Part((0, 0.080, 0.190), (0, 0.040, 0.275), 0.056, 0.036, fur, 0.03, limb=Limb.TAIL),
            Part(
                (0, 0.026, 0.300),
                (0, 0.024, 0.430),
                0.068,
                0.074,
                dark,
                0.012,
                flat=(1.0, 0.26, 1.0),
                limb=Limb.TAIL,
            ),
            Part((0.076, 0.100, 0.095), (0.086, 0.060, 0.080), 0.068, 0.044, fur, 0.02, True),
            Part(
                (0.090, 0.019, 0.100),
                (0.095, 0.018, 0.025),
                0.023,
                0.029,
                dark,
                0.012,
                flat=(1.0, 0.65, 1.0),
                **hind,
            ),
            Part((0.060, 0.100, -0.105), (0.066, 0.024, -0.128), 0.034, 0.020, fur, 0.014, **fore),
            Part((0.066, 0.017, -0.128), (0.068, 0.017, -0.155), 0.018, 0.018, dark, 0.010, **fore),
        ],
        balls=[
            Ball((0.048, 0.217, -0.232), 0.0100, DARK, True, on_skin=True, eye=True),
            Ball((0, 0.186, -0.300), 0.0145, DARK, on_skin=True),
        ],
        joints={Limb.FORE: (0.100, -0.105), Limb.HIND: (0.060, 0.090), Limb.TAIL: (0.080, 0.190)},
        neck=(0.160, -0.105),
        neck_reach=0.070,
        triangles=(1600, 420),
        cell=0.0125,
        reach={Limb.FORE: 0.06, Limb.HIND: 0.045, Limb.TAIL: 0.14},
    )


ANIMALS: dict[str, Callable[[], Animal]] = {
    "rabbit": rabbit,
    "desert_hare": desert_hare,
    "marmot": marmot,
    "hedgehog": hedgehog,
    "squirrel": squirrel,
    "otter": otter,
    "beaver": beaver,
}
