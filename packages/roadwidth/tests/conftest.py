import pytest
import scene

from roadwidth import cli


@pytest.fixture(scope="session")
def grid(tmp_path_factory):
    """Three streets of 8 m and three avenues of 6 m, with their image and pavement polygons. All blocks are 120 m."""
    folder = tmp_path_factory.mktemp("grid")
    stops = (0, 80, 200, 320, 400)
    lines = [[(x, y) for x in stops] for y in stops[1:4]] + [[(x, y) for y in stops] for x in stops[1:4]]
    names = ["A Street", "B Street", "C Street", "1 Avenue", "2 Avenue", "3 Avenue"]
    scene.write_roads(folder / "roads.gpkg", lines, name=names)
    strips = [scene.strip(line[0], line[-1], 8 if number < 3 else 6) for number, line in enumerate(lines)]
    scene.write_image(folder / "image.tif", [(strip, scene.ASPHALT) for strip in strips], size=400)
    return folder


@pytest.fixture
def collect(grid):
    """Runs `roadwidth collect` on the grid."""

    def run(output, *extra):
        box = map(str, scene.bbox(5, 5, 395, 395))
        return cli._run(
            ["collect", "--bbox", *box, "--output", str(output), "--roads", "local", "--roads-file", str(grid / "roads.gpkg"),
             "--imagery-file", str(grid / "image.tif"), "--imagery-license", "test", "--workers", "1", "--no-progress", *extra]
        )  # fmt: skip

    return run
