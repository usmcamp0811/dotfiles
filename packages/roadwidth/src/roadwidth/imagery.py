"""Georeferenced imagery: NAIP tiles from the USGS, or local GeoTIFF files."""

import hashlib
import json
import math
from collections.abc import Callable
from dataclasses import asdict, dataclass
from datetime import UTC, datetime
from pathlib import Path

import cv2
import numpy as np
import rasterio
from pyproj import CRS, Transformer
from rasterio.enums import ColorInterp
from rasterio.merge import merge
from rasterio.windows import Window, from_bounds
from shapely import STRtree
from shapely.geometry import box, shape
from shapely.ops import transform as transform_shape
from shapely.ops import unary_union

from . import RoadwidthError, web

NAIP_URL = "https://imagery.nationalmap.gov/arcgis/rest/services/USGSNAIPImagery/ImageServer"
NAIP_LICENSE = "Public domain. Credit: USDA Farm Production and Conservation Business Center, USGS The National Map"
TILE_PIXELS = 1000
# Measured on compressed tiles of the service: close to 3.5 bytes for the four bands of one pixel.
BYTES_PER_PIXEL = 3.5
GAP_SIZE_M = 3.0  # wider than white paint or a white car


@dataclass
class Asset:
    """One raster file that the measurement reads."""

    path: str
    provider: str
    license: str
    asset_ids: list  # of the provider
    capture_dates: list
    gsd_m: float
    resampling: str
    crs: str = ""
    transform: list | None = None
    nodata: float | None = None
    bounds: list | None = None  # in `crs`
    sha256: str = ""
    horizontal_accuracy: str = "not supplied"

    def inspect(self) -> "Asset":
        path = Path(self.path)
        with rasterio.open(path) as raster:
            if raster.crs is None or raster.transform.is_identity:
                raise RoadwidthError(f"{path} is not georeferenced.")
            if raster.transform.b or raster.transform.d or raster.transform.e > 0:
                raise RoadwidthError(f"{path} is rotated. Make it north-up first, for example with gdalwarp.")
            self.crs = raster.crs.to_wkt()
            self.transform = list(raster.transform)[:6]
            self.nodata = raster.nodata
            self.bounds = list(raster.bounds)
            self.gsd_m = self.gsd_m or _ground_pixel(raster)
            if not self.capture_dates and (stamp := raster.tags().get("TIFFTAG_DATETIME")):
                self.capture_dates = [stamp]
        self.sha256 = file_hash(path)
        return self

    def record(self) -> dict:
        return asdict(self)


def file_hash(path: Path) -> str:
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def _ground_pixel(raster) -> float:
    """Size of a pixel on the ground in the middle of the raster, also for a raster in degrees or Web Mercator."""
    row, col = raster.height // 2, raster.width // 2
    xs, ys = zip(*(raster.transform * point for point in ((col, row), (col + 1, row), (col, row + 1))))
    lon, lat = Transformer.from_crs(raster.crs, 4326, always_xy=True).transform(xs, ys)
    east = 111_320 * math.cos(math.radians(lat[0]))
    sizes = [math.hypot((lon[i] - lon[0]) * east, (lat[i] - lat[0]) * 110_950) for i in (1, 2)]
    return round(max(sizes), 4)


def local_assets(paths, license_text: str | None, capture_date: str | None) -> list[Asset]:
    return [
        Asset(
            path=str(Path(path).resolve()),
            provider="local file",
            license=license_text or "NOT STATED: check the license before you publish images or results",
            asset_ids=[Path(path).name],
            capture_dates=[capture_date] if capture_date else [],
            gsd_m=0.0,
            resampling="none",
        ).inspect()
        for path in paths
    ]


# --- NAIP ---------------------------------------------------------------------------------------------------------


@dataclass
class NaipTile:
    name: str
    bounds: tuple
    epsg: int
    items: list
    gsd_m: float


def plan_naip(areas, crs: CRS, bbox) -> tuple[list[NaipTile], int]:
    """Tiles that cover `areas` (shapes in `crs`), each from the newest year that covers it completely.

    Returns the tiles and the number of needed tiles without imagery.
    """
    answer = web.request(
        "GET",
        f"{NAIP_URL}/query",
        params={
            "where": "Category=1",
            "geometry": ",".join(map(str, bbox)),
            "geometryType": "esriGeometryEnvelope",
            "inSR": 4326,
            "spatialRel": "esriSpatialRelIntersects",
            "outFields": "OBJECTID,Year,raster_name,acquisition_date,resolution_value,resolution_units",
            "returnGeometry": "true",
            "outSR": 4326,
            "f": "json",
        },
    ).json()
    if "error" in answer:
        raise RoadwidthError(f"The NAIP service refused the query: {answer['error'].get('message')}")
    if answer.get("exceededTransferLimit"):
        raise RoadwidthError("This rectangle needs more NAIP photos than one query returns. Use a smaller rectangle.")
    features = answer.get("features", [])
    if not features:
        raise RoadwidthError("NAIP has no imagery here: it covers only the contiguous USA. Use --imagery local.")

    zone = crs.to_epsg() % 100
    epsg = 26900 + zone
    if not 10 <= zone <= 19:
        raise RoadwidthError("NAIP covers UTM zones 10 to 19 only. Use --imagery local.")
    to_tiles = Transformer.from_crs(4326, epsg, always_xy=True).transform
    items = []
    for feature in features:
        row = feature["attributes"]
        if row["resolution_units"] != "METER":
            raise RoadwidthError(f"NAIP photo {row['raster_name']} has an unknown resolution unit.")
        footprint = transform_shape(to_tiles, shape({"type": "Polygon", "coordinates": feature["geometry"]["rings"]}))
        date = datetime.fromtimestamp(row["acquisition_date"] / 1000, UTC).date().isoformat()
        items.append({"id": row["OBJECTID"], "name": row["raster_name"], "year": row["Year"], "date": date,
                      "gsd": round(row["resolution_value"], 3), "footprint": footprint})  # fmt: skip

    to_grid = Transformer.from_crs(crs, epsg, always_xy=True).transform
    needed = STRtree([transform_shape(to_grid, area) for area in areas])
    west, south, east, north = needed.geometries[0].bounds if len(areas) == 1 else _total_bounds(needed.geometries)
    tiles, missing = [], 0
    size = TILE_PIXELS * max(item["gsd"] for item in items)
    for column in range(int(west // size), int(east // size) + 1):
        for row in range(int(south // size), int(north // size) + 1):
            tile = box(column * size, row * size, (column + 1) * size, (row + 1) * size)
            if not len(needed.query(tile, predicate="intersects")):
                continue
            for year in sorted({item["year"] for item in items}, reverse=True):
                chosen = [i for i in items if i["year"] == year and i["footprint"].intersects(tile)]
                if chosen and unary_union([i["footprint"] for i in chosen]).buffer(0.5).covers(tile):
                    gsd = max(i["gsd"] for i in chosen)
                    tiles.append(NaipTile(f"naip-{year}-{epsg}-{column}-{row}", tile.bounds, epsg, chosen, gsd))
                    break
            else:
                missing += 1
    return tiles, missing


def _total_bounds(shapes) -> tuple:
    corners = np.array([item.bounds for item in shapes])
    return (*corners[:, :2].min(axis=0), *corners[:, 2:].max(axis=0))


def tile_bytes(tile: NaipTile) -> float:
    west, south, east, north = tile.bounds
    return (east - west) * (north - south) / tile.gsd_m**2 * BYTES_PER_PIXEL


def download_naip(tiles, folder: Path, limit_mb: float, advance: Callable[[int], None]) -> list[Asset]:
    """Download the tiles that are not in the cache. `advance` gets the bytes of each finished tile."""
    waiting = [tile for tile in tiles if not (folder / f"{tile.name}.tif").exists()]
    estimate = sum(map(tile_bytes, waiting)) / 1e6
    if estimate > limit_mb:
        raise RoadwidthError(f"The imagery needs about {estimate:.0f} MB. The limit is --max-download-mb {limit_mb:g}.")
    received = 0
    assets = []
    for tile in tiles:
        path = folder / f"{tile.name}.tif"
        if tile in waiting:
            west, south, east, north = tile.bounds
            body = web.request(
                "GET",
                f"{NAIP_URL}/exportImage",
                params={
                    "bbox": f"{west},{south},{east},{north}",
                    "bboxSR": tile.epsg,
                    "imageSR": tile.epsg,
                    "size": f"{round((east - west) / tile.gsd_m)},{round((north - south) / tile.gsd_m)}",
                    "format": "tiff",
                    "compression": "LZ77",
                    "pixelType": "U8",
                    "interpolation": "RSP_NearestNeighbor",
                    # Only the chosen photos: otherwise the service may mix years.
                    "mosaicRule": json.dumps({"mosaicMethod": "esriMosaicLockRaster", "lockRasterIds": [i["id"] for i in tile.items]}),
                    "f": "image",
                },
            ).content
            if body[:2] not in (b"II", b"MM"):
                raise RoadwidthError(f"The NAIP service did not return an image for {tile.name}: {body[:200]!r}")
            received += len(body)
            if received > limit_mb * 1e6:
                raise RoadwidthError(f"The download passed the limit of --max-download-mb {limit_mb:g}.")
            partial = path.with_suffix(".partial")
            partial.write_bytes(body)
            partial.replace(path)
        assets.append(
            Asset(
                path=str(path.resolve()),
                provider="USGS NAIP Imagery (The National Map)",
                license=NAIP_LICENSE,
                asset_ids=sorted(item["name"] for item in tile.items),
                capture_dates=sorted({item["date"] for item in tile.items}),
                gsd_m=tile.gsd_m,
                resampling="nearest neighbor by the service, to the UTM grid at the native pixel size",
            ).inspect()
        )
        advance(path.stat().st_size)
    return assets


# --- Reading ------------------------------------------------------------------------------------------------------


@dataclass
class Chip:
    """A north-up piece of imagery. `bands` is (3 or 4, rows, columns) in 0..255; `valid` marks real pixels."""

    bands: np.ndarray
    valid: np.ndarray
    transform: rasterio.Affine
    crs: str
    assets: list  # indexes into the reader's assets


class ImageReader:
    """Reads chips from many files. When files overlap, the first one in the list wins."""

    def __init__(self, assets: list[Asset], crs: CRS):
        self.assets = assets
        self.crs = crs
        self.to_raster = [Transformer.from_crs(crs, asset.crs, always_xy=True) for asset in assets]
        self.open_files: dict[int, rasterio.DatasetReader] = {}

    def _file(self, index: int):
        if index not in self.open_files:
            self.open_files[index] = rasterio.open(self.assets[index].path)
        return self.open_files[index]

    def read(self, bounds) -> Chip | None:
        """`bounds` in the measurement CRS. None if no file has this place."""
        found = []
        for index, asset in enumerate(self.assets):
            wanted = self.to_raster[index].transform_bounds(*bounds)
            if box(*wanted).intersects(box(*asset.bounds)):
                if box(*asset.bounds).contains(box(*wanted)):
                    found = [(index, wanted)]
                    break
                found.append((index, wanted))
        if not found:
            return None
        first, wanted = found[0]
        used = [index for index, _ in found if self.assets[index].crs == self.assets[first].crs]
        raster = self._file(first)
        # Whole pixels of the first file, so that nothing is resampled.
        exact = from_bounds(*wanted, transform=raster.transform)
        column, row = math.floor(exact.col_off), math.floor(exact.row_off)
        window = Window(column, row, math.ceil(exact.col_off + exact.width) - column, math.ceil(exact.row_off + exact.height) - row)
        if len(used) == 1:
            data = raster.read(window=window, boundless=True, masked=True)
            transform = raster.window_transform(window)
        else:
            data, transform = merge([self._file(i) for i in used], bounds=raster.window_bounds(window), res=raster.res, masked=True)
        return _chip(raster, data, transform, self.assets[first], used)


def _gaps(masked, gsd_m) -> np.ndarray:
    """Where the image has no data. City photos often use white for that, but paint and cars are white too: only a place
    without data in all bands that is at least GAP_SIZE_M wide is a gap."""
    size = max(1, round(GAP_SIZE_M / gsd_m))
    empty = masked.all(axis=0).astype(np.uint8)
    return cv2.morphologyEx(empty, cv2.MORPH_OPEN, np.ones((size, size), np.uint8)).astype(bool)


def _chip(raster, data, transform, asset, used) -> Chip:
    alpha = [i for i, kind in enumerate(raster.colorinterp) if kind == ColorInterp.alpha]
    valid = ~_gaps(np.ma.getmaskarray(data), asset.gsd_m)
    if alpha:
        valid &= np.asarray(data[alpha[0]]) > 0
    colors = [i for i in range(raster.count) if i not in alpha][:4]
    bands = np.ma.getdata(data)[colors].astype(np.float32)
    if len(bands) < 3:
        bands = np.repeat(bands[:1], 3, axis=0)
    if raster.dtypes[0] != "uint8" and valid.any():
        # One scale for all bands keeps their ratios.
        low, high = np.percentile(bands[:, valid], (1, 99))
        bands = np.clip((bands - low) / max(high - low, 1e-6), 0, 1) * 255
    return Chip(bands, valid, transform, asset.crs, used)
