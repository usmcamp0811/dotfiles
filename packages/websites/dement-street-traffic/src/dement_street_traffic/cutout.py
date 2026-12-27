"""Keeps the car in a picture and blurs everything else, so that the place cannot be recognized."""

from __future__ import annotations

import io

import numpy as np
import onnxruntime
from PIL import Image, ImageFilter

# U2-Net, which marks the main object of a picture. Its input is 320 x 320, normalized with these values.
INPUT_SIZE = (320, 320)
MEAN = (0.485, 0.456, 0.406)
DEVIATION = (0.229, 0.224, 0.225)

ASPECT = 16 / 10  # of the pictures on the website
MARGIN = 0.18  # on each side of the car, as a part of its width


class NoCar(Exception):
    """The model found no clear object in the picture."""


def keep_object(picture: Image.Image, mask: Image.Image) -> Image.Image:
    """mask is white where the object is. The rest is blurred and cropped to a margin around the object."""
    box = mask.point(lambda value: 255 if value > 127 else 0).getbbox()
    if box is None:
        raise NoCar
    left, top, right, bottom = box
    width = max((right - left) * (1 + 2 * MARGIN), (bottom - top) * (1 + 2 * MARGIN) * ASPECT)
    width = min(width, picture.width, picture.height * ASPECT)
    height = width / ASPECT
    # Centered on the object, but inside the picture.
    x = min(max((left + right - width) / 2, 0), picture.width - width)
    y = min(max((top + bottom - height) / 2, 0), picture.height - height)

    # The blur is this strong on purpose: with a light blur, houses and driveways keep their shape.
    background = picture.filter(ImageFilter.GaussianBlur(picture.width / 10))
    return Image.composite(picture, background, mask).crop((round(x), round(y), round(x + width), round(y + height)))


class Cutout:
    def __init__(self, model: str) -> None:
        self._session = onnxruntime.InferenceSession(model, providers=["CPUExecutionProvider"])
        self._input = self._session.get_inputs()[0].name

    def __call__(self, jpeg: bytes) -> bytes:
        picture = Image.open(io.BytesIO(jpeg)).convert("RGB")
        result = io.BytesIO()
        keep_object(picture, self._mask(picture)).save(result, "JPEG", quality=88)
        return result.getvalue()

    def _mask(self, picture: Image.Image) -> Image.Image:
        pixels = np.asarray(picture.resize(INPUT_SIZE, Image.Resampling.LANCZOS), dtype=np.float32)
        pixels = (pixels / max(pixels.max(), 1) - MEAN) / DEVIATION
        found = self._session.run(None, {self._input: pixels.transpose(2, 0, 1)[None].astype(np.float32)})[0][0, 0]
        # Below 0.3 is background: this removes faint remains of other things. Above 0.7 is the car.
        found = np.clip((found - 0.3) / 0.4, 0, 1)
        return Image.fromarray((found * 255).astype(np.uint8)).resize(picture.size, Image.Resampling.LANCZOS)
