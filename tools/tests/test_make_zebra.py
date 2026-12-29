"""Tests for tools.make_zebra: the stripes, the texture and the repainted model."""

from __future__ import annotations

import struct

from tools import make_zebra as zebra


def test_stripes_cross_the_body_and_lie_level_on_the_legs() -> None:
    """On the trunk the count changes along the body; on the legs, with height only."""
    trunk = zebra.stripe_phase((0.005, 0.000, 0.032)), zebra.stripe_phase((0.005, 0.004, 0.032))
    assert abs(trunk[1] - trunk[0]) > 0.8
    for y in (zebra.FRONT_LEG, zebra.HIND_LEG):
        across = (
            zebra.stripe_phase((0.003, y - 0.001, 0.008)),
            zebra.stripe_phase((0.003, y + 0.001, 0.008)),
        )
        assert abs(across[1] - across[0]) < 0.05
        down = zebra.stripe_phase((0.003, y, 0.008)), zebra.stripe_phase((0.003, y, 0.012))
        assert abs(down[1] - down[0]) > 1.0


def test_black_and_white_parts() -> None:
    """Hooves, muzzle and tail are black, the belly is white and the coat is striped."""
    assert zebra.black_share((0.004, 0.015, 0.001), "Hooves") == zebra.ALL_BLACK
    assert zebra.black_share((0.0, 0.021, 0.030), "Hair") == zebra.ALL_BLACK
    assert zebra.black_share((0.0, 0.0, 0.020), "Main") == zebra.ALL_WHITE
    assert zebra.black_share((0.006, 0.0, 0.033), "Main") == zebra.COAT_BLACK


def test_the_texture_goes_from_white_to_black() -> None:
    """The first row is white, the last black, and a middle one has a stripe in its middle."""
    rows = zebra.stripe_texture(32)
    assert set(rows[0]) == {zebra.WHITE}
    assert set(rows[-1]) == {zebra.BLACK}
    assert rows[16][0] == zebra.WHITE
    assert rows[16][16] == zebra.BLACK


def test_the_model_keeps_the_horse_rig_and_clips() -> None:
    """Only the coat changes: same skeleton, clips and triangles, every coat vertex with a UV."""
    source = zebra.SOURCE.read_bytes()
    before, _ = zebra.read_glb(source)
    after, binary = zebra.read_glb(zebra.repainted(source))
    assert [a["name"] for a in after["animations"]] == [a["name"] for a in before["animations"]]
    assert after["skins"] == before["skins"]
    striped = [
        p
        for p in after["meshes"][0]["primitives"]
        if after["materials"][p["material"]]["name"] == "Stripes"
    ]
    assert len(striped) == len(zebra.COAT + zebra.MANE + zebra.SOLID)
    for primitive in striped:
        accessor = after["accessors"][primitive["attributes"]["TEXCOORD_0"]]
        start = after["bufferViews"][accessor["bufferView"]]["byteOffset"]
        for i in range(accessor["count"]):
            _, share = struct.unpack_from("<2f", binary, start + i * 8)
            assert 0.0 < share < 1.0
