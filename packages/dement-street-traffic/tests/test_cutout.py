import pytest
from PIL import Image, ImageDraw

from dement_street_traffic.cutout import ASPECT, NoCar, keep_object


def test_the_object_is_sharp_and_the_rest_is_gone():
    # Black and white stripes, with a red object right of the middle.
    picture = Image.new("RGB", (800, 500), "white")
    draw = ImageDraw.Draw(picture)
    for x in range(0, 800, 40):
        draw.rectangle((x, 0, x + 19, 499), "black")
    draw.rectangle((500, 200, 639, 279), (200, 0, 0))
    mask = Image.new("L", picture.size)
    ImageDraw.Draw(mask).rectangle((500, 200, 639, 279), 255)

    result = keep_object(picture, mask)

    assert result.width < 300 and result.width / result.height == pytest.approx(ASPECT, abs=0.02)
    assert result.getpixel((result.width // 2, result.height // 2)) == (200, 0, 0)
    edge = [result.getpixel((x, 0))[1] for x in range(result.width)]
    assert max(edge) - min(edge) < 25  # the stripes cannot be seen


def test_a_picture_without_an_object_is_refused():
    with pytest.raises(NoCar):
        keep_object(Image.new("RGB", (800, 500)), Image.new("L", (800, 500)))
