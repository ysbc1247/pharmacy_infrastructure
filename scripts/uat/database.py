#!/usr/bin/env python3
"""Guarded logical UAT clone. Run only in the isolated, short-lived operator task."""
from __future__ import annotations

import argparse
import base64
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import secrets
import subprocess
import tempfile
import time
import uuid
import sys
import signal

import boto3
import psycopg
from psycopg import sql
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

MAIN = "pharmnote"
UAT = "pharmnote_uat"
OWNER = "pharmnote_uat_owner"
MAIN_ROLE = "pharmnote_main_runtime"
UAT_ROLE = "pharmnote_uat_runtime"
LOCK = 736182946210
SCHEMA_PREDICATE = "nspname NOT LIKE 'pg_%' AND nspname <> 'information_schema'"


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def generation_names(clone_id):
    require(re.fullmatch(r"[a-z0-9][a-z0-9_-]{7,63}", clone_id), "Invalid clone generation")
    suffix = hashlib.sha256(clone_id.encode()).hexdigest()[:20]
    return f"pharmnote_uat_build_{suffix}", f"pharmnote_uat_old_{suffix}"


def connect(database, credentials, **overrides):
    require(database == MAIN or database == "postgres" or database.startswith("pharmnote_uat"), "Database outside the operator boundary")
    return psycopg.connect(
        host=os.environ["PGHOST"], port=int(os.environ.get("PGPORT", "5432")),
        dbname=database, user=credentials["DB_USERNAME"], password=credentials["DB_PASSWORD"],
        sslmode=os.environ.get("PGSSLMODE", "verify-full"),
        sslrootcert=os.environ.get("PGSSLROOTCERT"), connect_timeout=10,
        application_name="pharmnote-uat-operator", autocommit=True, **overrides,
    )


def pg_environment(database, credentials):
    return os.environ | {
        "PGDATABASE": database, "PGUSER": credentials["DB_USERNAME"],
        "PGPASSWORD": credentials["DB_PASSWORD"], "PGSSLMODE": os.environ.get("PGSSLMODE", "verify-full"),
        "PGOPTIONS": "-c timezone=UTC -c datestyle=ISO,YMD -c extra_float_digits=3",
    }


def pg_command(arguments, database, credentials, output=None):
    # Never stream restore errors: PostgreSQL can include data values in error details.
    result = subprocess.run(arguments, env=pg_environment(database, credentials), capture_output=True)
    require(result.returncode == 0, f"{arguments[0]} failed; candidate remains unpublished")
    if output:
        Path(output).write_bytes(result.stdout)
    return result.stdout


def schemas(connection):
    return [r[0] for r in connection.execute(f"SELECT nspname FROM pg_namespace WHERE {SCHEMA_PREDICATE} ORDER BY nspname")]


def canonical_settings(connection):
    for statement in ["SET TIME ZONE 'UTC'", "SET datestyle='ISO,YMD'", "SET intervalstyle='postgres'", "SET extra_float_digits=3", "SET bytea_output='hex'"]:
        connection.execute(statement)


def data_manifest(connection):
    """Hash every canonical row, including duplicates, with deterministic chunk boundaries."""
    canonical_settings(connection)
    tables = connection.execute(f"""SELECT n.nspname,c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
        WHERE {SCHEMA_PREDICATE} AND c.relkind IN ('r','p') ORDER BY n.nspname,c.relname""").fetchall()
    result = {}
    for schema, name in tables:
        # ONLY avoids counting partition descendants twice; each leaf is independently verified.
        query = sql.SQL('SELECT row_to_json(t)::text FROM ONLY {} t ORDER BY row_to_json(t)::text COLLATE "C"').format(sql.Identifier(schema, name))
        count, digest, chunk, chunks = 0, hashlib.sha256(), hashlib.sha256(), []
        with connection.cursor(name=f"uat_hash_{len(result)}") as cursor:
            cursor.execute(query)
            for (row,) in cursor:
                raw = row.encode("utf-8")
                framed = len(raw).to_bytes(8, "big") + raw
                digest.update(framed)
                chunk.update(framed)
                count += 1
                if count % 1000 == 0:
                    chunks.append(chunk.hexdigest())
                    chunk = hashlib.sha256()
        if count % 1000:
            chunks.append(chunk.hexdigest())
        result[f"{schema}.{name}"] = {"rows": count, "sha256": digest.hexdigest(), "chunks": chunks}
    sequences = {}
    for schema, name in connection.execute(f"SELECT n.nspname,c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE {SCHEMA_PREDICATE} AND c.relkind='S' ORDER BY 1,2"):
        sequences[f"{schema}.{name}"] = list(connection.execute(sql.SQL("SELECT last_value,is_called FROM {}").format(sql.Identifier(schema, name))).fetchone())
    extensions = [list(r) for r in connection.execute("SELECT extname,extversion FROM pg_extension ORDER BY extname")]
    require(connection.execute("SELECT count(*) FROM pg_index WHERE NOT indisvalid OR NOT indisready").fetchone()[0] == 0, "Invalid database index")
    return {"schemas": schemas(connection), "tables": result, "sequences": sequences, "extensions": extensions}


def schema_digest(raw):
    # pg_dump banners and random psql restrict markers differ independently of schema meaning.
    lines = [line for line in raw.decode().splitlines() if not line.startswith(("--", "\\restrict", "\\unrestrict"))]
    return hashlib.sha256(canonical_schema_casts("\n".join(lines).strip()).encode()).hexdigest()


def canonical_schema_casts(schema):
    """Normalize only lossless literal varchar-array to text-array cast placement.

    PostgreSQL redistributes this cast when reparsing its own dump. Keep values,
    order, all other casts, quoted identifiers, strings and function bodies exact.
    """
    literal = r"'(?:[^']|'')*'"
    before = literal + r"::character varying"
    after = r"\(" + before + r"\)::text"
    expression = re.compile(
        r"(?P<before>\(ARRAY\[" + before + r"(?:, " + before + r")*\]\)::text\[\])"
        r"|(?P<after>ARRAY\[" + after + r"(?:, " + after + r")*\])"
        r"|(?P<protected>(?:[eE])?'(?:[^'\\]|\\.|'')*'|\"(?:[^\"]|\"\")*\""
        r"|(?P<dollar>\$(?:[A-Za-z_][A-Za-z_0-9]*)?\$)[\s\S]*?(?P=dollar)"
        r"|--[^\n]*|/\*[\s\S]*?\*/)"
    )
    def normalize(match):
        if match.group("protected") is not None:
            return match.group()
        values = re.findall(literal, match.group())
        return "ARRAY[" + ", ".join(value + "::text" for value in values) + "]"
    return expression.sub(normalize, schema)


def copy_signatures(source, target, old_key, new_key):
    source, target = Path(source), Path(target)
    require(source.resolve() != target.resolve(), "Source and target storage overlap")
    require(source.is_dir() and target.is_dir(), "Both EFS generation mounts are required")
    require(not any(target.iterdir()), "Candidate file generation must be empty")
    before, after, inventory = AESGCM(old_key), AESGCM(new_key), {}
    for path in sorted(source.rglob("*")):
        require(not path.is_symlink(), "Symlinks are forbidden in private signature storage")
        if path.is_dir():
            continue
        relative = path.relative_to(source).as_posix()
        require(relative.startswith("private/signatures/") and path.suffix == ".sig", "Unsupported private file requires an explicit clone adapter")
        encrypted = path.read_bytes()
        require(len(encrypted) >= 30 and encrypted[0] == 1, "Unsupported encrypted signature format")
        plaintext = before.decrypt(encrypted[1:13], encrypted[13:], relative.encode())
        digest = hashlib.sha256(plaintext).hexdigest()
        require(path.stem == digest, "Source signature plaintext digest mismatch")
        nonce = secrets.token_bytes(12)
        rewritten = b"\x01" + nonce + after.encrypt(nonce, plaintext, relative.encode())
        output = target / relative
        output.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
        with output.open("xb") as f:
            os.chmod(output, 0o600)
            f.write(rewritten)
            f.flush()
            os.fsync(f.fileno())
        verified = output.read_bytes()
        require(hashlib.sha256(after.decrypt(verified[1:13], verified[13:], relative.encode())).hexdigest() == digest, "Target signature verification failed")
        inventory[relative] = {"plaintextSha256": digest, "bytes": len(plaintext)}
    return inventory


def verify_signatures(root, key, expected):
    root = Path(root)
    actual = {}
    cipher = AESGCM(key)
    require(root.is_dir(), "Generation file mount is missing")
    for path in sorted(root.rglob("*")):
        require(not path.is_symlink(), "Generation contains a symlink")
        if path.is_dir():
            continue
        relative = path.relative_to(root).as_posix()
        require(relative in expected, "Generation contains an unexpected file")
        raw = path.read_bytes()
        require(len(raw) >= 30 and raw[0] == 1, "Invalid signature envelope")
        value = cipher.decrypt(raw[1:13], raw[13:], relative.encode())
        actual[relative] = {"plaintextSha256": hashlib.sha256(value).hexdigest(), "bytes": len(value)}
    require(actual == expected, "Generation file manifest no longer matches")


def marker(admin, database):
    row = admin.execute("SELECT oid,shobj_description(oid,'pg_database') FROM pg_database WHERE datname=%s", (database,)).fetchone()
    if row is None:
        return None
    try:
        value = json.loads(row[1] or "{}")
    except ValueError as error:
        raise RuntimeError("Database lacks a valid generation marker") from error
    return {"oid": row[0], **value}


def rename_pair(admin, incoming, outgoing, expected_id, expected_oid):
    """Names change atomically; a retry cannot accidentally promote a different database."""
    require(incoming.startswith(("pharmnote_uat_build_", "pharmnote_uat_old_")), "Unsafe incoming database")
    require(outgoing.startswith("pharmnote_uat_old_"), "Unsafe retained database")
    with admin.transaction():
        incoming_marker = marker(admin, incoming)
        require(incoming_marker and incoming_marker.get("cloneId") == expected_id and incoming_marker["oid"] == expected_oid, "Incoming generation identity changed")
        require(marker(admin, outgoing) is None, "Retained destination is already occupied")
        current = marker(admin, UAT)
        if current:
            require(current.get("environment") == "uat" and current.get("cloneId"), "Refusing to rename an unmanaged database")
            admin.execute(sql.SQL("ALTER DATABASE {} RENAME TO {}").format(sql.Identifier(UAT), sql.Identifier(outgoing)))
        admin.execute(sql.SQL("ALTER DATABASE {} RENAME TO {}").format(sql.Identifier(incoming), sql.Identifier(UAT)))
    return current


@contextmanager
def source_fence(credentials):
    """Hold native write locks while the application is stopped, without changing source rows."""
    with connect(MAIN, credentials) as fence, fence.transaction():
        fence.execute("SET LOCAL lock_timeout='5s'")
        tables = fence.execute(f"SELECT n.nspname,c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE {SCHEMA_PREDICATE} AND c.relkind IN ('r','p') ORDER BY 1,2").fetchall()
        for schema, name in tables:
            fence.execute(sql.SQL("LOCK TABLE {} IN SHARE MODE").format(sql.Identifier(schema, name)))
        # Sequence counters are outside MVCC. The current source has none; fail closed on future additions.
        require(fence.execute(f"SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE {SCHEMA_PREDICATE} AND c.relkind='S'").fetchone()[0] == 0, "Source sequences require a dedicated sequence-writer fence before cloning")
        yield fence.execute("SELECT pg_backend_pid()").fetchone()[0]


def create_candidate(admin, name):
    require(name.startswith("pharmnote_uat_build_") and len(name) <= 63, "Unsafe restore destination")
    encoding, collate, ctype, provider, locale, rules = admin.execute(
        "SELECT pg_encoding_to_char(encoding),datcollate,datctype,datlocprovider,datlocale,daticurules FROM pg_database WHERE datname=%s", (MAIN,),
    ).fetchone()
    providers = {"c": "libc", "i": "icu", "b": "builtin"}
    require(provider in providers, "Unsupported database locale provider")
    statement = sql.SQL("CREATE DATABASE {} WITH TEMPLATE template0 OWNER {} ENCODING {} LC_COLLATE {} LC_CTYPE {} LOCALE_PROVIDER {}").format(
        sql.Identifier(name), sql.Identifier(OWNER), sql.Literal(encoding), sql.Literal(collate), sql.Literal(ctype), sql.Literal(providers[provider]),
    )
    if provider in ("i", "b"):
        statement += sql.SQL(" {} {}").format(sql.SQL("ICU_LOCALE" if provider == "i" else "BUILTIN_LOCALE"), sql.Literal(locale))
    if rules is not None:
        statement += sql.SQL(" ICU_RULES {}").format(sql.Literal(rules))
    admin.execute(statement)


def wait_source_clients(source, fence_pid, timeout=60):
    """ECS counts can reach zero before a stopping task closes its database pool."""
    deadline = time.monotonic() + timeout
    while True:
        others = source.execute("SELECT count(*) FROM pg_stat_activity WHERE datname=current_database() AND pid NOT IN (pg_backend_pid(),%s) AND backend_type='client backend'", (fence_pid,)).fetchone()[0]
        if others == 0:
            return
        require(time.monotonic() < deadline, "Other database clients remain after drain deadline; source writers are not fenced")
        time.sleep(min(1, max(0, deadline - time.monotonic())))


class Operator:
    def __init__(self, clone_id):
        self.clone_id = clone_id
        self.candidate, self.previous = generation_names(clone_id)
        self.region = os.environ.get("AWS_REGION", "ap-northeast-2")
        self.session = boto3.Session(region_name=self.region)
        account = self.session.client("sts").get_caller_identity()["Account"]
        require(account == os.environ.get("EXPECTED_AWS_ACCOUNT", "876340401311"), "Wrong AWS account")
        require(self.region == "ap-northeast-2", "Wrong AWS region")
        self.prefix = f"/pharmnote-prototype/uat/generations/{clone_id}"
        self.ssm = self.session.client("ssm")
        self.ecs = self.session.client("ecs")
        self.credentials = json.loads(os.environ["MAIN_SECRET_JSON"])
        require(self.credentials["DB_USERNAME"] == "pharmnote_app", "Unexpected source owner")
        require(os.environ.get("PGSSLMODE", "verify-full") == "verify-full", "Live operations require verified database TLS")
        self.cluster = "pharmnote-prototype"

    def put(self, name, value, secure=True):
        self.ssm.put_parameter(Name=name, Value=value, Type="SecureString" if secure else "String", Tier="Standard", Overwrite=False)

    def get(self, name):
        try:
            return self.ssm.get_parameter(Name=name, WithDecryption=True)["Parameter"]["Value"]
        except self.ssm.exceptions.ParameterNotFound:
            return None

    def replace_json(self, name, value):
        self.ssm.put_parameter(Name=name, Value=json.dumps(value, sort_keys=True), Type="String", Tier="Standard", Overwrite=True)

    @contextmanager
    def lock(self):
        with connect("postgres", self.credentials) as admin:
            require(admin.execute("SELECT pg_try_advisory_lock(%s)", (LOCK,)).fetchone()[0], "Another UAT operation holds the database lock")
            try:
                yield admin
            finally:
                admin.execute("SELECT pg_advisory_unlock(%s)", (LOCK,))

    def capacity(self):
        """Fail closed before adding work to the shared instance; never resize it."""
        now = datetime.now(timezone.utc)
        metrics = [("CPUUtilization", "Average", "cpu"), ("FreeableMemory", "Minimum", "memory"), ("FreeStorageSpace", "Minimum", "storage"), ("DatabaseConnections", "Maximum", "connections")]
        response = self.session.client("cloudwatch").get_metric_data(
            StartTime=now - timedelta(minutes=6), EndTime=now,
            MetricDataQueries=[{"Id": key, "MetricStat": {"Metric": {"Namespace": "AWS/RDS", "MetricName": name, "Dimensions": [{"Name": "DBInstanceIdentifier", "Value": "pharmnote-prototype-postgres"}]}, "Period": 60, "Stat": stat}, "ReturnData": True} for name, stat, key in metrics],
        )
        values = {}
        for item in response["MetricDataResults"]:
            require(item.get("StatusCode") == "Complete" and len(item.get("Values", [])) >= 3, "Shared RDS capacity metrics are unavailable")
            require((now - max(item["Timestamps"])).total_seconds() <= 180, "Shared RDS capacity metrics are stale")
            values[item["Id"]] = item["Values"]
        require(set(values) == {key for _, _, key in metrics}, "Shared RDS capacity metrics are incomplete")
        with connect(MAIN, self.credentials) as db:
            size, limit = db.execute("SELECT pg_database_size(current_database()),current_setting('max_connections')::int").fetchone()
        require(max(values["cpu"]) < 70 and min(values["memory"]) >= 100 * 1024**2, "Shared RDS CPU or memory has insufficient reserve")
        require(min(values["storage"]) >= max(5 * 1024**3, size * 3), "Shared RDS storage has insufficient clone reserve")
        require(max(values["connections"]) <= limit - 20, "Shared RDS connection reserve is insufficient")

    def prepare_main_role(self):
        with self.lock() as admin:
            self.prepare_runtime(admin, MAIN_ROLE, MAIN, f"/pharmnote-prototype/main/runtime")

    def prepare_runtime(self, admin, role, database, prefix):
        require(role in (MAIN_ROLE, UAT_ROLE), "Unexpected runtime role")
        stored = self.get(f"{prefix}/DB_PASSWORD")
        exists = admin.execute("SELECT EXISTS(SELECT FROM pg_roles WHERE rolname=%s)", (role,)).fetchone()[0]
        require(not exists or stored is not None, "Existing runtime role has no managed credential; refusing rotation")
        if not exists:
            password = secrets.token_urlsafe(48)
            # Store first so interruption can be resumed without orphaning a role password.
            if stored is None:
                self.put(f"{prefix}/DB_PASSWORD", password)
            else:
                password = stored
            admin.execute(sql.SQL("CREATE ROLE {} LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS PASSWORD {}").format(sql.Identifier(role), sql.Literal(password)))
        if self.get(f"{prefix}/DB_USERNAME") is None:
            self.put(f"{prefix}/DB_USERNAME", role)
        require(self.get(f"{prefix}/DB_USERNAME") == role, "Managed runtime username differs")
        unsafe = admin.execute("SELECT rolsuper OR rolcreatedb OR rolcreaterole OR rolreplication OR rolbypassrls FROM pg_roles WHERE rolname=%s", (role,)).fetchone()[0]
        require(not unsafe, "Existing runtime role has elevated attributes")
        require(admin.execute("SELECT count(*) FROM pg_auth_members WHERE member=(SELECT oid FROM pg_roles WHERE rolname=%s)", (role,)).fetchone()[0] == 0, "Runtime role has inherited roles")
        self.grants(database, role)
        with connect(database, {"DB_USERNAME": role, "DB_PASSWORD": self.get(f"{prefix}/DB_PASSWORD")}) as probe:
            require(probe.execute("SELECT current_user").fetchone()[0] == role, "Managed runtime credential did not authenticate")

    def grants(self, database, role):
        with connect(database, self.credentials) as db:
            with db.transaction():
                db.execute(sql.SQL("REVOKE CONNECT ON DATABASE {} FROM PUBLIC").format(sql.Identifier(database)))
                db.execute(sql.SQL("GRANT CONNECT ON DATABASE {} TO {}").format(sql.Identifier(database), sql.Identifier(role)))
                for schema in schemas(db):
                    db.execute(sql.SQL("GRANT USAGE ON SCHEMA {} TO {}").format(sql.Identifier(schema), sql.Identifier(role)))
                    db.execute(sql.SQL("GRANT SELECT,INSERT,UPDATE,DELETE ON ALL TABLES IN SCHEMA {} TO {}").format(sql.Identifier(schema), sql.Identifier(role)))
                    db.execute(sql.SQL("GRANT USAGE,SELECT ON ALL SEQUENCES IN SCHEMA {} TO {}").format(sql.Identifier(schema), sql.Identifier(role)))
                    owner = OWNER if database.startswith("pharmnote_uat") else self.credentials["DB_USERNAME"]
                    db.execute(sql.SQL("ALTER DEFAULT PRIVILEGES FOR ROLE {} IN SCHEMA {} GRANT SELECT,INSERT,UPDATE,DELETE ON TABLES TO {}").format(sql.Identifier(owner), sql.Identifier(schema), sql.Identifier(role)))
                    db.execute(sql.SQL("ALTER DEFAULT PRIVILEGES FOR ROLE {} IN SCHEMA {} GRANT USAGE,SELECT ON SEQUENCES TO {}").format(sql.Identifier(owner), sql.Identifier(schema), sql.Identifier(role)))
                for table in ("databasechangelog", "databasechangeloglock"):
                    if db.execute("SELECT to_regclass(%s)", (f"public.{table}",)).fetchone()[0]:
                        db.execute(sql.SQL("REVOKE INSERT,UPDATE,DELETE ON {} FROM {}").format(sql.Identifier("public", table), sql.Identifier(role)))

    def wait_stopped(self, service):
        deadline = time.monotonic() + 180
        while time.monotonic() < deadline:
            state = self.ecs.describe_services(cluster=self.cluster, services=[service])["services"][0]
            if state["desiredCount"] == state["runningCount"] == state["pendingCount"] == 0:
                return
            time.sleep(3)
        raise RuntimeError("Service did not stop within the bounded maintenance window")

    def clone(self):
        # The caller must first install the independently durable main-service recovery schedule.
        require(os.environ.get("MAIN_RECOVERY_SCHEDULE"), "A durable source-service recovery schedule is mandatory")
        recovery = self.session.client("scheduler").get_schedule(Name=os.environ["MAIN_RECOVERY_SCHEDULE"], GroupName="pharmnote-prototype-uat")
        recovery_input = json.loads(recovery["Target"]["Input"])
        require(recovery["Target"]["RoleArn"] == "arn:aws:iam::876340401311:role/pharmnote-prototype-uat-main-recovery", "Unexpected main recovery role")
        require(recovery["State"] == "ENABLED" and recovery["Target"]["Arn"] == "arn:aws:scheduler:::aws-sdk:ecs:updateService", "Invalid source recovery target")
        require(recovery_input == {"Cluster": self.cluster, "Service": "backend", "DesiredCount": 1}, "Recovery must restore only the main service")
        expression = recovery["ScheduleExpression"]
        require(expression.startswith("at(") and recovery.get("ScheduleExpressionTimezone", "UTC") == "UTC", "Recovery must be a one-time UTC schedule")
        recovery_time = datetime.fromisoformat(expression[3:-1]).replace(tzinfo=timezone.utc)
        require(240 <= (recovery_time - datetime.now(timezone.utc)).total_seconds() <= 900, "Source recovery deadline outside its safe window")
        require(self.get(f"{self.prefix}/manifest") is None, "Generation already has a manifest; use a new generation")
        with self.lock() as admin, tempfile.TemporaryDirectory(prefix="uat-private-") as temp:
            from lifecycle import verify_main
            verify_main(self)
            self.capacity()
            os.chmod(temp, 0o700)
            require(not admin.execute("SELECT EXISTS(SELECT FROM pg_database WHERE datname=%s)", (self.candidate,)).fetchone()[0], "Candidate already exists; inspect failed work before cleanup")
            owner = admin.execute("SELECT EXISTS(SELECT FROM pg_roles WHERE rolname=%s)", (OWNER,)).fetchone()[0]
            if not owner:
                admin.execute(sql.SQL("CREATE ROLE {} NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS").format(sql.Identifier(OWNER)))
                admin.execute(sql.SQL("GRANT {} TO {}").format(sql.Identifier(OWNER), sql.Identifier(self.credentials["DB_USERNAME"])))
            require(not admin.execute("SELECT rolcanlogin OR rolsuper OR rolcreatedb OR rolcreaterole OR rolreplication OR rolbypassrls FROM pg_roles WHERE rolname=%s", (OWNER,)).fetchone()[0], "UAT owner has unsafe attributes")
            main_state = self.ecs.describe_services(cluster=self.cluster, services=["backend"])["services"][0]
            require(main_state["desiredCount"] == main_state["runningCount"] == 1 and main_state["pendingCount"] == 0, "Main service must begin in its expected healthy capacity")
            snapshot_manifest, files = None, None
            key = secrets.token_bytes(32)
            dump = Path(temp) / "baseline.dump"
            source_schema = None
            try:
                self.ecs.update_service(cluster=self.cluster, service="backend", desiredCount=0)
                self.wait_stopped("backend")
                with source_fence(self.credentials) as fence_pid, connect(MAIN, self.credentials) as source:
                    wait_source_clients(source, fence_pid)
                    with source.transaction():
                        source.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY")
                        snapshot = source.execute("SELECT pg_export_snapshot()").fetchone()[0]
                        cutoff = source.execute("SELECT clock_timestamp()").fetchone()[0].astimezone(timezone.utc).isoformat()
                        allowed = [str(uuid.UUID(value.strip())) for value in os.environ["UAT_ALLOWED_USER_IDS"].split(",") if value.strip()]
                        require(allowed and len(allowed) == len(set(allowed)), "Approved UAT users must be a nonempty unique UUID list")
                        # Validate the exact users before any source disruption can produce a usable clone.
                        user_ids = {str(row[0]) for row in source.execute("SELECT user_id FROM application_user WHERE user_id = ANY(%s::uuid[])", (allowed,))}
                        require(user_ids == set(allowed), "An approved UAT user is absent from the captured source")
                        for table in ("auth_session", "user_invitation"):
                            require(source.execute(sql.SQL("SELECT count(*) FROM {} WHERE created_at > %s").format(sql.Identifier("platform", table)), (cutoff,)).fetchone()[0] == 0, "Imported authentication rows are future dated")
                        require(source.execute("SELECT count(*) FROM pg_subscription").fetchone()[0] == 0, "Replication subscriptions require an explicit isolation adapter")
                        require(source.execute("SELECT count(*) FROM pg_foreign_server").fetchone()[0] == 0, "Foreign servers require an explicit isolation adapter")
                        require(source.execute("SELECT count(*) FROM pg_largeobject_metadata").fetchone()[0] == 0, "Large objects require an explicit content verifier")
                        pg_command(["pg_dump", "--format=custom", f"--snapshot={snapshot}", f"--file={dump}"], MAIN, self.credentials)
                        source_schema = schema_digest(pg_command(["pg_dump", "--schema-only", "--no-owner", "--no-acl", f"--snapshot={snapshot}"], MAIN, self.credentials))
                        snapshot_manifest = data_manifest(source)
                        files = copy_signatures(os.environ.get("SOURCE_FILES", "/mnt/main"), os.environ.get("TARGET_FILES", "/mnt/uat"), base64.b64decode(self.credentials["SIGNATURE_STORAGE_ENCRYPTION_KEY_BASE64"], validate=True), key)
                        references = source.execute("SELECT client_signature_url,signed_payload_hash FROM visit_session_header WHERE client_signature_url IS NOT NULL").fetchall()
                        for path, digest in references:
                            require(path in files and files[path]["plaintextSha256"] == digest, "A referenced signature is absent or has a different digest")
                        require(datetime.now(timezone.utc) < recovery_time, "Source recovery deadline passed during capture")
            finally:
                self.ecs.update_service(cluster=self.cluster, service="backend", desiredCount=1)
            # Source resumes before restore/hash verification; every comparison uses the captured snapshot.
            create_candidate(admin, self.candidate)
            admin.execute(sql.SQL("REVOKE CONNECT ON DATABASE {} FROM PUBLIC").format(sql.Identifier(self.candidate)))
            pg_command(["pg_restore", "--no-owner", "--no-acl", "--single-transaction", "--exit-on-error", f"--role={OWNER}", f"--dbname={self.candidate}", str(dump)], self.candidate, self.credentials)
            with connect(self.candidate, self.credentials) as target:
                with target.transaction():
                    target.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY")
                    actual = data_manifest(target)
            require(actual == snapshot_manifest, "Source snapshot and candidate table/sequence/extension manifests differ")
            target_schema = schema_digest(pg_command(["pg_dump", "--schema-only", "--no-owner", "--no-acl"], self.candidate, self.credentials))
            require(source_schema == target_schema, "Source snapshot and candidate schema differ")
            candidate_oid = admin.execute("SELECT oid FROM pg_database WHERE datname=%s", (self.candidate,)).fetchone()[0]
            manifest = {"format": 1, "cloneId": self.clone_id, "authNotBefore": cutoff, "candidate": self.candidate, "candidateOid": candidate_oid, "sourceDatabase": MAIN, "sourceOid": admin.execute("SELECT oid FROM pg_database WHERE datname=%s", (MAIN,)).fetchone()[0], "schemaSha256": source_schema, "database": actual, "files": files, "verified": True}
            encoded = json.dumps(manifest, sort_keys=True, separators=(",", ":")).encode()
            bucket = os.environ["EVIDENCE_BUCKET"]
            object_key = f"prototype/uat/{self.clone_id}/baseline-manifest.json"
            self.session.client("s3").put_object(Bucket=bucket, Key=object_key, Body=encoded, ContentType="application/json")
            marker = {"environment": "uat", "cloneId": self.clone_id, "authNotBefore": cutoff}
            admin.execute(sql.SQL("COMMENT ON DATABASE {} IS {}").format(sql.Identifier(self.candidate), sql.Literal(json.dumps(marker))))
            for name, value in {"AUTH_JWT_SECRET": secrets.token_urlsafe(64), "SIGNATURE_STORAGE_ENCRYPTION_KEY_BASE64": base64.b64encode(key).decode(), "UAT_AUTH_NOT_BEFORE": cutoff, "UAT_ALLOWED_USER_IDS": os.environ["UAT_ALLOWED_USER_IDS"]}.items():
                self.put(f"{self.prefix}/{name}", value)
            self.put(f"{self.prefix}/manifest", json.dumps({"cloneId": self.clone_id, "authNotBefore": cutoff, "candidate": self.candidate, "candidateOid": candidate_oid, "verified": True, "state": "candidate", "bucket": bucket, "key": object_key, "sha256": hashlib.sha256(encoded).hexdigest()}), secure=False)
            print(json.dumps({"cloneId": self.clone_id, "candidate": self.candidate, "tables": len(actual["tables"]), "rows": sum(t["rows"] for t in actual["tables"].values()), "files": len(files), "verified": True}))

    def promote(self):
        summary = json.loads(self.get(f"{self.prefix}/manifest") or "{}")
        require(summary.get("verified") and summary.get("cloneId") == self.clone_id and summary.get("state") in ("candidate", "promoting", "active"), "Generation is not a verified candidate")
        control_name = "/pharmnote-prototype/uat/control"
        with self.lock() as admin:
            self.ecs.update_service(cluster=self.cluster, service="backend-uat", desiredCount=0)
            self.wait_stopped("backend-uat")
            active = marker(admin, UAT)
            already_renamed = active and active.get("cloneId") == self.clone_id and active["oid"] == summary["candidateOid"]
            if not already_renamed:
                require(summary["candidate"] == self.candidate and summary["bucket"] == os.environ["EVIDENCE_BUCKET"] and summary["key"] == f"prototype/uat/{self.clone_id}/baseline-manifest.json", "Unexpected evidence location")
                encoded = self.session.client("s3").get_object(Bucket=summary["bucket"], Key=summary["key"])["Body"].read()
                require(hashlib.sha256(encoded).hexdigest() == summary["sha256"], "Baseline evidence digest changed")
                baseline = json.loads(encoded)
                with connect(self.candidate, self.credentials) as target, target.transaction():
                    target.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY")
                    require(data_manifest(target) == baseline["database"], "Candidate data changed after verification")
                require(schema_digest(pg_command(["pg_dump", "--schema-only", "--no-owner", "--no-acl"], self.candidate, self.credentials)) == baseline["schemaSha256"], "Candidate schema changed after verification")
                key = base64.b64decode(self.get(f"{self.prefix}/SIGNATURE_STORAGE_ENCRYPTION_KEY_BASE64"), validate=True)
                verify_signatures(os.environ.get("TARGET_FILES", "/mnt/uat"), key, baseline["files"])
                self.replace_json(control_name, {"state": "promoting", "cloneId": self.clone_id})
                summary.update(state="promoting", previous=active, retainedDatabase=self.previous)
                self.replace_json(f"{self.prefix}/manifest", summary)
                # No active runtime connection may survive a switch; never terminate main clients.
                for database in (UAT, self.candidate):
                    admin.execute("SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname=%s AND pid<>pg_backend_pid()", (database,))
                rename_pair(admin, self.candidate, self.previous, self.clone_id, summary["candidateOid"])
            self.prepare_runtime(admin, UAT_ROLE, UAT, "/pharmnote-prototype/uat/runtime")
            if marker(admin, self.previous):
                admin.execute(sql.SQL("REVOKE CONNECT ON DATABASE {} FROM {},PUBLIC").format(sql.Identifier(self.previous), sql.Identifier(UAT_ROLE)))
            for name in ("DB_USERNAME", "DB_PASSWORD"):
                source = self.get(f"/pharmnote-prototype/uat/runtime/{name}")
                current = self.get(f"{self.prefix}/{name}")
                require(current is None or current == source, "Generation runtime credential mismatch")
                if current is None:
                    self.put(f"{self.prefix}/{name}", source)
            require(not admin.execute("SELECT has_database_privilege(%s,%s,'CONNECT')", (UAT_ROLE, MAIN)).fetchone()[0], "UAT role can connect to main")
            require(not admin.execute("SELECT has_database_privilege(%s,%s,'CONNECT')", (MAIN_ROLE, UAT)).fetchone()[0], "Main role can connect to UAT")
            summary.update(state="active", promotedAt=datetime.now(timezone.utc).isoformat())
            self.replace_json(f"{self.prefix}/manifest", summary)
            self.replace_json(control_name, {"state": "stopped", "cloneId": self.clone_id, "verified": True})
            print(json.dumps({"cloneId": self.clone_id, "database": UAT, "state": "stopped", "verified": True}))

    def rollback(self):
        summary = json.loads(self.get(f"{self.prefix}/manifest") or "{}")
        previous = summary.get("previous")
        require(previous and summary.get("state") in ("active", "rolling-back", "rolled-back"), "No retained generation is available for rollback")
        previous_id = previous["cloneId"]
        generation_names(previous_id)
        retained = summary["retainedDatabase"]
        outgoing = "pharmnote_uat_old_" + hashlib.sha256((self.clone_id + ":rollback").encode()).hexdigest()[:20]
        with self.lock() as admin:
            self.ecs.update_service(cluster=self.cluster, service="backend-uat", desiredCount=0)
            self.wait_stopped("backend-uat")
            active = marker(admin, UAT)
            require(active and active.get("cloneId") in (self.clone_id, previous_id), "Active generation is outside this rollback pair")
            self.replace_json("/pharmnote-prototype/uat/control", {"state": "rolling-back", "cloneId": self.clone_id})
            summary["state"] = "rolling-back"
            self.replace_json(f"{self.prefix}/manifest", summary)
            if active.get("cloneId") != previous_id:
                for database in (UAT, retained):
                    admin.execute("SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname=%s AND pid<>pg_backend_pid()", (database,))
                rename_pair(admin, retained, outgoing, previous_id, previous["oid"])
            self.grants(UAT, UAT_ROLE)
            admin.execute(sql.SQL("REVOKE CONNECT ON DATABASE {} FROM {},PUBLIC").format(sql.Identifier(outgoing), sql.Identifier(UAT_ROLE)))
            summary.update(state="rolled-back", rolledBackAt=datetime.now(timezone.utc).isoformat(), quarantinedDatabase=outgoing)
            self.replace_json(f"{self.prefix}/manifest", summary)
            self.replace_json("/pharmnote-prototype/uat/control", {"state": "stopped", "cloneId": previous_id, "verified": True})
            print(json.dumps({"cloneId": previous_id, "state": "stopped", "next": "Restore matching retained EFS access point and task generation before start"}))


def main():
    def deadline(_signal, _frame):
        raise TimeoutError("Operator exceeded its fifteen-minute deadline")
    signal.signal(signal.SIGALRM, deadline)
    signal.alarm(900)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["prepare-main-role", "clone", "promote", "rollback", "start", "stop"])
    parser.add_argument("--clone-id", required=True)
    parser.add_argument("--image-digest")
    parser.add_argument("--minutes", type=int, default=60)
    args = parser.parse_args()
    operator = Operator(args.clone_id)
    if args.action == "prepare-main-role":
        operator.prepare_main_role()
        print("Dedicated main runtime role and managed credentials provisioned")
    elif args.action == "clone":
        operator.clone()
    elif args.action == "promote":
        operator.promote()
    elif args.action == "rollback":
        operator.rollback()
    else:
        from lifecycle import start, stop
        if args.action == "start":
            start(operator, args.image_digest, args.minutes)
        else:
            stop(operator)


if __name__ == "__main__":
    try:
        main()
    except RuntimeError as error:
        print(json.dumps({"error": str(error)}), file=sys.stderr)
        sys.exit(1)
    except Exception as error:
        print(json.dumps({"error": type(error).__name__, "message": "Operation failed; inspect generation state before retry"}), file=sys.stderr)
        sys.exit(1)
