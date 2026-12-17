# Akamai CPS sensor certificate delivery plugin (prototype)

**Not production-ready.** This project is an initial TLM sensor-plugin
foundation using `AbstractCertificateDeliveryWorkflow`. The delivery SDK routes
`generateCsr` and `dispatchCertificate` (implemented by `installCertificate`);
both return `NOT_IMPLEMENTED`. It cannot issue, renew, stage or deploy
certificates. Unlike the prior automation prototype, this workflow has no
`testConnection`, discovery, or separate `validateCertificate` action.

The CPS client contains request methods for listing/creating enrollments,
reading changes and CSRs, uploading a certificate payload and reading staging
or production deployment data. These methods are not connected to a TLM
workflow and have only been exercised against mocks. Callers must validate CPS state,
certificate/key matching, complete chains, correlation and safe recovery before
using mutating operations.

## Requirements

- Java 17+, Maven 3.6+, and network access to DigiCert's public TLM plugin SDK
  Maven repository.
- A DigiCert sensor with outbound HTTPS access to the configured EdgeGrid host.
- An Akamai API client with appropriate CPS permissions for the contract.
  Enter the client token, access token and secret as sensitive connector fields.
- The prototype accepts only `*.luna.akamaiapis.net` EdgeGrid hosts and does
  not yet support account-switch keys or secrets-manager integration.

Production requests use Akamai's Java EdgeGrid signer and standard Java TLS
certificate/hostname verification. The self-signed HTTPS trust in the
integration tests is test-only. Automatic HTTP retries and redirects are
disabled, particularly because a CPS write can succeed even when its response
is lost.

## Build and test

From this directory:

```bash
mvn test -s settings.xml
mvn verify -s settings.xml
bash build.sh
```

Surefire runs unit tests; Failsafe runs `*IT` integration tests on `verify`.
`build.sh` creates a prototype ZIP and SHA-256 checksum under `plugin-dist/`.
Do not upload the prototype for production use.

The prototype has not been verified against an actual sensor.

## Remaining work

The [design and implementation plan](../../SENSOR-PLUGIN-DESIGN.md) lists the
blocking TLM engineering questions, including stable target identity,
cross-action state, retry behavior, renewal and asynchronous deployment.
Do not enable lifecycle automation until those questions are resolved and a
non-production Akamai/TLM end-to-end test has succeeded.
