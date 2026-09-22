import sys, os, json, io, base64, hashlib, tempfile, unittest
import threading
from datetime import datetime, timedelta, timezone
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from database import (AESGCM, MAIN, MAIN_ROLE, UAT, UAT_ROLE, Operator, connect, generation_names, marker, psycopg, source_fence, wait_source_clients, pg_command, canonical_schema_casts)

class SSM:
    class exceptions:
        class ParameterNotFound(Exception): pass
    def __init__(self): self.values = {}
    def put_parameter(self, **kw):
        if kw["Name"] in self.values and not kw.get("Overwrite"): raise RuntimeError("duplicate")
        self.values[kw["Name"]] = kw["Value"]
    def get_parameter(self, **kw):
        if kw["Name"] not in self.values: raise self.exceptions.ParameterNotFound()
        return {"Parameter": {"Value": self.values[kw["Name"]]}}
class ECS:
    def __init__(self): self.counts = {"backend": 1, "backend-uat": 0}
    def describe_services(self, **kw): return {"services": [{"desiredCount": self.counts[kw["services"][0]], "runningCount": self.counts[kw["services"][0]], "pendingCount": 0, "deployments": [{"rolloutState": "COMPLETED"}], "taskDefinition": "synthetic-main:1"}]}
    def describe_task_definition(self, **kw):
        environment = {"APP_ENVIRONMENT": "main", "DB_RUNTIME_ENFORCE": "true", "DB_EXPECTED_NAME": MAIN, "DB_EXPECTED_USERNAME": MAIN_ROLE, "SPRING_LIQUIBASE_ENABLED": "false"}
        return {"taskDefinition": {"containerDefinitions": [{"name": "backend", "environment": [{"name": key, "value": value} for key, value in environment.items()], "secrets": [{"name": name, "valueFrom": f"arn:aws:ssm:ap-northeast-2:876340401311:parameter/pharmnote-prototype/main/runtime/{name}"} for name in ("DB_USERNAME", "DB_PASSWORD")]}]}}
    def update_service(self, **kw): self.counts[kw["service"]] = kw["desiredCount"]
class S3:
    def __init__(self): self.values = {}
    def put_object(self, **kw): self.values[(kw["Bucket"],kw["Key"])] = kw["Body"]
    def get_object(self, **kw): return {"Body": io.BytesIO(self.values[(kw["Bucket"],kw["Key"])])}
class Scheduler:
    def get_schedule(self, **kw): return {"State":"ENABLED","Target":{"Arn":"arn:aws:scheduler:::aws-sdk:ecs:updateService","RoleArn":"arn:aws:iam::876340401311:role/pharmnote-prototype-uat-main-recovery","Input":json.dumps({"Cluster":"pharmnote-prototype","Service":"backend","DesiredCount":1})},"ScheduleExpression": "at("+(datetime.now(timezone.utc)+timedelta(minutes=10)).strftime("%Y-%m-%dT%H:%M:%S")+")","ScheduleExpressionTimezone":"UTC"}
class CloudWatch:
    def get_metric_data(self, **kw):
        values = {"cpu": 10, "memory": 200 * 1024**2, "storage": 10 * 1024**3, "connections": 5}
        return {"MetricDataResults": [{"Id": key, "StatusCode": "Complete", "Values": [value] * 5, "Timestamps": [datetime.now(timezone.utc)] * 5} for key, value in values.items()]}
class Session:
    def __init__(self): self.s3=S3();self.scheduler=Scheduler();self.cloudwatch=CloudWatch()
    def client(self, name): return getattr(self,name)

class CloneTest(unittest.TestCase):
    def test_full_clone_and_atomic_promotion(self):
        creds={"DB_USERNAME":"pharmnote_app","DB_PASSWORD":"local-synthetic-only","SIGNATURE_STORAGE_ENCRYPTION_KEY_BASE64":base64.b64encode(b"a"*32).decode()}
        with connect(MAIN,creds) as db:
            db.execute("CREATE EXTENSION pgcrypto;CREATE EXTENSION pg_trgm;CREATE EXTENSION btree_gist;CREATE SCHEMA platform;CREATE SCHEMA marketing")
            db.execute("CREATE TABLE application_user(user_id uuid PRIMARY KEY,name text,status text); INSERT INTO application_user VALUES ('00000000-0000-0000-0000-000000000001','synthetic','active')")
            db.execute("CREATE TABLE platform.auth_session(id uuid,created_at timestamptz);CREATE TABLE platform.user_invitation(id uuid,created_at timestamptz)")
            db.execute("INSERT INTO platform.auth_session VALUES(gen_random_uuid(),now()-interval '1 day');INSERT INTO platform.user_invitation VALUES(gen_random_uuid(),now()-interval '1 day')")
            db.execute("CREATE TABLE visit_session_header(client_signature_url text,signed_payload_hash text);CREATE TABLE marketing.inquiry(content text,created_at timestamptz)")
            db.execute("INSERT INTO marketing.inquiry VALUES ('한글 Unicode',now())")
            db.execute("CREATE TABLE sample(id uuid PRIMARY KEY, value jsonb, raw bytea, numeric_value numeric(20,5), time timestamptz);INSERT INTO sample VALUES(gen_random_uuid(),'{\"null\":null,\"a\":[1,2]}',decode('002fff','hex'),-12345.6789,now())")
            db.execute("CREATE TABLE duplicates(value varchar);INSERT INTO duplicates SELECT 'same' FROM generate_series(1,1001)")
            # The original IN expression and its restored deparse place varchar
            # to text casts differently despite identical constraint semantics.
            db.execute("ALTER TABLE duplicates ADD CONSTRAINT allowed_value CHECK(value IN ('same'::varchar,'tampered'::varchar)); CREATE INDEX partial_literal_cast ON duplicates(value) WHERE value IN ('same'::varchar,'tampered'::varchar)")
            db.execute("ALTER TABLE sample ENABLE ROW LEVEL SECURITY;CREATE POLICY tenant_isolation ON sample USING (current_setting('app.test',true)='allowed')")
            db.execute("CREATE TABLE databasechangelog(id text);CREATE TABLE databasechangeloglock(id int, locked boolean)")
        original_schema = pg_command(['pg_dump', '--schema-only', '--no-owner', '--no-acl'], MAIN, creds).decode()
        self.assertNotEqual(canonical_schema_casts(original_schema), original_schema)
        with tempfile.TemporaryDirectory() as tmp:
            source=Path(tmp)/"main";target=Path(tmp)/"uat";source.mkdir();target.mkdir()
            content=b"synthetic signature";digest=hashlib.sha256(content).hexdigest();key=f"private/signatures/{digest}.sig";nonce=b"n"*12
            p=source/key;p.parent.mkdir(parents=True);p.write_bytes(b"\x01"+nonce+AESGCM(b"a"*32).encrypt(nonce,content,key.encode()))
            with connect(MAIN,creds) as db: db.execute("INSERT INTO visit_session_header VALUES(%s,%s)",(key,digest))
            os.environ.update(SOURCE_FILES=str(source),TARGET_FILES=str(target),UAT_ALLOWED_USER_IDS="00000000-0000-0000-0000-000000000001",EVIDENCE_BUCKET="synthetic-bucket",MAIN_RECOVERY_SCHEDULE="recover-test")
            op=Operator.__new__(Operator);op.clone_id="test-20260922";op.candidate,op.previous=generation_names(op.clone_id);op.credentials=creds;op.prefix=f"/pharmnote-prototype/uat/generations/{op.clone_id}";op.ssm=SSM();op.ecs=ECS();op.session=Session();op.cluster="pharmnote-prototype"
            op.prepare_main_role()
            op.clone()
            self.assertEqual(op.ecs.counts["backend"],1)
            self.assertNotEqual((target/key).read_bytes(),p.read_bytes())
            with connect(op.candidate, creds) as candidate:
                candidate.execute("INSERT INTO duplicates VALUES('tampered')")
            with self.assertRaisesRegex(RuntimeError, "data changed"):
                op.promote()
            with connect(op.candidate, creds) as candidate:
                candidate.execute("DELETE FROM duplicates WHERE value='tampered'")
            intact = (target/key).read_bytes()
            (target/key).write_bytes(b"invalid signature")
            with self.assertRaisesRegex(RuntimeError, "signature envelope"):
                op.promote()
            (target/key).write_bytes(intact)
            op.promote()
            op.promote() # idempotent interrupted promotion recovery
            with connect("postgres",creds) as admin:
                self.assertEqual(marker(admin,UAT)["cloneId"],op.clone_id)
                self.assertFalse(admin.execute("SELECT has_database_privilege(%s,%s,'CONNECT')",(UAT_ROLE,MAIN)).fetchone()[0])
                self.assertFalse(admin.execute("SELECT has_database_privilege(%s,%s,'CONNECT')",(MAIN_ROLE,UAT)).fetchone()[0])
            runtime={"DB_USERNAME":UAT_ROLE,"DB_PASSWORD":op.get(op.prefix+"/DB_PASSWORD")}
            with self.assertRaises(psycopg.OperationalError):connect(MAIN,runtime)
            with connect(UAT,runtime) as db:
                self.assertEqual(db.execute("SELECT count(*) FROM sample").fetchone()[0],0)
                self.assertEqual(db.execute("SELECT count(*) FROM duplicates").fetchone()[0],1001)
                with self.assertRaises(psycopg.errors.InsufficientPrivilege):db.execute("CREATE TABLE public.forbidden(x int)")
            # Native source write fence rejects a second writer while preserving its rows.
            with source_fence(creds):
                with connect(MAIN,creds) as db:
                    db.execute("SET lock_timeout='100ms'")
                    with self.assertRaises(psycopg.errors.LockNotAvailable):db.execute("INSERT INTO duplicates VALUES('blocked')")
            with connect(MAIN,creds) as db:self.assertEqual(db.execute("SELECT count(*) FROM duplicates").fetchone()[0],1001)
            # ECS may report zero running tasks before the old pool closes. Wait
            # for real disconnection, and never ignore or terminate a remaining client.
            with source_fence(creds) as fence_pid, connect(MAIN, creds) as source_db:
                draining = connect(MAIN, creds)
                closer = threading.Timer(0.2, draining.close)
                closer.start()
                try:
                    wait_source_clients(source_db, fence_pid, timeout=5)
                    self.assertTrue(draining.closed)
                finally:
                    closer.join()
                    draining.close()
                with connect(MAIN, creds):
                    with self.assertRaisesRegex(RuntimeError, "drain deadline"):
                        wait_source_clients(source_db, fence_pid, timeout=0)
            self.assertEqual(json.loads(op.get('/pharmnote-prototype/uat/control'))['state'],'stopped')
            old_oid = None
            with connect("postgres",creds) as admin: old_oid=marker(admin,UAT)["oid"]
            next_target=Path(tmp)/"next";next_target.mkdir();os.environ["TARGET_FILES"]=str(next_target)
            op.clone_id="test-20260923";op.candidate,op.previous=generation_names(op.clone_id);op.prefix=f"/pharmnote-prototype/uat/generations/{op.clone_id}"
            op.clone()
            op.promote()
            with connect("postgres",creds) as admin:
                self.assertNotEqual(marker(admin,UAT)["oid"],old_oid)
                self.assertEqual(marker(admin,op.previous)["oid"],old_oid)
                self.assertFalse(admin.execute("SELECT has_database_privilege(%s,%s,'CONNECT')",(UAT_ROLE,op.previous)).fetchone()[0])
            op.rollback()
            op.rollback()
            with connect("postgres",creds) as admin:self.assertEqual(marker(admin,UAT)["oid"],old_oid)
            self.assertEqual(json.loads(op.get('/pharmnote-prototype/uat/control'))['cloneId'],'test-20260922')
            # A dump failure while main is paused must resume it and leave nothing publishable.
            failed_target=Path(tmp)/"failed";failed_target.mkdir();os.environ["TARGET_FILES"]=str(failed_target)
            op.clone_id="test-failed-capture";op.candidate,op.previous=generation_names(op.clone_id);op.prefix=f"/pharmnote-prototype/uat/generations/{op.clone_id}"
            with patch("database.pg_command", side_effect=RuntimeError("synthetic dump failure")):
                with self.assertRaisesRegex(RuntimeError, "synthetic dump failure"):
                    op.clone()
            self.assertEqual(op.ecs.counts["backend"], 1)
            self.assertIsNone(op.get(op.prefix + "/manifest"))
            with connect("postgres", creds) as admin:
                self.assertIsNone(marker(admin, op.candidate))
            with op.lock():
                with self.assertRaisesRegex(RuntimeError, "lock"):
                    op.prepare_main_role()

if __name__ == '__main__':unittest.main()
