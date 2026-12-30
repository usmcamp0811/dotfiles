"""Small synthetic places with known pavement widths, near 86.57 W 34.74 N in UTM zone 16N."""

import cv2
import geopandas
import numpy as np
import rasterio
from pyproj import Transformer
from rasterio.transform import from_origin
from shapely.geometry import LineString

CRS = 32616
ORIGIN = (539000.0, 3844000.0)  # lower left corner of each scene
ASPHALT, GRASS, CANOPY, CAR = (125, 128, 130, 120), (120, 150, 100, 200), (45, 75, 50, 170), (220, 40, 40, 60)
OVERSAMPLE = 8  # the scene is drawn finer than the image, so that edges fall between pixels


def at(x, y):
    return ORIGIN[0] + x, ORIGIN[1] + y


def degrees(points):
    return list(zip(*Transformer.from_crs(CRS, 4326, always_xy=True).transform(*zip(*points))))


def bbox(x0, y0, x1, y1):
    (west, south), (east, north) = degrees([at(x0, y0), at(x1, y1)])
    return west, south, east, north


def write_roads(path, lines, **fields):
    """`lines` in scene meters."""
    data = {"highway": ["residential"] * len(lines), **fields}
    geometry = [LineString([at(*point) for point in line]) for line in lines]
    geopandas.GeoDataFrame(data, geometry=geometry, crs=CRS).to_file(path, driver="GeoJSON" if path.suffix == ".geojson" else "GPKG")
    return path


def write_image(path, shapes, size=200, gsd=0.6, noise=3.0, bands=4, nodata=None):
    """`shapes` are (polygon in scene meters, color), painted in order on grass."""
    fine = gsd / OVERSAMPLE
    pixels = round(size / gsd) * OVERSAMPLE
    image = np.empty((pixels, pixels, 4), np.uint8)
    image[:] = GRASS
    for polygon, color in shapes:
        corners = np.array([(x / fine - 0.5, pixels - y / fine - 0.5) for x, y in polygon])
        cv2.fillPoly(image, [np.round(corners * 256).astype(np.int32)], color, shift=8)
    small = cv2.resize(image, None, fx=1 / OVERSAMPLE, fy=1 / OVERSAMPLE, interpolation=cv2.INTER_AREA).astype(float)
    small += np.random.default_rng(1).normal(0, noise, small.shape)
    data = np.clip(small, 0, 255).astype(np.uint8).transpose(2, 0, 1)[:bands]
    top_left = from_origin(ORIGIN[0], ORIGIN[1] + small.shape[0] * gsd, gsd, gsd)
    profile = {"driver": "GTiff", "width": data.shape[2], "height": data.shape[1], "count": bands, "dtype": "uint8", "nodata": nodata}
    with rasterio.open(path, "w", crs=CRS, transform=top_left, photometric="RGB", **profile) as raster:
        raster.write(data)
    return path


def strip(start, end, width, shift=0.0):
    """A straight road as a polygon. `shift` moves it to the left of its direction."""
    start, end = np.array(start, float), np.array(end, float)
    forward = (end - start) / np.linalg.norm(end - start)
    left = np.array([-forward[1], forward[0]])
    return [tuple(p + left * (shift + s * width / 2)) for p, s in ((start, 1), (end, 1), (end, -1), (start, -1))]
