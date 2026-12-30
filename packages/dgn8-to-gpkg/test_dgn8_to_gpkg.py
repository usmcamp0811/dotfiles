"""Records as they are in the drawings, made by hand."""

import struct
import zlib

import numpy as np
import pytest

import dgn8_to_gpkg as dgn


def element(kind, layer, geometry):
    body = bytearray(104) + geometry
    body[0] = kind
    struct.pack_into("<I", body, 4, len(body) // 2)
    struct.pack_into("<I", body, 12, layer)
    return bytes(4) + bytes(body)


def layer(identifier, name):
    text = name.encode().ljust(8, b"\0")
    entry = bytearray(element(dgn.TABLE_ENTRY, dgn.LAYER_TABLE, struct.pack("<2I", 1, len(name)) + b"\0" * 4 + text))
    entry = entry[: 4 + 112] + struct.pack("<I", len(name)) + text
    struct.pack_into("<I", entry, 4 + 4, (len(entry) - 4) // 2)
    struct.pack_into("<I", entry, 4 + 32, identifier)
    return bytes(entry)


class Drawing:
    def __init__(self, names, elements):
        self.streams = {tuple(dgn.NAMES): names, tuple(dgn.ELEMENTS): elements}

    def __enter__(self):
        return self

    def __exit__(self, *_):
        pass

    def exists(self, name):
        return tuple(name) in self.streams

    def openstream(self, name):
        data = bytes(16) + zlib.compress(self.streams[tuple(name)])
        return type("Stream", (), {"read": lambda _: data})()


@pytest.fixture
def drawing(monkeypatch):
    line = element(dgn.LINE_STRING, 80, struct.pack("<2I6d", 3, 0, 0, 0, 1000, 0, 1000, 2000))
    arc = element(dgn.ARC, 80, struct.pack("<7d", 0, np.pi / 2, 5000, 5000, np.pi / 2, 10000, 0))
    other = element(dgn.LINE_STRING, 81, struct.pack("<2I4d", 2, 0, 0, 0, 1, 1))
    made = Drawing(layer(80, "6") + layer(81, "10"), line + arc + other)
    monkeypatch.setattr(dgn.olefile, "OleFileIO", lambda _: made)
    return made


def test_one_layer_in_units_of_the_projection(drawing):
    (line, arc), skipped, layers = dgn.read("x.dgn", "6", 1000)
    assert list(line.coords) == [(0, 0), (1, 0), (1, 2)]
    assert np.allclose([arc.coords[0], arc.coords[-1]], [(10, 5), (5, 0)])
    assert not skipped and layers == {"6": 2, "10": 1}


def test_unknown_data_is_an_error(drawing):
    drawing.streams[tuple(dgn.ELEMENTS)] += b"\1" * 40
    with pytest.raises(dgn.DrawingError, match="Unknown data"):
        dgn.read("x.dgn", "6", 1000)
