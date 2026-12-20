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
pom.xml                              Maven build, Mule 4.9.0, Java 17
mule-artifact.json                   Mule application descriptor
src/main/mule/test-api.xml           HTTPS listener (port 8082) + /helloworld flow
src/main/resources/api/helloworld.raml
src/main/resources/log4j2.xml
scripts/generate-keystore.sh         Create a self-signed keystore for local runs
```

## Run it

Prerequisites: JDK 17, Maven, and Anypoint Studio or the Mule runtime.

1. Generate a self-signed keystore for local HTTPS (the keystore itself
   is intentionally **not** committed to git — it contains a private key):

   ```sh
   ./scripts/generate-keystore.sh
   ```

   This creates `src/main/resources/keystore.jks` with password `changeit`,
   matching the TLS configuration in `src/main/mule/test-api.xml`.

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

- HTTPS is on port `8082`, host `0.0.0.0`.
- Change the keystore password and use a real certificate in production.
- No APIkit router is used, deliberately: APIkit would reject requests
  that do not match the RAML, whereas this API must return `OK` / `200`
  irrespective of the input. The RAML is the API contract/documentation.
