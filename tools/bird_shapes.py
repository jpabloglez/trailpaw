"""The birds built by :mod:`tools.make_critters`: a skin, open wings, a tail, legs and a bill.

Birds face -Z in metres; they stand or perch on their origin, water birds float on it and the
soaring ones hang from it. The skin has the wings folded; the open ones show in flight. Colours
are linear.
"""

from __future__ import annotations

from collections.abc import Callable

from tools.critter_shapes import DARK, Animal, Ball, Feathers, Limb, Part, Stick, Vec


def _legs(
    hip: Vec, foot: Vec, thick: float, toe: float, colour: Vec, webbed: bool = False
) -> list[Stick]:
    """Return both legs with their toes: three ahead and one behind, or a web."""
    legs = {"mirrored": True, "limb": Limb.HIND}
    x, y, z = foot
    low = max(y, thick * 0.5)
    ankle = (x, y + thick, z)
    out = [Stick(hip, ankle, thick * 1.3, thick, colour, **legs)]
    if webbed:
        ahead = (x + toe * 0.1, low, z - toe)
        return [*out, Stick(ankle, ahead, thick, toe * 0.45, colour, flat=0.2, **legs)]
    for side in (-0.55, 0.0, 0.55):
        ahead = (x + side * toe, low, z - toe * (1.0 - 0.3 * abs(side)))
        out.append(Stick(ankle, ahead, thick * 0.9, thick * 0.4, colour, **legs))
    return [*out, Stick(ankle, (x, low, z + toe * 0.6), thick * 0.8, thick * 0.4, colour, **legs)]


def songbird() -> Animal:
    """Return the songbird (16 cm long): what is white here takes the colour of its flock."""
    plumage, wing, cream = (1.0, 1.0, 1.0), (0.62, 0.60, 0.58), (0.86, 0.78, 0.66)
    horn, tint = (0.30, 0.22, 0.13), {"tinted": True}
    return Animal(
        parts=[
            Part((0, 0.062, 0.022), (0, 0.072, -0.018), 0.028, 0.030, plumage, 0.012, **tint),
            Part((0, 0.052, 0.004), (0, 0.068, -0.032), 0.027, 0.028, cream, 0.006),
            Part((0, 0.100, -0.034), (0, 0.100, -0.040), 0.023, 0.021, plumage, 0.012, **tint),
            Part((0, 0.088, -0.044), (0, 0.086, -0.048), 0.016, 0.015, cream, 0.006),
            Part((0, 0.062, 0.042), (0, 0.060, 0.062), 0.017, 0.009, plumage, 0.010, **tint),
            Part(
                (0.024, 0.076, -0.012),
                (0.016, 0.064, 0.056),
                0.019,
                0.007,
                wing,
                0.004,
                True,
                (0.5, 1.0, 1.0),
                **tint,
            ),
        ],
        balls=[Ball((0.018, 0.105, -0.048), 0.0042, DARK, True, on_skin=True, eye=True)],
        sticks=[
            Stick((0, 0.098, -0.056), (0, 0.095, -0.074), 0.0062, 0.0012, horn, flat=0.9),
            *_legs((0.012, 0.042, 0.004), (0.013, 0.0, -0.004), 0.0017, 0.014, horn),
        ],
        wing=Feathers(
            [
                (0.016, -0.024, 0.036, 0.082),
                (0.070, -0.036, 0.034, 0.084),
                (0.115, -0.026, 0.034, 0.082),
                (0.150, 0.004, 0.034, 0.080),
            ],
            plumage,
            wing,
            (0.80, 0.77, 0.72),
            (0.45, 0.43, 0.42),
            tinted=True,
        ),
        tail=Feathers(
            [(0.052, 0, 0.007, 0.064), (0.080, 0, 0.012, 0.062), (0.112, 0, 0.019, 0.060)],
            plumage,
            wing,
            wing,
            (0.45, 0.43, 0.42),
            tinted=True,
        ),
        joints={Limb.HIND: (0.045, 0.004), Limb.WING: (0.082, 0.0)},
        neck=(0.084, -0.024),
        neck_reach=0.020,
        triangles=(620, 170),
        cell=0.0052,
    )


def eagle() -> Animal:
    """Return the golden eagle, wings spread (2.1 m): dark brown with a golden nape."""
    brown, dark, gold = (0.17, 0.095, 0.045), (0.075, 0.045, 0.028), (0.46, 0.27, 0.10)
    yellow = (0.80, 0.55, 0.12)
    return Animal(
        parts=[
            Part((0, 0.0, 0.14), (0, 0.0, -0.13), 0.085, 0.115, brown, 0.04),
            Part((0, 0.005, 0.20), (0, 0.010, 0.36), 0.065, 0.028, brown, 0.04),
            Part((0, 0.020, -0.21), (0, 0.032, -0.31), 0.078, 0.060, gold, 0.04),
            Part((0, 0.045, -0.33), (0, 0.040, -0.36), 0.054, 0.044, gold, 0.02),
            Part((0.05, -0.075, 0.08), (0.05, -0.080, 0.20), 0.036, 0.022, brown, 0.02, True),
        ],
        balls=[Ball((0.040, 0.056, -0.372), 0.0105, DARK, True, on_skin=True, eye=True)],
        sticks=[
            Stick((0, 0.040, -0.385), (0, 0.032, -0.425), 0.027, 0.018, yellow),
            Stick((0, 0.032, -0.425), (0, 0.002, -0.452), 0.018, 0.003, (0.08, 0.07, 0.07)),
            Stick((0.05, -0.085, 0.20), (0.05, -0.080, 0.265), 0.016, 0.008, yellow, True),
        ],
        wing=Feathers(
            [
                (0.060, -0.150, 0.170, 0.030),
                (0.300, -0.210, 0.170, 0.060),
                (0.560, -0.215, 0.160, 0.085),
                (0.760, -0.160, 0.140, 0.095),
            ],
            brown,
            dark,
            (0.21, 0.135, 0.075),
            (0.045, 0.030, 0.022),
            fingers=6,
            finger=0.30,
        ),
        tail=Feathers(
            [(0.30, 0, 0.045, 0.015), (0.42, 0, 0.120, 0.012), (0.60, 0, 0.190, 0.010)],
            brown,
            (0.24, 0.17, 0.10),
            (0.28, 0.21, 0.14),
            dark,
        ),
        joints={Limb.WING: (0.030, 0.0)},
        neck=(0.02, -0.22),
        neck_reach=0.10,
        triangles=(900, 260),
        cell=0.021,
        lowest=-1.0,
    )


def vulture() -> Animal:
    """Return the vulture, wings spread (2.4 m): sandy in front, a bald head in a pale ruff."""
    sand, dark, ruff = (0.38, 0.27, 0.16), (0.065, 0.048, 0.040), (0.78, 0.70, 0.58)
    bald = (0.62, 0.40, 0.33)
    return Animal(
        parts=[
            Part((0, 0.0, 0.15), (0, 0.0, -0.14), 0.095, 0.130, sand, 0.05),
            Part((0, 0.005, 0.20), (0, 0.010, 0.32), 0.070, 0.035, dark, 0.04),
            Part((0, 0.010, -0.225), (0, 0.005, -0.250), 0.085, 0.080, ruff, 0.015),
            Part((0, -0.010, -0.28), (0, -0.035, -0.355), 0.040, 0.031, bald, 0.012),
            Part((0, -0.030, -0.375), (0, -0.040, -0.410), 0.036, 0.026, bald, 0.010),
        ],
        balls=[Ball((0.030, -0.022, -0.392), 0.0085, DARK, True, on_skin=True, eye=True)],
        sticks=[
            Stick((0, -0.040, -0.420), (0, -0.050, -0.462), 0.019, 0.015, (0.45, 0.42, 0.36)),
            Stick((0, -0.050, -0.462), (0, -0.082, -0.485), 0.015, 0.003, dark),
            Stick(
                (0.05, -0.085, 0.16), (0.05, -0.070, 0.300), 0.020, 0.010, (0.4, 0.36, 0.3), True
            ),
        ],
        wing=Feathers(
            [
                (0.070, -0.160, 0.220, 0.030),
                (0.330, -0.215, 0.250, 0.075),
                (0.640, -0.215, 0.230, 0.115),
                (0.880, -0.165, 0.175, 0.130),
            ],
            sand,
            dark,
            (0.42, 0.31, 0.20),
            dark,
            fingers=7,
            finger=0.33,
        ),
        tail=Feathers(
            [(0.27, 0, 0.060, 0.012), (0.36, 0, 0.130, 0.008), (0.47, 0, 0.160, 0.0)],
            dark,
            dark,
            dark,
            (0.05, 0.04, 0.035),
        ),
        joints={Limb.WING: (0.030, 0.0)},
        neck=(0.0, -0.25),
        neck_reach=0.08,
        triangles=(900, 260),
        cell=0.021,
        lowest=-1.0,
    )


def owl() -> Animal:
    """Return the tawny owl, upright (35 cm tall): a big round head with a pale face."""
    brown, dark, pale = (0.34, 0.215, 0.12), (0.20, 0.125, 0.07), (0.74, 0.62, 0.46)
    bark, horn = (0.27, 0.17, 0.095), (0.72, 0.58, 0.28)
    face = {"flat": (1.0, 1.0, 0.55)}
    return Animal(
        parts=[
            Part((0, 0.110, 0.012), (0, 0.185, 0.0), 0.082, 0.078, brown, 0.04),
            Part((0, 0.105, -0.022), (0, 0.175, -0.026), 0.066, 0.062, pale, 0.02),
            Part((0, 0.275, -0.002), (0, 0.288, -0.004), 0.083, 0.078, brown, 0.03),
            Part(
                (0.033, 0.272, -0.052),
                (0.033, 0.280, -0.054),
                0.045,
                0.042,
                pale,
                0.010,
                True,
                **face,
            ),
            Part((0, 0.325, -0.050), (0, 0.300, -0.070), 0.015, 0.009, dark, 0.008),
            Part(
                (0.070, 0.200, 0.010),
                (0.040, 0.050, 0.060),
                0.056,
                0.022,
                bark,
                0.008,
                True,
                (0.45, 1.0, 1.0),
            ),
            Part((0.030, 0.045, -0.010), (0.032, 0.020, -0.016), 0.026, 0.018, pale, 0.010, True),
        ],
        balls=[Ball((0.030, 0.280, -0.085), 0.0125, DARK, True, on_skin=True, eye=True)],
        sticks=[
            Stick((0, 0.272, -0.078), (0, 0.248, -0.098), 0.0095, 0.0020, horn),
            *(
                Stick(
                    (x, 0.012, -0.020),
                    (x * 1.15, 0.005, -0.052),
                    0.0065,
                    0.0025,
                    horn,
                    True,
                    Limb.HIND,
                )
                for x in (0.022, 0.036)
            ),
        ],
        wing=Feathers(
            [
                (0.045, -0.050, 0.120, 0.205),
                (0.170, -0.080, 0.125, 0.212),
                (0.300, -0.065, 0.115, 0.212),
                (0.410, 0.005, 0.090, 0.205),
            ],
            brown,
            bark,
            (0.62, 0.50, 0.36),
            dark,
        ),
        tail=Feathers(
            [(0.045, 0, 0.030, 0.075), (0.075, 0, 0.042, 0.030), (0.092, 0, 0.044, -0.020)],
            brown,
            bark,
            pale,
            dark,
        ),
        joints={Limb.HIND: (0.050, 0.0), Limb.WING: (0.205, 0.0)},
        neck=(0.230, 0.030),
        neck_reach=0.035,
        triangles=(1000, 280),
        cell=0.0125,
        reach={Limb.HIND: 0.03},
    )


def kingfisher() -> Animal:
    """Return the kingfisher (18 cm tall): blue above, orange below, a dagger of a bill."""
    blue, bright, orange = (0.02, 0.24, 0.46), (0.08, 0.58, 0.78), (0.82, 0.30, 0.06)
    white, coral = (0.90, 0.88, 0.80), (0.75, 0.17, 0.07)
    return Animal(
        parts=[
            Part((0, 0.062, 0.014), (0, 0.095, -0.002), 0.034, 0.036, blue, 0.02),
            Part((0, 0.058, -0.004), (0, 0.092, -0.016), 0.031, 0.031, orange, 0.008),
            Part((0, 0.110, 0.030), (0, 0.045, 0.044), 0.012, 0.012, bright, 0.006),
            Part((0, 0.143, -0.010), (0, 0.143, -0.030), 0.034, 0.028, blue, 0.014),
            Part((0, 0.122, -0.032), (0, 0.120, -0.036), 0.018, 0.016, white, 0.006),
            Part((0.024, 0.138, -0.034), (0.030, 0.134, -0.012), 0.011, 0.010, orange, 0.004, True),
            Part((0.029, 0.128, 0.004), (0.028, 0.124, 0.012), 0.010, 0.008, white, 0.004, True),
            Part(
                (0.031, 0.096, 0.004),
                (0.016, 0.040, 0.046),
                0.024,
                0.009,
                blue,
                0.004,
                True,
                (0.5, 1.0, 1.0),
            ),
        ],
        balls=[Ball((0.024, 0.149, -0.040), 0.0055, DARK, True, on_skin=True, eye=True)],
        sticks=[
            Stick((0, 0.139, -0.050), (0, 0.136, -0.112), 0.0085, 0.0012, (0.05, 0.045, 0.05)),
            *_legs((0.012, 0.035, -0.002), (0.013, 0.0, -0.004), 0.0028, 0.015, coral),
        ],
        wing=Feathers(
            [
                (0.020, -0.030, 0.045, 0.108),
                (0.080, -0.044, 0.042, 0.112),
                (0.130, -0.030, 0.040, 0.110),
                (0.170, 0.008, 0.036, 0.107),
            ],
            blue,
            (0.02, 0.30, 0.48),
            (0.70, 0.34, 0.14),
            (0.02, 0.09, 0.16),
        ),
        tail=Feathers(
            [(0.040, 0, 0.012, 0.045), (0.054, 0, 0.015, 0.030), (0.066, 0, 0.016, 0.016)],
            bright,
            blue,
            (0.05, 0.10, 0.16),
            blue,
        ),
        joints={Limb.HIND: (0.038, 0.0), Limb.WING: (0.108, 0.0)},
        neck=(0.122, 0.004),
        neck_reach=0.020,
        triangles=(900, 230),
        cell=0.0058,
    )


def heron() -> Animal:
    """Return the grey heron (1 m tall): long legs, a neck in an S and a black crest."""
    grey, slate, pale = (0.34, 0.38, 0.43), (0.10, 0.115, 0.14), (0.80, 0.81, 0.79)
    yellow, shank = (0.80, 0.56, 0.16), (0.38, 0.31, 0.19)
    return Animal(
        parts=[
            Part((0, 0.625, 0.120), (0, 0.660, -0.080), 0.075, 0.088, grey, 0.05),
            Part((0, 0.600, 0.060), (0, 0.625, -0.100), 0.062, 0.062, pale, 0.03),
            Part((0, 0.690, -0.130), (0, 0.760, -0.205), 0.052, 0.034, pale, 0.04),
            Part((0, 0.760, -0.205), (0, 0.840, -0.165), 0.032, 0.026, pale, 0.02),
            Part((0, 0.840, -0.165), (0, 0.930, -0.175), 0.026, 0.024, pale, 0.02),
            Part((0, 0.950, -0.185), (0, 0.948, -0.235), 0.034, 0.023, pale, 0.015),
            Part((0.018, 0.968, -0.205), (0.014, 0.966, -0.150), 0.013, 0.012, slate, 0.006, True),
            Part(
                (0.080, 0.670, -0.050),
                (0.040, 0.600, 0.200),
                0.066,
                0.022,
                grey,
                0.010,
                True,
                (0.45, 1.0, 1.0),
            ),
            Part((0.050, 0.615, 0.170), (0.030, 0.590, 0.250), 0.024, 0.014, slate, 0.012, True),
            Part((0.040, 0.560, 0.030), (0.042, 0.480, 0.030), 0.032, 0.015, pale, 0.02, True),
        ],
        balls=[
            Ball((0.024, 0.956, -0.222), 0.0075, (0.75, 0.60, 0.10), True, on_skin=True, eye=True)
        ],
        sticks=[
            Stick((0, 0.946, -0.250), (0, 0.932, -0.385), 0.014, 0.0025, yellow),
            Stick((0.008, 0.966, -0.155), (0.012, 0.925, -0.050), 0.006, 0.0015, slate, True),
            *_legs((0.042, 0.500, 0.030), (0.044, 0.0, 0.030), 0.0085, 0.075, shank),
        ],
        wing=Feathers(
            [
                (0.055, -0.130, 0.160, 0.705),
                (0.300, -0.200, 0.160, 0.735),
                (0.560, -0.165, 0.150, 0.740),
                (0.800, -0.020, 0.130, 0.725),
            ],
            grey,
            slate,
            (0.50, 0.53, 0.57),
            slate,
        ),
        tail=Feathers(
            [(0.180, 0, 0.030, 0.620), (0.240, 0, 0.050, 0.605), (0.310, 0, 0.056, 0.590)],
            grey,
            grey,
            pale,
            slate,
        ),
        joints={Limb.HIND: (0.530, 0.030), Limb.WING: (0.700, 0.0)},
        neck=(0.690, -0.120),
        neck_reach=0.090,
        triangles=(1150, 320),
        cell=0.0165,
        reach={Limb.HIND: 0.05},
    )


def duck() -> Animal:
    """Return the mallard, afloat (30 cm long): a green head, a white collar and a curled tail."""
    back, side, breast = (0.30, 0.25, 0.20), (0.60, 0.57, 0.53), (0.24, 0.11, 0.06)
    green, white, black = (0.02, 0.20, 0.10), (0.90, 0.90, 0.86), (0.04, 0.045, 0.05)
    bill, blue = (0.80, 0.60, 0.10), (0.06, 0.12, 0.42)
    return Animal(
        parts=[
            Part((0, 0.035, 0.070), (0, 0.035, -0.045), 0.068, 0.070, side, 0.03),
            Part((0, 0.075, 0.075), (0, 0.072, -0.025), 0.045, 0.046, back, 0.02),
            Part((0, 0.045, -0.075), (0, 0.075, -0.088), 0.056, 0.036, breast, 0.02),
            Part((0, 0.100, -0.094), (0, 0.108, -0.097), 0.026, 0.026, white, 0.004),
            Part((0, 0.122, -0.100), (0, 0.140, -0.104), 0.028, 0.030, green, 0.006),
            Part((0, 0.153, -0.108), (0, 0.148, -0.130), 0.034, 0.026, green, 0.015),
            Part((0, 0.065, 0.120), (0, 0.092, 0.175), 0.035, 0.013, black, 0.02),
            Part(
                (0.058, 0.070, -0.030),
                (0.026, 0.078, 0.140),
                0.042,
                0.014,
                back,
                0.006,
                True,
                (0.45, 1.0, 1.0),
            ),
            Part((0.063, 0.062, 0.055), (0.053, 0.064, 0.090), 0.012, 0.010, blue, 0.003, True),
        ],
        balls=[Ball((0.026, 0.160, -0.128), 0.0062, DARK, True, on_skin=True, eye=True)],
        sticks=[
            Stick((0, 0.146, -0.148), (0, 0.137, -0.196), 0.015, 0.015, bill, flat=0.45),
            *_legs((0.030, -0.010, 0.040), (0.034, -0.062, 0.040), 0.006, 0.045, bill, webbed=True),
        ],
        wing=Feathers(
            [
                (0.040, -0.060, 0.080, 0.095),
                (0.160, -0.085, 0.065, 0.105),
                (0.290, -0.055, 0.060, 0.105),
                (0.400, 0.015, 0.050, 0.100),
            ],
            back,
            blue,
            (0.78, 0.76, 0.72),
            (0.17, 0.14, 0.12),
        ),
        joints={Limb.HIND: (-0.005, 0.040), Limb.WING: (0.095, 0.0)},
        neck=(0.085, -0.085),
        neck_reach=0.030,
        triangles=(1000, 280),
        cell=0.0098,
        lowest=-0.04,
    )


def swan() -> Animal:
    """Return the mute swan, afloat (75 cm tall): white, raised wings, an orange bill."""
    white, shade, black = (0.93, 0.93, 0.91), (0.80, 0.81, 0.82), (0.045, 0.04, 0.045)
    orange = (0.86, 0.33, 0.06)
    wing = {"mirrored": True, "flat": (0.5, 1.0, 1.0)}
    return Animal(
        parts=[
            Part((0, 0.100, 0.200), (0, 0.090, -0.150), 0.160, 0.165, white, 0.08),
            Part((0, 0.170, 0.340), (0, 0.250, 0.450), 0.085, 0.026, white, 0.06),
            Part((0, 0.170, -0.240), (0, 0.290, -0.325), 0.088, 0.050, white, 0.06),
            Part((0, 0.290, -0.325), (0, 0.440, -0.310), 0.047, 0.038, white, 0.03),
            Part((0, 0.440, -0.310), (0, 0.580, -0.265), 0.037, 0.033, white, 0.02),
            Part((0, 0.580, -0.265), (0, 0.665, -0.295), 0.033, 0.034, white, 0.02),
            Part((0, 0.680, -0.310), (0, 0.665, -0.365), 0.043, 0.030, white, 0.02),
            Part((0.130, 0.210, -0.080), (0.085, 0.270, 0.290), 0.105, 0.050, white, 0.03, **wing),
            Part((0.100, 0.250, 0.180), (0.045, 0.290, 0.400), 0.060, 0.020, shade, 0.03, **wing),
        ],
        balls=[
            Ball((0.036, 0.680, -0.342), 0.0075, DARK, True, on_skin=True, eye=True),
            Ball((0, 0.678, -0.390), 0.0125, black),
        ],
        sticks=[
            Stick((0, 0.664, -0.380), (0, 0.636, -0.472), 0.023, 0.017, orange, flat=0.7),
            Stick((0, 0.638, -0.466), (0, 0.630, -0.484), 0.017, 0.010, black, flat=0.6),
            *_legs((0.070, -0.010, 0.120), (0.080, -0.150, 0.120), 0.014, 0.11, black, webbed=True),
        ],
        wing=Feathers(
            [
                (0.090, -0.160, 0.190, 0.240),
                (0.400, -0.230, 0.170, 0.275),
                (0.740, -0.165, 0.150, 0.280),
                (1.030, 0.000, 0.120, 0.265),
            ],
            white,
            shade,
            shade,
            white,
        ),
        joints={Limb.HIND: (0.0, 0.120), Limb.WING: (0.240, 0.0)},
        neck=(0.230, -0.270),
        neck_reach=0.110,
        triangles=(1300, 360),
        cell=0.0185,
        lowest=-0.09,
    )


def chicken() -> Animal:
    """Return the white hen (35 cm tall): a red comb and wattles, a tail held high."""
    white, cream, red = (0.90, 0.87, 0.80), (0.78, 0.71, 0.60), (0.70, 0.05, 0.035)
    yellow = (0.82, 0.55, 0.12)
    comb = {"flat": (0.4, 1.0, 1.0)}
    return Animal(
        parts=[
            Part((0, 0.165, 0.045), (0, 0.165, -0.040), 0.078, 0.076, white, 0.04),
            Part((0, 0.190, -0.075), (0, 0.262, -0.092), 0.055, 0.033, white, 0.04),
            Part((0, 0.282, -0.095), (0, 0.280, -0.108), 0.034, 0.029, white, 0.02),
            Part((0, 0.200, 0.090), (0, 0.305, 0.165), 0.052, 0.012, white, 0.04, flat=(0.6, 1, 1)),
            Part((0, 0.215, 0.105), (0, 0.265, 0.185), 0.036, 0.010, cream, 0.02, flat=(0.6, 1, 1)),
            Part((0, 0.318, -0.122), (0, 0.326, -0.110), 0.013, 0.016, red, 0.004, **comb),
            Part((0, 0.324, -0.098), (0, 0.334, -0.090), 0.014, 0.014, red, 0.004, **comb),
            Part((0, 0.316, -0.078), (0, 0.322, -0.068), 0.012, 0.009, red, 0.004, **comb),
            Part((0.009, 0.252, -0.128), (0.010, 0.240, -0.126), 0.0085, 0.010, red, 0.003, True),
            Part(
                (0.062, 0.185, -0.030),
                (0.048, 0.165, 0.095),
                0.052,
                0.020,
                cream,
                0.008,
                True,
                (0.5, 1.0, 1.0),
            ),
            Part((0.036, 0.105, 0.010), (0.036, 0.075, 0.008), 0.034, 0.015, white, 0.02, True),
        ],
        balls=[Ball((0.026, 0.290, -0.118), 0.0062, DARK, True, on_skin=True, eye=True)],
        sticks=[
            Stick((0, 0.277, -0.132), (0, 0.268, -0.160), 0.0105, 0.0020, yellow),
            *_legs((0.036, 0.085, 0.008), (0.038, 0.0, 0.004), 0.0062, 0.040, yellow),
        ],
        wing=Feathers(
            [
                (0.050, -0.055, 0.075, 0.205),
                (0.130, -0.075, 0.080, 0.212),
                (0.200, -0.050, 0.070, 0.210),
                (0.245, 0.000, 0.050, 0.205),
            ],
            white,
            cream,
            cream,
            white,
        ),
        joints={Limb.HIND: (0.095, 0.008), Limb.WING: (0.205, 0.0)},
        neck=(0.215, -0.060),
        neck_reach=0.035,
        triangles=(1200, 330),
        cell=0.0100,
        reach={Limb.HIND: 0.03},
    )


BIRDS: dict[str, Callable[[], Animal]] = {
    "songbird": songbird,
    "eagle": eagle,
    "vulture": vulture,
    "owl": owl,
    "kingfisher": kingfisher,
    "heron": heron,
    "duck": duck,
    "swan": swan,
    "chicken": chicken,
}
