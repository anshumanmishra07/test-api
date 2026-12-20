# test-api

A minimal MuleSoft (Mule 4) HTTPS API with a single endpoint.

## Endpoint

| Method | Path | Response |
| ------ | ---- | -------- |
| GET / POST / PUT / PATCH / DELETE | `/helloworld` | `200 OK`, plain-text body `OK` |

Irrespective of the input — query parameters, headers, or body — the
response is always `OK` with HTTP status code 200.

## API specification

RAML 1.0: [`src/main/resources/api/helloworld.raml`](src/main/resources/api/helloworld.raml)

## Project layout

```
pom.xml                              Maven build, Mule 4.9.0, Java 17, MUnit 2.3.13
mule-artifact.json                   Mule application descriptor
src/main/mule/global.xml             All global config: properties, TLS, HTTPS listener
src/main/mule/test-api.xml           /helloworld flow + logic sub-flow (no global config)
src/main/resources/config.properties Host, port, keystore type/path/password
src/main/resources/api/helloworld.raml
src/main/resources/log4j2.xml
src/test/munit/helloworld-test-suite.xml
                                     MUnit tests (100% coverage, see below)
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

Why the flow is split in two: MUnit does not start flow sources such as the HTTP listener, so the response logic lives in the `helloworldLogicFlow` sub-flow. Tests invoke `helloworldFlow` via `flow-ref`, which runs its `flow-ref` processor and the sub-flow's `set-payload` — the application's only two event processors — so coverage is 100%. The listener's error response still returns `OK` with HTTP 200 if the listener itself errors.

## Import into Anypoint Studio

This is a Maven project. Use the Maven import, not the generic
Eclipse "Existing Projects into Workspace" import — that one looks
for a `.project` file, and this repo now also includes one
(`.project`, `.classpath`, `.settings/`), so either should work,
but the Maven route is the reliable one:

1. In Anypoint Studio: **File > Import…**
2. Expand **Anypoint Studio** and select **Maven-based Mule Project
   from pom.xml** (in Studio 7, under **Mule**).
3. Browse to this project's `pom.xml` and select it.
4. Check the project name is `test-api` and the Mule runtime is
   **4.9.0** (or the closest 4.9.x runtime you have installed).
5. Click **Finish** and let Studio download the dependencies.

If you use **File > Import… > General > Existing Projects into
Workspace** instead, point it at the project folder itself
(the folder containing `pom.xml`) — not its parent folder — and
make sure **Search for nested projects** / **Copy projects into
workspace** are set as you need them.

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
