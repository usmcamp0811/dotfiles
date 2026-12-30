"""The command line. Each command checks its options here and leaves the work to its module."""

import argparse
import json
import os
import sys

import yaml

from . import RoadwidthError, __version__, store
from .collect import collect
from .progress import Display
from .review import draw
from .validate import validate


def _collect_parser(commands) -> None:
    parser = commands.add_parser("collect", help="measure all roads in a rectangle", formatter_class=argparse.ArgumentDefaultsHelpFormatter, allow_abbrev=False)
    flag = argparse.BooleanOptionalAction
    parser.add_argument("--config", metavar="FILE", help="YAML file with the same options; the command line wins")
    parser.add_argument("--bbox", nargs=4, type=float, required=True, metavar=("W", "S", "E", "N"), help="rectangle in degrees (WGS 84)")
    parser.add_argument("--output", required=True, metavar="DIR", help="new directory for the results")
    parser.add_argument("--roads", choices=("osm", "local"), default="osm")
    parser.add_argument("--roads-file", metavar="FILE", help="--roads local: vector file with centerlines. --roads osm: cache/roads-osm.json of an earlier run")
    parser.add_argument("--imagery", choices=("auto", "naip", "local"), default="auto")
    parser.add_argument("--imagery-file", nargs="+", metavar="FILE", help="georeferenced images; the first one wins where they overlap")
    parser.add_argument("--imagery-license", metavar="TEXT", help="license of the local images, for the manifest")
    parser.add_argument("--imagery-date", metavar="DATE", help="capture date of the local images, for the manifest")
    parser.add_argument("--pavement-file", nargs="+", metavar="FILE", help="pavement polygons or edge lines; replaces the image measurement")
    parser.add_argument("--segment-yards", type=float, default=50, metavar="N", help="longest segment")
    parser.add_argument("--sample-feet", type=float, default=10, metavar="N", help="distance between transects")
    parser.add_argument("--sweep", choices=("auto", "ns", "ew"), default="auto", help="direction of the first sweep")
    parser.add_argument("--include-service-roads", action=flag, default=False)
    parser.add_argument("--review-sample", type=int, default=0, metavar="N", help="random review sites, one per block")
    parser.add_argument("--review-images", action=flag, default=False, help="save pictures of the review sites")
    parser.add_argument("--review-tolerance-ft", type=float, default=1, metavar="N")
    parser.add_argument("--diagnostic-sample", type=int, default=0, metavar="N", help="extra difficult sites, not part of the test")
    parser.add_argument("--seed", type=int, metavar="N", help="for the review sample; random and recorded if not given")
    parser.add_argument("--resume", action=flag, default=False, help="continue the run in --output, with the same options")
    parser.add_argument("--dry-run", action=flag, default=False, help="plan only: no image download, no measurement")
    parser.add_argument("--workers", type=int, default=min(4, os.cpu_count() or 1), metavar="N")
    parser.add_argument("--max-download-mb", type=float, default=500, metavar="N")
    parser.add_argument("--progress", action=flag, default=True, help="progress bars; without them, a line every 10 seconds")


def _parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="roadwidth", description="Measure the pavement width of all roads in a rectangle.")
    parser.add_argument("--version", action="version", version=__version__)
    commands = parser.add_subparsers(dest="command", required=True)
    _collect_parser(commands)

    status = commands.add_parser("status", help="show the counts of a run and the state of its reviews")
    sample = commands.add_parser("sample", help="draw review sites from a finished run")
    check = commands.add_parser("validate", help="compare the predictions with the observations")
    again = commands.add_parser("export", help="write the CSV and GeoJSON files again")
    for command in (status, sample, check, again):
        command.add_argument("--run", required=True, metavar="DIR")
    sample.add_argument("--count", type=int, required=True, metavar="N")
    sample.add_argument("--seed", type=int, required=True, metavar="N")
    sample.add_argument("--images", action="store_true", help="save pictures of the sites")
    sample.add_argument("--tolerance-ft", type=float, default=1, metavar="N")
    sample.add_argument("--exclude-manifest", nargs="+", default=[], metavar="FILE", help="sample-manifest.json of other runs: leave out their blocks")
    for command in (sample, check):
        command.add_argument("--name", default="review", metavar="NAME", help="directory of the sample inside the run (default: review)")
    check.add_argument("--observations", required=True, metavar="FILE")
    again.add_argument("--format", choices=("csv", "geojson", "all"), default="all")
    return parser


def _config_arguments(path: str) -> list[str]:
    """The options of a YAML file as command line arguments, so that both have the same checks."""
    try:
        with open(path) as file:
            values = yaml.safe_load(file) or {}
    except yaml.YAMLError as error:
        raise RoadwidthError(f"{path} is not valid YAML: {error}") from error
    if not isinstance(values, dict):
        raise RoadwidthError(f"{path} must have one option per line, for example segment-yards: 50.")
    arguments = []
    for key, value in values.items():
        name = f"--{str(key).replace('_', '-')}"
        if isinstance(value, bool):
            arguments.append(name if value else name.replace("--", "--no-", 1))
        elif value is not None:
            arguments += [name, *map(str, value if isinstance(value, list) else [value])]
    return arguments


def _show(summary: dict) -> None:
    counts = summary["transects_by_status"]
    print(f"Run {summary['run_id']}: {summary['status']}")
    print(f"  Roads      {summary['road_length_km'] / 1.609344:.1f} miles, {summary['blocks']} blocks, {summary['segments']} segments")
    print("  Transects  " + ", ".join(f"{count} {status}" for status, count in counts.items() if count))
    print("  Segments   " + ", ".join(f"{count} {name}" for name, count in summary["segments_by_quality"].items()))
    if summary["transect_reasons"]:
        print("  Reasons    " + ", ".join(f"{count} {name}" for name, count in list(summary["transect_reasons"].items())[:6]))


def _status(run) -> None:
    summary_file = run.folder / "summary.json"
    if run.finished and summary_file.exists():
        _show(json.loads(summary_file.read_text()))
    else:
        planned = run.manifest.get("plan", {}).get("segments", "unknown")
        print(f"Run {run.manifest.get('run_id', '(no plan yet)')}: {run.manifest['status']}")
        print(f"  Measured   {len(run.read_checkpoint())} of {planned} segments. Continue with collect --resume.")
    for folder in run.sample_folders():
        report = folder / "validation-report.json"
        outcome = json.loads(report.read_text())["outcome"] if report.exists() else "not validated"
        print(f"  Sample     {folder.name}: {outcome}")


def _run(arguments: list[str]) -> int:
    if arguments[:1] == ["collect"]:
        first = argparse.ArgumentParser(add_help=False, allow_abbrev=False)
        first.add_argument("--config")
        config = first.parse_known_args(arguments[1:])[0].config
        if config:
            arguments = ["collect", *_config_arguments(config), *arguments[1:]]
    options = _parser().parse_args(arguments)

    if options.command == "collect":
        with Display(options.progress) as display:
            summary = collect(options, display)
        _show(summary)
        print(f"  Results    {options.output}")
        return 1 if summary["status"] == "COMPLETE_WITH_FAILURES" else 0

    run = store.Run.open(options.run)
    if options.command == "status":
        _status(run)
    elif options.command == "export":
        for path in store.export(run, ("csv", "geojson") if options.format == "all" else (options.format,)):
            print(path)
    elif options.command == "sample":
        if options.count < 1 or options.tolerance_ft <= 0:
            raise RoadwidthError("--count and --tolerance-ft must be more than 0.")
        with Display(True) as display:
            manifest = draw(run, options.count, options.seed, options.tolerance_ft, options.images, display=display,
                            name=options.name, exclude=options.exclude_manifest)  # fmt: skip
        print(f"{len(manifest['sites'])} sites of {manifest['frame_blocks']} blocks: {run.folder / options.name}")
    elif options.command == "validate":
        report = validate(run, options.observations, options.name)
        print(f"{report['outcome']}: {report['passed']} of {report['planned']} passed, p-value {report['p_value']}")
        for reason in report["why_insufficient"]:
            print(f"  {reason}")
        print(run.folder / options.name / "validation-report.md")
    return 0


def main() -> None:
    try:
        sys.exit(_run(sys.argv[1:]))
    except (RoadwidthError, OSError) as error:
        print(f"roadwidth: {error}", file=sys.stderr)
        sys.exit(2)
    except KeyboardInterrupt:
        print("\nroadwidth: stopped. Finished segments are saved; continue with the same command and --resume.", file=sys.stderr)
        sys.exit(130)


if __name__ == "__main__":
    main()
