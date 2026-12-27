# Stores the hourly weather at LATITUDE, LONGITUDE next to the recorded objects, in weather.hourly of the database
# "frigate_events". Run by frigate-event-weather.service as the owner of the database, which logs in through the local socket.
#
# Every run asks for the last 92 days, the most that this address of Open-Meteo has, and replaces the hours that are
# stored. So the first run fills in the past, and a missed run repairs itself.

days=92

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

curl -fsS --retry 5 --retry-delay 30 --get https://api.open-meteo.com/v1/forecast \
  -d latitude="$LATITUDE" -d longitude="$LONGITUDE" -d past_days="$days" -d forecast_days=1 -d timeformat=unixtime \
  -d hourly=temperature_2m,apparent_temperature,precipitation,weather_code,cloud_cover,wind_speed_10m \
  -d temperature_unit=fahrenheit -d precipitation_unit=inch -d wind_speed_unit=mph -o "$work/weather.json"

# One row per hour. Hours that are not over are a forecast and are left out.
jq -r '.hourly
  | [.time, .temperature_2m, .apparent_temperature, .precipitation, .weather_code, .cloud_cover, .wind_speed_10m]
  | transpose[] | select(.[0] + 3600 <= now and all(. != null)) | @csv' "$work/weather.json" >"$work/weather.csv"

if [ ! -s "$work/weather.csv" ]; then
  echo "Open-Meteo sent no complete hours" >&2
  exit 1
fi

cd "$work"
psql --dbname=frigate_events --no-psqlrc --quiet --set=ON_ERROR_STOP=1 --single-transaction <<'SQL'
SET client_min_messages = warning; -- no notice for what exists already

CREATE SCHEMA IF NOT EXISTS weather;
CREATE TABLE IF NOT EXISTS weather.hourly (
    hour                timestamptz PRIMARY KEY,
    temperature_f       real     NOT NULL,
    feels_like_f        real     NOT NULL,
    precipitation_in    real     NOT NULL,
    weather_code        smallint NOT NULL,
    cloud_cover_percent smallint NOT NULL,
    wind_mph            real     NOT NULL
);
COMMENT ON TABLE weather.hourly IS 'Hourly weather from Open-Meteo (weather models, not a station at the camera). Written by frigate-event-weather.service.';
COMMENT ON COLUMN weather.hourly.hour IS 'Start of the hour. The values are for this moment, except precipitation_in.';
COMMENT ON COLUMN weather.hourly.precipitation_in IS 'Rain and melted snow during the hour BEFORE this moment, in inches.';
COMMENT ON COLUMN weather.hourly.weather_code IS 'WMO code: 0-3 clear to overcast, 45-48 fog, 51-67 and 80-82 rain, 71-77 and 85-86 snow, 95-99 thunderstorm.';

CREATE TEMP TABLE fresh (
    epoch bigint, temperature real, feels_like real, precipitation real, code smallint, clouds smallint, wind real
) ON COMMIT DROP;
\copy fresh FROM 'weather.csv' WITH (FORMAT csv)

INSERT INTO weather.hourly
SELECT to_timestamp(epoch), temperature, feels_like, precipitation, code, clouds, wind FROM fresh
ON CONFLICT (hour) DO UPDATE SET
    temperature_f       = EXCLUDED.temperature_f,
    feels_like_f        = EXCLUDED.feels_like_f,
    precipitation_in    = EXCLUDED.precipitation_in,
    weather_code        = EXCLUDED.weather_code,
    cloud_cover_percent = EXCLUDED.cloud_cover_percent,
    wind_mph            = EXCLUDED.wind_mph;

\pset tuples_only on
\pset format unaligned
SELECT count(*) || ' hours of weather stored, ' || min(hour) || ' to ' || max(hour) FROM weather.hourly;
SQL
