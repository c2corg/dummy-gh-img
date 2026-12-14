> Note (2026-12-14): written for the 2026-12-08 base of the branch (Elasticsearch 8.19, ruff 0.17.6, paths of the sandbox).
> Master now builds Elasticsearch 9.6.0 (`docker/Dockerfile.elasticsearch`) and has `scripts/sandbox-up.sh`: prefer those.

# v6_api test environment (feat/partner-route)

Verified on this machine (Ubuntu 24.04, root, Docker 29.9, uv 0.11.32, Python 3.15.0b4 via uv).
Tests need: PostgreSQL 18 + PostGIS (test DB `c2corg_tests`), Redis 8.6, and Elasticsearch 8.19 with
analysis-icu. Elasticsearch is required for every run (`setup_package` in `c2corg_api/tests/__init__.py`
drops and rebuilds the `c2corg_tests` index), so it cannot be skipped for the partner tests.

## 1. Docker daemon (only if `docker info` fails)

The socket can be stale with no daemon behind it:

```sh
pgrep -a dockerd || (nohup dockerd > /tmp/claude-0/dockerd.log 2>&1 &)
sleep 8; docker info | grep 'Server Version'
```

## 2. Python dependencies

```sh
cd /home/user/v6_api
uv sync --frozen          # equivalent of `make install` minus the pre-commit hook
```

## 3. Service containers (re-runnable; drops and recreates them)

```sh
docker rm -f c2c-test-pg c2c-test-redis c2c-test-es >/dev/null 2>&1
docker run -d --name c2c-test-pg -e POSTGRES_USER=postgres -e POSTGRES_PASSWORD=test \
  -p 127.0.0.1:5432:5432 postgis/postgis:18-3.6
docker run -d --name c2c-test-redis -p 127.0.0.1:6379:6379 redis:8.6
docker run -d --name c2c-test-es -p 127.0.0.1:9200:9200 \
  -e discovery.type=single-node -e xpack.security.enabled=false -e ES_JAVA_OPTS='-Xms512m -Xmx512m' \
  c2corg_es:analysis-icu
```

Do NOT add `--ulimit nofile=...` to the Elasticsearch run: the sandbox refuses it
(`error setting rlimit type 7: operation not permitted`).

## 4. Elasticsearch image (once; needs the proxy CA for the plugin download)

```sh
cd /home/user/v6_api
docker build --secret id=ca_bundle,src=/root/.ccr/ca-bundle.crt \
  -t c2corg_es:analysis-icu -f docker/Dockerfile.elasticsearch docker
```

## 5. Wait for the services

```sh
PGPASSWORD=test pg_isready -h 127.0.0.1 -U postgres        # or: docker exec c2c-test-pg pg_isready -U postgres
docker exec c2c-test-redis redis-cli ping                  # PONG
curl -s 'http://127.0.0.1:9200/_cluster/health?wait_for_status=yellow&timeout=60s' | head -c 200; echo
```

## 6. Test database (once per container; the script is idempotent)

```sh
cd /home/user/v6_api
PGPASSWORD=test PGUSER=postgres PGHOST=127.0.0.1 PGPORT=5432 POSTGRES_USER=postgres \
  sh scripts/database/create_test_schema.sh
```

It creates `c2corg_tests` with the postgis extension and the schemas guidebook, users, sympa, alembic.
Schema tables are created by the test session itself (`setup_package` runs alembic `downgrade base`
then `initializedb`), so nothing else is needed.

## 7. Config files (gitignored outputs; re-run after template or env changes)

```sh
cd /home/user/v6_api
make CONFIG=config/env.test load-env
```

This writes `alembic.ini common.ini development.ini production.ini test.ini` and
`c2corg_api/scripts/loadtests/loadtests.ini`. `git status` stays clean for them.
Note: `load-env` uses `git ls-files`, so it does nothing in an archive without `.git`.

## 8. Run the target tests

```sh
cd /home/user/v6_api
export NAVITIA_API_KEY="${NAVITIA_API_KEY:-test-key}"   # as CI does
uv run --frozen pytest c2corg_api/tests/partners c2corg_api/tests/jobs \
  c2corg_api/tests/views/test_partner_outings.py c2corg_api/tests/contract c2corg_api/tests/harvest \
  -q -p no:cacheprovider
```

Add `-n 4` only if it works here: the tests use the xdist per-worker databases (`c2corg_tests_gw0`...),
which need `CREATEDB` (the `postgres` user has it). Not tried in this session.
Add `--no-cov` to skip the coverage table in the output.

## 9. Baseline results

Pristine HEAD `f70fd8b` (exported with `git archive` to the scratchpad, `head/`): 
**2 failed, 1801 passed, 6 deselected** in about 2m35s.

- `c2corg_api/tests/jobs/test_partner_outings_e2e.py::test_items_carry_credit_rating_and_areas`:
  `assert by_id['skitour:188880']['gpx_url'] is None` fails, the value is
  `https://skitour.fr/sorties/gpx/188880.gpx`. The skitour GPX reading added in `f70fd8b` makes the
  test expectation stale.
- `c2corg_api/tests/contract/test_partner_outings.py::TestPartnerOutingTrack::test_track`:
  the snapshot `contract/snapshots/partner_outing_track.json` has `"licence": "null"`, while
  `partners/sources/skitour.py` sets `TRACK_LICENCE = 'CC BY-NC-ND'`. The snapshot is stale.
- `c2corg_api/tests/harvest/test_runner.py::test_scheduled_when_on` PASSES on HEAD here (the
  "known failure" did not reproduce in this subset).

Live working tree of `/home/user/v6_api` (feat/partner-route, uncommitted edits in progress, changing
during this session): an earlier run collected fine, then the contract module stopped importing
(`ImportError: cannot import name 'PartnerOutingRoute' from 'c2corg_api.models.partner_outing'`).
Run the tests on a clean export or a commit, not on the moving tree.

## Notes

- Tests write to the shared `c2corg_tests` database and the `c2corg_tests` ES index: do not run two
  test sessions against the same containers at once.
- Warnings are errors (`filterwarnings = error` in pyproject): a new warning fails the run.
- Clean-up: `docker rm -f c2c-test-pg c2c-test-redis c2c-test-es`.
- Exporting HEAD without `.git` for a clean baseline:
  `git archive <rev> | tar -x -C <dir>`, then steps 2 and 7 in that directory (run
  `scripts/env_replace` per template, since `load-env` needs `git ls-files`).
