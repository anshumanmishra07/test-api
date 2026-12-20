# test-api

A minimal MuleSoft (Mule 4) HTTPS API with a single endpoint.

## Endpoints

| Method | Path | Response |
| ------ | ---- | -------- |
| GET / POST / PUT / PATCH / DELETE | `/helloworld` | `200 OK`, plain-text body `OK` |
| POST | `/employees/batch` | `202 ACCEPTED`, JSON `{"status":"ACCEPTED", ...}` — batch job runs in the background |

Irrespective of the input — query parameters, headers, or body — the
`/helloworld` response is always `OK` with HTTP status code 200.

## Employee batch upload — POST /employees/batch

Upload a JSON array of employees, each with only two fields:

```json
[
  { "empId": 101, "empName": "Anshuman" },
  { "empId": 102, "empName": "Priya" }
]
```

The array can be huge — millions of records. It is processed by a
Mule Batch Job (`employeeBatchJob` in `src/main/mule/test-api.xml`),
not loaded into memory as a whole:

- The Batch Job splits the array into individual records and queues
  them in blocks of `batch.block.size` (default **1000**, in
  `config.properties`). Only one block is processed at a time, so
  memory stays bounded no matter how many records arrive.
- `maxFailedRecords="-1"`, so one bad record never stops the job.
- The endpoint returns **202 ACCEPTED** as soon as the job starts.
  The job runs asynchronously; when it finishes it logs a summary
  (`loaded`, `successful`, `failed`, `total`).
- Each record does one DB update:
  `UPDATE employees SET emp_name = :empName WHERE emp_id = :empId`
  Change the table / column names in `updateEmployeeRecordFlow` to
  match your real table.

### Failed records — error handling

If a record's DB update fails, the CommonErrorHandler in
`common-error-handler.xml` catches it (the per-record Try scope
in `updateEmployeeRecordFlow` references it), logs that record's
`empId` at ERROR level, and appends the `empId`
to a file on SFTP — then moves on to the next record:

```
Failed to update employee empId=999, empName=Fails, error=...
```

The SFTP file is at `sftp.failed.file.path` (default
`/failed-employees/failed-emp-ids.txt`), one `empId` per line,
appended in mode `APPEND`, so it accumulates failures across
records and across runs. Clear or rotate it once you have dealt
with the failures.

To list every failed empId after a run, read that SFTP file, or
search the application log for `Failed to update employee`.

If the SFTP server itself is down, that failure is also logged at
ERROR (`Failed to write failed empId=... to SFTP file ...`) and
does **not** stop the batch job — the empId is still in the app log.

### SFTP — placeholders only

The SFTP connection is `SFTP_Config` in `src/main/mule/global.xml`,
with all values as placeholders in `src/main/resources/config.properties`:

```properties
sftp.host=<host>
sftp.port=22
sftp.user=<username>
sftp.password=<password>
sftp.working.dir=/
sftp.failed.file.path=/failed-employees/failed-emp-ids.txt
```

Fill in your actual SFTP host, port, username and password there.
The SFTP write is mocked in the MUnit tests, so no real SFTP
server is needed to run them.

### Database — placeholders only

The DB connection is `Database_Config` in `src/main/mule/global.xml`,
with all values as placeholders in `src/main/resources/config.properties`:

```properties
db.url=jdbc:postgresql://localhost:5432/<database>
db.driver=org.postgresql.Driver
db.user=<username>
db.password=<password>
```

Fill in your actual DB host, database, username and password there.
The PostgreSQL JDBC driver is included in `pom.xml` as a default —
swap it for your DB's driver (e.g. MySQL, Oracle) and update
`db.driver` / `db.url` to match. The DB is never touched by the
MUnit tests: `db:update` is mocked there.

Test it (once the DB values are filled in):

```sh
curl -k -X POST https://localhost:8082/employees/batch \
  -H 'Content-Type: application/json' \
  -d '[{"empId": 101, "empName": "Anshuman"}]'
# {"status":"ACCEPTED","message":"Employee batch accepted for processing. ..."}
```

## Common error handling

All error handling lives in one file:
`src/main/mule/common-error-handler.xml`. There are no inline
on-error scopes in `test-api.xml` — every Try scope there
references the common handler with
`<error-handler ref="CommonErrorHandler" />`.

It defines:

- **`CommonErrorHandler`** — the global error handler:
  - `DB:*` errors (connectivity, query execution, bad SQL,
    timeout) → the failed employee record is handled: its
    `empId` is logged at ERROR and appended to the SFTP file.
  - `SFTP:*` errors → logged at ERROR only. This branch never
    calls the failed-employee handling again, so it cannot
    recurse.
  - `ANY` (anything else) → logged with its type, description
    and correlationId; if it happened while an employee record
    was being processed (`vars.employeeId` is set), it is also
    treated as a failed employee record.
- **`handleFailedEmployeeFlow`** — log one failed `empId` and
  write it to SFTP.
- **`writeFailedEmpIdToSftpFlow`** — append one failed `empId`
  to the SFTP file (mode `APPEND`).

Any new configuration the error handling needs goes in
`global.xml`, not in this file — it contains no global config
elements, only the error handler and sub-flows, and it
references `Database_Config` / `SFTP_Config` by name. No new
config was needed for this refactor: both configs were
already in `global.xml`.

One deliberate exception: `helloworldFlow` is **not** handled
here. It must always return `OK` with HTTP 200, whatever the
input, and its listener error-response already guarantees that.

## API specification

RAML 1.0: [`src/main/resources/api/helloworld.raml`](src/main/resources/api/helloworld.raml)

## Project layout

```
pom.xml                              Maven build, Mule 4.9.0, Java 17, MUnit 2.3.13
mule-artifact.json                   Mule application descriptor
src/main/mule/global.xml             All global config: properties, TLS, HTTPS listener, Database config, SFTP config
src/main/mule/common-error-handler.xml
                                     CommonErrorHandler + failed-employee / SFTP sub-flows (no global config)
src/main/mule/test-api.xml           /helloworld flow + logic sub-flow, /employees/batch Batch Job + per-record DB update
src/main/resources/config.properties Host, port, keystore type/path/password, DB placeholders, SFTP placeholders, batch.block.size
src/main/resources/api/helloworld.raml
src/main/resources/log4j2.xml
src/test/munit/helloworld-test-suite.xml
                                     MUnit tests (100% coverage, see below)
src/test/munit/employee-batch-test-suite.xml
                                     MUnit tests for the batch job (DB mocked)
src/test/munit/common-error-handler-test-suite.xml
                                     MUnit tests for the common error handler (DB + SFTP mocked)
scripts/generate-keystore.sh         Create a self-signed keystore for local runs
```

## MUnit tests — 100% coverage

Generate the keystore first (the TLS config in `global.xml` is loaded
when the tests start, so it needs the keystore file to exist):

```sh
./scripts/generate-keystore.sh
mvn clean test
```

The suite is in `src/test/munit/helloworld-test-suite.xml` and has three tests:

1. `helloworldFlowTest` — calls `helloworldFlow` with no input, asserts the payload is `OK` and that `helloworldLogicFlow` was called once.
2. `helloworldFlow_withArbitraryInput_returnsOK` — calls it with a JSON body, query param, header and POST method, and still asserts `OK`.
3. `helloworldLogicFlowTest` — calls the sub-flow directly and asserts `OK`.

Coverage is enforced in `pom.xml` (`munit-maven-plugin`): application, resource and flow coverage must all be 100%, otherwise the build fails (`failBuild=true`). Reports are generated in `target/site/munit/coverage/` (HTML/JSON) and printed to the console.

The batch suite (`src/test/munit/employee-batch-test-suite.xml`) has five tests, all with `db:update` / `sftp:write` mocked so no real DB or SFTP is needed:

1. `updateEmployeeRecordFlow_success` — a record updates, `empId`/`empName` are saved.
2. `updateEmployeeRecordFlow_dbError_logsFailedEmpId` — a mocked `DB:CONNECTIVITY` error goes through the CommonErrorHandler and the failed `empId` is kept.
3. `writeFailedEmpIdToSftpFlow_success` — a failed `empId` is written to the SFTP file.
4. `writeFailedEmpIdToSftpFlow_sftpError_doesNotFail` — a mocked `SFTP:CONNECTIVITY` error is handled by the CommonErrorHandler and the `empId` is kept.
5. `employeeBatchFlow_acceptsBatch` — a 2-record batch returns `ACCEPTED` (the Batch Job itself runs asynchronously, so this test asserts the 202 response, not per-record counts).

The common error handler suite (`src/test/munit/common-error-handler-test-suite.xml`) has three tests:

1. `commonErrorHandler_dbError_writesFailedEmpIdToSftp` — a DB error in `updateEmployeeRecordFlow` goes through the CommonErrorHandler and calls `handleFailedEmployeeFlow`.
2. `handleFailedEmployeeFlow_success` — failed-employee handling logs the `empId` and calls the SFTP write flow.
3. `handleFailedEmployeeFlow_sftpError_doesNotFail` — an SFTP error while handling a failed record does not fail the handling.

Why the flow is split in two: MUnit does not start flow sources such as the HTTP listener, so the response logic lives in the `helloworldLogicFlow` sub-flow. Tests invoke `helloworldFlow` via `flow-ref`, which runs its `flow-ref` processor and the sub-flow's `set-payload` — the application's only two event processors — so coverage is 100%. The listener's error response still returns `OK` with HTTP 200 if the listener itself errors.

## Import into Anypoint Studio

This is a Maven project. In current Studio versions there is no
separate "Maven-based Mule Project from pom.xml" option — that import
is merged into **Anypoint Studio project from File System**. Do not
use the "Archive file" import (it only extracts files into an
existing project) and do not use **General > Existing Projects into
Workspace** as a first choice.

1. Download the repo as a zip from GitHub and extract it in Windows
   Explorer (right-click the zip > **Extract All**). Watch out: the
   zip extracts one level deep — the folder that contains `pom.xml`
   is the *inner* `test-api-main` folder, not the outer one.
2. In Anypoint Studio: **File > Import…**
3. Expand **Anypoint Studio** and select **Anypoint Studio project
   from File System**, then **Next**.
4. For the Project Root, browse to the extracted folder containing
   `pom.xml`. Untick **Copy project into workspace** to import it
   in place.
5. Check the project name is `test-api` and the Mule runtime is
   **4.9.0** (or the closest 4.9.x / newer runtime you have
   installed — 4.10.3 EE also works for the import step).
6. Click **Finish** and let Studio download the dependencies.
   Studio generates its own `.project`, `.classpath` and
   `.settings/` from `pom.xml` — those files are intentionally
   not in the repo (see `.gitignore`).

1. Generate a self-signed keystore for local HTTPS (the keystore itself
   is intentionally **not** committed to git — it contains a private key):

   ```sh
   ./scripts/generate-keystore.sh
   ```

   This creates `src/main/resources/keystore.jks` with password `changeit`,
   matching the TLS configuration in `src/main/mule/global.xml` and the
   values in `src/main/resources/config.properties`.

2. Build and run:

   ```sh
   mvn clean package
   ```

   Then deploy the resulting jar to Mule runtime / Anypoint Studio, or run
   it from Anypoint Studio.

3. Test it (the `-k` flag accepts the self-signed certificate):

   ```sh
   curl -k https://localhost:8082/helloworld
   # OK

   curl -k -X POST https://localhost:8082/helloworld?foo=bar -d '{"anything": true}'
   # OK
   ```

## Notes

- HTTPS is on port `8082`, host `0.0.0.0` — set in
  `src/main/resources/config.properties`, loaded by `global.xml`.
  Change the keystore password there and use a real certificate in production.
- No APIkit router is used, deliberately: APIkit would reject requests
  that do not match the RAML, whereas this API must return `OK` / `200`
  irrespective of the input. The RAML is the API contract/documentation.
