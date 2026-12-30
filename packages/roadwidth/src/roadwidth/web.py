"""HTTP requests with retries. A generic client name: it must not identify the user."""

import time

import requests

from . import RoadwidthError

HEADERS = {"User-Agent": "road-geometry-client/1.0"}
RETRY_STATUS = {429, 500, 502, 503, 504}


def request(method: str, url: str, *, attempts: int = 4, timeout: int = 180, **kwargs) -> requests.Response:
    problem = ""
    for attempt in range(attempts):
        if attempt:
            time.sleep(5 * 2 ** (attempt - 1))
        try:
            response = requests.request(method, url, headers=HEADERS, timeout=timeout, **kwargs)
        except (requests.ConnectionError, requests.Timeout) as error:
            problem = str(error)
            continue
        if response.ok:
            return response
        problem = f"HTTP {response.status_code}"
        if response.status_code not in RETRY_STATUS:
            break
    raise RoadwidthError(f"{url} did not answer: {problem}. Try again later with --resume.")
