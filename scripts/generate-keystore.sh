#!/bin/sh
# Generate a self-signed keystore for local HTTPS testing.
# Requires a JDK (keytool). Do NOT use this self-signed certificate in production.
# Run from the project root. Creates src/main/resources/keystore.jks
# with password "changeit", matching src/main/mule/test-api.xml.
set -e
cd "$(dirname "$0")/.."
mkdir -p src/main/resources
keytool -genkeypair \
  -alias test-api \
  -keyalg RSA -keysize 2048 -validity 365 \
  -keystore src/main/resources/keystore.jks \
  -storetype JKS \
  -storepass changeit -keypass changeit \
  -dname "CN=localhost, OU=test-api, O=test-api, L=Hyderabad, ST=Telangana, C=IN" \
  -noprompt
echo "Created src/main/resources/keystore.jks"
